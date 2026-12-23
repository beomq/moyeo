import type { ReadableStreamDefaultReader as PipeReader } from "node:stream/web";
import { z } from "zod";
import {
	type LocalSupabaseStatus,
	readLocalSupabaseStatus,
	resolveLocalSupabaseStatusWorkdir,
} from "./local_supabase_status";

const containerInspectSchema = z.array(z.object({
	Id: z.string().regex(/^[a-f0-9]{64}$/),
	NetworkSettings: z.object({
		Ports: z.record(z.string(), z.array(z.object({ HostPort: z.string() })).nullable()),
	}),
}));
const functionSignatureSchema = z.string().regex(
	/^[a-z_][a-z0-9_]*\.[a-z_][a-z0-9_]*\([a-z0-9_, \[\]]+\)$/,
);
const roleSchema = z.string().regex(/^[a-z_][a-z0-9_]*$/);
// `supabase stack logs --output-format stream-json` emits one event per line;
// log entries carry the raw Postgres stderr line in `line`.
const stackLogEventSchema = z.object({ type: z.string() });
const stackLogEntrySchema = z.object({
	type: z.literal("log-entry"),
	service: z.literal("database"),
	line: z.string(),
});
const backendPidSchema = z.number().int().positive();
const postgresLogPrefix = /^\S+ \d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}\.\d{3} UTC \[(\d+)\] \S+@\S+ /;
const functionConfigurationSchema = z.object({
	owner: roleSchema,
	logLockWaits: z.string().nullable(),
	deadlockTimeout: z.string().nullable(),
});

const INSTRUMENTATION_ADVISORY_LOCK = "7391442820260911";
const OBSERVED_PARAMETERS = ["log_lock_waits", "deadlock_timeout"] as const;

type ObservedParameter = (typeof OBSERVED_PARAMETERS)[number];

type FunctionConfiguration = z.infer<typeof functionConfigurationSchema> & {
	readonly signature: string;
};

type AddedParameterPrivilege = {
	readonly owner: string;
	readonly parameter: ObservedParameter;
};

type StreamWaiter = {
	readonly pattern: RegExp;
	readonly resolve: (line: string) => void;
	readonly timer: ReturnType<typeof setTimeout>;
};

type FunctionWaiter = {
	readonly functionName: string;
	readonly minimumDistinctPids: number;
	readonly resolve: (events: readonly LockWaitEvent[]) => void;
	readonly timer: ReturnType<typeof setTimeout>;
};

type LogFraming = "raw" | "stack_stream_json";

type LogStreamSource = {
	readonly command: readonly string[];
	readonly cwd: string | undefined;
	readonly framing: LogFraming;
};

type ObservedLogLine = {
	readonly backendPid: number | null;
	readonly line: string;
};

export type LockWaitTarget = {
	readonly backendPid: number;
	readonly functionName: string;
};

export type LockWaitEvent = {
	readonly backendPid: number;
	readonly line: string;
};

export type FunctionLockWaitTarget = {
	readonly functionName: string;
	readonly minimumDistinctPids: number;
};

function elevatedDatabaseUrl(status: LocalSupabaseStatus): URL {
	const url = status.databaseUrl;
	if (url === null) throw new TypeError("lock_observer_database_url_missing");
	const elevated = new URL(url);
	elevated.username = "supabase_admin";
	return elevated;
}

function runPsql(url: URL, sql: string): string {
	const result = Bun.spawnSync(
		["psql", url.href, "--no-psqlrc", "-X", "-At", "-v", "ON_ERROR_STOP=1", "-c", sql],
		{ stdout: "pipe", stderr: "pipe" },
	);
	if (result.exitCode !== 0) {
		throw new TypeError(`lock_observer_psql_failed:${new TextDecoder().decode(result.stderr).trim()}`);
	}
	return new TextDecoder().decode(result.stdout).trim();
}

function sqlLiteral(value: string): string {
	return `'${value.replaceAll("'", "''")}'`;
}

