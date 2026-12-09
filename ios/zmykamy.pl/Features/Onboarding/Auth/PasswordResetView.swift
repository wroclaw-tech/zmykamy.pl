import SwiftUI

/// "Nie pamiętasz hasła?": e-mails a 6-digit code, then sets a new password with it and signs in.
struct PasswordResetView: View {
    /// Called when the password changed but signing in with it failed, so the login screen can take over.
    let onPasswordChanged: (_ email: String) -> Void

    private enum Step {
        case email
        case code
    }

    private enum Field: Hashable {
        case email
        case code
        case password
        case confirmation
    }

    @Environment(AuthStore.self) private var auth
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme
    @State private var step = Step.email
    @State private var email: String
    @State private var code = ""
    @State private var password = ""
    @State private var confirmation = ""
    @State private var isSubmitting = false
    @State private var errorTitle = ""
    @State private var errorMessage = ""
    @State private var isShowingError = false
    @FocusState private var focusedField: Field?

    init(email: String, onPasswordChanged: @escaping (_ email: String) -> Void) {
        _email = State(initialValue: email)
        self.onPasswordChanged = onPasswordChanged
    }

    private var trimmedEmail: String { email.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var passwordsMatch: Bool { password == confirmation }

    private var canRequestCode: Bool {
        AuthValidation.isValidEmail(trimmedEmail) && !isSubmitting
    }

    private var canReset: Bool {
        AuthValidation.isCompleteResetCode(code)
            && AuthValidation.isValidNewPassword(password)
            && passwordsMatch
            && !isSubmitting
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: Spacing.s12) {
                    switch step {
                    case .email: emailStep
                    case .code: codeStep
                    }
                }
                .padding(.horizontal, Spacing.gutter)
                .padding(.top, Spacing.s20)
                .padding(.bottom, Spacing.s24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background { theme.background.ignoresSafeArea() }
            .navigationTitle("Reset hasła")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(role: .close) { dismiss() }
                }
            }
            .alert(errorTitle, isPresented: $isShowingError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorMessage)
            }
        }
        .tint(theme.accent)
        .interactiveDismissDisabled(isSubmitting)
    }

    private var emailStep: some View {
        Group {
            explanation("Podaj e-mail, na który masz konto. Wyślemy na niego \(AuthClient.resetCodeLength)-cyfrowy kod do ustawienia nowego hasła.")
            FormCard(title: "E-mail") {
                FormFieldRow {
                    TextField("E-mail", text: $email, prompt: Text("np. kuba@zmykamy.pl"))
                        .typography(.bodyRegular)
                        .foregroundStyle(.neutralInk)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.send)
                        .focused($focusedField, equals: .email)
                        .onSubmit(requestCode)
                }
            }
            PrimaryButton(title: isSubmitting ? "Wysyłanie…" : "Wyślij kod", isEnabled: canRequestCode, action: requestCode)
                .padding(.top, Spacing.s12)
        }
    }

    private var codeStep: some View {
        Group {
            explanation("Jeśli konto z adresem \(trimmedEmail) istnieje, wysłaliśmy na nie kod. Jest ważny przez 10 minut. Sprawdź też folder ze spamem.")
            FormCard(title: "Kod z e-maila") {
                FormFieldRow {
                    TextField("Kod", text: Binding(get: { code }, set: { code = AuthValidation.resetCode(from: $0) }), prompt: Text("123456"))
                        .typography(.bodyRegular)
                        .monospacedDigit()
                        .foregroundStyle(.neutralInk)
                        .textContentType(.oneTimeCode)
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .code)
                }
            }
            FormCard(title: "Nowe hasło") {
                FormFieldRow {
                    SecureField("Nowe hasło", text: $password, prompt: Text("Min. \(AuthClient.minPasswordLength) znaków"))
                        .typography(.bodyRegular)
                        .foregroundStyle(.neutralInk)
                        .textContentType(.newPassword)
                        .submitLabel(.next)
                        .focused($focusedField, equals: .password)
                        .onSubmit { focusedField = .confirmation }
                }
                FormFieldRow {
                    SecureField("Powtórz hasło", text: $confirmation, prompt: Text("Powtórz hasło"))
                        .typography(.bodyRegular)
                        .foregroundStyle(.neutralInk)
                        .textContentType(.newPassword)
                        .submitLabel(.go)
                        .focused($focusedField, equals: .confirmation)
                        .onSubmit(resetPassword)
                }
                if !confirmation.isEmpty, !passwordsMatch {
                    Text("Hasła się różnią.")
                        .typography(.footnote)
                        .foregroundStyle(.statusDanger)
                }
            }
            PrimaryButton(title: isSubmitting ? "Zapisywanie…" : "Ustaw nowe hasło", isEnabled: canReset, action: resetPassword)
                .padding(.top, Spacing.s12)
            Button("Wyślij kod ponownie", action: requestCode)
                .typography(.bodyEmphasis)
                .foregroundStyle(theme.accentStrong)
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .disabled(isSubmitting)
        }
    }

    private func explanation(_ text: String) -> some View {
        Text(text)
            .typography(.bodyRegular)
            .foregroundStyle(.neutralGray)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, Spacing.s6)
            .padding(.bottom, Spacing.s8)
    }

    private func requestCode() {
        guard canRequestCode else { return }
        submit(failureTitle: "Nie udało się wysłać kodu") { () async throws(AuthError) in
            try await auth.requestPasswordReset(email: trimmedEmail)
            code = ""
            withAnimation(.snappy) { step = .code }
            focusedField = .code
        }
    }

    private func resetPassword() {
        guard canReset else { return }
        submit(failureTitle: "Nie udało się zmienić hasła") { () async throws(AuthError) in
            do throws(AuthError) {
                // Signing in replaces the login screen, and this sheet with it.
                try await auth.resetPassword(email: trimmedEmail, code: code, newPassword: password)
            } catch .passwordResetButSignInFailed {
                onPasswordChanged(trimmedEmail)
                dismiss()
            } catch {
                throw error
            }
        }
    }

    private func submit(failureTitle: String, _ action: @escaping () async throws(AuthError) -> Void) {
        focusedField = nil
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            do throws(AuthError) {
                try await action()
            } catch {
                errorTitle = failureTitle
                errorMessage = error.localizedDescription
                isShowingError = true
            }
        }
    }
}

#Preview {
    Color.clear
        .sheet(isPresented: .constant(true)) {
            PasswordResetView(email: "kuba@zmykamy.pl", onPasswordChanged: { _ in })
        }
        .environment(AuthStore())
}
