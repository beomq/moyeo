import { buildPhotoUploadPlan, type PhotoInputFormat, type PhotoUploadPlan } from "./photoUploadPlan";

export type PhotoExif = {
  readonly takenAt: Date | null;
  readonly latitude: number | null;
  readonly longitude: number | null;
};

export type PhotoVariantBlobs = {
  readonly original: Blob;
  readonly compressed: Blob;
  readonly thumbnail: Blob;
  readonly width: number;
  readonly height: number;
};

export type PreparedPhotoUpload = {
  readonly plan: PhotoUploadPlan;
  readonly exif: PhotoExif;
  readonly variants: PhotoVariantBlobs;
};

class PhotoPipelineError extends Error {
  constructor(readonly code: string) {
    super(code);
    this.name = "PhotoPipelineError";
  }
}

export function imageDimensionsForLongEdge(input: { readonly width: number; readonly height: number; readonly longEdge: number }) {
  const longest = Math.max(input.width, input.height);
  if (longest <= input.longEdge) {
    return { width: input.width, height: input.height };
  }
  const scale = input.longEdge / longest;
  return {
    width: Math.round(input.width * scale),
    height: Math.round(input.height * scale)
  };
}

export function chooseFirstBlob(blobOrBlobs: Blob | readonly Blob[]): Blob {
  if (blobOrBlobs instanceof Blob) {
    return blobOrBlobs;
  }
  const first = blobOrBlobs[0];
  if (first === undefined) {
    throw new PhotoPipelineError("empty_heic_decode_result");
  }
  return first;
}

export function normalizeExifDate(value: unknown): Date | null {
  if (value instanceof Date && Number.isFinite(value.getTime())) {
    return value;
  }
  if (typeof value === "string") {
    const normalized = value.includes("T") ? value : value.replace(/^(\d{4}):(\d{2}):(\d{2})/u, "$1-$2-$3");
    const date = new Date(normalized);
    return Number.isFinite(date.getTime()) ? date : null;
  }
  return null;
}

function dateFromExifPayload(payload: unknown): Date | null {
  if (payload === null || typeof payload !== "object") {
    return null;
  }
  if ("DateTimeOriginal" in payload) {
    return normalizeExifDate(payload.DateTimeOriginal);
  }
  if ("CreateDate" in payload) {
    return normalizeExifDate(payload.CreateDate);
  }
  return null;
}

async function readExif(file: File): Promise<PhotoExif> {
  const exifr = await import("exifr");
  const metadata: unknown = await exifr.parse(file, ["DateTimeOriginal", "CreateDate"]);
  const gps = await exifr.gps(file).catch((error: unknown) => {
    if (error instanceof Error) {
      return null;
    }
    throw error;
  });
  return {
    takenAt: dateFromExifPayload(metadata),
    latitude: gps?.latitude ?? null,
    longitude: gps?.longitude ?? null
  };
}

async function decodeHeicIfNeeded(file: File, inputFormat: PhotoInputFormat): Promise<Blob> {
  if (inputFormat !== "heic") {
    return file;
  }
  const { default: heic2any } = await import("heic2any");
  return chooseFirstBlob(await heic2any({ blob: file, toType: "image/jpeg", quality: 0.92 }));
}

function canvasToWebp(canvas: HTMLCanvasElement, quality: number): Promise<Blob> {
  return new Promise((resolve, reject) => {
    canvas.toBlob((blob) => {
      if (blob === null) {
        reject(new PhotoPipelineError("canvas_to_blob_failed"));
        return;
      }
      resolve(blob);
    }, "image/webp", quality);
  });
}

async function resizeToWebp(source: ImageBitmap, longEdge: number, quality: number): Promise<Blob> {
  const dimensions = imageDimensionsForLongEdge({ width: source.width, height: source.height, longEdge });
  const canvas = document.createElement("canvas");
  canvas.width = dimensions.width;
  canvas.height = dimensions.height;
  const context = canvas.getContext("2d");
  if (context === null) {
    throw new PhotoPipelineError("canvas_context_unavailable");
  }
  context.drawImage(source, 0, 0, dimensions.width, dimensions.height);
  return canvasToWebp(canvas, quality);
}

export async function preparePhotoUpload(input: {
  readonly tripId: string;
  readonly file: File;
  readonly uploadedAt: Date;
}): Promise<PreparedPhotoUpload> {
  const photoId = crypto.randomUUID();
  const plan = buildPhotoUploadPlan({
    tripId: input.tripId,
    photoId,
    fileName: input.file.name,
    mimeType: input.file.type,
    uploadedAt: input.uploadedAt
  });
  if (plan.inputFormat === "unsupported") {
    throw new PhotoPipelineError("unsupported_photo_format");
  }
  const exif = await readExif(input.file);
  const displayableBlob = await decodeHeicIfNeeded(input.file, plan.inputFormat);
  const bitmap = await createImageBitmap(displayableBlob);
  try {
    return {
      plan,
      exif,
      variants: {
        original: input.file,
        compressed: await resizeToWebp(bitmap, 1920, 0.82),
        thumbnail: await resizeToWebp(bitmap, 400, 0.78),
        width: bitmap.width,
        height: bitmap.height
      }
    };
  } finally {
    bitmap.close();
  }
}
