import { afterEach, beforeAll, beforeEach, describe, expect, spyOn, test } from "bun:test";
import { db } from "../db";
import { trip, user } from "../db/schema";
import app from "../index";
import { createTrip, createUser, type TestUser } from "./test-helpers";

beforeAll(() => {
  if (!process.env.DATABASE_URL?.endsWith("_test")) {
    throw new Error("Tests must run against the test database, run `bun run test`");
  }
});

const image = new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3]);

const pingoDoce = {
  isReceipt: true,
  merchant: "PINGO DOCE",
  total: "47.82",
  currency: "EUR",
  date: "2027-05-14",
  icon: "shopping_cart",
};

const mockOpenRouter = (extraction: unknown, status = 200) =>
  spyOn(globalThis, "fetch").mockImplementation((async () =>
    status === 200
      ? Response.json({ choices: [{ message: { content: JSON.stringify(extraction) } }] })
      : new Response("upstream error", { status })) as unknown as typeof fetch);

const scan = (
  tripId: string,
  as: TestUser,
  { body = image, contentType = "image/jpeg" }: { body?: Uint8Array; contentType?: string } = {},
) =>
  app.request(`/trips/${tripId}/scans/receipt`, {
    method: "POST",
    headers: { ...as.headers, "Content-Type": contentType },
    body,
  });

type ScanBody = {
  merchant: string | null;
  amount: number | null;
  currency: string | null;
  date: string | null;
  icon: string;
};

type ErrorBody = { error: { code: string } };

const readScan = async (response: Response) => (await response.json()) as ScanBody;

const readErrorCode = async (response: Response) =>
  ((await response.json()) as ErrorBody).error.code;

let fetchSpy: ReturnType<typeof mockOpenRouter> | undefined;

beforeEach(async () => {
  await db.delete(trip);
  await db.delete(user);
  process.env.OPENROUTER_API_KEY = "test-key";
});

afterEach(() => {
  fetchSpy?.mockRestore();
  fetchSpy = undefined;
  delete process.env.OPENROUTER_API_KEY;
  delete process.env.OPENROUTER_MODEL;
});

describe("POST /trips/:id/scans/receipt", () => {
  test("returns the receipt details with the amount in minor units", async () => {
    const kuba = await createUser("Kuba");
    const { id } = await createTrip(kuba);
    fetchSpy = mockOpenRouter(pingoDoce);

    const response = await scan(id, kuba);

    expect(response.status).toBe(200);
    expect(await readScan(response)).toEqual({
      merchant: "PINGO DOCE",
      amount: 4782,
      currency: "EUR",
      date: "2027-05-14",
      icon: "shopping_cart",
    });
  });

  test("sends the photo to the model and keeps prompts out of training", async () => {
    const kuba = await createUser("Kuba");
    const { id } = await createTrip(kuba);
    fetchSpy = mockOpenRouter(pingoDoce);
    process.env.OPENROUTER_MODEL = "google/test-flash";

    await scan(id, kuba, { contentType: "image/png" });

    const [url, init] = fetchSpy.mock.calls[0] as unknown as [string, RequestInit];
    const body = JSON.parse(String(init.body));
    expect(url).toBe("https://openrouter.ai/api/v1/chat/completions");
    expect(new Headers(init.headers).get("Authorization")).toBe("Bearer test-key");
    expect(body.model).toBe("google/test-flash");
    expect(body.provider).toEqual({ data_collection: "deny", require_parameters: true });
    expect(body.reasoning).toEqual({ effort: "low" });
    expect(body.response_format.json_schema.strict).toBe(true);
    expect(body.messages[1].content[0].image_url.url).toBe(
      `data:image/png;base64,${Buffer.from(image).toString("base64")}`,
    );
  });

  test("uses minor units of the receipt currency", async () => {
    const kuba = await createUser("Kuba");
    const { id } = await createTrip(kuba);
    fetchSpy = mockOpenRouter({ ...pingoDoce, total: "1 500", currency: "jpy" });

    const body = await readScan(await scan(id, kuba));

    expect(body).toMatchObject({ amount: 1500, currency: "JPY" });
  });

  test("leaves out details the model couldn't read", async () => {
    const kuba = await createUser("Kuba");
    const { id } = await createTrip(kuba);
    fetchSpy = mockOpenRouter({
      ...pingoDoce,
      merchant: "  ",
      total: "12,5",
      currency: "XYZ",
      date: "14/05/2027",
      icon: "rocket",
    });

    const body = await readScan(await scan(id, kuba));

    expect(body).toEqual({
      merchant: null,
      amount: 1250,
      currency: null,
      date: null,
      icon: "savings",
    });
  });

  test("drops totals that aren't a positive amount", async () => {
    const kuba = await createUser("Kuba");
    const { id } = await createTrip(kuba);

    for (const total of ["", "0.00", "-5", "1.234,50", "abc"]) {
      fetchSpy = mockOpenRouter({ ...pingoDoce, total });
      const body = await readScan(await scan(id, kuba));
      expect(body.amount).toBeNull();
      fetchSpy.mockRestore();
    }
    fetchSpy = undefined;
  });

  test("rejects photos without a receipt", async () => {
    const kuba = await createUser("Kuba");
    const { id } = await createTrip(kuba);
    fetchSpy = mockOpenRouter({ ...pingoDoce, isReceipt: false });

    const response = await scan(id, kuba);

    expect(response.status).toBe(422);
    expect(await readErrorCode(response)).toBe("not_a_receipt");
  });

  test("reports a failed scan when the model is down or answers off-schema", async () => {
    const kuba = await createUser("Kuba");
    const { id } = await createTrip(kuba);

    fetchSpy = mockOpenRouter(null, 500);
    const down = await scan(id, kuba);
    expect(down.status).toBe(502);
    expect(await readErrorCode(down)).toBe("scan_failed");
    fetchSpy.mockRestore();

    fetchSpy = mockOpenRouter({ merchant: "PINGO DOCE" });
    const offSchema = await scan(id, kuba);
    expect(offSchema.status).toBe(502);
    expect(await readErrorCode(offSchema)).toBe("scan_failed");
  });

  test("is unavailable without an API key", async () => {
    const kuba = await createUser("Kuba");
    const { id } = await createTrip(kuba);
    delete process.env.OPENROUTER_API_KEY;
    fetchSpy = mockOpenRouter(pingoDoce);

    const response = await scan(id, kuba);

    expect(response.status).toBe(503);
    expect(await readErrorCode(response)).toBe("scan_unavailable");
    expect(fetchSpy).not.toHaveBeenCalled();
  });

  test("accepts only non-empty images", async () => {
    const kuba = await createUser("Kuba");
    const { id } = await createTrip(kuba);
    fetchSpy = mockOpenRouter(pingoDoce);

    const pdf = await scan(id, kuba, { contentType: "application/pdf" });
    expect(pdf.status).toBe(415);

    const empty = await scan(id, kuba, { body: new Uint8Array() });
    expect(empty.status).toBe(400);

    expect(fetchSpy).not.toHaveBeenCalled();
  });

  test("is only for trip members", async () => {
    const kuba = await createUser("Kuba");
    const ola = await createUser("Ola");
    const { id } = await createTrip(kuba);
    fetchSpy = mockOpenRouter(pingoDoce);

    const response = await scan(id, ola);

    expect(response.status).toBe(404);
    expect(fetchSpy).not.toHaveBeenCalled();
  });
});
