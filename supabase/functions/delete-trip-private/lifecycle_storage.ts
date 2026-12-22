export type LifecycleStorageEntry = {
  readonly name: string;
  readonly id: string | null;
};

export interface LifecycleStorage {
  list(
    prefix: string,
    options: { readonly limit: number; readonly offset: number },
  ): Promise<{
    readonly data: readonly LifecycleStorageEntry[] | null;
    readonly error: unknown | null;
  }>;
  remove(paths: readonly string[]): Promise<{ readonly error: unknown | null }>;
}

const storagePageSize = 1000;
type Renew = () => Promise<boolean>;

function isSafeSegment(value: string): boolean {
  return (
    value.length > 0 &&
    !value.includes("/") &&
    !value.includes("\\") &&
    value !== "." &&
    value !== ".."
  );
}

function childPath(prefix: string, name: string): string {
  return prefix.length === 0 ? name : `${prefix}/${name}`;
}

async function collectPaths(
  storage: LifecycleStorage,
  prefix: string,
  renew?: Renew,
): Promise<readonly string[] | null> {
  const paths: string[] = [];
  for (let offset = 0;; offset += storagePageSize) {
    if (renew && !(await renew())) return null;
    const listed = await storage.list(prefix, {
      limit: storagePageSize,
      offset,
    });
    if (listed.error !== null || listed.data === null) return null;
    for (const entry of listed.data) {
      if (!isSafeSegment(entry.name)) return null;
      const path = childPath(prefix, entry.name);
      if (entry.id === null) {
        const nested = await collectPaths(storage, path, renew);
        if (nested === null) return null;
        paths.push(...nested);
      } else {
        paths.push(path);
      }
    }
    if (listed.data.length < storagePageSize) return paths;
  }
}

export async function removeStoragePaths(
  storage: LifecycleStorage,
  paths: readonly string[],
  renew?: Renew,
): Promise<boolean> {
  for (let start = 0; start < paths.length; start += storagePageSize) {
    if (renew && !(await renew())) return false;
    const removed = await storage.remove(
      paths.slice(start, start + storagePageSize),
    );
    if (removed.error !== null) return false;
  }
  return true;
}

export async function removeStoragePrefixes(
  storage: LifecycleStorage,
  prefixes: readonly string[],
  renew?: Renew,
): Promise<boolean> {
  const paths = new Set<string>();
  for (const prefix of prefixes) {
    const nested = await collectPaths(storage, prefix, renew);
    if (nested === null) return false;
    for (const path of nested) paths.add(path);
  }
  if (!(await removeStoragePaths(storage, [...paths], renew))) return false;
  for (const prefix of prefixes) {
    if (renew && !(await renew())) return false;
    const check = await storage.list(prefix, { limit: 1, offset: 0 });
    if (check.error !== null || check.data?.length !== 0) return false;
  }
  return true;
}

export function tripStoragePrefixes(tripId: string): readonly string[] {
  return [`trips/${tripId}`, `shopping/${tripId}`];
}
