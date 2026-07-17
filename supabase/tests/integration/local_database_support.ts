import { z } from "../../../apps/web/node_modules/zod/index.js";
import { ContractUnavailableError } from "./expense_privacy_contract_support";
import type { ReadyPrivacyFixture } from "./expense_privacy_fixture";
import { readLocalSupabaseStatus } from "./local_supabase_status";

const uuidSchema = z.string().uuid();
const backendPidSchema = z.coerce.number().int().positive();
const blockedTransactionSchema = z.object({
	backendPid: backendPidSchema,
	transactionId: z.string().regex(/^\d+$/),
});
const blockedTransactionsSchema = z.array(blockedTransactionSchema);

function localDatabaseUrl(): URL {
	const status = readLocalSupabaseStatus();
	if (status.databaseUrl === null) {
		throw new ContractUnavailableError("local_database_url");
	}
	return status.databaseUrl;
}

export type LocalSqlResult = {
	readonly succeeded: boolean;
	readonly output: string;
};

export function runLocalSql(sql: string): LocalSqlResult {
	const processResult = Bun.spawnSync(
		[
			"psql",
			localDatabaseUrl().href,
			"--no-psqlrc",
			"--quiet",
			"--tuples-only",
			"--no-align",
			"--set",
			"ON_ERROR_STOP=1",
		],
		{
			stdin: new TextEncoder().encode(sql),
			stdout: "pipe",
			stderr: "pipe",
		},
	);
	return {
		succeeded: processResult.exitCode === 0,
		output: new TextDecoder().decode(processResult.stdout).trim(),
	};
}

export class ParentRowLock {
	private released = false;

	private constructor(
		private readonly processHandle: Bun.Subprocess<"pipe", "pipe", "pipe">,
		readonly backendPid: number,
	) {}

	static async acquire(expenseIdInput: string): Promise<ParentRowLock> {
		const expenseId = uuidSchema.parse(expenseIdInput);
		const processHandle = Bun.spawn(
			[
				"psql",
				localDatabaseUrl().href,
				"--no-psqlrc",
				"--quiet",
				"--tuples-only",
				"--no-align",
				"--set",
				"ON_ERROR_STOP=1",
			],
			{ stdin: "pipe", stdout: "pipe", stderr: "pipe" },
		);
		processHandle.stdin.write(
			`begin; select 1 from public.expenses where id = '${expenseId}' for update; select 'PID:' || pg_backend_pid(); select 'READY';\n`,
		);
		await processHandle.stdin.flush();
		const reader = processHandle.stdout.getReader();
		const decoder = new TextDecoder();
		let output = "";
		while (!output.includes("READY")) {
			const chunk = await reader.read();
			if (chunk.done) {
				throw new ContractUnavailableError("parent_lock_session");
			}
			output += decoder.decode(chunk.value, { stream: true });
		}
		reader.releaseLock();
		const backendPid = backendPidSchema.safeParse(
			output.match(/PID:(\d+)/)?.[1],
		);
		if (!backendPid.success) {
			throw new ContractUnavailableError("parent_lock_backend");
		}
		return new ParentRowLock(processHandle, backendPid.data);
	}

	async release(): Promise<void> {
		if (this.released) {
			return;
		}
		this.released = true;
		this.processHandle.stdin.write("commit;\\q\n");
		this.processHandle.stdin.end();
		if ((await this.processHandle.exited) !== 0) {
			throw new ContractUnavailableError("parent_lock_release");
		}
	}
}

export type BlockedTransaction = z.infer<typeof blockedTransactionSchema>;

export async function waitForBlockedTransactions(
	blockingBackendPid: number,
	minimum: number,
	maximumAttempts = 200,
): Promise<readonly BlockedTransaction[]> {
	const blocker = backendPidSchema.parse(blockingBackendPid);
	for (let attempt = 0; attempt < maximumAttempts; attempt += 1) {
		const result = runLocalSql(`
			with blocker_transactions as (
				select transactionid from pg_catalog.pg_locks
				where pid = ${blocker} and locktype = 'transactionid' and granted
			), scoped_waiters as (
				select distinct waiter.pid, waiter.transactionid::text as transaction_id
				from pg_catalog.pg_locks waiter
				join blocker_transactions blocker
					on blocker.transactionid = waiter.transactionid
				where waiter.locktype = 'transactionid' and not waiter.granted
			)
			select coalesce(string_agg(pid::text || ':' || transaction_id, ',' order by pid), '')
			from scoped_waiters;
    `);
		const parsed = blockedTransactionsSchema.safeParse(
			result.output.length === 0
				? []
				: result.output.split(",").map((entry) => {
						const [backendPid, transactionId] = entry.split(":");
						return { backendPid, transactionId };
					}),
		);
		if (result.succeeded && parsed.success && parsed.data.length >= minimum) {
			return parsed.data;
		}
		await new Promise<void>((resolve) => setImmediate(resolve));
	}
	return [];
}

export type BypassChildFixture = {
	readonly participantId: string;
	readonly itemId: string;
	readonly itemMemberId: string;
};

export function seedBypassPrivateChildren(
	fixture: ReadyPrivacyFixture,
	expenseIdInput: string,
): BypassChildFixture {
	const expenseId = uuidSchema.parse(expenseIdInput);
	const participantId = crypto.randomUUID();
	const itemId = crypto.randomUUID();
	const itemMemberId = crypto.randomUUID();
	const userId = uuidSchema.parse(fixture.aId);
	const result = runLocalSql(`
    begin;
    set local session_replication_role = replica;
    insert into public.expense_participants (id, expense_id, user_id, amount)
    values ('${participantId}', '${expenseId}', '${userId}', 1);
    insert into public.expense_items (id, expense_id, name, amount, quantity)
    values ('${itemId}', '${expenseId}', 'probe', 1, 1);
    insert into public.expense_item_members (id, expense_item_id, user_id)
    values ('${itemMemberId}', '${itemId}', '${userId}');
    commit;
  `);
	if (!result.succeeded) {
		throw new ContractUnavailableError("private_child_fixture");
	}
	return { participantId, itemId, itemMemberId };
}
