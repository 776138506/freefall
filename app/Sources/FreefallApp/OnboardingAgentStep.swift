import FreefallClient
import FreefallCore
import SwiftUI

/// Where a pasted key is: not checked yet, being checked, or the answer.
enum KeyCheckPhase: Equatable {
    case idle, checking
    case done(KeyCheck.Verdict)
}

/// Step 1, Agent: accounts already signed in on this Mac first ("Use
/// ChatGPT"), then Configure manually (a key into the login Keychain,
/// checked before it is saved, or Ollama on this Mac), then the Demo model.
extension OnboardingView {
    static let manualProviders: [(value: String, title: String)] = [
        ("OpenAI", "OpenAI"), ("Anthropic", "Anthropic"), ("Gemini", "Gemini"),
        ("OpenRouter", "OpenRouter"), ("DeepSeek", "DeepSeek"), ("Custom", "Custom API"), ("Local", "Ollama"),
    ]

    var chosen: BrainLaunch.Provider { BrainLaunch.provider(named: state.provider) }
    var selectedKeyAccount: String? {
        chosen.isCustom ? state.activeCustomProfile?.keyAccount : chosen.keyAccount
    }
    var keyPresent: Bool { selectedKeyAccount.map { state.keyIsSaved($0) } ?? false }
    var hasKey: Bool { chosen.keyAccount.map { _ in !chosen.requiresKey || keyPresent } ?? true }

    var checkingAccounts: Bool { state.agentAccounts.isEmpty || state.agentAccounts.values.contains(.checking) }
    var signedInCLIs: [AgentCLI] { AgentAccounts.signedIn(state.agentAccounts) }

    /// Open when nothing is signed in, or when a manual provider is already
    /// set up (its key saved, or Ollama). A first run on the default provider
    /// with no key and a signed-in account keeps it folded: the account comes first.
    var showManual: Bool {
        let manual = Self.manualProviders.contains { $0.value == state.provider }
        return manualOpen ?? (signedInCLIs.isEmpty && !checkingAccounts || manual && hasKey)
    }

    /// Who receives data with this provider, from the same rule as the
    /// disclosure (Live off, as it is during setup).
    func dataLine(_ provider: String) -> String {
        let model = provider == state.provider ? state.model : BrainLaunch.provider(named: provider).defaultModel
        let r = Disclosure.recipients(provider: provider, model: model, liveProvider: nil,
                                      openAIKey: state.keyIsSaved("OPENAI_API_KEY"),
                                      localBaseURL: state.localBaseURL, customBaseURL: state.normalizedCustomBaseURL,
                                      voiceLocal: state.voiceStaysLocal)
        return r.isEmpty ? tr("Data stays on this Mac") : trf("Data goes to %@", Disclosure.list(r))
    }

    func pick(_ name: String) {
        let before = state.provider
        state.chooseModel(name)  // restarts a running brain (Run onboarding again)
        if state.provider != before {
            keyDraft = KeychainDraft()
            keyCheck = .idle
        }
    }

    /// Under the Demo model. Not "nothing leaves this Mac": with a saved key,
    /// speech to text and the safety check still go to that company.
    static var demoLine: String {
        tr("Demo runs on this Mac and never acts. It shows a plan and where it would act. Pick a real model to get work done.")
    }

