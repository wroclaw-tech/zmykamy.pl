import Foundation

nonisolated enum AuthError: LocalizedError, Equatable, Sendable {
    case invalidCredentials
    case userAlreadyExists
    case passwordTooShort
    case passwordTooLong
    case invalidEmail
    case validation(String)
    case invalidResetCode
    case resetCodeExpired
    case tooManyResetAttempts
    /// The password was reset, but signing in with it afterwards failed.
    case passwordResetButSignInFailed
    case rateLimited
    case unauthorized
    case network
    case server(status: Int, code: String?)

    init(status: Int, response: AuthErrorResponse?) {
        switch response?.code {
        case "INVALID_EMAIL_OR_PASSWORD", "INVALID_PASSWORD": self = .invalidCredentials
        case "USER_ALREADY_EXISTS", "USER_ALREADY_EXISTS_USE_ANOTHER_EMAIL": self = .userAlreadyExists
        case "PASSWORD_TOO_SHORT": self = .passwordTooShort
        case "PASSWORD_TOO_LONG": self = .passwordTooLong
        case "INVALID_EMAIL": self = .invalidEmail
        case "VALIDATION_ERROR": self = .validation(response?.message ?? "")
        case "INVALID_OTP": self = .invalidResetCode
        case "OTP_EXPIRED": self = .resetCodeExpired
        case "TOO_MANY_ATTEMPTS": self = .tooManyResetAttempts
        default:
            switch status {
            case 401: self = .unauthorized
            case 429: self = .rateLimited
            default: self = .server(status: status, code: response?.code)
            }
        }
    }

    var errorDescription: String? {
        switch self {
        case .invalidCredentials: "Nieprawidłowy e-mail lub hasło."
        case .userAlreadyExists: "Konto z tym adresem e-mail już istnieje. Zaloguj się."
        case .passwordTooShort: "Hasło musi mieć co najmniej \(AuthClient.minPasswordLength) znaków."
        case .passwordTooLong: "Hasło jest za długie."
        case .invalidEmail: "Nieprawidłowy adres e-mail."
        case .validation(let message):
            switch message {
            case "Invalid phone number": "Nieprawidłowy numer telefonu. Podaj go z kierunkowym, np. +48 512 345 678."
            case "BLIK requires a +48 phone number": "BLIK wymaga polskiego numeru telefonu (+48)."
            case "Invalid IBAN": "Nieprawidłowy numer konta. Sprawdź, czy zaczyna się od kodu kraju, np. PL."
            case "Unsupported currency": "Nieobsługiwana waluta."
            default: "Sprawdź wpisane dane i spróbuj ponownie."
            }
        case .invalidResetCode: "Nieprawidłowy kod. Sprawdź, czy wpisujesz kod z najnowszego e-maila."
        case .resetCodeExpired: "Kod wygasł. Poproś o nowy."
        case .tooManyResetAttempts: "Za dużo prób z tym kodem. Poproś o nowy."
        case .passwordResetButSignInFailed: "Hasło zostało zmienione, ale nie udało się zalogować. Zaloguj się nowym hasłem."
        case .rateLimited: "Za dużo prób. Spróbuj ponownie za kilka minut."
        case .unauthorized: "Sesja wygasła. Zaloguj się ponownie."
        case .network: "Brak połączenia z serwerem. Spróbuj ponownie."
        case .server: "Coś poszło nie tak. Spróbuj ponownie za chwilę."
        }
    }
}
