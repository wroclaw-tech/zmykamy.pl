import { afterEach, beforeAll, beforeEach, describe, expect, mock, spyOn, test } from "bun:test";
import { like } from "drizzle-orm";
import { db } from "../db";
import { rateLimit, user, verification } from "../db/schema";
import app from "../index";
import { PASSWORD_RESET_CODE_ATTEMPTS, PASSWORD_RESET_CODE_TTL_SECONDS } from "../lib/auth";
import { type Email, mailer } from "../lib/email";
import { createUser, randomIp } from "./test-helpers";

beforeAll(() => {
  if (!process.env.DATABASE_URL?.endsWith("_test")) {
    throw new Error("Tests must run against the test database, run `bun run test`");
  }
});

let sent: Email[];

beforeEach(async () => {
  await db.delete(user);
  await db.delete(verification);
  await db.delete(rateLimit).where(like(rateLimit.key, "passwordReset%"));
  sent = [];
  spyOn(mailer, "send").mockImplementation(async (email) => {
    sent.push(email);
  });
});

afterEach(() => {
  mock.restore();
});

const post = (path: string, body: unknown, ip = randomIp()) =>
  app.request(`/auth${path}`, {
    method: "POST",
    headers: { "Content-Type": "application/json", "X-Forwarded-For": ip },
    body: JSON.stringify(body),
  });

const requestReset = (email: string, ip?: string) =>
  post("/email-otp/request-password-reset", { email }, ip);

const resetPassword = (email: string, otp: string, password: string) =>
  post("/email-otp/reset-password", { email, otp, password });

const signIn = (email: string, password: string) => post("/sign-in/email", { email, password });

const codeFrom = (email: Email) => {
  const code = email.text.match(/\b\d{6}\b/)?.[0];
  expect(code).toBeDefined();
  return code!;
};

const requestCode = async (email: string) => {
  expect((await requestReset(email)).status).toBe(200);
  return codeFrom(sent.at(-1)!);
};

const wrongCode = (code: string) => String((Number(code) + 1) % 1_000_000).padStart(6, "0");

