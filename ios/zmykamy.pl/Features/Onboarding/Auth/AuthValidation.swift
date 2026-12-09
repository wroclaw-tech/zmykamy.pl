import Foundation

nonisolated enum AuthValidation {
    static func isValidEmail(_ email: String) -> Bool {
        email.wholeMatch(of: /[^@\s]+@[^@\s]+\.[^@\s]+/) != nil
    }

    static func isValidNewPassword(_ password: String) -> Bool {
        password.count >= AuthClient.minPasswordLength
    }

    /// Digits from what the user typed or pasted (e.g. "123 456"), at most one code long.
    static func resetCode(from input: String) -> String {
        String(input.filter(\.isASCIIDigit).prefix(AuthClient.resetCodeLength))
    }

    static func isCompleteResetCode(_ code: String) -> Bool {
        code.count == AuthClient.resetCodeLength && code.allSatisfy(\.isASCIIDigit)
    }
}

private extension Character {
    nonisolated var isASCIIDigit: Bool { isASCII && isNumber }
}
