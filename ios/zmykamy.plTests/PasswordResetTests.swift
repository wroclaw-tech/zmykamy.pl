import Foundation
import Testing
@testable import zmykamy_pl

/// "Nie pamiętasz hasła?": requesting an e-mailed code and setting a new password with it.
@MainActor
struct PasswordResetTests {
    let backend = FakeBackend()

    private static let signInJSON = """
    {"token":"new-token","user":{"id":"u1","name":"Kuba","email":"kuba@zmykamy.pl","image":null}}
    """

    @Test func requestsACodeForTheEnteredAddress() async throws {
        backend.on("POST", "auth/email-otp/request-password-reset", json: #"{"success":true}"#)
        let auth = backend.authStore()

        try await auth.requestPasswordReset(email: "kuba@zmykamy.pl")

        let request = try #require(backend.requests("POST", "auth/email-otp/request-password-reset").first)
        #expect(request.json as? [String: String] == ["email": "kuba@zmykamy.pl"])
        #expect(request.header("Authorization") == nil)
        #expect(auth.user == nil)
    }

    @Test func setsTheNewPasswordAndSignsInWithIt() async throws {
        backend.on("POST", "auth/email-otp/reset-password", json: #"{"success":true}"#)
        backend.on("POST", "auth/sign-in/email", json: Self.signInJSON)
        let auth = backend.authStore()

        try await auth.resetPassword(email: "kuba@zmykamy.pl", code: "123456", newPassword: "nowehaslo123")

        let reset = try #require(backend.requests("POST", "auth/email-otp/reset-password").first)
        #expect(reset.json as? [String: String] == ["email": "kuba@zmykamy.pl", "otp": "123456", "password": "nowehaslo123"])
        let signIn = try #require(backend.requests("POST", "auth/sign-in/email").first)
        #expect(signIn.json as? [String: String] == ["email": "kuba@zmykamy.pl", "password": "nowehaslo123"])
        #expect(auth.user?.name == "Kuba")
        #expect(backend.keychain.load()?.token == "new-token")
    }

    @Test(arguments: [
        (400, #"{"code":"INVALID_OTP","message":"Invalid OTP"}"#, AuthError.invalidResetCode),
        (400, #"{"code":"OTP_EXPIRED","message":"OTP expired"}"#, .resetCodeExpired),
        (403, #"{"code":"TOO_MANY_ATTEMPTS","message":"Too many attempts"}"#, .tooManyResetAttempts),
        (400, #"{"code":"PASSWORD_TOO_SHORT","message":"Password too short"}"#, .passwordTooShort),
        (429, #"{"error":{"code":"rate_limited","message":"Too many requests, try again later"}}"#, .rateLimited),
    ])
    func rejectedCodeLeavesTheUserSignedOut(status: Int, json: String, expected: AuthError) async {
        backend.on("POST", "auth/email-otp/reset-password", status: status, json: json)
        let auth = backend.authStore()

        await #expect(throws: expected) {
            try await auth.resetPassword(email: "kuba@zmykamy.pl", code: "123456", newPassword: "nowehaslo123")
        }

        #expect(auth.user == nil)
        #expect(backend.requests("POST", "auth/sign-in/email").isEmpty)
    }

    @Test func tellsTheUserToSignInWhenSigningInAfterTheResetFails() async {
        backend.on("POST", "auth/email-otp/reset-password", json: #"{"success":true}"#)
        backend.offline("POST", "auth/sign-in/email")
        let auth = backend.authStore()

        await #expect(throws: AuthError.passwordResetButSignInFailed) {
            try await auth.resetPassword(email: "kuba@zmykamy.pl", code: "123456", newPassword: "nowehaslo123")
        }

        #expect(auth.user == nil)
    }

    @Test func tooManyCodeRequestsAskTheUserToWait() async {
        backend.on("POST", "auth/email-otp/request-password-reset", status: 429, json: #"{"error":{"code":"rate_limited","message":"Too many requests, try again later"}}"#)
        let auth = backend.authStore()

        await #expect(throws: AuthError.rateLimited) {
            try await auth.requestPasswordReset(email: "kuba@zmykamy.pl")
        }
    }

    @Test(arguments: [AuthError.invalidResetCode, .resetCodeExpired, .tooManyResetAttempts, .passwordResetButSignInFailed, .rateLimited])
    func resetErrorsHaveTheirOwnMessage(error: AuthError) {
        #expect(error.localizedDescription != AuthError.server(status: 400, code: nil).localizedDescription)
    }

    @Test(arguments: [
        ("123456", "123456"),
        ("123 456", "123456"),
        ("12-34-56", "123456"),
        ("1234567", "123456"),
        ("kod: 98", "98"),
        ("١٢٣", ""),
    ])
    func keepsOnlyTheCodeDigits(input: String, code: String) {
        #expect(AuthValidation.resetCode(from: input) == code)
    }

    @Test(arguments: [("123456", true), ("12345", false), ("12345a", false), ("", false)])
    func acceptsOnlyAFullCode(code: String, isComplete: Bool) {
        #expect(AuthValidation.isCompleteResetCode(code) == isComplete)
    }

    @Test(arguments: [("haslo123", true), ("haslo12", false)])
    func newPasswordNeedsTheSignUpLength(password: String, isValid: Bool) {
        #expect(AuthValidation.isValidNewPassword(password) == isValid)
    }
}
