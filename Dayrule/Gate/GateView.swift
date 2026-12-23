import SwiftUI

struct GateView: View {
    @Bindable var model: AppModel
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var colorSchemeContrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    /// Sign-in email stays in local `@State` (not `model.email`) so Password
    /// AutoFill writing the username does not rebuild this view via Observation
    /// and remount `SecureField` before the password is inserted (Mac Passwords).
    @State private var email = ""
    @State private var password = ""
    @State private var confirmPassword = ""
    @State private var recoveryPhrase = ""
    @State private var codeSent = false
    /// The button that started the in-flight action; only it shows a busy title.
    @State private var pending: GateAction?
    /// Debug Advanced options. UI tests with `DAYRULE_API` start open so
    /// `gate.api` / `signup.api` stay in the tree.
    #if DEBUG
    @State private var showAdvancedOptions = APIConfig.hasLaunchOverride
    #endif
    @FocusState private var focus: Field?
    @AccessibilityFocusState private var titleFocused: Bool
    /// Matrix-ish ink rain Easter egg (triple-tap locked lock). Once per locked visit;
    /// re-arms the next time the vault locks after unlock.
    @State private var showInkRain = false
    @State private var inkRainConsumed = false

    private enum Field: Hashable {
        case api, email, password
        case signupEmail, code, signupPassword, confirmPassword
        case recoveryEmail, phrase
    }

    private enum GateAction {
        case signIn, biometric, passkey
        case sendCode, verifyCode, signupContinue
        case secondStepPasskey, recoveryUnlock
    }

    /// One key per screen: locked and unlocking share the sign-in form, so they don't cut.
    private enum Screen: Hashable {
        case restoring, signIn, secondStep, recovery, signup, confirmRecovery, unlocked
    }

    private var screen: Screen {
        switch model.phase {
        case .locked, .unlocking: model.isRestoringSession ? .restoring : .signIn
        case .needsSecondStep: .secondStep
        case .needsRecovery: .recovery
        case .signup: .signup
        case .confirmRecovery: .confirmRecovery
        case .unlocked: .unlocked
        }
    }

    var body: some View {
        let colors = DayruleColors.resolve(colorScheme: colorScheme, contrast: colorSchemeContrast, reduceTransparency: reduceTransparency)
        Group {
            switch model.phase {
            case .locked, .unlocking:
                if model.isRestoringSession {
                    // Cold launch: hold the cover until device unlock has had its go,
                    // so the password form doesn't flash before the lists.
                    PrivacyCover(showsProgress: true)
                        .transition(.dayruleScreen)
                } else {
                    lockedForm(colors: colors, busy: model.phase == .unlocking || model.gateBusy)
                        .transition(.dayruleScreen)
                }
            case .needsSecondStep:
                secondStepForm(colors: colors)
                    .transition(.dayruleScreen)
            case .needsRecovery:
                recoveryForm(colors: colors)
                    .transition(.dayruleScreen)
            case .signup:
                signupForm(colors: colors)
                    .transition(.dayruleScreen)
            case .confirmRecovery:
                RecoveryPhraseView(words: model.pendingRecoveryWords, busy: model.signupBusy) {
                    Task { await model.finishSignup() }
                }
                .accessibilityIdentifier("gate.recovery")
                .transition(.dayruleScreen)
            case .unlocked:
                ListsBrowserView(model: model)
                    .transition(.dayruleScreen)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            colors.bg.ignoresSafeArea()
        }
        .dayruleAnimation(Motion.screen, value: screen)
        .task {
            defer { model.finishRestoringSession() }
            #if DEBUG
            if ProcessInfo.processInfo.environment["DAYRULE_UI_TEST_UNLOCKED"] == "1" {
                await model.testingOpenEmptyUnlockedVault()
                return
            }
            #endif
            await model.tryDeviceUnlock()
        }
        .onChange(of: screen) { previous, next in
            if previous == .unlocked, next == .signIn {
                inkRainConsumed = false
                showInkRain = false
            }
            focus = nil
            guard next != .restoring, next != .unlocked else { return }
            // Let the screen transition land before moving VoiceOver to the new title.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(350))
                titleFocused = true
            }
        }
        .onChange(of: model.gateResetEpoch) { _, _ in
            clearSensitiveGateFields()
        }
        // Help menu / ⌘?: offline articles + Legal (PLAN decision 21 / 52).
        // Hosted on Gate so it works before unlock as well as after.
        .sheet(isPresented: $model.showHelp) {
            HelpView()
        }
        .overlay {
            if showInkRain {
                InkRainEasterEgg {
                    showInkRain = false
                }
                .transition(.opacity)
            }
        }
        .dayruleAnimation(Motion.fade, value: showInkRain)
    }