async function readUntil(
	reader: PipeReader<Uint8Array<ArrayBuffer>>,
	pattern: RegExp,
	timeoutCode: string,
): Promise<void> {
	const decoder = new TextDecoder();
	let output = "";
	let timer: ReturnType<typeof setTimeout> | undefined;
	const timeout = new Promise<never>((_resolve, reject) => {
		timer = setTimeout(() => reject(new TypeError(timeoutCode)), 10_000);
	});
	try {
		while (true) {
			pattern.lastIndex = 0;
			if (pattern.test(output)) return;
			const chunk = await Promise.race([reader.read(), timeout]);
			if (chunk.done) throw new TypeError(`${timeoutCode}:stream_closed`);
			output += decoder.decode(chunk.value, { stream: true });
		}
	} finally {
		if (timer !== undefined) clearTimeout(timer);
	}
}

class InstrumentationLease {
	private closed = false;

	private constructor(
		private readonly processHandle: Bun.Subprocess<"pipe", "pipe", "pipe">,
		private readonly reader: PipeReader<Uint8Array<ArrayBuffer>>,
	) {}

	static async acquire(url: URL): Promise<InstrumentationLease> {
		const processHandle = Bun.spawn(
			["psql", url.href, "--no-psqlrc", "-X", "-At", "-v", "ON_ERROR_STOP=1"],
			{ stdin: "pipe", stdout: "pipe", stderr: "pipe" },
		);
		const reader = processHandle.stdout.getReader();
		const marker = `LOCK_OBSERVER_LEASE_${crypto.randomUUID()}`;
		processHandle.stdin.write(
			`select pg_advisory_lock(${INSTRUMENTATION_ADVISORY_LOCK}); select '${marker}';\n`,
		);
		await processHandle.stdin.flush();
		try {
			await readUntil(reader, new RegExp(`^${marker}$`, "m"), "lock_observer_lease_timeout");
			return new InstrumentationLease(processHandle, reader);
		} catch (error) {
			processHandle.kill();
			reader.releaseLock();
			await processHandle.exited;
			throw error;
		}
	}

	async close(): Promise<void> {
		if (this.closed) return;
		this.closed = true;
		this.processHandle.stdin.write(
			`select pg_advisory_unlock(${INSTRUMENTATION_ADVISORY_LOCK});\\q\n`,
		);
		this.processHandle.stdin.end();
		this.reader.releaseLock();
		if ((await this.processHandle.exited) !== 0) {
			throw new TypeError("lock_observer_lease_release_failed");
		}
	}
}

function readFunctionConfiguration(url: URL, signature: string): FunctionConfiguration {
	const raw = runPsql(url, `
		select json_build_object(
			'owner', pg_get_userbyid(proowner),
			'logLockWaits', (select split_part(setting, '=', 2) from unnest(coalesce(proconfig, array[]::text[])) setting where split_part(setting, '=', 1)='log_lock_waits'),
			'deadlockTimeout', (select split_part(setting, '=', 2) from unnest(coalesce(proconfig, array[]::text[])) setting where split_part(setting, '=', 1)='deadlock_timeout')
		)
		from pg_catalog.pg_proc where oid=${sqlLiteral(signature)}::regprocedure;
	`);
	return { signature, ...functionConfigurationSchema.parse(JSON.parse(raw)) };
}

function restoreScalarSetting(
	url: URL,
	signature: string,
	parameter: ObservedParameter,
	value: string | null,
): void {
	runPsql(
		url,
		value === null
			? `alter function ${signature} reset ${parameter};`
			: `alter function ${signature} set ${parameter}=${sqlLiteral(value)};`,
	);
}

function restoreFunctionConfigurations(
	url: URL,
	configurations: readonly FunctionConfiguration[],
): void {
	for (const configuration of configurations) {
		restoreScalarSetting(url, configuration.signature, "log_lock_waits", configuration.logLockWaits);
		restoreScalarSetting(url, configuration.signature, "deadlock_timeout", configuration.deadlockTimeout);
	}
}

