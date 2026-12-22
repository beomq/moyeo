import { describe, expect, it } from "bun:test";
import type { AccountErasurePort } from "../../functions/delete-trip-private/lifecycle_account_operation.ts";
import { runAccountErasure } from "../../functions/delete-trip-private/lifecycle_account_operation.ts";
import { runTripDeletion } from "../../functions/delete-trip-private/lifecycle_trip_operation.ts";
import { removeStoragePrefixes } from "../../functions/delete-trip-private/lifecycle_storage.ts";
import type {
	TripDeletionJobStatus,
	TripDeletionPort,
} from "../../functions/delete-trip-private/lifecycle_trip_operation.ts";

class InMemoryTripDeletionPort implements TripDeletionPort {
	constructor(
		private readonly storageSucceeds = true,
		private readonly databaseSucceeds = true,
		private readonly persistenceSucceeds = true,
		private jobStatus: TripDeletionJobStatus = "pending",
	) {}

	storageDeleted = false;
	tripDeleted = false;

	async begin() {
		if (this.jobStatus !== "completed") {
			this.jobStatus = "running";
		}
		return { id: "job", status: this.jobStatus, claimed: true, attempt: 1 };
	}

	async readStatus(): Promise<TripDeletionJobStatus> {
		return this.jobStatus;
	}

	async removeStorage(): Promise<boolean> {
		this.storageDeleted = this.storageSucceeds;
		return this.storageSucceeds;
	}

	async deleteTripRow(): Promise<boolean> {
		this.tripDeleted = this.databaseSucceeds;
		return this.databaseSucceeds;
	}

	async markCompleted(): Promise<boolean> {
		if (!this.persistenceSucceeds) return false;
		this.jobStatus = "completed";
		return true;
	}

	async markFailed(): Promise<void> {
		this.jobStatus = "failed";
	}

	get status(): TripDeletionJobStatus {
		return this.jobStatus;
	}
}

class InMemoryAccountErasurePort implements AccountErasurePort {
	constructor(
		private readonly dataSucceeds = true,
		private readonly queuesDrain = true,
		private readonly residueExists = false,
		private readonly authSucceeds = true,
	) {}

	authDeleted = false;
	jobFailed = false;
	readonly events: string[] = [];

	async begin() {
		this.events.push("begin");
		return { id: "job" };
	}

	async markRunning(): Promise<boolean> {
		this.events.push("running");
		return true;
	}

	async removeSubjectData(): Promise<boolean> {
		this.events.push("data");
		return this.dataSucceeds;
	}

	async drainSubjectQueues(): Promise<boolean> {
		this.events.push("queues");
		return this.queuesDrain;
	}

	async hasQueueResidue(): Promise<boolean> {
		this.events.push("residue");
		return this.residueExists;
	}

	async deleteAuthUser(): Promise<boolean> {
		this.events.push("auth");
		this.authDeleted = this.authSucceeds;
		return this.authSucceeds;
	}

	async markCompleted(): Promise<boolean> {
		this.events.push("completed");
		return true;
	}

	async markFailed(): Promise<void> {
		this.events.push("failed");
		this.jobFailed = true;
	}

	async hasCompletedRetryCapability(): Promise<boolean> {
		return false;
	}
}

describe("Todo 9 lifecycle operations", () => {
	it("stops between provider pages on lease loss and retries only the remaining objects", async () => {
		const objects = new Set(Array.from({ length: 1001 }, (_, i) => `file-${i}`));
		let lease = true;
		let firstRemoval = true;
		const remove = () => removeStoragePrefixes({
			async list(_, { offset, limit }) {
				const names = [...objects].slice(offset, offset + limit);
				return { data: names.map(name => ({ name, id: name })), error: null };
			},
			async remove(paths) {
				if (!lease) throw new TypeError("expired_worker_deleted_objects");
				for (const path of paths) expect(objects.delete(path.slice("trip/".length))).toBeTrue();
				if (firstRemoval) {
					firstRemoval = false;
					lease = false;
				}
				return { error: null };
			},
		}, ["trip"], async () => lease);
		expect(await remove()).toBeFalse();
		expect([...objects]).toEqual(["file-1000"]);
		lease = true;
		expect(await remove()).toBeTrue();
		expect(objects.size).toBe(0);
	});

	it("does not complete a provider delete that leaves a live object", async () => {
		expect(await removeStoragePrefixes({
			async list() { return { data: [{ name: "kept.jpg", id: "object" }], error: null }; },
			async remove() { return { error: null }; },
		}, ["trip"])).toBeFalse();
	});

	it("does not report success when storage, database, or completion persistence fails", async () => {
		// Given
		const ports = [
			new InMemoryTripDeletionPort(false),
			new InMemoryTripDeletionPort(true, false),
			new InMemoryTripDeletionPort(true, true, false),
		] as const;

		// When
		const outcomes = await Promise.all(
			ports.map((port) =>
				runTripDeletion(port, {
					kind: "delete_trip",
					tripId: "trip",
					idempotencyKey: "key",
					accessToken: "token",
					requesterId: "owner",
				}),
			),
		);

		// Then
		expect(outcomes).toEqual([
			{ kind: "failed" },
			{ kind: "failed" },
			{ kind: "failed" },
		]);
		expect(ports.map((port) => port.status)).toEqual([
			"failed",
			"failed",
			"running",
		]);
		expect(ports.map((port) => port.tripDeleted)).toEqual([false, false, true]);
	});

	it("deletes auth last and fails while a queue item remains", async () => {
		// Given
		const port = new InMemoryAccountErasurePort(true, true, true);

		// When
		const outcome = await runAccountErasure(port, {
			subjectId: "subject",
			retryCapability: "capability",
		});

		// Then
		expect(outcome).toEqual({ kind: "failed" });
		expect(port.authDeleted).toBeFalse();
		expect(port.jobFailed).toBeTrue();
		expect(port.events).toEqual([
			"begin",
			"running",
			"data",
			"queues",
			"residue",
			"failed",
		]);
	});

	it("removes data and queues before deleting the authenticated account", async () => {
		// Given
		const port = new InMemoryAccountErasurePort();

		// When
		const outcome = await runAccountErasure(port, {
			subjectId: "subject",
			retryCapability: "capability",
		});

		// Then
		expect(outcome).toEqual({ kind: "completed" });
		expect(port.authDeleted).toBeTrue();
			expect(port.events).toEqual([
			"begin",
			"running",
			"data",
			"queues",
			"residue",
			"auth",
			"completed",
		]);
	});

	it("marks the durable job failed when auth-last deletion fails", async () => {
		// Given
		const port = new InMemoryAccountErasurePort(true, true, false, false);

		// When
		const outcome = await runAccountErasure(port, {
			subjectId: "subject",
			retryCapability: "capability",
		});

		// Then
		expect(outcome).toEqual({ kind: "failed" });
		expect(port.authDeleted).toBeFalse();
		expect(port.jobFailed).toBeTrue();
		expect(port.events).toEqual([
			"begin",
			"running",
			"data",
			"queues",
			"residue",
			"auth",
			"failed",
		]);
	});
});
