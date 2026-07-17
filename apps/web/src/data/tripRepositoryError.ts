export class TripRepositoryError extends Error {
  constructor(readonly causeMessage: string) {
    super(`Trip repository failed: ${causeMessage}`);
    this.name = "TripRepositoryError";
  }
}