    @ViewBuilder var agentStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            signedInSection
            manualSection
            if state.provider == "Demo" {
                HStack(spacing: 10) {
                    OBStatusTag(on: true, onText: tr("Demo model"))
                    Text(Self.demoLine).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                }
            } else {
                Button(tr("Just looking? Use the Demo model")) { pick("Demo") }
                    .buttonStyle(OBTextButton(accent: true))
                    .obControl(tr("Just looking? Use the Demo model"), hint: tr("A scripted model with no key and no network, for a first look"))
            }
        }
        // Ask each agent CLI whether it is signed in, once, when this page shows.
        .onAppear { if state.agentAccounts.isEmpty && !isStatic { state.checkAgentAccounts() } }
    }

    // MARK: Signed in on this Mac

    @ViewBuilder var signedInSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("Signed in on this Mac")).font(.system(.headline)).foregroundStyle(OB.ink)
                    .obLabel(tr("Signed in on this Mac")).accessibilityAddTraits(.isHeader)
                Spacer()
                Button(tr("Check again")) { state.checkAgentAccounts() }
                    .buttonStyle(OBTextButton(accent: true))
                    .disabled(checkingAccounts && !state.agentAccounts.isEmpty)
                    .obControl(tr("Check again"), hint: tr("Asks the Codex, Claude and Antigravity command line tools again whether they are signed in"))
            }
            if checkingAccounts {
                HStack(spacing: 8) {
                    if isStatic { Image(systemName: "hourglass").foregroundStyle(OB.ink2) } else { ProgressView().controlSize(.small) }
                    Text(tr("Looking for agents signed in on this Mac")).font(.callout).foregroundStyle(OB.ink2)
                }
                .obLabel(tr("Looking for agents signed in on this Mac"))
            } else if signedInCLIs.isEmpty {
                Text(tr("No signed-in agent found on this Mac. Set one up below."))
                    .font(.callout).foregroundStyle(OB.ink2)
                    .obLabel(tr("No signed-in agent found on this Mac. Set one up below."))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(signedInCLIs.enumerated()), id: \.element) { i, cli in
                        if i > 0 { Rectangle().fill(OB.line).frame(height: 1).padding(.leading, 58) }
                        accountRow(cli)
                    }
                }
                .background(RoundedRectangle(cornerRadius: 14).fill(OB.card))
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(OB.line, lineWidth: 1))
            }
            Text(tr("Freefall only asks each tool whether it is signed in. It never opens their sign-in files."))
                .font(.caption).foregroundStyle(OB.ink2)
        }
    }

    func accountIcon(_ cli: AgentCLI) -> String {
        switch cli {
        case .codex: return "bubble.left.and.text.bubble.right.fill"
        case .claude: return "asterisk"
        case .antigravity: return "triangle.fill"
        }
    }

    func accountRow(_ cli: AgentCLI) -> some View {
        let selected: Bool = {
            switch cli.route {
            case .provider(let name): return state.provider == name
            case .manual: return false
            }
        }()
        return HStack(spacing: 12) {
            Image(systemName: accountIcon(cli)).font(.system(size: 16, weight: .semibold))
                .foregroundStyle(selected ? OB.actionText : OB.ink)
                .frame(width: 34, height: 34)
                .background(RoundedRectangle(cornerRadius: 9).fill(selected ? OB.action : OB.surface))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(cli.accountName).font(.system(.body, weight: .semibold)).foregroundStyle(OB.ink)
                    Text(tr("Signed in on this Mac")).font(.callout).foregroundStyle(OB.ink2)
                }
                Text(cli.cardLine).font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                if case .provider(let name) = cli.route {
                    Text(dataLine(name)).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if selected {
                Label(tr("Selected"), systemImage: "checkmark.circle.fill")
                    .font(.system(.callout, weight: .semibold)).foregroundStyle(OB.accentText).labelStyle(.titleAndIcon)
                    .obLabel("\(cli.accountName): selected")
            } else {
                Button(cli.buttonTitle) { use(cli) }
                    .buttonStyle(OBSecondaryButton())
                    .obControl(cli.buttonTitle, hint: cli.cardLine)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }

    func use(_ cli: AgentCLI) {
        switch cli.route {
        case .provider(let name): pick(name)
        case .manual(let name):
            pick(name)
            withAnimation(pageAnimation) { manualOpen = true }
        }
    }

    // MARK: Configure manually

    @ViewBuilder var manualSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button { withAnimation(pageAnimation) { manualOpen = !showManual } } label: {
                Label(tr("Configure manually"), systemImage: showManual ? "chevron.down" : "chevron.right")
                    .labelStyle(.titleAndIcon)
            }
            .buttonStyle(OBTextButton())
            .obControl(tr("Configure manually"), hint: tr("An API key, kept in the Keychain, or a model running on this Mac"),
                       value: showManual ? "Open" : "Closed")
            if showManual {
                VStack(alignment: .leading, spacing: 10) {
                    OBSegments(label: "Provider", options: Self.manualProviders,
                               selection: Binding(get: { state.provider }, set: { pick($0) }))
                    if Self.manualProviders.contains(where: { $0.value == state.provider }) {
                        if state.provider == "Local" {
                            Text(tr("Ollama on this Mac. No key, no cloud. Install Ollama and pull the model once; Freefall never downloads it for you."))
                                .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                        } else {
                            if chosen.isCustom { customBaseURLRow }
                            keyRow
                        }
                        modelRow
                        if let problem = state.providerConfigurationError {
                            Label(problem, systemImage: "exclamationmark.triangle.fill")
                                .font(.callout).foregroundStyle(OB.ink).fixedSize(horizontal: false, vertical: true)
                        }
                        Text(dataLine(state.provider)).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink)
                    }
                    if !state.chatgptSignIn.usable, state.chatgptSignIn != .unchecked, state.chatgptSignIn != .missing {
                        Label(trf("ChatGPT plan: %@", state.chatgptSignIn.summary), systemImage: "info.circle")
                            .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 14).fill(OB.card))
            }
        }
    }

    var customBaseURLRow: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(tr("Profile")).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink2)
                Group {
                    if isStatic {
                        OBFieldLook(text: state.activeCustomProfile?.name ?? "Custom 1", menu: true)
                    } else {
                        Picker(tr("Profile"), selection: Binding(get: { state.activeCustomProfileID },
                                                                 set: { state.selectCustomProfile($0) })) {
                            ForEach(state.customProfiles) { profile in Text(profile.name).tag(profile.id) }
                        }
                        .labelsHidden()
                    }
                }
                .frame(maxWidth: 240)
                .obControl(tr("Custom provider profile"), hint: tr("Restores the base URL, model and Keychain key belonging to one profile"))
                Button(tr("New")) { _ = state.newCustomProfile() }
                    .buttonStyle(OBSecondaryButton())
                    .obControl(tr("New profile"), hint: tr("Creates a separate base URL, model and key slot"))
            }
            Text(tr("Base URL")).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink2)
            Group {
                if isStatic {
                    OBFieldLook(text: state.customBaseURL.isEmpty ? "https://provider.example/v1" : state.customBaseURL,
                                placeholder: state.customBaseURL.isEmpty, mono: true)
                } else {
                    TextField(tr("https://provider.example/v1"), text: $state.customBaseURL)
                        .textFieldStyle(.roundedBorder).font(.system(.body, design: .monospaced))
                        .onSubmit { state.applyBrainSettings() }
                }
            }
            .obControl(tr("Custom provider base URL"), hint: tr("The OpenAI-compatible API root, usually ending in /v1"))
            Text(tr("Use the provider's OpenAI-compatible endpoint. API key is optional for a server on this Mac; remote http is refused."))
                .font(.callout).foregroundStyle(OB.ink2).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder var keyRow: some View {
        if let account = selectedKeyAccount {
            HStack(spacing: 10) {
                if keyPresent && !keyDraft.replacing {
                    OBStatusTag(on: true, onText: keyCheck == .done(.notVerified)
                                ? tr("Key saved, not verified") : tr("Key saved in Keychain"))
                    Button(tr("Replace")) { keyDraft.beginReplacement(); keyCheck = .idle }.buttonStyle(OBTextButton(accent: true))
                        .obControl(tr("Replace key"), hint: "Paste a new \(chosen.name) key")
                } else {
                    Group {
                        if isStatic {
                            OBFieldLook(text: trf("Paste your %@ key", chosen.name), placeholder: true)
                        } else {
                            SecureField(trf("Paste your %@ key", chosen.name), text: $keyDraft.value)
                                .textFieldStyle(.roundedBorder).font(.body)
                                .onSubmit(checkAndSaveKey)
                        }
                    }
                    .obControl(trf("%@ API key", chosen.name),
                               hint: trf("Checked with %@, then saved to the login Keychain, never to a file. Return does this.", chosen.name))
                    Button(keyCheck == .checking ? tr("Checking") : tr("Check and save"), action: checkAndSaveKey)
                        .buttonStyle(OBSecondaryButton())
                        .disabled(!keyDraft.canSave || keyCheck == .checking)
                        .obControl(tr("Check and save key"), hint: "Asks \(chosen.name) whether the key works (a free request, no screenshot), then saves it to the login Keychain")
                }
            }
            if case .done(let verdict) = keyCheck {
                HStack(spacing: 10) {
                    Label(verdict.message, systemImage: verdict.saves ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .font(.callout).foregroundStyle(verdict.saves ? OB.ok : OB.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .obLabel(verdict.message)
                    if (verdict == .unreachable || verdict == .refused) && keyDraft.canSave {
                        Button(tr("Save without checking")) {
                            saveKey()
                            if hasKey { keyCheck = .done(.notVerified) }
                        }
                        .buttonStyle(OBTextButton(accent: true))
                            .obControl(tr("Save without checking"), hint: "Saves the key to the login Keychain without asking \(chosen.name)")
                    }
                }
            }
            if keyDraft.saveFailed {
                Label(tr("Could not save to Keychain. Try again."), systemImage: "exclamationmark.triangle.fill")
                    .font(.callout).foregroundStyle(OB.ink)
            }
            Text(chosen.isCustom
                 ? tr("Optional for a keyless local server. This profile has its own key slot in your login Keychain.")
                 : trf("Get one at %@. Kept as %@ in your login Keychain.", chosen.keyHint, account))
                .font(.callout).foregroundStyle(OB.ink2)
        }
    }

    var modelRow: some View {
        HStack(spacing: 10) {
            Text(tr("Model")).font(.system(.callout, weight: .semibold)).foregroundStyle(OB.ink2)
            Group {
                if isStatic {
                    OBFieldLook(text: state.model, mono: true).frame(width: 220)
                } else {
                    TextField(tr("Model"), text: $state.model).font(.system(.body, design: .monospaced))
                        .textFieldStyle(.roundedBorder).frame(width: 220)
                        .onSubmit { state.applyBrainSettings() }  // as in Settings: a running brain picks it up
                }
            }
            .obControl(tr("Model name"), hint: chosen.isCustom
                       ? "The exact model ID expected by your OpenAI-compatible provider"
                       : "The model id for \(chosen.name). The default is fine.")
        }
    }

    /// Asks the provider whether the key works (one free request, no
    /// screenshot), then saves it. A refused key is not saved; with no answer
    /// the user may save it anyway.
    func checkAndSaveKey() {
        guard selectedKeyAccount != nil, keyDraft.canSave, keyCheck != .checking else { return }
        let provider = chosen.name, key = keyDraft.value
        keyCheck = .checking
        Task { @MainActor in
            // Where the brain will send this key: a custom base URL (a gateway) when one is set.
            let base = KeyCheck.vendor(provider: provider).flatMap { state.brainBaseURL(vendor: $0) }
            let cleartext = ProcessInfo.processInfo.environment["FREEFALL_ALLOW_CLEARTEXT_BASE_URL"] == "1"
            let verdict = await KeyCheck.check(provider: provider, key: key, baseURL: base, allowCleartext: cleartext,
                                               send: Self.send)
            guard state.provider == provider, keyDraft.value == key else { return }  // changed meanwhile
            keyCheck = .done(verdict)
            if verdict.saves { saveKey() }
        }
    }

    func saveKey() {
        guard let account = selectedKeyAccount else { return }
        if keyDraft.save(using: { KeychainStore.save($0, account: account) }) {
            state.keySaved(account: account)
        }
    }

    /// The key check's network: an ephemeral session (no cookies, no cache).
    static func send(_ request: URLRequest) async -> Int? {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        guard let (_, response) = try? await session.data(for: request) else { return nil }
        return (response as? HTTPURLResponse)?.statusCode
    }
}