function grantRequiredParameterPrivileges(
	url: URL,
	configurations: readonly FunctionConfiguration[],
): readonly AddedParameterPrivilege[] {
	const added: AddedParameterPrivilege[] = [];
	const seen = new Set<string>();
	try {
		for (const configuration of configurations) {
			for (const parameter of OBSERVED_PARAMETERS) {
				const key = `${configuration.owner}:${parameter}`;
				if (seen.has(key)) continue;
				seen.add(key);
				const alreadyGranted = runPsql(
					url,
					`select has_parameter_privilege(${sqlLiteral(configuration.owner)}, ${sqlLiteral(parameter)}, 'SET');`,
				) === "t";
				if (alreadyGranted) continue;
				runPsql(url, `grant set on parameter ${parameter} to ${configuration.owner};`);
				added.push({ owner: configuration.owner, parameter });
			}
		}
		return added;
	} catch (error) {
		revokeAddedParameterPrivileges(url, added);
		throw error;
	}
}

function revokeAddedParameterPrivileges(
	url: URL,
	privileges: readonly AddedParameterPrivilege[],
): void {
	for (const privilege of privileges) {
		runPsql(url, `revoke set on parameter ${privilege.parameter} from ${privilege.owner};`);
	}
}

function resolveDatabaseContainer(databasePort: string): string {
	const listed = Bun.spawnSync(["docker", "container", "ls", "-q"], {
		stdout: "pipe",
		stderr: "pipe",
	});
	if (listed.exitCode !== 0) throw new TypeError("lock_observer_docker_list_failed");
	const ids = new TextDecoder().decode(listed.stdout).trim().split(/\s+/).filter(Boolean);
	if (ids.length === 0) throw new TypeError("lock_observer_no_containers");
	const inspected = Bun.spawnSync(["docker", "inspect", ...ids], {
		stdout: "pipe",
		stderr: "pipe",
	});
	if (inspected.exitCode !== 0) throw new TypeError("lock_observer_docker_inspect_failed");
	const containers = containerInspectSchema.parse(JSON.parse(new TextDecoder().decode(inspected.stdout)));
	const matches = containers.filter((container) =>
		container.NetworkSettings.Ports["5432/tcp"]?.some(
			(binding) => binding.HostPort === databasePort,
		),
	);
	if (matches.length !== 1) throw new TypeError("lock_observer_database_container_ambiguous");
	return matches[0].Id;
}

/**
 * Legacy CLI stacks run Postgres in a container published on the status port.
 * Managed stacks (native or container) are followed through the CLI from the
 * same workdir that resolved the status, from just before the readiness marker.
 */
function resolveLogStreamSource(status: LocalSupabaseStatus, url: URL): LogStreamSource {
	switch (status.management) {
		case "legacy_cli":
			return {
				command: ["docker", "logs", "--follow", "--since", "0s", resolveDatabaseContainer(url.port)],
				cwd: undefined,
				framing: "raw",
			};
		case "managed_stack":
			return {
				command: [
					"supabase", "stack", "logs", "--service", "database", "--follow",
					"--since", new Date().toISOString(), "--output-format", "stream-json",
				],
				cwd: resolveLocalSupabaseStatusWorkdir(Bun.env),
				framing: "stack_stream_json",
			};
		default: {
			const unreachable: never = status.management;
			throw new TypeError(`lock_observer_unknown_management:${String(unreachable)}`);
		}
	}
}

function decodeLogLine(framing: LogFraming, rawLine: string): string | null {
	switch (framing) {
		case "raw":
			return rawLine;
		case "stack_stream_json": {
			if (rawLine.trim().length === 0) return null;
			const decoded: unknown = JSON.parse(rawLine);
			if (stackLogEventSchema.parse(decoded).type !== "log-entry") return null;
			return stackLogEntrySchema.parse(decoded).line;
		}
		default: {
			const unreachable: never = framing;
			throw new TypeError(`lock_observer_unknown_framing:${String(unreachable)}`);
		}
	}
}

