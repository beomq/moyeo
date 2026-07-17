export type CompanionInfo = {
  readonly name: string;
  readonly count: number;
  readonly trips: readonly string[];
};

export type CurrentProfile = {
  readonly id: string;
  readonly email: string;
  readonly name: string | null;
  readonly avatarUrl: string | null;
};

export type CategorySummary = {
  readonly category: string;
  readonly amount: number;
  readonly percentage: number;
};
