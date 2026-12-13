import SwiftUI

struct Wordmark: View {
    var onInk = false
    var body: some View {
        let font = Font.custom(FontName.display, size: 18, relativeTo: .headline)
        (Text("GCSE").foregroundStyle(onInk ? Palette.white : Palette.ink)
            + Text("2").foregroundStyle(Palette.highlight)
            + Text("MED").foregroundStyle(onInk ? Palette.white : Palette.ink))
            .font(font)
            .tracking(0.2)
            .accessibilityLabel("GCSE2MED")
    }
}

/// A topic bar on the dark welcome card.
struct TopicBar: View {
    let name: String
    let value: Double
    let color: Color
    let label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Txt(name, .bodyStrong, color: Palette.white)
                Spacer()
                Txt(label, .caption, color: color)
            }
            ProgressBar(value: value, color: color, track: Color(hex: 0x26335F))
        }
        .padding(.vertical, Space.xs)
    }
}

struct WelcomeView: View {
    var body: some View {
        Screen(background: Palette.ink) {
            Wordmark(onInk: true).padding(.top, Space.md)
            Txt("Find your weak spots. Fix them first.", .display, color: Palette.white).padding(.top, Space.xxl)
            Txt("Flashcards and exam questions built from your exam board's specification. If you have lessons with us, your timetable, tutor and marked work are here too.", .body, color: Palette.onInkMuted)
            VStack(spacing: 0) {
                TopicBar(name: "Moles", value: 0.22, color: Color(hex: 0xFF6B6B), label: "Weak spot")
                TopicBar(name: "Equilibrium", value: 0.5, color: Color(hex: 0xFFB547), label: "Getting there")
                TopicBar(name: "Atomic structure", value: 0.9, color: Color(hex: 0x3DDC97), label: "Secure")
            }
            .padding(Space.md)
            .background(Palette.inkSoft, in: RoundedRectangle(cornerRadius: Radius.xl, style: .continuous))
            .padding(.top, Space.md)
            if !AppConfig.configured {
                Banner(tone: .amber, text: DevPreview.available
                    ? "No Supabase settings in this build, so real sign-in is off. Tap Developer preview below to use the app with sample data, or see docs/setup.md."
                    : "This build has no Supabase settings yet. Copy apps/ios/GCSE2MED/Secrets.example.xcconfig to Secrets.xcconfig and fill it in to sign in.")
            }
        } footer: {
            NavigationLink { SignupView() } label: { ButtonLabel("Get started", tone: .highlight) }.buttonStyle(PressStyle())
            NavigationLink { LoginView() } label: { ButtonLabel("I already have an account", tone: .ghostOnInk) }.buttonStyle(PressStyle())
            DevPreviewButton()
        }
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
            Txt("The same account works on gcse2med.com.", .body, color: Palette.slate)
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
                Txt("Free. Works in the app and on gcse2med.com.", .body, color: Palette.slate)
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
