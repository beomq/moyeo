import type { PlaceCategory, TripRole } from "./constants";
import type {
  ExpenseMemoMetadata,
  ExpenseVisibility,
  SettlementScope,
} from "./expensePrivacy";
import type { ViewerId } from "./workspaceIdentity";

export type ScheduleStatus = "confirmed" | "wishlist";

export type Trip = {
  readonly id: string;
  readonly title: string;
  readonly startDate: string;
  readonly endDate: string;
  readonly description: string;
  readonly baseCurrency: string;
  readonly gphotosAlbumUrl?: string;
};

export type TripMember = {
  readonly id: string;
  readonly name: string;
  readonly avatarUrl?: string;
  readonly role: TripRole;
  readonly status: "accepted" | "pending";
  readonly uploadCount: number;
};

export type Place = {
  readonly id: string;
  readonly tripId: string;
  readonly name: string;
  readonly address: string;
  readonly lat: number;
  readonly lng: number;
  readonly category: PlaceCategory;
  readonly memo: string;
  readonly review: string;
  readonly isWishlist: boolean;
};

export type ScheduleItem = {
  readonly id: string;
  readonly tripId: string;
  readonly placeId?: string;
  readonly title: string;
  readonly description: string;
  readonly startAt?: string | null;
  readonly endAt?: string | null;
  readonly sortOrder: number;
  readonly createdBy: string;
  readonly status: ScheduleStatus;
};

export type ScheduleVote = {
  readonly id: string;
  readonly tripId: string;
  readonly scheduleId: string;
  readonly userId: string;
  readonly vote: boolean;
  readonly createdAt: string;
};

export type ExpenseParticipant = {
  readonly userId: string;
  readonly amount: number;
  readonly isSettled: boolean;
};

export type Expense = {
  readonly id: string;
  readonly tripId: string;
  readonly scheduleId?: string;
  readonly title: string;
  readonly totalAmount: number;
  readonly currency: string;
  readonly fxRate: number;
  readonly amountBase: number;
  readonly paidBy: string;
  readonly createdBy: ViewerId;
  readonly visibility: ExpenseVisibility;
  readonly settlementScope: SettlementScope;
  readonly splitType: "equal" | "item";
  readonly settlementStatus?: "unsplit" | "unsettled" | "settled";
  readonly expenseDate: string;
  readonly participants: readonly ExpenseParticipant[];
  readonly memo?: string;
  readonly memoMetadata: ExpenseMemoMetadata;
  readonly payerType?: "shared" | "individual";
  readonly usageType?: "shared" | "individual";
  readonly payMethod?: "cash" | "card";
  readonly isDeposit?: boolean;
};

export type Photo = {
  readonly id: string;
  readonly tripId: string;
  readonly placeId?: string;
  readonly scheduleId?: string;
  readonly uploadedBy: string;
  readonly thumbnailUrl: string;
  readonly compressedUrl: string;
  readonly originalUrl?: string;
  readonly originalExpiresAt?: string;
  readonly takenAt: string;
  readonly fileSize: number;
};

export type RouteStop = {
  readonly label: string;
  readonly lat: number;
  readonly lng: number;
};

export type ShoppingItem = {
  readonly id: string;
  readonly tripId: string;
  readonly name: string;
  readonly category: string;
  readonly targetPrice: number | null;
  readonly actualPrice: number | null;
  readonly currency: string;
  readonly memo: string;
  readonly isPurchased: boolean;
  readonly createdBy: string;
  readonly createdAt: string;
};

export type AppNotification = {
  readonly id: string;
  readonly tripId: string | null;
  readonly type: string;
  readonly title: string;
  readonly body: string;
  readonly url: string | null;
  readonly isRead: boolean;
  readonly createdAt: string;
};
