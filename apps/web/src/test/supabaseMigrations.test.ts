import { existsSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "bun:test";

describe("supabase migration policy repairs", () => {
  it("restricts schedule vote writes to wishlist schedules", () => {
    // Given
    const migrationPath = fileURLToPath(new URL("../../../../supabase/migrations/202606050003_schedule_votes_wishlist_policy_repair.sql", import.meta.url));
    const broadPolicyRepairPath = fileURLToPath(new URL("../../../../supabase/migrations/202606050004_schedule_votes_broad_policy_repair.sql", import.meta.url));
    const legacyPlaceVotesRepairPath = fileURLToPath(new URL("../../../../supabase/migrations/202606050005_place_votes_policy_repair.sql", import.meta.url));

    // When
    const exists = existsSync(migrationPath);
    const broadPolicyRepairExists = existsSync(broadPolicyRepairPath);
    const legacyPlaceVotesRepairExists = existsSync(legacyPlaceVotesRepairPath);
    const migrationSql = exists ? readFileSync(migrationPath, "utf8") : "";
    const broadPolicyRepairSql = broadPolicyRepairExists ? readFileSync(broadPolicyRepairPath, "utf8") : "";
    const legacyPlaceVotesRepairSql = legacyPlaceVotesRepairExists ? readFileSync(legacyPlaceVotesRepairPath, "utf8") : "";

    // Then
    expect(exists).toBe(true);
    expect(broadPolicyRepairExists).toBe(true);
    expect(legacyPlaceVotesRepairExists).toBe(true);
    expect(migrationSql).toContain("vote_schedule.status = 'wishlist'");
    expect(migrationSql).toContain("schedule_votes_insert_self");
    expect(migrationSql).toContain("schedule_votes_update_self");
    expect(broadPolicyRepairSql).toContain('DROP POLICY IF EXISTS "schedule_votes_trip_members"');
    expect(legacyPlaceVotesRepairSql).toContain('DROP POLICY IF EXISTS "place_votes_trip_members"');
  });
});