    private func clearSensitiveGateFields() {
        email = model.email
        password = ""
        confirmPassword = ""
        recoveryPhrase = ""
        codeSent = false
        pending = nil
    }

    /// Prefill from Keychain-cached account when the sign-in screen appears.
    private func seedSignInEmailIfNeeded() {
        if email.isEmpty, !model.email.isEmpty {
            email = model.email
        }
    }

    // MARK: - Sign in

    @ViewBuilder
    private func lockedForm(colors: DayruleColors, busy: Bool) -> some View {
        let canSignIn = !password.isEmpty && !email.isEmpty && !busy
        GateScaffold(alignment: .center) { proxy in
            form(alignment: .center, proxy: proxy) {
                // Easter egg: triple-tap the lock while the vault is locked.
                Image(systemName: "lock.fill")
                    .font(.title2)
                    .foregroundStyle(colors.textSecondary)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 3) {
                        guard !inkRainConsumed, !showInkRain else { return }
                        inkRainConsumed = true
                        showInkRain = true
                    }
                    .padding(.bottom, Tokens.Space.xs)
                    .accessibilityIdentifier("gate.lockedLock")
                    .accessibilityHidden(true)

                header(
                    "Dayrule",
                    intro: "Sign in to open your lists.",
                    font: DayruleType.brand,
                    alignment: .center,
                    identifier: "gate.brand",
                    colors: colors
                )

                // Isolated pair: local bindings only — see `email` docs above.
                // Keep Advanced / toggles outside so managers detect a login form
                // (PLAN decision 67).
                GateSignInCredentialFields(
                    email: $email,
                    password: $password,
                    focus: $focus,
                    busy: busy,
                    colors: colors,
                    onSubmitPassword: {
                        guard canSignIn else { return }
                        signIn()
                    }
                )

                #if DEBUG
                advancedOptions(identifier: "gate.api", next: .email, busy: busy, colors: colors)
                #endif

                // Preference is written only after a successful unlock
                // (`finishOnlineSession`); do not persist the toggle alone.
                Toggle(isOn: $model.stayUnlocked) {
                    Text("Stay unlocked on this device")
                        .foregroundStyle(colors.text)
                }
                .accessibilityIdentifier("gate.stayUnlocked")
                .disabled(busy)

                if model.biometricUnlockAvailable {
                    Button {
                        run(.biometric) { await model.unlockWithBiometrics() }
                    } label: {
                        DayruleBusyLabel(
                            title: "Unlock with \(model.biometryLabel)",
                            busyTitle: "Unlocking…",
                            busy: busy && pending == .biometric
                        )
                    }
                    .buttonStyle(.dayruleSecondary)
                    .accessibilityIdentifier("gate.biometric")
                    .disabled(busy)
                }

                if model.passkeyUnlockAvailable {
                    Button {
                        run(.passkey) { await model.unlockWithPasskey() }
                    } label: {
                        DayruleBusyLabel(
                            title: "Unlock with passkey",
                            busyTitle: "Unlocking…",
                            busy: busy && pending == .passkey
                        )
                    }
                    .buttonStyle(.dayruleSecondary)
                    .accessibilityIdentifier("gate.passkey")
                    .disabled(busy)
                }

                Button {
                    signIn()
                } label: {
                    DayruleBusyLabel(title: "Sign in", busyTitle: "Unlocking…", busy: busy && pending == .signIn)
                }
                .buttonStyle(.dayrulePrimary)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("gate.signIn")
                .disabled(!canSignIn)

                message("gate.error", alignment: .center)

                Button("Create an account") {
                    model.email = email
                    model.beginSignup()
                }
                .buttonStyle(.dayruleLink)
                .accessibilityIdentifier("gate.createAccount")
                .disabled(busy)

                Button("Use recovery phrase") {
                    model.email = email
                    model.phase = .needsRecovery
                    model.errorMessage = nil
                }
                .buttonStyle(.dayruleLink)
                .disabled(busy)
            }
        }
        .onAppear { seedSignInEmailIfNeeded() }
        #if os(macOS)
        // Mac: ready to type. iOS keeps the keyboard down until a field is tapped,
        // so the sign-in screen isn't half covered at launch.
        .task {
            seedSignInEmailIfNeeded()
            focus = email.isEmpty ? .email : .password
        }
        #endif
    }

    private func signIn() {
        run(.signIn) {
            model.email = email
            await model.unlock(password: password)
            password = ""
        }
    }

    // MARK: - Sign up

    @ViewBuilder
    private func signupForm(colors: DayruleColors) -> some View {
        let busy = model.signupBusy || model.gateBusy
        let canContinue = model.signupToken != nil && !password.isEmpty && !busy
        GateScaffold { proxy in
            form(alignment: .leading, proxy: proxy) {
                header(
                    "Create an account",
                    intro: "We’ll email a code, then show your recovery phrase.",
                    identifier: "signup.title",
                    colors: colors
                )

                TextField("Email", text: $model.email, prompt: prompt("Email", colors))
                    .focused($focus, equals: .signupEmail)
                    .id(Field.signupEmail)
                    .accessibilityIdentifier("signup.email")
                    .dayruleAutofillUsername()
                    .dayruleField(isFocused: focus == .signupEmail, colors: colors)
                    .disabled(busy)
                    .onChange(of: model.email) { codeSent = false }

                #if DEBUG
                advancedOptions(identifier: "signup.api", next: .signupEmail, busy: busy, colors: colors)
                #endif

                Button {
                    run(.sendCode) {
                        await model.signupSendCode()
                        if model.errorMessage == nil {
                            codeSent = true
                            focus = .code
                        }
                    }
                } label: {
                    DayruleBusyLabel(title: "Send code", busyTitle: "Sending…", busy: busy && pending == .sendCode)
                }
                .buttonStyle(.dayruleStep(isCurrent: !codeSent))
                .accessibilityIdentifier("signup.sendCode")
                .disabled(model.email.isEmpty || busy)

                if codeSent && model.errorMessage == nil {
                    GateInlineMessage(text: "Code sent to \(model.email)", kind: .info, identifier: "signup.codeSent")
                }

                TextField("Code", text: $model.signupCode, prompt: prompt("Code", colors))
                    .focused($focus, equals: .code)
                    .id(Field.code)
                    .accessibilityIdentifier("signup.code")
                    .textContentType(.oneTimeCode)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.numberPad)
                    #endif
                    .onSubmit {
                        guard !model.signupCode.isEmpty, !busy, model.signupToken == nil else { return }
                        verifyCode()
                    }
                    .dayruleField(isFocused: focus == .code, colors: colors)
                    .disabled(busy)

                Button {
                    verifyCode()
                } label: {
                    DayruleBusyLabel(
                        title: model.signupToken == nil ? "Verify code" : "Code verified",
                        busyTitle: "Verifying…",
                        busy: busy && pending == .verifyCode
                    )
                }
                .buttonStyle(.dayruleStep(isCurrent: codeSent && model.signupToken == nil))
                .accessibilityIdentifier("signup.verifyCode")
                .disabled(model.signupCode.isEmpty || busy || model.signupToken != nil)

                SecureField("Password", text: $password, prompt: prompt("Password", colors))
                    .focused($focus, equals: .signupPassword)
                    .id(Field.signupPassword)
                    .accessibilityIdentifier("signup.password")
                    .dayruleAutofillNewPassword()
                    .submitLabel(.next)
                    .onSubmit { focus = .confirmPassword }
                    .dayruleField(isFocused: focus == .signupPassword, colors: colors)
                    .disabled(model.signupToken == nil || busy)

                SecureField("Confirm password", text: $confirmPassword, prompt: prompt("Confirm password", colors))
                    .focused($focus, equals: .confirmPassword)
                    .id(Field.confirmPassword)
                    .accessibilityIdentifier("signup.confirmPassword")
                    .dayruleAutofillNewPassword()
                    .submitLabel(.go)
                    .onSubmit {
                        guard canContinue else { return }
                        continueSignup()
                    }
                    .dayruleField(isFocused: focus == .confirmPassword, colors: colors)
                    .disabled(model.signupToken == nil || busy)

                Button {
                    continueSignup()
                } label: {
                    DayruleBusyLabel(
                        title: "Continue",
                        busyTitle: "Working…",
                        busy: busy && pending == .signupContinue
                    )
                }
                .buttonStyle(.dayrulePrimary)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("signup.continue")
                .disabled(!canContinue)

                message("signup.error")

                Button("Back") {
                    codeSent = false
                    model.cancelSignup()
                }
                .buttonStyle(.dayruleLink)
                .accessibilityIdentifier("signup.back")
            }
        }
    }

    private func verifyCode() {
        run(.verifyCode) { await model.signupVerifyCode() }
    }

    private func continueSignup() {
        run(.signupContinue) {
            await model.signupPrepareAccount(password: password, confirm: confirmPassword)
            password = ""
            confirmPassword = ""
        }
    }

    // MARK: - Second step

    @ViewBuilder
    private func secondStepForm(colors: DayruleColors) -> some View {
        let busy = model.gateBusy
        GateScaffold { proxy in
            form(alignment: .leading, proxy: proxy) {
                header(
                    "Confirm it’s you",
                    intro: "This account has a sign-in passkey. Confirm with it, or use your recovery phrase (that counts as both factors). This is separate from Unlock with passkey on a device.",
                    identifier: "gate.secondStep",
                    colors: colors
                )

                Button {
                    run(.secondStepPasskey) { await model.continuePasskeySecondStep() }
                } label: {
                    DayruleBusyLabel(
                        title: "Continue with passkey",
                        busyTitle: "Confirming…",
                        busy: busy && pending == .secondStepPasskey
                    )
                }
                .buttonStyle(.dayrulePrimary)
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("gate.secondStep.passkey")
                .disabled(busy)

                message("gate.secondStep.error")

                Button("Use recovery phrase") {
                    model.beginRecoveryFromSecondStep()
                }
                .buttonStyle(.dayruleLink)
                .accessibilityIdentifier("gate.secondStep.recovery")
                .disabled(busy)

                Button("Cancel") {
                    model.cancelSecondStep()
                }
                .buttonStyle(.dayruleLink)
                .disabled(busy)
            }
        }
    }

    // MARK: - Recovery sign-in

    @ViewBuilder
    private func recoveryForm(colors: DayruleColors) -> some View {
        let busy = model.gateBusy || model.phase == .unlocking
        GateScaffold { proxy in
            form(alignment: .leading, proxy: proxy) {
                header(
                    "Recovery sign-in",
                    intro: "Enter your 24-word recovery phrase. This counts as both factors when a second step is required.",
                    colors: colors
                )

                TextField("Email", text: $model.email, prompt: prompt("Email", colors))
                    .focused($focus, equals: .recoveryEmail)
                    .id(Field.recoveryEmail)
                    .accessibilityIdentifier("recovery.email")
                    .dayruleAutofillUsername()
                    .submitLabel(.next)
                    .onSubmit { focus = .phrase }
                    .dayruleField(isFocused: focus == .recoveryEmail, colors: colors)
                    .disabled(busy)

                TextField(
                    "Recovery phrase",
                    text: $recoveryPhrase,
                    prompt: prompt("twenty four words…", colors),
                    axis: .vertical
                )
                .focused($focus, equals: .phrase)
                .id(Field.phrase)
                .lineLimit(4...8)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .dayruleField(isFocused: focus == .phrase, colors: colors)
                .disabled(busy)

                #if DEBUG
                advancedOptions(identifier: "gate.recovery.api", next: .phrase, busy: busy, colors: colors)
                #endif

                Button {
                    run(.recoveryUnlock) {
                        await model.unlockWithRecovery(phrase: recoveryPhrase)
                        recoveryPhrase = ""
                    }
                } label: {
                    DayruleBusyLabel(
                        title: "Unlock with phrase",
                        busyTitle: "Unlocking…",
                        busy: busy && pending == .recoveryUnlock
                    )
                }
                .buttonStyle(.dayrulePrimary)
                .keyboardShortcut(.defaultAction)
                .disabled(model.email.isEmpty || recoveryPhrase.isEmpty || busy)

                message("gate.recoverySignIn.error")

                Button("Back") {
                    // Recovery edits `model.email`; local sign-in email must follow.
                    email = model.email
                    model.phase = .locked
                    model.errorMessage = nil
                }
                .buttonStyle(.dayruleLink)
                .disabled(busy)
            }
        }
    }

    // MARK: - Shared pieces

    /// Runs a gate action and remembers which button started it until it returns.
    private func run(_ action: GateAction, _ work: @escaping @MainActor () async -> Void) {
        pending = action
        Task { @MainActor in
            await work()
            if pending == action { pending = nil }
        }
    }

    #if DEBUG
    /// Shown when Advanced is closed but the field is not the launch default.
    private var customAPICaption: String? {
        let current = APIConfig.resolvedBaseURLString(model.apiBaseURLString)
        guard current != APIConfig.defaultBaseURLString else { return nil }
        return "Using \(current)"
    }

    /// Disclosure only. Blank stays blank; a typed override stays typed.
    private func advancedOptions(identifier: String, next: Field, busy: Bool, colors: DayruleColors) -> some View {
        VStack(alignment: .leading, spacing: Tokens.Space.s) {
            Button {
                withAnimation(Motion.standard) {
                    showAdvancedOptions.toggle()
                }
            } label: {
                HStack(spacing: Tokens.Space.s) {
                    Text("Advanced options")
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.semibold))
                        .rotationEffect(.degrees(showAdvancedOptions ? 90 : 0))
                        .accessibilityHidden(true)
                }
            }
            .buttonStyle(.plain)
            .dayruleLink()
            .foregroundStyle(colors.textSecondary)
            .frame(minHeight: Tokens.minHit)
            .accessibilityIdentifier("\(identifier).advanced")
            .accessibilityLabel("Advanced options")
            .accessibilityValue(showAdvancedOptions ? "Open" : "Closed")
            .disabled(busy)

            if showAdvancedOptions {
                HStack(alignment: .center, spacing: Tokens.Space.m) {
                    Text("Server")
                        .foregroundStyle(colors.text)
                        .accessibilityHidden(true)
                    TextField(
                        "Server",
                        text: $model.apiBaseURLString,
                        prompt: prompt(APIConfig.defaultBaseURLString, colors),
                        axis: .vertical
                    )
                    .labelsHidden()
                    .lineLimit(1...3)
                    .focused($focus, equals: .api)
                    .id(Field.api)
                    .accessibilityIdentifier(identifier)
                    .autocorrectionDisabled()
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    .keyboardType(.URL)
                    #endif
                    .submitLabel(.next)
                    .onSubmit { focus = next }
                    .onChange(of: model.apiBaseURLString) { _, value in
                        let single = value.filter { !$0.isNewline }
                        if single != value { model.apiBaseURLString = single }
                    }
                    .dayruleField(isFocused: focus == .api, colors: colors)
                    .disabled(busy)
                }
            } else if let using = customAPICaption {
                Text(using)
                    .font(.footnote)
                    .foregroundStyle(colors.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("\(identifier).using")
            }
        }
        .dayruleAnimation(Motion.standard, value: showAdvancedOptions)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    #endif

    private func prompt(_ text: String, _ colors: DayruleColors) -> Text {
        Text(text).foregroundStyle(colors.textSecondary)
    }

    /// Screen title (a VoiceOver heading that takes focus on arrival) and intro.
    @ViewBuilder
    private func header(
        _ title: String,
        intro: String,
        font: Font = DayruleType.pageTitle,
        alignment: TextAlignment = .leading,
        identifier: String? = nil,
        colors: DayruleColors
    ) -> some View {
        let stackAlignment: HorizontalAlignment = alignment == .center ? .center : .leading
        VStack(alignment: stackAlignment, spacing: Tokens.Space.s) {
            Text(title)
                .font(font)
                .tracking(DayruleType.titleTracking)
                .foregroundStyle(colors.text)
                .multilineTextAlignment(alignment)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($titleFocused)
                .accessibilityIdentifier(identifier ?? "")
            Text(intro)
                .font(.body)
                .foregroundStyle(colors.textSecondary)
                .multilineTextAlignment(alignment)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// Inline error or info under the primary button.
    @ViewBuilder
    private func message(_ identifier: String, alignment: TextAlignment = .leading) -> some View {
        if let errorMessage = model.errorMessage {
            GateInlineMessage(
                text: errorMessage,
                kind: model.gateMessageIsInfo ? .info : .error,
                identifier: identifier
            )
            .multilineTextAlignment(alignment)
        }
    }

    /// Form column: scrolls a new message / focused field into view and announces errors.
    private func form<Content: View>(
        alignment: HorizontalAlignment,
        proxy: ScrollViewProxy,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: alignment, spacing: Tokens.Space.l) {
            content()
        }
        .dayruleAnimation(Motion.standard, value: model.errorMessage)
        .dayruleAnimation(Motion.standard, value: codeSent)
        .onChange(of: model.errorMessage) { _, message in
            guard let message else { return }
            withAnimation(Motion.system(Motion.standard)) {
                proxy.scrollTo("gate.message", anchor: .center)
            }
            AccessibilityNotification.Announcement(message).post()
        }
        .onChange(of: focus) { _, field in
            guard let field else { return }
            withAnimation(Motion.system(Motion.standard)) {
                proxy.scrollTo(field, anchor: .center)
            }
        }
    }

    /// Username + password only — kept as its own view so `@Observable` AppModel
    /// updates (biometrics availability, errors, stay-unlocked) do not remount
    /// the password field while AutoFill is inserting.
    private struct GateSignInCredentialFields: View {
        @Binding var email: String
        @Binding var password: String
        var focus: FocusState<Field?>.Binding
        var busy: Bool
        var colors: DayruleColors
        var onSubmitPassword: () -> Void
        @State private var passwordsBusy = false
        @State private var credentialsApplyNonce = 0

        var body: some View {
            VStack(spacing: Tokens.Space.l) {
                #if os(macOS)
                // One AppKit form owns both fields so AutoFill’s password write is
                // not wiped when the email binding refreshes the representable.
                MacAutofillCredentialFields(
                    email: $email,
                    password: $password,
                    colors: colors,
                    isEnabled: !busy,
                    credentialsApplyNonce: credentialsApplyNonce,
                    focusTarget: macFocusTarget,
                    onSubmitPassword: onSubmitPassword
                )
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    fillFromPasswords()
                } label: {
                    DayruleBusyLabel(
                        title: "Fill from Passwords…",
                        busyTitle: "Opening Passwords…",
                        busy: passwordsBusy
                    )
                }
                .buttonStyle(.dayruleSecondary)
                .accessibilityIdentifier("gate.fillPasswords")
                .disabled(busy || passwordsBusy)
                .help("Use iCloud Keychain / Passwords without relying on field AutoFill")
                #else
                TextField(
                    "Email",
                    text: $email,
                    prompt: Text("Email").foregroundStyle(colors.textSecondary)
                )
                .focused(focus, equals: .email)
                .accessibilityIdentifier("gate.email")
                .dayruleAutofillUsername()
                .submitLabel(.next)
                .onSubmit { focus.wrappedValue = .password }
                .dayruleField(isFocused: focus.wrappedValue == .email, colors: colors)
                .disabled(busy)

                SecureField(
                    "Password",
                    text: $password,
                    prompt: Text("Password").foregroundStyle(colors.textSecondary)
                )
                .focused(focus, equals: .password)
                .accessibilityIdentifier("gate.password")
                .dayruleAutofillPassword()
                .submitLabel(.go)
                .onSubmit(onSubmitPassword)
                .dayruleField(isFocused: focus.wrappedValue == .password, colors: colors)
                .disabled(busy)
                #endif
            }
        }

        #if os(macOS)
        private var macFocusTarget: MacAutofillFocusTarget? {
            switch focus.wrappedValue {
            case .email: .email
            case .password: .password
            default: nil
            }
        }

        private func fillFromPasswords() {
            passwordsBusy = true
            Task { @MainActor in
                defer { passwordsBusy = false }
                do {
                    let cred = try await PasswordAuthorization.requestSavedPassword()
                    email = cred.user
                    password = cred.password
                    credentialsApplyNonce += 1
                    focus.wrappedValue = .password
                } catch PasskeyPRF.Error.cancelled, PasswordAuthorization.Error.cancelled {
                    // User dismissed the sheet.
                } catch {
                    // Leave fields as-is; Sign in error path is for unlock failures.
                }
            }
        }
        #endif
    }
}
