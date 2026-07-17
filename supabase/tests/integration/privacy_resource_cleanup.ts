import { z } from "../../../apps/web/node_modules/zod/index.js";
import { runLocalSql } from "./local_database_support";

const uuidSchema = z.string().uuid();
const objectPathSchema = z.string().regex(/^[A-Za-z0-9_./-]+$/);
const censusSchema = z.object({
	users: z.number().int().nonnegative(),
	trips: z.number().int().nonnegative(),
	objects: z.number().int().nonnegative(),
	deletionJobs: z.number().int().nonnegative(),
	erasureJobs: z.number().int().nonnegative(),
	auditRows: z.number().int().nonnegative(),
	reviewRows: z.number().int().nonnegative(),
});

export type LocalRunResources = {
	readonly userIds: readonly string[];
	readonly tripIds: readonly string[];
	readonly objectPaths: readonly string[];
};

function uuidArraySql(values: readonly string[]): string {
	const parsed = values.map((value) => uuidSchema.parse(value));
	return parsed.length === 0
		? "array[]::uuid[]"
		: `array[${parsed.map((value) => `'${value}'::uuid`).join(",")}]`;
}

function textArraySql(values: readonly string[]): string {
	const parsed = values.map((value) => objectPathSchema.parse(value));
	return parsed.length === 0
		? "array[]::text[]"
		: `array[${parsed.map((value) => `'${value}'::text`).join(",")}]`;
}

export function removePrivateRunRows(resources: LocalRunResources): boolean {
	const users = uuidArraySql(resources.userIds);
	const trips = uuidArraySql(resources.tripIds);
	return runLocalSql(`
    delete from private.trip_deletion_jobs
      where trip_id = any(${trips}) or requested_by = any(${users});
    delete from private.account_erasure_jobs where subject_id = any(${users});
    delete from private.expense_privacy_audit where trip_id = any(${trips});
    delete from private.expense_privacy_review where trip_id = any(${trips});
  `).succeeded;
}

export function countLocalRunResources(resources: LocalRunResources): number {
	const users = uuidArraySql(resources.userIds);
	const trips = uuidArraySql(resources.tripIds);
	const objects = textArraySql(resources.objectPaths);
	const result = runLocalSql(`
    select jsonb_build_object(
      'users', (select count(*)::integer from auth.users where id = any(${users})),
      'trips', (select count(*)::integer from public.trips where id = any(${trips})),
      'objects', (select count(*)::integer from storage.objects where name = any(${objects})),
      'deletionJobs', (select count(*)::integer from private.trip_deletion_jobs
        where trip_id = any(${trips}) or requested_by = any(${users})),
      'erasureJobs', (select count(*)::integer from private.account_erasure_jobs
        where subject_id = any(${users})),
      'auditRows', (select count(*)::integer from private.expense_privacy_audit
        where trip_id = any(${trips})),
      'reviewRows', (select count(*)::integer from private.expense_privacy_review
        where trip_id = any(${trips}))
    );
  `);
	if (!result.succeeded) {
		return 1;
	}
	const census = censusSchema.parse(JSON.parse(result.output));
	return Object.values(census).reduce((total, count) => total + count, 0);
}
