import type { Photo } from "@/lib/types";
import type { TripWorkspace } from "@/data/tripRepository";
import type {
  ParsedPhoto,
  ParsedTripWorkspace,
} from "@/lib/workspacePayload";

function mapPhoto(photo: ParsedPhoto): Photo {
  return {
    id: photo.id,
    tripId: photo.tripId,
    ...(photo.placeId === undefined ? {} : { placeId: photo.placeId }),
    ...(photo.scheduleId === undefined ? {} : { scheduleId: photo.scheduleId }),
    uploadedBy: photo.uploadedBy,
    thumbnailUrl: photo.thumbnailUrl,
    compressedUrl: photo.compressedUrl,
    ...(photo.originalUrl === undefined ? {} : { originalUrl: photo.originalUrl }),
    ...(photo.originalExpiresAt === undefined
      ? {}
      : { originalExpiresAt: photo.originalExpiresAt }),
    takenAt: photo.takenAt,
    fileSize: photo.fileSize,
  };
}

export function mapWorkspaceResponse(
  workspace: ParsedTripWorkspace,
): TripWorkspace {
  return {
    source: workspace.source,
    viewerId: workspace.viewerId,
    trip: {
      id: workspace.trip.id,
      title: workspace.trip.title,
      startDate: workspace.trip.startDate,
      endDate: workspace.trip.endDate,
      description: workspace.trip.description,
      baseCurrency: workspace.trip.baseCurrency,
      ...(workspace.trip.gphotosAlbumUrl === undefined
        ? {}
        : { gphotosAlbumUrl: workspace.trip.gphotosAlbumUrl }),
    },
    members: workspace.members.map((member) => ({
      id: member.id,
      name: member.name,
      ...(member.avatarUrl === undefined ? {} : { avatarUrl: member.avatarUrl }),
      role: member.role,
      status: member.status,
      uploadCount: member.uploadCount,
    })),
    places: workspace.places.map((place) => ({
      id: place.id,
      tripId: place.tripId,
      name: place.name,
      address: place.address,
      lat: place.lat,
      lng: place.lng,
      category: place.category,
      memo: place.memo,
      review: place.review,
      isWishlist: place.isWishlist,
    })),
    schedules: workspace.schedules.map((schedule) => ({
      id: schedule.id,
      tripId: schedule.tripId,
      ...(schedule.placeId === undefined ? {} : { placeId: schedule.placeId }),
      title: schedule.title,
      description: schedule.description,
      ...(schedule.startAt === undefined ? {} : { startAt: schedule.startAt }),
      ...(schedule.endAt === undefined ? {} : { endAt: schedule.endAt }),
      sortOrder: schedule.sortOrder,
      createdBy: schedule.createdBy,
      status: schedule.status,
    })),
    expenses: workspace.expenses.map((expense) => ({
      id: expense.id,
      tripId: expense.tripId,
      ...(expense.scheduleId === undefined ? {} : { scheduleId: expense.scheduleId }),
      title: expense.title,
      totalAmount: expense.totalAmount,
      currency: expense.currency,
      fxRate: expense.fxRate,
      amountBase: expense.amountBase,
      paidBy: expense.paidBy,
      createdBy: expense.createdBy,
      visibility: expense.visibility,
      settlementScope: expense.settlementScope,
      splitType: expense.splitType,
      ...(expense.settlementStatus === undefined
        ? {}
        : { settlementStatus: expense.settlementStatus }),
      expenseDate: expense.expenseDate,
      participants: expense.participants.map((participant) => ({
        userId: participant.userId,
        amount: participant.amount,
        isSettled: participant.isSettled,
      })),
      ...(expense.memo === undefined ? {} : { memo: expense.memo }),
      memoMetadata: expense.memoMetadata,
      ...(expense.payerType === undefined ? {} : { payerType: expense.payerType }),
      ...(expense.usageType === undefined ? {} : { usageType: expense.usageType }),
      ...(expense.payMethod === undefined ? {} : { payMethod: expense.payMethod }),
      ...(expense.isDeposit === undefined ? {} : { isDeposit: expense.isDeposit }),
    })),
    photos: workspace.photos.map(mapPhoto),
    scheduleVotes: workspace.scheduleVotes.map((vote) => ({
      id: vote.id,
      tripId: vote.tripId,
      scheduleId: vote.scheduleId,
      userId: vote.userId,
      vote: vote.vote,
      createdAt: vote.createdAt,
    })),
  };
}

export function mapPhotoResponse(photos: readonly ParsedPhoto[]): readonly Photo[] {
  return photos.map(mapPhoto);
}
