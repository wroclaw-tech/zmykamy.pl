import { betterAuth } from "better-auth";
import { drizzleAdapter } from "better-auth/adapters/drizzle";
import { APIError } from "better-auth/api";
import { bearer, emailOTP } from "better-auth/plugins";
import { db } from "../db";
import * as schema from "../db/schema";
import {
  THEME_PALETTES,
  blikPhoneSchema,
  ibanSchema,
  personNameSchema,
  phoneSchema,
  termsVersionSchema,
  themePaletteSchema,
  userNameSchema,
} from "../schemas/user";
import { getDeviceName } from "./device-name";
import { mailer } from "./email";
import { getIpLocation } from "./geolocation";
import { logger } from "./logger";
import { renderPasswordResetEmail } from "./password-reset-email";

export const PASSWORD_RESET_CODE_TTL_SECONDS = 10 * 60;
export const PASSWORD_RESET_CODE_ATTEMPTS = 5;

// The email-otp plugin is only used for password reset; its other endpoints (OTP sign-in that
// would also sign up new users, e-mail verification, e-mail change) stay off.
const UNUSED_EMAIL_OTP_PATHS = [
  "/email-otp/send-verification-otp",
  "/email-otp/check-verification-otp",
  "/email-otp/verify-email",
  "/sign-in/email-otp",
  "/forget-password/email-otp",
  "/email-otp/request-email-change",
  "/email-otp/change-email",
];

const sendPasswordResetCode = (email: string, code: string) => {
  const content = renderPasswordResetEmail({
    code,
    expiresInMinutes: PASSWORD_RESET_CODE_TTL_SECONDS / 60,
  });
  // Not awaited, so the response for a registered address takes as long as for an unknown one
  mailer
    .send({ to: email, ...content })
    .catch((error) => logger.error("Failed to send the password reset e-mail", { error }));
};

const getValidatedUserName = (name: unknown) => {
  const result = userNameSchema.safeParse(name);
  if (!result.success) {
    throw new APIError("BAD_REQUEST", {
      code: "VALIDATION_ERROR",
      message: result.error.issues[0]?.message ?? "Invalid name",
    });
  }
  return result.data;
};

export const auth = betterAuth({
  basePath: "/auth",
  database: drizzleAdapter(db, { provider: "pg", schema }),
  emailAndPassword: {
    enabled: true,
    revokeSessionsOnPasswordReset: true,
  },
  disabledPaths: UNUSED_EMAIL_OTP_PATHS,
  rateLimit: {
    enabled: false,
  },
  user: {
    changeEmail: {
      enabled: true,
      updateEmailWithoutVerification: true,
    },
    deleteUser: {
      enabled: true,
    },
    additionalFields: {
      firstName: {
        type: "string",
        required: false,
        validator: { input: personNameSchema.nullable() },
      },
      lastName: {
        type: "string",
        required: false,
        validator: { input: personNameSchema.nullable() },
      },
      phone: {
        type: "string",
        required: false,
        validator: { input: phoneSchema.nullable() },
      },
      blikPhone: {
        type: "string",
        required: false,
        validator: { input: blikPhoneSchema.nullable() },
      },
      iban: {
        type: "string",
        required: false,
        validator: { input: ibanSchema.nullable() },
      },
      themePalette: {
        type: [...THEME_PALETTES],
        required: false,
        validator: { input: themePaletteSchema.nullable() },
      },
      termsVersion: {
        type: "string",
        required: false,
        validator: { input: termsVersionSchema },
      },
      termsAcceptedAt: {
        type: "date",
        required: false,
        input: false,
      },
    },
  },
  session: {
    additionalFields: {
      deviceName: {
        type: "string",
        required: false,
        input: false,
      },
      city: {
        type: "string",
        required: false,
        input: false,
      },
      countryCode: {
        type: "string",
        required: false,
        input: false,
      },
    },
  },
  databaseHooks: {
    session: {
      create: {
        before: async (newSession, context) => {
          const { city, countryCode } = await getIpLocation(newSession.ipAddress);
          return {
            data: {
              ...newSession,
              deviceName: getDeviceName(context?.headers ?? context?.request?.headers),
              city,
              countryCode,
            },
          };
        },
      },
    },
    user: {
      create: {
        before: async (newUser) => ({
          data: {
            ...newUser,
            name: getValidatedUserName(newUser.name),
            termsAcceptedAt: newUser.termsVersion ? new Date() : null,
          },
        }),
      },
      update: {
        before: async (userUpdate, context) => {
          const currentTermsVersion = context?.context.session?.user.termsVersion;
          const isNewTermsVersion =
            Boolean(userUpdate.termsVersion) && userUpdate.termsVersion !== currentTermsVersion;
          return {
            data: {
              ...(userUpdate.name !== undefined
                ? { name: getValidatedUserName(userUpdate.name) }
                : {}),
              ...(isNewTermsVersion ? { termsAcceptedAt: new Date() } : {}),
            },
          };
        },
      },
    },
  },
  plugins: [
    bearer(),
    emailOTP({
      expiresIn: PASSWORD_RESET_CODE_TTL_SECONDS,
      allowedAttempts: PASSWORD_RESET_CODE_ATTEMPTS,
      storeOTP: "hashed",
      sendVerificationOTP: async ({ email, otp, type }) => {
        if (type !== "forget-password") {
          logger.error("Unexpected e-mail OTP type", { type });
          return;
        }
        sendPasswordResetCode(email, otp);
      },
    }),
  ],
});