describe("password reset", () => {
  test("e-mails a 6-digit code that sets a new password", async () => {
    await createUser("Kuba");

    const response = await requestReset("kuba@example.com");

    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ success: true });
    expect(sent).toHaveLength(1);
    expect(sent[0]!.to).toBe("kuba@example.com");
    expect(sent[0]!.subject).toContain("Kod do zmiany hasła");
    const code = codeFrom(sent[0]!);
    expect(sent[0]!.html).toContain(code);

    const reset = await resetPassword("kuba@example.com", code, "nowehaslo123");
    expect(reset.status).toBe(200);
    expect((await signIn("kuba@example.com", "password123")).status).toBe(401);
    expect((await signIn("kuba@example.com", "nowehaslo123")).status).toBe(200);
  });

  test("accepts the address in any letter case", async () => {
    await createUser("Kuba");

    const code = await requestCode("Kuba@Example.com");

    expect(sent[0]!.to).toBe("kuba@example.com");
    expect((await resetPassword("KUBA@example.com", code, "nowehaslo123")).status).toBe(200);
    expect((await signIn("kuba@example.com", "nowehaslo123")).status).toBe(200);
  });

  test("responds the same for an unknown address without sending anything", async () => {
    const response = await requestReset("nobody@example.com");

    expect(response.status).toBe(200);
    expect(await response.json()).toEqual({ success: true });
    expect(sent).toHaveLength(0);
    expect(await db.select().from(verification)).toHaveLength(0);
  });

  test("signs out every device after the reset", async () => {
    const kuba = await createUser("Kuba");
    const code = await requestCode("kuba@example.com");

    await resetPassword("kuba@example.com", code, "nowehaslo123");

    const session = await app.request("/auth/get-session", { headers: kuba.headers });
    expect(await session.json()).toBeNull();
  });

  test("rejects a wrong code and keeps the old password", async () => {
    await createUser("Kuba");
    const code = await requestCode("kuba@example.com");

    const response = await resetPassword("kuba@example.com", wrongCode(code), "nowehaslo123");

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ code: "INVALID_OTP" });
    expect((await signIn("kuba@example.com", "password123")).status).toBe(200);
    expect((await resetPassword("kuba@example.com", code, "nowehaslo123")).status).toBe(200);
  });

  test("rejects a code for an address that never asked for one", async () => {
    await createUser("Kuba");

    const response = await resetPassword("kuba@example.com", "123456", "nowehaslo123");

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ code: "INVALID_OTP" });
  });

  test("locks the code after too many wrong attempts", async () => {
    await createUser("Kuba");
    const code = await requestCode("kuba@example.com");
    for (let attempt = 0; attempt < PASSWORD_RESET_CODE_ATTEMPTS; attempt++) {
      await resetPassword("kuba@example.com", wrongCode(code), "nowehaslo123");
    }

    const response = await resetPassword("kuba@example.com", code, "nowehaslo123");

    expect(response.status).toBe(403);
    expect(await response.json()).toMatchObject({ code: "TOO_MANY_ATTEMPTS" });
    expect((await signIn("kuba@example.com", "password123")).status).toBe(200);
  });

  test("rejects an expired code", async () => {
    await createUser("Kuba");
    const code = await requestCode("kuba@example.com");
    await db.update(verification).set({ expiresAt: new Date(Date.now() - 1000) });

    const response = await resetPassword("kuba@example.com", code, "nowehaslo123");

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ code: "OTP_EXPIRED" });
  });

  test("keeps the code valid for 10 minutes and stores only its hash", async () => {
    await createUser("Kuba");
    const before = Date.now();

    const code = await requestCode("kuba@example.com");

    const [stored] = await db.select().from(verification);
    expect(stored!.value).not.toContain(code);
    const ttl = stored!.expiresAt.getTime() - before;
    expect(ttl).toBeGreaterThan((PASSWORD_RESET_CODE_TTL_SECONDS - 5) * 1000);
    expect(ttl).toBeLessThanOrEqual((PASSWORD_RESET_CODE_TTL_SECONDS + 5) * 1000);
    expect(PASSWORD_RESET_CODE_TTL_SECONDS).toBe(600);
  });

  test("a new code replaces the previous one", async () => {
    await createUser("Kuba");
    const first = await requestCode("kuba@example.com");
    const second = await requestCode("kuba@example.com");
    expect(second).not.toBe(first);

    expect((await resetPassword("kuba@example.com", first, "nowehaslo123")).status).toBe(400);
    expect((await resetPassword("kuba@example.com", second, "nowehaslo123")).status).toBe(200);
  });

  test("requires a password as long as at sign-up", async () => {
    await createUser("Kuba");
    const code = await requestCode("kuba@example.com");

    const response = await resetPassword("kuba@example.com", code, "krotkie");

    expect(response.status).toBe(400);
    expect(await response.json()).toMatchObject({ code: "PASSWORD_TOO_SHORT" });
    expect((await resetPassword("kuba@example.com", code, "nowehaslo123")).status).toBe(200);
  });

  test("limits codes sent to one address, registered or not", async () => {
    await createUser("Kuba");

    for (const email of ["kuba@example.com", "nobody@example.com"]) {
      const responses = [];
      for (let index = 0; index < 6; index++) {
        responses.push(await requestReset(email, randomIp()));
      }
      expect(responses.slice(0, 5).map((response) => response.status)).toEqual([
        200, 200, 200, 200, 200,
      ]);
      expect(responses[5]!.status).toBe(429);
      expect(await responses[5]!.json()).toMatchObject({ error: { code: "rate_limited" } });
    }
    expect(sent).toHaveLength(5);
  });

  test("keeps the other e-mail code endpoints disabled", async () => {
    await createUser("Kuba");

    const otpSignIn = await post("/email-otp/send-verification-otp", {
      email: "kuba@example.com",
      type: "sign-in",
    });

    expect(otpSignIn.status).toBe(404);
    expect((await post("/sign-in/email-otp", { email: "new@example.com", otp: "1" })).status).toBe(
      404,
    );
    expect(sent).toHaveLength(0);
  });
});