/**
 * Contract for deterministic RPC lock tests:
 * open before triggering, execute the real RPC in a controlled SQL session,
 * capture pg_backend_pid(), await its lock-wait event, then release the blocker.
 * close() must run in finally and restores only observer-owned instrumentation.
 */
export class EventDrivenLockObserver {
	private readonly waiters = new Set<StreamWaiter>();
	private readonly functionWaiters = new Set<FunctionWaiter>();
	private readonly lines: string[] = [];
	private readonly observedLines: ObservedLogLine[] = [];
	private closed = false;

	private constructor(
		private readonly url: URL,
		private readonly configurations: readonly FunctionConfiguration[],
		private readonly addedPrivileges: readonly AddedParameterPrivilege[],
		private readonly lease: InstrumentationLease,
		private readonly processHandle: Bun.Subprocess<"ignore", "pipe", "pipe">,
		framing: LogFraming,
	) {
		void this.consume(processHandle.stdout, framing);
		void this.consume(processHandle.stderr, "raw");
	}

	static async open(functionSignatures: readonly string[]): Promise<EventDrivenLockObserver> {
		if (functionSignatures.length === 0) throw new TypeError("lock_observer_functions_missing");
		const signatures = functionSignatures.map((value) => functionSignatureSchema.parse(value));
		const status = readLocalSupabaseStatus();
		const url = elevatedDatabaseUrl(status);
		const lease = await InstrumentationLease.acquire(url);
		let configurations: readonly FunctionConfiguration[] = [];
		let addedPrivileges: readonly AddedParameterPrivilege[] = [];
		let processHandle: Bun.Subprocess<"ignore", "pipe", "pipe"> | undefined;
		try {
			configurations = signatures.map((signature) => readFunctionConfiguration(url, signature));
			addedPrivileges = grantRequiredParameterPrivileges(url, configurations);
			for (const configuration of configurations) {
				runPsql(url, `alter function ${configuration.signature} set log_lock_waits=on; alter function ${configuration.signature} set deadlock_timeout='50ms';`);
			}
			const source = resolveLogStreamSource(status, url);
			processHandle = Bun.spawn([...source.command], {
				stdin: "ignore",
				stdout: "pipe",
				stderr: "pipe",
				...(source.cwd === undefined ? {} : { cwd: source.cwd }),
			});
			const observer = new EventDrivenLockObserver(
				url,
				configurations,
				addedPrivileges,
				lease,
				processHandle,
				source.framing,
			);
			const marker = `LOCK_OBSERVER_READY_${crypto.randomUUID()}`;
			const ready = observer.waitForLine(new RegExp(marker), 10_000, "lock_observer_ready_timeout");
			runPsql(url, `do $$ begin raise log ${sqlLiteral(marker)}; end $$;`);
			await ready;
			return observer;
		} catch (error) {
			processHandle?.kill();
			if (processHandle !== undefined) await processHandle.exited;
			try {
				restoreFunctionConfigurations(url, configurations);
			} finally {
				try {
					revokeAddedParameterPrivileges(url, addedPrivileges);
				} finally {
					await lease.close();
				}
			}
			throw error;
		}
	}

	waitForLockWait(target: LockWaitTarget, timeoutMs = 10_000): Promise<LockWaitEvent> {
		const backendPid = backendPidSchema.parse(target.backendPid);
		const functionName = z.string().regex(/^[a-z_][a-z0-9_]*$/).parse(target.functionName);
		return this.waitForLine(
			new RegExp(
				`^\\S+ \\d{4}-\\d{2}-\\d{2} \\d{2}:\\d{2}:\\d{2}\\.\\d{3} UTC \\[${backendPid}\\] \\S+@\\S+ .*still waiting for .*lock`,
				"i",
			),
			timeoutMs,
			`lock_wait_timeout:${functionName}:${backendPid}`,
		).then((line) => ({ backendPid, line }));
	}

