import SwiftUI

/// GCSE2MED, with the 2 marked in highlighter (yellow on light pages).
struct Wordmark: View {
    var onInk = false
    var size: CGFloat = 18

    var body: some View {
        let font = Font.custom(FontName.display, size: size)
        HStack(spacing: 0) {
            Text(verbatim: "GCSE").foregroundStyle(onInk ? Palette.white : Palette.ink)
            Text(verbatim: "2")
                .foregroundStyle(onInk ? Palette.highlight : Palette.ink)
                .padding(.horizontal, size * 0.12)
                .background(onInk ? Color.clear : Palette.highlight, in: RoundedRectangle(cornerRadius: size * 0.18, style: .continuous))
            Text(verbatim: "MED").foregroundStyle(onInk ? Palette.white : Palette.ink)
        }
        .font(font)
        .tracking(0.2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("GCSE2MED")
    }
}

/// Cal AI style: big brand, a moving phone in the middle, the promise under
/// it, then the two buttons.
struct WelcomeView: View {
    var body: some View {
        VStack(spacing: 0) {
            Wordmark(size: 34)
                .padding(.top, Space.lg)
            WelcomePhoneDemo()
                .frame(maxHeight: 440)
                .padding(.vertical, Space.xl)
                .frame(maxHeight: .infinity)
            Txt("Find your weak spots.\nFix them first.", .display, align: .center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, Space.lg)
            if !AppConfig.configured {
                Banner(tone: .amber, text: DevPreview.available
                    ? "No Supabase settings in this build, so real sign-in is off. Tap Developer preview below to use the app with sample data, or see docs/setup.md."
                    : "This build has no Supabase settings yet. Copy apps/ios/GCSE2MED/Secrets.example.xcconfig to Secrets.xcconfig and fill it in to sign in.")
                    .padding(.horizontal, Space.lg)
                    .padding(.top, Space.sm)
            }
            VStack(spacing: Space.xs) {
                NavigationLink { SignupView() } label: { ButtonLabel("Get started", tone: .primary) }.buttonStyle(PressStyle())
                NavigationLink { LoginView() } label: { ButtonLabel("I already have an account", tone: .ghost) }.buttonStyle(PressStyle())
                DevPreviewButton()
            }
            .frame(maxWidth: maxContentWidth)
            .padding(.horizontal, Space.lg)
            .padding(.top, Space.lg)
            .padding(.bottom, Space.sm)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.white.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

/// The look of AppButton, for NavigationLinks.
struct ButtonLabel: View {
    let label: String
    let tone: ButtonTone
    init(_ label: String, tone: ButtonTone = .primary) {
        self.label = label
        self.tone = tone
    }
    var body: some View {
        AppButton(label, tone: tone) {}.allowsHitTesting(false)
    }
}

struct LoginView: View {
    @State private var email = ""
    @State private var password = ""
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Screen {
            Header()
            Txt("Log in", .title)
            if let error { Banner(tone: .red, text: error) }
            Field(label: "Email", text: $email, keyboard: .emailAddress, capitalization: .never, contentType: .emailAddress, autocorrect: false)
            Field(label: "Password", text: $password, secure: true, contentType: .password, onSubmit: submit)
            NavigationLink { ForgotView() } label: {
                Text("Forgot password?").font(TextStyle.bodyStrong.font).foregroundStyle(Palette.blue).frame(minHeight: 44)
            }
            .padding(.top, -Space.xs)
        } footer: {
            AppButton("Log in", loading: busy, action: submit)
        }
    }

    private func submit() {
        guard !email.trimmingCharacters(in: .whitespaces).isEmpty, !password.isEmpty else {
            error = "Enter your email and password."
            return
        }
        busy = true
        error = nil
        Task {
            do {
                // On success the app swaps to onboarding or Today automatically.
                try await API.shared.signIn(email: email.trimmingCharacters(in: .whitespaces).lowercased(), password: password)
            } catch {
                self.error = (error as? APIError)?.authMessage ?? "Something went wrong. Please try again."
            }
            busy = false
        }
    }
}

struct SignupView: View {
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var age = false
    @State private var terms = false
    @State private var busy = false
    @State private var error: String?
    @State private var checkEmail = false

    var body: some View {
        if checkEmail {
            Screen {
                Header()
                Txt("Check your email", .title)
                Txt("We sent a link to \(email.trimmingCharacters(in: .whitespaces)). Tap it to confirm your account, then come back and log in.")
                Banner(text: "It can take a minute, and sometimes lands in junk.")
            }
        } else {
            Screen {
                Header()
                Txt("Create your account", .title)
                    if let error { Banner(tone: .red, text: error) }
                Field(label: "Your name", text: $name, capitalization: .words, contentType: .name)
                Field(label: "Email", text: $email, keyboard: .emailAddress, capitalization: .never, contentType: .emailAddress, autocorrect: false)
                Field(label: "Password", text: $password, hint: "At least 8 characters.", secure: true, contentType: .newPassword)
                TickRow(on: $age, text: "I'm 13 or older, or I'm a parent setting this up for my child.")
                TickRow(on: $terms, text: "I agree to the GCSE2MED terms and have read the privacy notice.")
                HStack(spacing: Space.md) {
                    AppButton("Read terms", tone: .ghost, compact: true) { Browser.open(AppConfig.site("/terms")) }
                    AppButton("Read privacy", tone: .ghost, compact: true) { Browser.open(AppConfig.site("/privacy")) }
                }
            } footer: {
                AppButton("Create account", loading: busy, action: submit)
            }
        }
    }

    private func submit() {
        let trimmedEmail = email.trimmingCharacters(in: .whitespaces)
        if name.trimmingCharacters(in: .whitespaces).count < 2 { return error = "Enter your name." }
        if trimmedEmail.range(of: "^[^@\\s]+@[^@\\s]+\\.[^@\\s]+$", options: .regularExpression) == nil { return error = "Enter a valid email address." }
        if password.count < 8 { return error = "Use at least 8 characters for your password." }
        if !age { return error = "Tick the box to confirm your age." }
        if !terms { return error = "Tick the box to agree to the terms." }
        busy = true
        error = nil
        Task {
            do {
                let started = try await API.shared.signUp(
                    email: trimmedEmail.lowercased(), password: password, fullName: name.trimmingCharacters(in: .whitespaces),
                    redirectTo: AppConfig.site("/auth/confirm?next=/account/welcome")
                )
                // With a session, the app moves straight to onboarding.
                if !started { checkEmail = true }
            } catch {
                self.error = (error as? APIError)?.authMessage ?? "Something went wrong. Please try again."
            }
            busy = false
        }
    }
}

struct TickRow: View {
    @Binding var on: Bool
    let text: String
    var body: some View {
        Button { on.toggle() } label: {
            HStack(alignment: .top, spacing: Space.sm) {
                Tick(on: on, square: true).padding(.top, 1)
                Txt(text, .small).frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, Space.xxs)
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct ForgotView: View {
    @State private var email = ""
    @State private var busy = false
    @State private var sent = false

    var body: some View {
        Screen {
            Header()
            Txt("Reset your password", .title)
            if sent {
                Banner(tone: .green, text: "If there's an account with that email, we've sent a link. Open it, choose a new password, then come back and log in.")
            } else {
                Txt("We'll email you a link to choose a new one.", .body, color: Palette.slate)
                Field(label: "Email", text: $email, keyboard: .emailAddress, capitalization: .never, contentType: .emailAddress, autocorrect: false)
            }
        } footer: {
            if !sent {
                AppButton("Send reset link", loading: busy) {
                    guard email.contains("@") else { return }
                    busy = true
                    Task {
                        // The link opens the website, where they choose a new password, then log in here.
                        try? await API.shared.resetPassword(email: email.trimmingCharacters(in: .whitespaces).lowercased(), redirectTo: AppConfig.site("/auth/confirm?next=/auth/new-password"))
                        busy = false
                        sent = true
                    }
                }
            }
        }
    }
}
