import { z } from "zod";
import { ApiError } from "./errors";
import { logger } from "./logger";

const OPENROUTER_URL = "https://openrouter.ai/api/v1/chat/completions";
const OPENROUTER_TIMEOUT_MS = 30_000;
const DEFAULT_MODEL = "google/gemini-3.5-flash-lite";

export type ImageInput = { data: ArrayBuffer; contentType: string };

export type ImageExtraction = {
  name: string;
  instructions: string;
  schema: Record<string, unknown>;
  image: ImageInput;
};

const completionSchema = z.object({
  choices: z.array(z.object({ message: z.object({ content: z.string() }) })).min(1),
});

const toDataUrl = ({ data, contentType }: ImageInput) =>
  `data:${contentType};base64,${Buffer.from(data).toString("base64")}`;

const scanFailed = () => new ApiError(502, "scan_failed", "Couldn't read the scan, try again");

const requestCompletion = async (apiKey: string, extraction: ImageExtraction) => {
  const response = await fetch(OPENROUTER_URL, {
    method: "POST",
    headers: { Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json" },
    body: JSON.stringify({
      model: process.env.OPENROUTER_MODEL || DEFAULT_MODEL,
      temperature: 0,
      reasoning: { effort: "low" },
      messages: [
        { role: "system", content: extraction.instructions },
        {
          role: "user",
          content: [{ type: "image_url", image_url: { url: toDataUrl(extraction.image) } }],
        },
      ],
      response_format: {
        type: "json_schema",
        json_schema: { name: extraction.name, strict: true, schema: extraction.schema },
      },
      // Scans hold names and addresses, so skip providers that store or train on prompts
      provider: { data_collection: "deny", require_parameters: true },
    }),
    signal: AbortSignal.timeout(OPENROUTER_TIMEOUT_MS),
  });
  if (!response.ok) {
    throw new Error(`OpenRouter responded with ${response.status}: ${await response.text()}`);
  }
  const { choices } = completionSchema.parse(await response.json());
  return JSON.parse(choices[0]!.message.content) as unknown;
};

export const openRouter = {
  extractFromImage: async (extraction: ImageExtraction) => {
    const apiKey = process.env.OPENROUTER_API_KEY;
    if (!apiKey) {
      throw new ApiError(503, "scan_unavailable", "Scanning is not available right now");
    }
    try {
      return await requestCompletion(apiKey, extraction);
    } catch (error) {
      logger.error("Image extraction failed", { error, name: extraction.name });
      throw scanFailed();
    }
  },
};
