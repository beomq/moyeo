import { describe, expect, it } from "bun:test";
import { z } from "../../../apps/web/node_modules/zod/index.js";
import { runLocalSql } from "./local_database_support";

const policySchema = z.array(
	z.object({
		name: z.string(),
		command: z.enum(["SELECT", "INSERT", "UPDATE", "DELETE"]),
		roles: z.array(z.string()),
	}),
);

describe("Todo 7 storage policy catalog exactness", () => {
	it("retains the exact privacy and approved namespace policy sets", () => {
		// Given
		const privacyPolicies = [
			{
				name: "expense_storage_delete",
				command: "DELETE",
				roles: ["authenticated"],
			},
			{
				name: "expense_storage_insert",
				command: "INSERT",
				roles: ["authenticated"],
			},
			{
				name: "expense_storage_select",
				command: "SELECT",
				roles: ["authenticated"],
			},
			{
				name: "expense_storage_update",
				command: "UPDATE",
				roles: ["authenticated"],
			},
		] satisfies z.infer<typeof policySchema>;
		const retainedPolicies = [
			{ name: "avatar_storage_delete", command: "DELETE", roles: ["public"] },
			{ name: "avatar_storage_read", command: "SELECT", roles: ["public"] },
			{ name: "avatar_storage_update", command: "UPDATE", roles: ["public"] },
			{ name: "avatar_storage_write", command: "INSERT", roles: ["public"] },
			{ name: "trip_storage_cover_read", command: "SELECT", roles: ["public"] },
			{
				name: "trip_storage_shopping_delete",
				command: "DELETE",
				roles: ["public"],
			},
			{
				name: "trip_storage_shopping_insert",
				command: "INSERT",
				roles: ["public"],
			},
			{
				name: "trip_storage_shopping_read",
				command: "SELECT",
				roles: ["public"],
			},
			{
				name: "trip_storage_shopping_update",
				command: "UPDATE",
				roles: ["public"],
			},
		] satisfies z.infer<typeof policySchema>;
		const expected = [
			...retainedPolicies.slice(0, 4),
			...privacyPolicies,
			...retainedPolicies.slice(4),
		];

		// When
		const inspection = runLocalSql(`
      select coalesce(jsonb_agg(jsonb_build_object(
        'name', policyname, 'command', cmd, 'roles', roles
      ) order by policyname), '[]'::jsonb)
      from pg_catalog.pg_policies
      where schemaname = 'storage' and tablename = 'objects';
    `);
		const policies = policySchema.parse(JSON.parse(inspection.output));

		// Then
		expect(inspection.succeeded).toBeTrue();
		expect(
			policies.filter((policy) => policy.name.startsWith("expense_")),
		).toEqual(privacyPolicies);
		expect(policies).toEqual(expected);
	});
});
