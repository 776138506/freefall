import FreefallClient
import FreefallCore
import SwiftUI

/// Settings: 700 x 520, sidebar + grouped forms.
struct SettingsView: View {
    enum Pane: String, CaseIterable, Identifiable {
        case general = "General", voice = "Voice", models = "Models", safety = "Safety", shortcuts = "Shortcuts", privacy = "Privacy", about = "About"
        var id: String { rawValue }
        var title: String { tr(rawValue) }
        var icon: (String, Color) {
            switch self {
            case .general: return ("gearshape.fill", .gray)
            case .voice: return ("mic.fill", P.canopy)
            case .models: return ("cpu", P.sky)
            case .safety: return ("shield.fill", P.hold)
            case .shortcuts: return ("command", .gray)
            case .privacy: return ("lock.fill", P.landed)
            case .about: return ("info", .gray)
            }
        }
    }

    @ObservedObject var state: AppState
    @ViewState var pane: Pane? = .general
    @StateObject var mic = MicrophonePermission()
    @StateObject var appNotes = AppNotesModel()
    @ViewState var noteApp = ""
    @ViewState var noteText = ""
    /// The app whose notes Remove is about to delete (asks first).
    @ViewState var removeNotesApp: String?
    @ViewState var liveModelDraft = ""

    var body: some View {
        NavigationSplitView {
            List(Pane.allCases, selection: $pane) { p in
                Label {
                    Text(p.title).font(T.body)
                } icon: {
                    Image(systemName: p.icon.0).font(.system(size: 10, weight: .semibold)).foregroundStyle(.white)
                        .frame(width: 20, height: 20)
                        .background(RoundedRectangle(cornerRadius: 5).fill(p.icon.1.opacity(0.85)))
                }
                .tag(p)
            }
            .navigationSplitViewColumnWidth(170)
        } detail: {
            Group {
                switch pane ?? .general {
                case .general: general
                case .models: models
                case .safety: safety
                case .privacy: privacy
                case .shortcuts: shortcuts
                case .voice: voice
                case .about: about
                }
            }
            .formStyle(.grouped)
            .toggleStyle(CanopySwitch())
            .safeAreaInset(edge: .top, spacing: 0) {
                Text((pane ?? .general).title).font(T.title).foregroundStyle(P.ink)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 20).padding(.top, 14)
            }
        }
        .tint(P.canopy)
        .frame(width: 700, height: 520)
    }

    var general: some View {
        Form {
            Section(header: FormHeader(tr("Behaviour"))) {
                LabeledContent(tr("Language / 语言")) {
                    Picker(tr("Language / 语言"), selection: $state.appLanguage) {
                        ForEach(AppLanguage.allCases) { language in Text(language.displayName).tag(language) }
                    }
                    .labelsHidden().frame(width: 160)
                }
                LabeledContent(tr("Input mode")) {
                    ModeSegments(mode: $state.mode, driveAllowed: state.driveConsent).frame(width: 320)
                }
                VStack(alignment: .leading, spacing: 2) {
                    HStack {
                        Text(tr("Speed")).accessibilityHidden(true)
                        Spacer()
                        Text(tr("Careful")).font(T.caption).foregroundStyle(P.ink3)
                        Slider(value: $state.speed, in: 0...1, step: 0.5).frame(width: 150)
                            .accessibilityLabel(tr("Speed"))
                        Text(tr("Fast")).font(T.caption).foregroundStyle(P.ink3)
                    }
                    Text(tr("Careful waits for the screen to settle after every step.")).font(T.callout).foregroundStyle(P.ink2)
                }
                Toggle(tr("Show the buddy"), isOn: $state.showBuddy)
                Toggle(tr("Follow my cursor when idle"), isOn: $state.followCursor)
            }
            Section(header: FormHeader(tr("Drawing on screen"))) {
                Toggle(isOn: $state.drawingOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Let Freefall draw on my screen"))
                        Text(tr("Boxes, arrows, numbered steps, notes and written answers. Esc clears them; click one to dismiss it."))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Toggle(isOn: $state.drawingsVisible) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Let the model see its drawings"))
                        Text(tr("On: the drawings are in the screenshots, so the model can check where it drew. Private mode never includes them."))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Picker(tr("Pointer speed"), selection: $state.cursorSpeed) {
                    Text(tr("Slow")).tag(Theme.Buddy.Speed.slow)
                    Text(tr("Normal")).tag(Theme.Buddy.Speed.normal)
                    Text(tr("Fast")).tag(Theme.Buddy.Speed.fast)
                }
                .pickerStyle(.segmented)
            }
            startupSection
            safetySection
            brainSection
            Section(header: FormHeader(tr("Setup"))) {
                LabeledContent(tr("Onboarding")) {
                    Button(tr("Run onboarding again")) { state.runOnboarding() }
                        .accessibilityHint(tr("Opens the first-run setup from the start. Your settings and consent stay."))
                }
            }
        }
    }

    var safetySection: some View {
        Section(header: FormHeader(tr("Safety"))) {
            Toggle(isOn: $state.confirmRisky) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Ask before sending, deleting, paying or entering a password"))
                    Text(tr("Everything else runs without asking. Off: Freefall never asks.")).font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Stepper(value: $state.countdown, in: 1...10) {
                VStack(alignment: .leading, spacing: 2) {
                    HStack { Text(tr("Countdown")); Spacer(); Text("\(state.countdown) s").font(T.mono.monospacedDigit()).foregroundStyle(P.ink2) }
                    Text(tr("How long a confirmation waits. If you don't choose Now, Freefall does not do it.")).font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Toggle(isOn: $state.driveConsent) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Allow Drive mode"))
                    Text(tr("Drive uses your real mouse and keyboard. Press Esc twice to stop.")).font(T.callout).foregroundStyle(P.ink2)
                }
            }
            LabeledContent(tr("Stop")) { Text(tr("Esc twice, always on")).foregroundStyle(P.ink2) }
            VStack(alignment: .leading, spacing: 4) {
                Picker(tr("Pointer tolerance"), selection: $state.pointerTolerance) {
                    ForEach(PointerTolerance.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(state.pointerTolerance.note + " Used in Drive and Dry-run.").font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }

    var brainSection: some View {
        Section(header: FormHeader(tr("Brain"))) {
            LabeledContent(tr("Brain")) {
                HStack(spacing: 8) {
                    statusDot
                    TextField("", text: $state.brainURL).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 230)
                    if case .unreachable = state.status { Button(tr("Retry")) { state.connect() } }
                }
            }
            HStack {
                Button(tr("Restart brain")) { state.restartBrain() }
                    .disabled(state.status == .connecting)
                    .accessibilityHint(tr("Stops the brain this app started and reconnects. An external brain is only reconnected."))
                Spacer()
            }
            if let note = state.brainNote {
                Text(note).font(T.callout).foregroundStyle(P.ink2).textSelection(.enabled)
            }
            Toggle(isOn: $state.autoStartBrain) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Start the brain automatically"))
                    Text(tr("When nothing answers at a local brain URL, Freefall starts one with your model and keys."))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            LabeledContent(tr("Provider and model")) {
                HStack {
                    Picker("", selection: Binding(get: { state.provider }, set: { name in
                        state.chooseModel(name)
                    })) {
                        ForEach(BrainLaunch.providers, id: \.name) { Text($0.name).tag($0.name) }
                    }.labelsHidden().frame(width: 110)
                    TextField("", text: $state.model).font(T.mono).textFieldStyle(.roundedBorder).frame(width: 130)
                        .onSubmit { state.brainSettingsChanged() }
                }
            }
            if BrainLaunch.provider(named: state.provider).isCustom {
                LabeledContent(tr("Profile")) {
                    HStack {
                        Picker(tr("Profile"), selection: Binding(get: { state.activeCustomProfileID }, set: { id in
                            profileKeyDraft = KeychainDraft()
                            state.selectCustomProfile(id)
                        })) {
                            ForEach(state.customProfiles) { profile in Text(profile.name).tag(profile.id) }
                        }
                        .labelsHidden().frame(width: 180)
                        Button(tr("New")) { _ = state.newCustomProfile() }
                    }
                }
                if let profile = state.activeCustomProfile {
                    LabeledContent(tr("Profile name")) {
                        TextField(tr("Profile name"), text: Binding(get: { profile.name }, set: { state.renameActiveCustomProfile($0) }))
                            .textFieldStyle(.roundedBorder).frame(width: 220)
                    }
                    if state.keyIsSaved(profile.keyAccount) && !profileKeyDraft.replacing {
                        LabeledContent(tr("Profile key")) {
                            HStack {
                                Text(tr("Saved for this profile")).foregroundStyle(P.ink2)
                                Button(tr("Replace")) { profileKeyDraft.beginReplacement() }
                            }
                        }
                    } else {
                        LabeledContent(tr("Profile key")) {
                            HStack {
                                SecureField(tr("Paste the key"), text: $profileKeyDraft.value)
                                Button(tr("Save")) {
                                    if profileKeyDraft.save(using: { KeychainStore.save($0, account: profile.keyAccount) }) {
                                        state.keySaved(account: profile.keyAccount)
                                    }
                                }.disabled(!profileKeyDraft.canSave)
                            }
                        }
                    }
                    if profileKeyDraft.saveFailed {
                        Text(tr("Could not save to Keychain. Try again.")).foregroundStyle(.red)
                    }
                }
                LabeledContent(tr("Base URL")) {
                    TextField(tr("https://provider.example/v1"), text: $state.customBaseURL)
                        .font(T.mono).textFieldStyle(.roundedBorder).frame(width: 280)
                        .onSubmit { state.brainSettingsChanged() }
                }
                Text(tr("OpenAI-compatible API root, usually ending in /v1. The API key below is optional for a keyless local server. Remote http is refused; use HTTPS."))
                    .font(T.callout).foregroundStyle(P.ink2)
                if let problem = state.providerConfigurationError {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(T.callout).foregroundStyle(P.cutaway)
                }
            }
            ChatGPTPlanRow(state: state)
        }
    }

    var statusDot: some View {
        let (text, color): (String, Color) = {
            switch state.status {
            case .connected: return ("Connected", P.landed)
            case .connecting: return ("Connecting", P.hold)
            case .unreachable: return ("Not reachable", P.cutaway)
            case .off: return ("Not connected", P.ink3)
            }
        }()
        return HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(T.caption).foregroundStyle(P.ink2)
        }
    }

    @ViewState var keyDraft = KeychainDraft()
    @ViewState var keyAccount = "OPENAI_API_KEY"
    @ViewState var profileKeyDraft = KeychainDraft()

    var models: some View {
        Form {
            brainSection
            liveSection
            Section(header: FormHeader(tr("API keys"))) {
                Picker(tr("Key"), selection: $keyAccount) {
                    ForEach(BrainLaunch.keyAccounts, id: \.self) { Text($0).font(T.mono) }
                }
                .onChange(of: keyAccount) { _, _ in
                    keyDraft = KeychainDraft()
                }
                if KeychainStore.has(account: keyAccount) && !keyDraft.replacing {
                    LabeledContent(tr("Saved in Keychain")) {
                        Button(tr("Replace")) { keyDraft.beginReplacement() }
                    }
                } else {
                    HStack {
                        SecureField(tr("Paste the key"), text: $keyDraft.value)
                        Button(tr("Save")) {
                            if keyDraft.save(using: { KeychainStore.save($0, account: keyAccount) }) {
                                state.keySaved(account: keyAccount)
                            }
                        }.disabled(!keyDraft.canSave)
                    }
                }
                if keyDraft.saveFailed { Text(tr("Could not save to Keychain. Try again.")).foregroundStyle(.red) }
                Text(tr("Keys stay in your login Keychain. Freefall hands the selected model's key (and the OpenAI key, for voice) only to the brain it starts on this Mac, as that process's environment: never over the network, never to files or logs. Saving a key or changing the model restarts that brain. A brain you start yourself, or a remote one, uses its own environment."))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
        }
    }

    var liveSection: some View {
        Section(header: FormHeader(tr("Live mode"))) {
            Picker(tr("Live service"), selection: Binding(
                get: { LiveProviders.choice(for: state.liveProvider).vendor },
                set: { vendor in
                    state.chooseLiveProvider(vendor)
                    liveModelDraft = LiveProviders.choice(for: state.liveProvider).defaultModel
                })) {
                    ForEach(LiveProviders.appChoices) { choice in Text(choice.name).tag(choice.vendor) }
                }
            LabeledContent(tr("Live model")) {
                TextField(tr("Model ID"), text: $liveModelDraft)
                    .font(T.mono).textFieldStyle(.roundedBorder).frame(width: 220)
                    .onSubmit { state.setLiveModel(liveModelDraft) }
            }
            let account = LiveProviders.keyAccount(for: state.liveProvider)
            Text(state.keyIsSaved(account)
                 ? trf("%@ uses the saved %@ key. Live streams your voice and screen while it is on.",
                       LiveProviders.choice(for: state.liveProvider).name, account)
                 : trf("Needs %@ in API keys below. Live uses its own realtime model, not the planning provider selected above.", account))
                .font(T.callout).foregroundStyle(P.ink2)
            Text(tr("Preview: OpenAI Realtime support still needs real-API validation. A normal OpenAI-compatible chat endpoint cannot serve as a Live backend."))
                .font(T.callout).foregroundStyle(P.ink3)
        }
        .onAppear {
            liveModelDraft = LiveProviders.forApp(state.liveProvider).split(separator: ":", maxSplits: 1)
                .dropFirst().joined(separator: ":")
        }
    }

    var safety: some View { Form { safetySection } }

    var privacy: some View {
        Form {
            Section(header: FormHeader(tr("What leaves your Mac"))) {
                Picker(tr("Share"), selection: $state.captureMode) {
                    Text(tr("Whole screen")).tag(CaptureMode.screen)
                    Text(tr("Private mode: one app")).tag(CaptureMode.app)
                }
                if state.captureMode == .app {
                    Picker(tr("App to share"), selection: $state.privateApp) {
                        Text(tr("Pick an app")).tag("")
                        ForEach(Self.appChoices(state.privateApp), id: \.self) { Text($0).tag($0) }
                    }
                }
                Text(state.sendingText + ".").font(T.callout).foregroundStyle(P.ink2)
                Text(state.captureMode == .screen
                     ? "Every window on the display you are using streams to the model while Freefall runs, plus your voice and the text of the app you are using."
                     : "Only that app's windows are sent; everything else is blacked out, and Freefall reads and acts in that app only.")
                    .font(T.callout).foregroundStyle(P.ink2)
                if state.companion.memoryEnabled {
                    Text(state.shownRecipients.isEmpty ? Disclosure.memoryLocal : Disclosure.memorySent)
                        .font(T.callout).foregroundStyle(P.ink2)
                }
                if appNotes.answer.enabled, !appNotes.answer.apps.isEmpty {
                    Text(Disclosure.appNotesLine(recipient: state.notesRecipient))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            Section(header: FormHeader(tr("What the model sees"))) {
                Toggle(tr("Let the model see Freefall"), isOn: $state.letModelSeeFreefall)
                Text(tr("Off: the buddy, pills and popover are hidden from screen capture.")).font(T.callout).foregroundStyle(P.ink2)
            }
            memorySection
            appNotesSection
            Section(header: FormHeader(tr("Permissions"))) {
                permissionRow("Screen Recording", CGPreflightScreenCaptureAccess()) {
                    PermissionsModel.open("Privacy_ScreenCapture")
                }
                permissionRow("Accessibility", AXIsProcessTrusted()) {
                    PermissionsModel.open("Privacy_Accessibility")
                }
                permissionRow("Microphone", mic.status == .authorized,
                              button: mic.status == .notDetermined ? "Allow" : "Open") {
                    Task { await mic.resolve { PermissionsModel.open("Privacy_Microphone") } }
                }
                .disabled(mic.requesting)
                .onAppear { mic.refresh() }
                .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                    mic.refresh()
                }
            }
            Section(header: FormHeader(tr("Permission repair"))) {
                Button(tr("Repair Freefall permissions")) { state.repairPermissions() }
                    .disabled(state.permissionRepairRunning)
                Text(tr("Use after replacing Freefall with a differently signed build. Resets only Freefall's Screen Recording, Accessibility and Microphone records; other apps are not affected. Quit and reopen Freefall afterwards."))
                    .font(T.callout).foregroundStyle(P.ink2)
                if let note = state.permissionRepairNote {
                    Text(note).font(T.callout).foregroundStyle(P.ink).textSelection(.enabled)
                }
            }
        }
    }

    /// Running apps for the Private mode picker, keeping the saved one listed.
    static func appChoices(_ saved: String) -> [String] {
        var apps = AppState.shareableApps()
        if !saved.isEmpty, !apps.contains(saved) { apps.insert(saved, at: 0) }
        return apps
    }

    func permissionRow(_ name: String, _ ok: Bool, button: String = "Open", action: @escaping () -> Void) -> some View {
        LabeledContent(tr(name)) {
            HStack {
                Image(systemName: ok ? "checkmark.circle.fill" : "circle").foregroundStyle(ok ? P.landed : P.ink3)
                Button(tr(button), action: action)
            }
        }
    }

    var shortcuts: some View {
        Form {
            Section(header: FormHeader(tr("Keys"))) {
                LabeledContent(tr("Push to talk (hold)")) {
                    ShortcutRecorder(current: state.companion.talk, others: [state.companion.stop, state.companion.open],
                                     clearable: false) { s in
                        if let s { state.companion.talk = s }
                    }
                }
                LabeledContent(tr("Open the command box")) {
                    ShortcutRecorder(current: state.companion.open, others: [state.companion.talk, state.companion.stop],
                                     clearable: true) { s in
                        state.companion.open = s
                    }
                }
                if let note = state.openShortcutNote { Text(note).font(T.callout).foregroundStyle(P.cutaway) }
                LabeledContent(tr("Stop everything")) { Keycap(text: tr("Esc Esc")) }
                LabeledContent(tr("Also stop with")) {
                    ShortcutRecorder(current: state.companion.stop, others: [state.companion.talk, state.companion.open],
                                     clearable: true) { s in
                        state.companion.stop = s
                    }
                }
                LabeledContent(tr("Confirm / cancel")) { HStack { Keycap(text: tr("Return")); Keycap(text: tr("Esc")) } }
                if let note = state.shortcutNote { Text(note).font(T.callout).foregroundStyle(P.cutaway) }
                Text(tr("Esc twice always stops everything and cannot be changed. Shortcuts macOS already uses (Spotlight, screenshots, app switching and others) are refused."))
                    .font(T.callout).foregroundStyle(P.ink2)
                if state.companion.talk != .defaultTalk {
                    Button(tr("Restore ⌃Space")) { state.companion.talk = .defaultTalk }.buttonStyle(LinkButton())
                }
            }
        }
    }

    @ViewState var microphoneList: [AudioInputDevice] = []

    var voice: some View {
        Form {
            Section(header: FormHeader(tr("Voice"))) {
                Picker(tr("Microphone"), selection: Binding(get: { state.companion.microphoneUID ?? "" },
                                                        set: { state.companion.microphoneUID = $0.isEmpty ? nil : $0 })) {
                    Text(tr("System default")).tag("")
                    ForEach(microphoneList) { Text($0.name).tag($0.uid) }
                    if let uid = state.companion.microphoneUID, MicrophoneChoice.resolve(uid: uid, in: microphoneList) == nil {
                        Text(tr("Not connected (system default)")).tag(uid)
                    }
                }
                LabeledContent(tr("Format")) { Text(tr("24 kHz mono, 40 ms chunks")).font(T.mono).foregroundStyle(P.ink2) }
                Text(tr("The microphone opens while you hold the talk keys, and stays open while Live is on. A chosen microphone that is unplugged falls back to the system default."))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            Section(header: FormHeader(tr("Speech to text"))) {
                Toggle(isOn: Binding(get: { state.voiceLocal }, set: { on in state.setVoiceLocal(on) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Voice stays on this Mac"))
                        Text(trf("Your speech is turned into text by a Whisper server on this Mac (%@), never sent to a cloud service. The text of your request still goes to the model you picked. Live mode stays off while this is on, because it streams your voice to its model. Set up the server once: the README section Voice that stays on your Mac.", BrainLaunch.Voice.localURL))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Picker(tr("Language"), selection: Binding(get: { state.voiceLanguage }, set: { code in
                    state.voiceLanguage = code
                    state.brainSettingsChanged()
                })) {
                    ForEach(BrainLaunch.Voice.languages, id: \.code) { Text($0.name).tag($0.code) }
                }
                Text(tr("The language you speak. It goes to speech to text and tells the model how to read your request. Applies to the brain Freefall starts."))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
            SpeechRecognitionSection(state: state)
            Section(header: FormHeader(tr("Spoken replies"))) {
                Toggle(isOn: $state.voiceOn) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr("Speak replies"))
                        Text(tr("Off by default. Answers are always written on screen; this reads them out loud too."))
                            .font(T.callout).foregroundStyle(P.ink2)
                    }
                }
                Picker(tr("Voice engine"), selection: $state.voiceEngine) {
                    Text(tr("On this Mac")).tag(SpeechSettings.Engine.system)
                    Text(tr("OpenAI (cloud)")).tag(SpeechSettings.Engine.openai)
                }
                .disabled(!state.voiceOn)
                .onChange(of: state.voiceEngine) { _, _ in state.voiceName = "" }
                Picker(tr("Voice"), selection: $state.voiceName) {
                    Text(tr("Default")).tag("")
                    if state.voiceEngine == .system {
                        ForEach(SystemSpeech.voices, id: \.id) { v in Text(v.name).tag(v.id) }
                    } else {
                        ForEach(SpeechSettings.cloudVoices, id: \.self) { Text($0.capitalized).tag($0) }
                    }
                }
                .disabled(!state.voiceOn)
                HStack {
                    Text(tr("Rate")).accessibilityHidden(true)
                    Spacer()
                    Text(tr("Slow")).font(T.caption).foregroundStyle(P.ink3)
                    Slider(value: $state.voiceRate, in: 0...1).frame(width: 150)
                        .accessibilityLabel(tr("Speech rate"))
                    Text(tr("Fast")).font(T.caption).foregroundStyle(P.ink3)
                }
                .disabled(!state.voiceOn)
                LabeledContent(tr("Test")) {
                    Button(tr("Play a test reply")) { state.playTestReply() }
                        .accessibilityHint(tr("Speaks one sample line in the chosen voice. No microphone needed."))
                }
                .disabled(!state.voiceOn)
                Text(state.voiceEngine == .system
                     ? "Spoken on this Mac: no key, nothing leaves your computer. The talk keys or Esc stop it at once."
                     : (KeychainStore.has(account: "OPENAI_API_KEY")
                        ? "Each reply's text goes to OpenAI with your OpenAI key and plays as it streams. The talk keys or Esc stop it at once."
                        : "Needs an OpenAI key (Settings > Models). Until then replies are spoken on this Mac."))
                    .font(T.callout).foregroundStyle(P.ink2)
            }
        }
        .onAppear { microphoneList = state.microphones.inputDevices() }
    }

    @ViewState var launchAtLogin = false
    @ViewState var launchNote: String?

    var startupSection: some View {
        Section(header: FormHeader(tr("Startup"))) {
            Toggle(tr("Open Freefall at login"), isOn: Binding(get: { launchAtLogin }, set: { on in
                state.loginItem.set(on)
                launchAtLogin = state.loginItem.isOn
                launchNote = state.loginItem.note
            }))
            if let launchNote { Text(launchNote).font(T.callout).foregroundStyle(P.ink2) }
            Toggle(isOn: $state.updateDaily) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Check for updates once a day"))
                    Text(tr("Asks GitHub for a newer signed release and only tells you; nothing downloads without your OK. Off: Freefall checks only when you pick Check for Updates in the menu-bar icon's right-click menu."))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
        }
        .onAppear {
            launchAtLogin = state.loginItem.isOn
            launchNote = state.loginItem.note
        }
    }

    @ViewState var memoryContents = MemoryStore.Contents()

    var memorySection: some View {
        Section(header: FormHeader(tr("Memory"))) {
            Toggle(isOn: $state.companion.memoryEnabled) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(tr("Remember my recent tasks and preferences"))
                    Text(tr("Kept only on this Mac in ~/.freefall/memory.json (readable by you alone). A short summary goes to the model you picked with each request, so it plans with your context. Nothing else leaves the Mac."))
                        .font(T.callout).foregroundStyle(P.ink2)
                }
            }
            if memoryContents.isEmpty {
                Text(tr("Nothing remembered yet.")).font(T.callout).foregroundStyle(P.ink3)
            } else {
                ForEach(memoryContents.preferences) { e in
                    LabeledContent(tr("Preference")) { Text(e.text).font(T.callout).lineLimit(2).textSelection(.enabled) }
                }
                ForEach(memoryContents.tasks) { e in
                    LabeledContent(tr("Task")) { Text(e.text).font(T.callout).lineLimit(1).truncationMode(.middle).textSelection(.enabled) }
                }
            }
            Button(tr("Clear memory")) {
                state.clearMemory()
                memoryContents = state.memory.load()
            }
            .disabled(memoryContents.isEmpty)
        }
        .onAppear { memoryContents = state.memory.load() }
    }

    /// Per-app notes (#143): the brain keeps them and sends an app's notes
    /// only while that app is the one Freefall works in or the one in front.
    var appNotesSection: some View {
        Section(header: FormHeader(tr("Notes for one app"))) {
            Text(tr("Instructions the model follows in one app only, such as how to sign emails in your mail app. An app's notes are sent only with requests while that app is the one Freefall works in or the one in front, never for other apps. They never turn confirmations off."))
                .font(T.callout).foregroundStyle(P.ink2)
            Text(Disclosure.appNotesLine(recipient: state.notesRecipient)).font(T.callout).foregroundStyle(P.ink2)
            if !appNotes.answer.enabled {
                Text(tr("Notes are off in the brain's config (app_notes = false), so none are sent."))
                    .font(T.callout).foregroundStyle(P.ink3)
            }
            ForEach(appNotes.answer.appNames, id: \.self) { app in
                LabeledContent(app) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            // Keyed by position, never by the text: two equal notes
                            // would make SwiftUI log a fault that quotes them.
                            ForEach(Array((appNotes.answer.apps[app] ?? []).enumerated()), id: \.offset) { _, line in
                                Text(line).font(T.callout).lineLimit(2).textSelection(.enabled)
                            }
                        }
                        Button(tr("Remove")) { removeNotesApp = app }
                            .disabled(appNotes.working)
                    }
                }
            }
            Picker(tr("App"), selection: $noteApp) {
                Text(tr("Choose a running app")).tag("")
                ForEach(appNotes.choices, id: \.self) { Text($0).tag($0) }
            }
            TextField(tr("Note"), text: $noteText, prompt: Text(tr("One line, up to 200 characters")))
            Button(tr("Add note")) {
                appNotes.add(app: noteApp, note: noteText) { ok in if ok { noteText = "" } }
            }
            .disabled(appNotes.working || noteApp.isEmpty || noteText.trimmingCharacters(in: .whitespaces).isEmpty)
            if let why = appNotes.error { Text(why).font(T.callout).foregroundStyle(.red) }
        }
        .confirmationDialog(
            "Remove all notes for \(removeNotesApp ?? "this app")?",
            isPresented: Binding(get: { removeNotesApp != nil }, set: { if !$0 { removeNotesApp = nil } }),
            titleVisibility: .visible
        ) {
            Button(tr("Remove all notes"), role: .destructive) {
                if let app = removeNotesApp { appNotes.remove(app: app) }
                removeNotesApp = nil
            }
            Button(tr("Cancel"), role: .cancel) { removeNotesApp = nil }
        } message: {
            Text(tr("Every note for this app is deleted. This cannot be undone."))
        }
        .onAppear {
            appNotes.refreshChoices()
            appNotes.refresh()
        }
    }

    var about: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    DropMark(size: 36)
                    VStack(alignment: .leading) {
                        Text(tr("Freefall")).font(T.title)
                        Text(trf("Version %@. Open source, model-agnostic.", Freefall.version)).font(T.callout).foregroundStyle(P.ink2)
                    }
                }
            }
        }
    }
}
