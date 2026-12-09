import { z } from "zod";
import { PLAN_ICONS, type PlanIcon } from "../db/schema";
import { MAX_AMOUNT } from "../schemas/expense";
import { currencySchema } from "../schemas/user";
import { ApiError } from "./errors";
import { getMinorUnitDigits } from "./exchange-rates";
import { type ImageInput, openRouter } from "./openrouter";

const RECEIPT_ICONS = [
  "restaurant",
  "coffee",
  "bakery_dining",
  "shopping_cart",
  "storefront",
  "local_taxi",
  "directions_car",
  "train",
  "tram",
  "flight",
  "bed",
  "confirmation_number",
  "music_note",
  "castle",
  "park",
  "luggage",
  "savings",
] as const satisfies readonly PlanIcon[];

const INSTRUCTIONS = `You read photos of receipts and bills for a trip expense app.
Return:
- isReceipt: false when the photo doesn't show a receipt, bill or invoice; leave the other fields empty then.
- merchant: the shop or venue name as printed, without the legal form, address or tax ID.
- total: the final amount paid, with a dot as the decimal separator and no thousands separators, e.g. "1234.50"; empty when unreadable.
- currency: the ISO 4217 code of the total, inferred from symbols or the country when not printed; empty when unknown.
- date: the purchase date as YYYY-MM-DD; empty when not printed.
- icon: the category that fits the purchase best, "savings" when none does.`;

const RESPONSE_SCHEMA = {
  type: "object",
  properties: {
    isReceipt: { type: "boolean" },
    merchant: { type: "string" },
    total: { type: "string" },
    currency: { type: "string" },
    date: { type: "string" },
    icon: { type: "string", enum: RECEIPT_ICONS },
  },
  required: ["isReceipt", "merchant", "total", "currency", "date", "icon"],
  additionalProperties: false,
};

const extractionSchema = z.object({
  isReceipt: z.boolean(),
  merchant: z.string(),
  total: z.string(),
  currency: z.string(),
  date: z.string(),
  icon: z.string(),
});

const MERCHANT_MAX_LENGTH = 120;

const toNullable = <Value>(result: { success: true; data: Value } | { success: false }) =>
  result.success ? result.data : null;

const parseTotal = (total: string, currency: string) => {
  const normalized = total.replace(/\s/g, "").replace(",", ".");
  if (!/^\d+(\.\d+)?$/.test(normalized)) {
    return null;
  }
  const amount = Math.round(Number(normalized) * 10 ** getMinorUnitDigits(currency));
  return amount > 0 && amount <= MAX_AMOUNT ? amount : null;
};

export type ReceiptScan = {
  merchant: string | null;
  amount: number | null;
  currency: string | null;
  date: string | null;
  icon: PlanIcon;
};

// `amount` is in minor units of `currency`, or of `fallbackCurrency` when the currency is unknown
export const scanReceipt = async (
  image: ImageInput,
  fallbackCurrency: string,
): Promise<ReceiptScan> => {
  const extracted = extractionSchema.safeParse(
    await openRouter.extractFromImage({
      name: "receipt",
      instructions: INSTRUCTIONS,
      schema: RESPONSE_SCHEMA,
      image,
    }),
  );
  if (!extracted.success) {
    throw new ApiError(502, "scan_failed", "Couldn't read the scan, try again");
  }
  const { isReceipt, merchant, total, currency, date, icon } = extracted.data;
  if (!isReceipt) {
    throw new ApiError(422, "not_a_receipt", "No receipt found in the photo");
  }
  const knownCurrency = currency ? toNullable(currencySchema.safeParse(currency)) : null;
  const title = merchant.trim().slice(0, MERCHANT_MAX_LENGTH);
  return {
    merchant: title || null,
    amount: parseTotal(total, knownCurrency ?? fallbackCurrency),
    currency: knownCurrency,
    date: toNullable(z.iso.date().safeParse(date)),
    icon: toNullable(z.enum(PLAN_ICONS).safeParse(icon)) ?? "savings",
  };
};
