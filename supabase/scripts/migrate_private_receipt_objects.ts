import { createClient } from "../../apps/web/node_modules/@supabase/supabase-js/dist/index.mjs";
import { type SupabaseClient } from "../../apps/web/node_modules/@supabase/supabase-js/dist/index.mjs";
import { z } from "../../apps/web/node_modules/zod/index.js";
import {
	parseCanonicalLoopbackSupabaseUrl,
	requireMigrationServiceRoleKey,
	ReceiptMigrationConfigError,
	type MigrationEnvironment,
} from "./receipt_migration_authority";
import {
	createReceiptObjectMigrationGateway,
	migrateReceiptObject,
	receiptIdSchema,
	receiptRowSchema,
	type ReceiptMigrationOutcome,
} from "./receipt_object_migration_core";

export {
	createReceiptObjectMigrationGateway,
	migrateReceiptObject,
	parseLegacyReceiptObject,
} from "./receipt_object_migration_core";
export type {
	ReceiptMigrationRow,
	ReceiptObjectMove,
	ReceiptObjectMigrationGateway,
	ReceiptMigrationOutcome,
} from "./receipt_object_migration_core";

export { ReceiptMigrationConfigError } from "./receipt_migration_authority";

export type MigrationOptions = {
	readonly dryRun: boolean;
	readonly limit: number;
	readonly receiptId?: string;
};

function parseLimit(argumentsList: readonly string[]): number {
	const value = argumentsList.find((argument) =>
		argument.startsWith("--limit="),
	);
	if (value === undefined) return 100;
	const limit = Number(value.slice("--limit=".length));
	if (!Number.isSafeInteger(limit) || limit < 1 || limit > 1000)
		throw new ReceiptMigrationConfigError("invalid_arguments");
	return limit;
}

function parseReceiptId(argumentsList: readonly string[]): string | undefined {
	const values = argumentsList.filter((argument) =>
		argument.startsWith("--receipt-id="),
	);
	if (values.length > 1)
		throw new ReceiptMigrationConfigError("invalid_arguments");
	if (values.length === 0) return undefined;
	const parsed = receiptIdSchema.safeParse(
		values[0]?.slice("--receipt-id=".length),
	);
	if (!parsed.success)
		throw new ReceiptMigrationConfigError("invalid_arguments");
	return parsed.data;
}

type MigrationExecutionConfiguration = {
	readonly options: MigrationOptions;
	readonly supabaseUrl: URL;
	readonly serviceRoleKey: string;
};

export type MigrationClientFactory = (
	supabaseUrl: string,
	serviceRoleKey: string,
) => SupabaseClient;

export type ReceiptObjectMigrationReport = {
	readonly dryRun: boolean;
	readonly scanned: number;
	readonly summary: Record<ReceiptMigrationOutcome["kind"], number>;
};

export type ReceiptObjectMigrationRunInput = {
	readonly argumentsList: readonly string[];
	readonly environment: MigrationEnvironment;
	readonly clientFactory: MigrationClientFactory;
	readonly report: (result: ReceiptObjectMigrationReport) => void;
};

function parseMigrationExecutionConfiguration(
	argumentsList: readonly string[],
	environment: MigrationEnvironment,
): MigrationExecutionConfiguration {
	const supabaseUrl = parseCanonicalLoopbackSupabaseUrl(environment);
	const serviceRoleKey = requireMigrationServiceRoleKey(environment);
	if (
		argumentsList.some(
			(argument) =>
				argument !== "--apply" &&
				!argument.startsWith("--limit=") &&
				!argument.startsWith("--receipt-id="),
		)
	) {
		throw new ReceiptMigrationConfigError("invalid_arguments");
	}
	const receiptId = parseReceiptId(argumentsList);
	return {
		supabaseUrl,
		serviceRoleKey,
		options: {
			dryRun: !argumentsList.includes("--apply"),
			limit: parseLimit(argumentsList),
			...(receiptId === undefined ? {} : { receiptId }),
		},
	};
}

export function parseMigrationOptions(
	argumentsList: readonly string[],
	environment: MigrationEnvironment,
): MigrationOptions {
	return parseMigrationExecutionConfiguration(argumentsList, environment)
		.options;
}

export async function runReceiptObjectMigration(
	input: ReceiptObjectMigrationRunInput,
): Promise<void> {
	const configuration = parseMigrationExecutionConfiguration(
		input.argumentsList,
		input.environment,
	);
	const client = input.clientFactory(
		configuration.supabaseUrl.href,
		configuration.serviceRoleKey,
	);
	const receiptQuery = client
		.from("receipts")
		.select("id,trip_id,image_url")
		.order("id")
		.limit(configuration.options.limit);
	const { data, error } = await (configuration.options.receiptId === undefined
		? receiptQuery
		: receiptQuery.eq("id", configuration.options.receiptId));
	if (error !== null)
		throw new ReceiptMigrationConfigError("missing_configuration");
	const parsed = z.array(receiptRowSchema).safeParse(data);
	if (!parsed.success)
		throw new ReceiptMigrationConfigError("missing_configuration");
	const gateway = createReceiptObjectMigrationGateway(client);
	const outcomes = await Promise.all(
		parsed.data.map((row) =>
			migrateReceiptObject({
				row,
				gateway,
				dryRun: configuration.options.dryRun,
			}),
		),
	);
	const summary = outcomes.reduce<
		Record<ReceiptMigrationOutcome["kind"], number>
	>(
		(counts, outcome) => ({
			...counts,
			[outcome.kind]: counts[outcome.kind] + 1,
		}),
		{ already_canonical: 0, would_migrate: 0, migrated: 0, failed: 0 },
	);
	input.report({
		dryRun: configuration.options.dryRun,
		scanned: parsed.data.length,
		summary,
	});
}

if (import.meta.main) {
	await runReceiptObjectMigration({
		argumentsList: process.argv.slice(2),
		environment: process.env,
		clientFactory: (supabaseUrl, serviceRoleKey) =>
			createClient(supabaseUrl, serviceRoleKey, {
				auth: { autoRefreshToken: false, persistSession: false },
			}),
		report: (result) => console.info(JSON.stringify(result)),
	});
}
