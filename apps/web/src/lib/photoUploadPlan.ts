import { originalExpiresAt } from "./photos";

export const photoVariantKinds = ["original", "compressed", "thumbnail"] as const;
export type PhotoVariantKind = (typeof photoVariantKinds)[number];

export type PhotoInputFormat = "heic" | "jpeg" | "png" | "webp" | "unsupported";

export type PhotoVariantPath = {
  readonly kind: PhotoVariantKind;
  readonly path: string;
};

export type PhotoUploadPlan = {
  readonly photoId: string;
  readonly steps: readonly string[];
  readonly inputFormat: PhotoInputFormat;
  readonly requiresHeicDecode: boolean;
  readonly originalExpiresAt: Date;
  readonly paths: readonly PhotoVariantPath[];
};

function extensionFromFileName(fileName: string): string {
  const pieces = fileName.toLowerCase().split(".");
  return pieces.length < 2 ? "" : pieces[pieces.length - 1] ?? "";
}

export function detectPhotoInputFormat(fileName: string, mimeType: string): PhotoInputFormat {
  const extension = extensionFromFileName(fileName);
  if (mimeType === "image/heic" || mimeType === "image/heif" || extension === "heic" || extension === "heif") {
    return "heic";
  }
  if (mimeType === "image/jpeg" || extension === "jpg" || extension === "jpeg") {
    return "jpeg";
  }
  if (mimeType === "image/png" || extension === "png") {
    return "png";
  }
  if (mimeType === "image/webp" || extension === "webp") {
    return "webp";
  }
  return "unsupported";
}

export function buildPhotoObjectPaths(tripId: string, photoId: string, originalExtension: string): readonly PhotoVariantPath[] {
  const basePath = `trips/${tripId}/photos/${photoId}`;
  return [
    { kind: "original", path: `${basePath}/original.${originalExtension}` },
    { kind: "compressed", path: `${basePath}/compressed.webp` },
    { kind: "thumbnail", path: `${basePath}/thumb.webp` }
  ];
}

export function buildPhotoUploadPlan(input: {
  readonly tripId: string;
  readonly photoId: string;
  readonly fileName: string;
  readonly mimeType: string;
  readonly uploadedAt: Date;
}): PhotoUploadPlan {
  const inputFormat = detectPhotoInputFormat(input.fileName, input.mimeType);
  const originalExtension = inputFormat === "unsupported" ? "bin" : inputFormat;
  return {
    photoId: input.photoId,
    inputFormat,
    requiresHeicDecode: inputFormat === "heic",
    originalExpiresAt: originalExpiresAt(input.uploadedAt),
    steps: [
      "read_exif_before_transform",
      inputFormat === "heic" ? "decode_heic" : "skip_heic_decode",
      "resize_long_edge_1920_to_webp",
      "generate_400px_thumbnail_webp",
      "upload_original_compressed_thumbnail"
    ],
    paths: buildPhotoObjectPaths(input.tripId, input.photoId, originalExtension)
  };
}
