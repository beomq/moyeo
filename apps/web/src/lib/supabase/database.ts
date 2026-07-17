type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[];

type Table<T extends object> = {
  Row: T;
  Insert: Partial<T>;
  Update: Partial<T>;
  Relationships: [];
};

export type TripRow = {
  readonly id: string;
  readonly title: string;
  readonly start_date: string;
  readonly end_date: string;
  readonly description: string | null;
  readonly cover_image_url: string | null;
  readonly base_currency: string;
  readonly gphotos_album_url: string | null;
  readonly created_by: string;
  readonly created_at: string;
  readonly updated_at: string;
};

export type ProfileRow = {
  readonly id: string;
  readonly email: string;
  readonly name: string | null;
  readonly avatar_url: string | null;
  readonly created_at: string;
  readonly updated_at: string | null;
};

export type TripMemberRow = {
  readonly id: string;
  readonly trip_id: string;
  readonly user_id: string;
  readonly role: "owner" | "editor" | "viewer";
  readonly status: "pending" | "accepted";
  readonly joined_at: string | null;
  readonly created_at: string;
  readonly profiles?: { readonly name: string | null; readonly email: string; readonly avatar_url: string | null } | null;
};


export type TripInviteRow = {
  readonly id: string;
  readonly trip_id: string;
  readonly token: string;
  readonly email: string | null;
  readonly role: "owner" | "editor" | "viewer";
  readonly expires_at: string;
  readonly max_uses: number;
  readonly used_count: number;
  readonly is_active: boolean;
  readonly created_by: string;
  readonly created_at: string;
};

export type ReceiptRow = {
  readonly id: string;
  readonly trip_id: string;
  readonly expense_id: string | null;
  readonly image_url: string;
  readonly ocr_text: string | null;
  readonly parsed_store_name: string | null;
  readonly parsed_date: string | null;
  readonly parsed_total_amount: number | null;
  readonly created_by: string;
  readonly created_at: string;
};

export type PlaceRow = {
  readonly id: string;
  readonly trip_id: string;
  readonly name: string;
  readonly address: string | null;
  readonly lat: number;
  readonly lng: number;
  readonly category: "airport" | "accommodation" | "restaurant" | "cafe" | "landmark" | "shopping" | "transport" | "etc";
  readonly memo: string | null;
  readonly review: string | null;
  readonly is_wishlist: boolean;
  readonly created_by: string;
  readonly created_at: string;
  readonly updated_at: string;
};

export type ScheduleRow = {
  readonly id: string;
  readonly trip_id: string;
  readonly place_id: string | null;
  readonly title: string;
  readonly description: string | null;
  readonly start_at: string;
  readonly end_at: string | null;
  readonly sort_order: number;
  readonly created_by: string;
  readonly created_at: string;
  readonly updated_at: string;
  readonly status: "confirmed" | "wishlist";
};

export type PlaceVoteRow = {
  readonly id: string;
  readonly trip_id: string;
  readonly place_id: string;
  readonly user_id: string;
  readonly vote: boolean;
  readonly created_at: string;
};

export type ScheduleVoteRow = {
  readonly id: string;
  readonly trip_id: string;
  readonly schedule_id: string;
  readonly user_id: string;
  readonly vote: boolean;
  readonly created_at: string;
};

export type PlaceRatingRow = {
  readonly id: string;
  readonly place_id: string;
  readonly user_id: string;
  readonly rating: number;
  readonly created_at: string;
  readonly profiles?: { readonly name: string | null; readonly email: string } | null;
};

export type ExpenseRow = {
  readonly id: string;
  readonly trip_id: string;
  readonly place_id: string | null;
  readonly schedule_id: string | null;
  readonly title: string;
  readonly total_amount: number;
  readonly currency: string;
  readonly fx_rate: number;
  readonly amount_base: number;
  readonly paid_by: string;
  readonly split_type: "equal" | "item";
  readonly expense_date: string;
  readonly memo: string | null;
  readonly settlement_status: string | null;
  readonly usage_type: string | null;
  readonly receipt_id: string | null;
  readonly created_by: string;
  readonly visibility: string;
  readonly created_at: string;
  readonly updated_at: string;
  readonly expense_participants?: readonly ExpenseParticipantRow[] | null;
};

export type ExpenseParticipantRow = {
  readonly id: string;
  readonly expense_id: string;
  readonly user_id: string;
  readonly amount: number;
  readonly is_settled: boolean;
  readonly settled_at: string | null;
};

export type PhotoRow = {
  readonly id: string;
  readonly trip_id: string;
  readonly place_id: string | null;
  readonly schedule_id: string | null;
  readonly uploaded_by: string;
  readonly thumbnail_url: string;
  readonly compressed_url: string;
  readonly original_url: string | null;
  readonly original_expires_at: string | null;
  readonly taken_at: string;
  readonly file_size: number;
  readonly width: number | null;
  readonly height: number | null;
  readonly created_at: string;
};

export type PushSubscriptionRow = {
  readonly id: string;
  readonly user_id: string;
  readonly endpoint: string;
  readonly p256dh: string;
  readonly auth: string;
  readonly created_at: string;
};

export type ShoppingItemRow = {
  readonly id: string;
  readonly trip_id: string;
  readonly name: string;
  readonly category: string;
  readonly target_price: number | null;
  readonly actual_price: number | null;
  readonly currency: string;
  readonly memo: string | null;
  readonly is_purchased: boolean;
  readonly created_by: string;
  readonly created_at: string;
  readonly updated_at: string;
};

export type NotificationRow = {
  readonly id: string;
  readonly trip_id: string | null;
  readonly user_id: string;
  readonly type: string;
  readonly title: string;
  readonly body: string;
  readonly url: string | null;
  readonly dedupe_key: string;
  readonly is_read: boolean;
  readonly created_at: string;
};

export type Database = {
  public: {
    Tables: {
      profiles: Table<ProfileRow>;
      trips: Table<TripRow>;
      trip_members: Table<TripMemberRow>;
      trip_invites: Table<TripInviteRow>;
      places: Table<PlaceRow>;
      schedules: Table<ScheduleRow>;
      place_votes: Table<PlaceVoteRow>;
      schedule_votes: Table<ScheduleVoteRow>;
      place_ratings: Table<PlaceRatingRow>;
      expenses: Table<ExpenseRow>;
      expense_participants: Table<ExpenseParticipantRow>;
      photos: Table<PhotoRow>;
      receipts: Table<ReceiptRow>;
      push_subscriptions: Table<PushSubscriptionRow>;
      shopping_items: Table<ShoppingItemRow>;
      notifications: Table<NotificationRow>;
    };
    Views: Record<string, never>;
    Functions: {
      accept_trip_invite: {
        Args: { readonly p_token: string };
        Returns: string;
      };
      create_trip_with_owner: {
        Args: {
          readonly p_title: string;
          readonly p_start_date: string;
          readonly p_end_date: string;
          readonly p_description: string;
          readonly p_base_currency: string;
          readonly p_gphotos_album_url: string;
        };
        Returns: string;
      };
      mark_expired_originals_deleted: {
        Args: Record<string, never>;
        Returns: readonly PhotoRow[];
      };
    };
    Enums: Record<string, never>;
    CompositeTypes: Record<string, Json>;
  };
};
