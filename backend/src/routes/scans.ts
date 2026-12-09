import { Hono } from "hono";
import type { AppEnv } from "../lib/app-env";
import { ApiError } from "../lib/errors";
import { scanReceipt } from "../lib/receipt-scan";
import { validate } from "../lib/validation";
import { rateLimit } from "../middleware/rate-limit";
import { requireAuth } from "../middleware/require-auth";
import { tripIdParamSchema } from "../schemas/trip";
import { getMemberTrip } from "./trips";

const SCAN_CONTENT_TYPES = new Set(["image/jpeg", "image/png", "image/webp"]);
const MAX_SCAN_BYTES = 10 * 1024 * 1024;

const readImage = async (request: Request) => {
  const contentType = request.headers.get("Content-Type")?.split(";")[0]?.trim() ?? "";
  if (!SCAN_CONTENT_TYPES.has(contentType)) {
    throw new ApiError(415, "unsupported_media_type", "Send a JPEG, PNG or WebP image");
  }
  if (Number(request.headers.get("Content-Length") ?? 0) > MAX_SCAN_BYTES) {
    throw new ApiError(413, "file_too_large", "The image is too large");
  }
  const data = await request.arrayBuffer();
  if (data.byteLength === 0) {
    throw new ApiError(400, "empty_image", "The image is empty");
  }
  if (data.byteLength > MAX_SCAN_BYTES) {
    throw new ApiError(413, "file_too_large", "The image is too large");
  }
  return { data, contentType };
};

export const scans = new Hono<AppEnv>()
  .use(requireAuth)
  .post(
    "/:id/scans/receipt",
    validate("param", tripIdParamSchema),
    rateLimit("scan", "user"),
    async (c) => {
      const { id } = c.req.valid("param");
      const record = await getMemberTrip(id, c.get("user").id);
      const image = await readImage(c.req.raw);
      return c.json(await scanReceipt(image, record.currency));
    },
  );
