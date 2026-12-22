import PortalCastCore
import SwiftUI

struct SignInView: View {
    let flow: SignInFlow

    var body: some View {
        ZStack {
            Color(Theme.current.palette.background).ignoresSafeArea()
            switch flow.screen {
            case .server: ServerView(flow: flow, model: flow.server)
            case .pairing: PairingView(flow: flow, model: flow.pairing)
            case .password: PasswordView(flow: flow, model: flow.password)
            }
        }
        // Back: from the password to the code; from the others out of the app, by the system.
        .onExitCommand(perform: flow.screen == .password ? { flow.useCode() } : nil)
    }
}

/// Logo, title, a line under it and what the screen is for (Android: ui/auth/AuthFrame.kt).
private struct SignInFrame<Content: View>: View {
    let title: String
    let subtitle: String
    var width = 560.0
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            Image("Logo")
                .resizable()
                .scaledToFit()
                .frame(height: Layout.points(40))
                .accessibilityLabel("PortalCast")
            Text(title)
                .font(.app(.headlineLarge))
                .foregroundStyle(Color(Theme.current.palette.text))
                .padding(.top, Layout.points(8))
            Text(subtitle)
                .font(.app(.bodyLarge))
                .foregroundStyle(Color(Theme.current.palette.textMuted))
                .padding(.top, Layout.points(8))
                .padding(.bottom, Layout.points(28))
            content
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, Layout.points(32))
        .frame(maxWidth: Layout.points(width))
    }
}

private struct ServerView: View {
    private enum Field { case address, connect }

    let flow: SignInFlow
    @Bindable var model: ServerModel
    @FocusState private var focus: Field?

    var body: some View {
        SignInFrame(title: Copy.Server.title, subtitle: Copy.Server.subtitle) {
            FormField(label: Copy.Server.label, isFocused: focus == .address) {
                TextField(Copy.Server.hint, text: $model.input)
                    .keyboardType(.URL)
                    .submitLabel(.go)
                    .onSubmit(connect)
                    .focused($focus, equals: .address)
            }
            FormError(text: model.error)
            Button(model.isBusy ? Copy.Server.connecting : Copy.Server.connect, action: connect)
                .buttonStyle(FormButtonStyle(kind: .primary, isWorking: model.isBusy))
                .focused($focus, equals: .connect)
        }
        .defaultFocus($focus, .address)
    }

    private func connect() {
        Task { await flow.connect() }
    }
}

private struct PairingView: View {
    private enum Action { case newCode, password, server }

    let flow: SignInFlow
    let model: PairingModel
    @FocusState private var focus: Action?

    var body: some View {
        SignInFrame(title: Copy.Pair.title, subtitle: Copy.Pair.subtitle, width: 1100) {
            HStack(spacing: Layout.points(56)) {
                VStack(spacing: Layout.points(12)) {
                    if case .showing(let code) = model.state {
                        QRCode(text: code.verificationUrl, size: Layout.points(260))
                        Text(code.verificationUrl)
                            .font(.app(.bodyMedium))
                            .foregroundStyle(Color(Theme.current.palette.textMuted))
                    }
                }
                .frame(width: Layout.points(320))
                VStack(spacing: Layout.points(32)) {
                    status
                    actions
                }
                .frame(maxWidth: .infinity)
            }
            // The code comes a moment later; nothing moves when it does.
            .frame(minHeight: Layout.points(300))
            if let server = flow.server.input.isEmpty ? nil : flow.server.input {
                Text(Copy.Pair.server(server))
                    .font(.app(.bodyMedium))
                    .foregroundStyle(Color(Theme.current.palette.textMuted))
                    .padding(.top, Layout.points(28))
            }
        }
        .defaultFocus($focus, firstAction)
        .onChange(of: model.needsNewCode) { focus = firstAction }
        .onAppear { model.enter() }
        .onDisappear { model.leave() }
    }

    private var firstAction: Action { model.needsNewCode ? .newCode : .password }

    @ViewBuilder
    private var status: some View {
        switch model.state {
        case .loading:
            Text(Copy.Pair.generating)
                .font(.app(.titleLarge))
                .foregroundStyle(Color(Theme.current.palette.textMuted))
        case .showing(let code):
            VStack(spacing: 0) {
                Text(Copy.Pair.yourCode)
                    .font(.app(.labelLarge, .medium))
                    .foregroundStyle(Color(Theme.current.palette.textMuted))
                Text(code.userCode)
                    .font(.system(size: Layout.points(72), weight: .bold, design: .monospaced))
                    .kerning(Layout.points(8))
                    .foregroundStyle(Color(Theme.current.palette.primary))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.vertical, Layout.points(8))
                Text(Copy.Pair.waiting)
                    .font(.app(.bodyLarge))
                    .foregroundStyle(Color(Theme.current.palette.textMuted))
            }
        case .expired:
            Text(Copy.Pair.expired)
                .font(.app(.titleLarge))
                .foregroundStyle(Color(Theme.current.palette.error))
        case .failed(let message):
            FormError(text: message)
        case .authorized:
            Text(Copy.Pair.authorized)
                .font(.app(.titleLarge))
                .foregroundStyle(Color(Theme.current.palette.text))
        }
    }

    private var actions: some View {
        VStack(spacing: Layout.points(12)) {
            if model.needsNewCode {
                Button(Copy.Pair.newCode) { model.newCode() }
                    .buttonStyle(FormButtonStyle(kind: .primary))
                    .focused($focus, equals: .newCode)
            }
            Button(Copy.Pair.usePassword) { flow.usePassword() }
                .buttonStyle(FormButtonStyle(kind: .secondary))
                .focused($focus, equals: .password)
            Button(Copy.Pair.changeServer) { flow.changeServer() }
                .buttonStyle(FormButtonStyle(kind: .subtle))
                .focused($focus, equals: .server)
        }
        .disabled(model.state == .authorized)
        .frame(maxWidth: Layout.points(420))
    }
}

private struct PasswordView: View {
    private enum Field { case email, password, signIn, code }

    let flow: SignInFlow
    @Bindable var model: PasswordModel
    @FocusState private var focus: Field?

    var body: some View {
        SignInFrame(title: Copy.Password.title, subtitle: Copy.Password.subtitle) {
            FormField(label: Copy.Password.email, isFocused: focus == .email) {
                TextField(Copy.Password.emailHint, text: $model.email)
                    .keyboardType(.emailAddress)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
                    .focused($focus, equals: .email)
            }
            FormField(label: Copy.Password.password, isFocused: focus == .password) {
                SecureField(Copy.Password.password, text: $model.password)
                    .submitLabel(.go)
                    .onSubmit(signIn)
                    .focused($focus, equals: .password)
            }
            FormError(text: model.error)
            if model.isRefused {
                Text(Copy.Password.noPassword)
                    .font(.app(.bodyLarge))
                    .foregroundStyle(Color(Theme.current.palette.textMuted))
                    .padding(.bottom, Layout.points(16))
            }
            Button(model.buttonTitle, action: signIn)
                .buttonStyle(FormButtonStyle(kind: .primary, isWorking: model.isBusy || model.isSignedIn))
                .focused($focus, equals: .signIn)
                .padding(.bottom, Layout.points(12))
            Button(Copy.Password.useCode) { flow.useCode() }
                .buttonStyle(FormButtonStyle(kind: .subtle))
                .focused($focus, equals: .code)
        }
        .defaultFocus($focus, .email)
    }

    private func signIn() {
        Task {
            await model.signIn()
            // Sent from the keyboard too: the code's button is the next one down.
            if model.isRefused { focus = .signIn }
        }
    }
}
