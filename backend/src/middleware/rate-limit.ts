import { createMiddleware } from "hono/factory";
import type { AppEnv } from "../lib/app-env";
import { RATE_LIMITS, consumeRateLimit, getClientIp } from "../lib/rate-limit";

export const rateLimit = (name: keyof typeof RATE_LIMITS, by: "ip" | "user" = "ip") =>
  createMiddleware<AppEnv>(async (c, next) => {
    const id = by === "user" ? c.get("user").id : getClientIp(c);
    await consumeRateLimit(`${name}:${id}`, RATE_LIMITS[name]);
    await next();
  });

const readEmail = async (request: Request) => {
  try {
    const body: unknown = await request.clone().json();
    const email = (body as { email?: unknown } | null)?.email;
    return typeof email === "string" ? email.trim().toLowerCase() : undefined;
  } catch {
    return undefined;
  }
};

/** Limits by the `email` in the JSON body, e.g. to stop flooding one inbox from many IPs. */
export const rateLimitByEmail = (name: keyof typeof RATE_LIMITS) =>
  createMiddleware<AppEnv>(async (c, next) => {
    const email = await readEmail(c.req.raw);
    if (email) {
      await consumeRateLimit(`${name}:${email}`, RATE_LIMITS[name]);
    }
    await next();
  });