	waitForFunctionLockWaits(
		target: FunctionLockWaitTarget,
		timeoutMs = 10_000,
	): Promise<readonly LockWaitEvent[]> {
		const functionName = z.string().regex(/^[a-z_][a-z0-9_]*$/).parse(target.functionName);
		const minimumDistinctPids = z.number().int().positive().parse(target.minimumDistinctPids);
		const existing = this.matchingFunctionLockWaits(functionName);
		if (existing.length >= minimumDistinctPids) return Promise.resolve(existing);
		return new Promise<readonly LockWaitEvent[]>((resolve, reject) => {
			const waiter: FunctionWaiter = {
				functionName,
				minimumDistinctPids,
				resolve,
				timer: setTimeout(() => {
					this.functionWaiters.delete(waiter);
					reject(new TypeError(`function_lock_wait_timeout:${functionName}:${minimumDistinctPids}`));
				}, timeoutMs),
			};
			this.functionWaiters.add(waiter);
		});
	}

	async close(): Promise<void> {
		if (this.closed) return;
		this.closed = true;
		this.processHandle.kill();
		await this.processHandle.exited;
		try {
			restoreFunctionConfigurations(this.url, this.configurations);
		} finally {
			try {
				revokeAddedParameterPrivileges(this.url, this.addedPrivileges);
			} finally {
				await this.lease.close();
			}
		}
	}

	private async consume(stream: ReadableStream<Uint8Array>, framing: LogFraming): Promise<void> {
		const reader = stream.getReader();
		const decoder = new TextDecoder();
		let pending = "";
		let continuationPid: number | null = null;
		try {
			while (true) {
				const chunk = await reader.read();
				if (chunk.done) return;
				pending += decoder.decode(chunk.value, { stream: true });
				const parts = pending.split("\n");
				pending = parts.pop() ?? "";
				for (const rawLine of parts) {
					const line = decodeLogLine(framing, rawLine);
					if (line === null) continue;
					const prefixedPid = line.match(postgresLogPrefix)?.[1];
					if (prefixedPid !== undefined) continuationPid = Number(prefixedPid);
					this.publish(line, continuationPid);
				}
			}
		} finally {
			reader.releaseLock();
		}
	}

	private publish(line: string, backendPid: number | null): void {
		this.lines.push(line);
		this.observedLines.push({ backendPid, line });
		for (const waiter of this.waiters) {
			waiter.pattern.lastIndex = 0;
			if (!waiter.pattern.test(line)) continue;
			clearTimeout(waiter.timer);
			this.waiters.delete(waiter);
			waiter.resolve(line);
		}
		for (const waiter of this.functionWaiters) {
			const events = this.matchingFunctionLockWaits(waiter.functionName);
			if (events.length < waiter.minimumDistinctPids) continue;
			clearTimeout(waiter.timer);
			this.functionWaiters.delete(waiter);
			waiter.resolve(events);
		}
	}

	private matchingFunctionLockWaits(functionName: string): readonly LockWaitEvent[] {
		const functionPids = new Set<number>();
		for (const entry of this.observedLines) {
			if (entry.backendPid !== null && entry.line.includes(functionName)) {
				functionPids.add(entry.backendPid);
			}
		}
		const events = new Map<number, LockWaitEvent>();
		for (const entry of this.observedLines) {
			if (
				entry.backendPid === null ||
				!functionPids.has(entry.backendPid) ||
				!/still waiting for .*lock/i.test(entry.line)
			) continue;
			events.set(entry.backendPid, { backendPid: entry.backendPid, line: entry.line });
		}
		return [...events.values()];
	}

	private waitForLine(pattern: RegExp, timeoutMs: number, timeoutCode: string): Promise<string> {
		for (const line of this.lines) {
			pattern.lastIndex = 0;
			if (pattern.test(line)) return Promise.resolve(line);
		}
		return new Promise<string>((resolve, reject) => {
			const waiter: StreamWaiter = {
				pattern,
				resolve,
				timer: setTimeout(() => {
					this.waiters.delete(waiter);
					reject(new TypeError(timeoutCode));
				}, timeoutMs),
			};
			this.waiters.add(waiter);
		});
	}
}
