import Combine
import ServiceManagement
import SwiftUI

struct SettingsView: View {
    let controller: DictationController
    @EnvironmentObject private var navigation: SettingsNavigation

    var body: some View {
        TabView(selection: $navigation.tab) {
            GeneralTab(controller: controller)
                .tabItem { Label("General", systemImage: "gearshape") }
                .tag(SettingsTab.general)
            SpeechTab()
                .tabItem { Label("Speech", systemImage: "waveform") }
                .tag(SettingsTab.speech)
            AITab()
                .tabItem { Label("AI Polish", systemImage: "sparkles") }
                .tag(SettingsTab.ai)
            DictionaryTab()
                .tabItem { Label("Dictionary", systemImage: "character.book.closed") }
                .tag(SettingsTab.dictionary)
            SnippetsTab()
                .tabItem { Label("Snippets", systemImage: "text.badge.plus") }
                .tag(SettingsTab.snippets)
            HistoryTab()
                .tabItem { Label("History", systemImage: "clock") }
                .tag(SettingsTab.history)
            PermissionsTab(controller: controller)
                .tabItem { Label("Setup", systemImage: "checkmark.shield") }
                .tag(SettingsTab.permissions)
        }
        .frame(width: 680, height: 560)
    }
}

// MARK: - General

private struct GeneralTab: View {
    let controller: DictationController
    @EnvironmentObject private var settings: AppSettings
    @State private var locales: [Locale] = []
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled

    var body: some View {
        Form {
            Section {
                Picker("Hold to talk", selection: $settings.hotkey) {
                    ForEach(Hotkey.allCases) { Text($0.label).tag($0) }
                }
                .onChange(of: settings.hotkey) { controller.hotkeyChanged() }
                VStack(alignment: .leading, spacing: 4) {
                    hint("Hold **\(settings.hotkey.shortLabel)**, speak, release. Your words appear wherever you're typing.")
                    hint("**Double-tap** for hands-free; tap again to finish. **Esc** cancels.")
                    hint("Hold **⌃ Control** too for **Command Mode**: select text and say \"make this friendlier\", or say \"write a reply saying I'm in\" to generate text.")
                }
                if settings.hotkey == .fn, Permissions.fnKeyDoesSomethingElse {
                    Warning(text: "macOS is set to open Emoji or Dictation when you press 🌐. Set \"Press 🌐 key to\" to **Do Nothing**.",
                            button: "Open Keyboard Settings") { Permissions.openKeyboardSettings() }
                }
            } header: { Text("Dictation key") }

            Section {
                Picker("Tone", selection: $settings.tone) {
                    ForEach(Tone.allCases) { Text($0.label).tag($0) }
                }
                Picker("Insert text by", selection: $settings.insertionMethod) {
                    ForEach(InsertionMethod.allCases) { Text($0.label).tag($0) }
                }
                if settings.insertionMethod == .type {
                    LabeledContent("Typing speed") {
                        HStack(spacing: 10) {
                            Slider(value: Binding(
                                get: { TypingSpeedScale.position(forWPM: settings.typingSpeed * 12) },
                                set: { settings.typingSpeed = TypingSpeedScale.wpm(at: $0) / 12 }
                            ), in: 0...1) {
                                Text("Typing speed")
                            } minimumValueLabel: {
                                Image(systemName: "tortoise").foregroundStyle(.secondary)
                            } maximumValueLabel: {
                                Image(systemName: "hare").foregroundStyle(.secondary)
                            }
                            .labelsHidden()
                            VStack(alignment: .trailing, spacing: 0) {
                                Text("\(Int((settings.typingSpeed * 12).rounded()).formatted()) wpm").monospacedDigit()
                                Text("\(settings.typingSpeed.formatted(.number.precision(.fractionLength(0...1)))) chars/sec")
                                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                            }
                            .frame(width: 96, alignment: .trailing)
                        }
                    }
                    hint("Types one character at a time, for apps that block pasting. Slow it down if an app drops characters (remote desktops and virtual machines often need this). The app's own autocorrect or autocomplete may change what's typed. Press **esc** to stop. Typing also stops if you switch to another app, so it never types into the wrong window. In chat apps, line breaks are typed as Shift-Return so nothing gets sent early.")
                }
                Toggle("Make spelling mistakes", isOn: $settings.makeTypos)
                if settings.makeTypos {
                    Picker("How often", selection: $settings.typoFrequency) {
                        ForEach(TypoFrequency.allCases) { Text($0.label).tag($0) }
                    }
                    hint("Slips in a typo now and then, like a swapped, missed, or doubled letter or the key next door, so text looks typed by hand. Short words, the first letter of a word, Dictionary terms, snippets, links, and acronyms are never changed. History keeps the correct spelling.")
                    if settings.insertionMethod == .type {
                        hint("While typing it out, it also makes some extra slips and catches them a letter or two later, or just after the space, backspacing and retyping the way a person would. These are extra, so the number left in your text stays the same.")
                        Warning(text: "When typing it out, the app's autocorrect usually fixes these as they're typed. Use **Pasting**, or turn off autocorrect (in Google Docs: Tools → Preferences → **Automatically correct spelling**).",
                                button: "Use Pasting") { settings.insertionMethod = .paste }
                    }
                }
                Toggle("Add a space after each dictation", isOn: $settings.addTrailingSpace)
                Toggle("Play start and stop sounds", isOn: $settings.playSounds)
            } header: { Text("Output") }

            Section {
                Picker("Language", selection: $settings.localeIdentifier) {
                    Text("System (\(Locale.current.localizedString(forIdentifier: Locale.current.identifier) ?? Locale.current.identifier))").tag("")
                    ForEach(locales, id: \.identifier) { locale in
                        Text(Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier)
                            .tag(locale.identifier)
                    }
                }
            } header: { Text("Language") }

            Section {
                Toggle("Launch WeFlow at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) {
                        do {
                            if launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                Toggle("Keep a history of dictations on this Mac", isOn: $settings.keepHistory)
            } header: { Text("App") }
        }
        .formStyle(.grouped)
        .task {
            locales = await AppleSpeechTranscriber.supportedLocales()
                .sorted { ($0.localizedString(forIdentifier: $0.identifier) ?? "") < ($1.localizedString(forIdentifier: $1.identifier) ?? "") }
        }
    }
}

// MARK: - Speech

private struct SpeechTab: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var modelStatus = ""
    @State private var downloading = false

    var body: some View {
        Form {
            Section {
                Picker("Engine", selection: $settings.speechEngine) {
                    ForEach(SpeechEngine.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.radioGroup)
            } header: { Text("Speech recognition") }

            if settings.speechEngine == .apple {
                Section {
                    hint("Runs entirely on your Mac with Apple's speech model. Nothing you say leaves the device unless AI polish is on.")
                    HStack {
                        Text(modelStatus.isEmpty ? "Checking model…" : modelStatus)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button(downloading ? "Downloading…" : "Download / Verify Model") { Task { await prepare() } }
                            .disabled(downloading)
                    }
                } header: { Text("On-device model") }
            } else {
                Section {
                    TextField("Base URL", text: $settings.speechAPIBaseURL)
                    TextField("Model", text: $settings.speechAPIModel)
                    SecureField("API key", text: $settings.speechAPIKey, prompt: Text("Paste your key"))
                    HStack {
                        Text("Presets").foregroundStyle(.secondary)
                        Spacer()
                        Button("Groq") { preset("https://api.groq.com/openai/v1", "whisper-large-v3-turbo") }
                        Button("OpenAI") { preset("https://api.openai.com/v1", "whisper-1") }
                        Button("Local server") { preset("http://localhost:8000/v1", "Systran/faster-whisper-small") }
                    }
                    hint("Audio is uploaded to this server when you finish speaking. Any OpenAI-compatible /audio/transcriptions endpoint works.")
                } header: { Text("Whisper API") }
            }
        }
        .formStyle(.grouped)
        .task(id: settings.localeIdentifier) { await checkModel() }
    }

    private func preset(_ url: String, _ model: String) {
        settings.speechAPIBaseURL = url
        settings.speechAPIModel = model
    }

    private func checkModel() async {
        let installed = await AppleSpeechTranscriber.isInstalled(settings.locale)
        modelStatus = installed ? "Model ready for \(settings.locale.identifier)" : "Model not downloaded yet for \(settings.locale.identifier)"
    }

    private func prepare() async {
        downloading = true
        defer { downloading = false }
        do {
            try await AppleSpeechTranscriber.prepare(locale: settings.locale)
            modelStatus = "Model ready for \(settings.locale.identifier)"
        } catch {
            modelStatus = error.localizedDescription
        }
    }
}

// MARK: - AI

private struct AITab: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var sample = "um so I think we should uh meet at 2 no wait actually 3 tomorrow and bring the the slides the budget and the roadmap"
    @State private var output = ""
    @State private var running = false

    var body: some View {
        Form {
            Section {
                Picker("Provider", selection: $settings.polishProvider) {
                    ForEach(PolishProvider.allCases) { Text($0.label).tag($0) }
                }
                hint("AI polish removes filler words, applies self-corrections (\"2, no, 3\"), fixes punctuation, and matches the app you're typing in. When it's off or unreachable, WeFlow pastes a basic cleanup instead.")
            } header: { Text("Polish with AI") }

            switch settings.polishProvider {
            case .anthropic:
                Section {
                    SecureField("API key", text: $settings.anthropicKey, prompt: Text("sk-ant-…"))
                    HStack {
                        TextField("Model", text: $settings.anthropicModel)
                        Menu("Choose") {
                            Button("claude-opus-5-5 — best quality") { settings.anthropicModel = "claude-opus-5-5" }
                            Button("claude-sonnet-5-5 — balanced") { settings.anthropicModel = "claude-sonnet-5-5" }
                            Button("claude-haiku-4-5 — fastest") { settings.anthropicModel = "claude-haiku-4-5" }
                        }
                        .fixedSize()
                    }
                    Link("Get an API key at console.anthropic.com", destination: URL(string: "https://console.anthropic.com/settings/keys")!)
                        .font(.callout)
                } header: { Text("Claude") }
            case .openAICompatible:
                Section {
                    TextField("Base URL", text: $settings.openAIBaseURL)
                    TextField("Model", text: $settings.openAIModel)
                    SecureField("API key", text: $settings.openAIKey, prompt: Text("Optional for local servers"))
                    HStack {
                        Text("Presets").foregroundStyle(.secondary)
                        Spacer()
                        Button("Ollama") { preset("http://localhost:11434/v1", "llama3.2") }
                        Button("LM Studio") { preset("http://localhost:1234/v1", settings.openAIModel) }
                        Button("OpenAI") { preset("https://api.openai.com/v1", "gpt-4o-mini") }
                        Button("Groq") { preset("https://api.groq.com/openai/v1", "llama-3.3-70b-versatile") }
                    }
                } header: { Text("OpenAI-compatible server") }
            case .off:
                EmptyView()
            }

            if settings.polishProvider != .off {
                Section {
                    Toggle("Send the app name and window title for context", isOn: $settings.shareAppContext)
                    hint("Lets the AI write an email like an email and a Slack message like a Slack message.")
                } header: { Text("Privacy") }
            }

            Section {
                TextEditor(text: $sample)
                    .font(.body)
                    .frame(height: 54)
                HStack {
                    Button(running ? "Polishing…" : "Polish This") { Task { await tryIt() } }
                        .disabled(running || sample.isEmpty)
                    Spacer()
                }
                if !output.isEmpty {
                    Text(output)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } header: { Text("Try it") }
        }
        .formStyle(.grouped)
    }

    private func preset(_ url: String, _ model: String) {
        settings.openAIBaseURL = url
        settings.openAIModel = model
    }

    private func tryIt() async {
        running = true
        defer { running = false }
        let start = Date()
        let result = await Polisher.dictation(sample, context: nil, settings: settings)
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        if let warning = result.warning {
            output = "⚠︎ \(warning)\n\nBasic cleanup: \(result.text)"
        } else {
            output = "\(result.text)\n\n— \(result.usedAI ? "AI polish" : "basic cleanup") in \(ms) ms"
        }
    }
}

// MARK: - Dictionary

private struct DictionaryTab: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var newEntry = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Names, jargon, and product terms WeFlow should spell your way. Add a plain term (`Kubernetes`) or a rewrite rule (`we flow -> WeFlow`).")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                TextField("Add a word or “spoken -> written” rule", text: $newEntry)
                    .onSubmit(add)
                Button("Add", action: add).disabled(newEntry.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            List {
                ForEach(settings.dictionary, id: \.self) { entry in
                    HStack {
                        Text(entry)
                        Spacer()
                        Button(role: .destructive) {
                            settings.dictionary.removeAll { $0 == entry }
                        } label: { Image(systemName: "trash") }
                            .buttonStyle(.borderless)
                    }
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
        }
        .padding(20)
    }

    private func add() {
        let entry = newEntry.trimmingCharacters(in: .whitespaces)
        guard !entry.isEmpty, !settings.dictionary.contains(entry) else { return }
        settings.dictionary.append(entry)
        newEntry = ""
    }
}

// MARK: - Snippets

private struct SnippetsTab: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Say a trigger phrase and WeFlow types the full text, like \"my calendar link\" → your booking URL.")
                .foregroundStyle(.secondary)
            List {
                ForEach($settings.snippets) { $snippet in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            TextField("Trigger phrase", text: $snippet.trigger)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 200)
                            Image(systemName: "arrow.right").foregroundStyle(.secondary)
                            TextField("Expands to", text: $snippet.expansion, axis: .vertical)
                                .textFieldStyle(.roundedBorder)
                                .lineLimit(1...4)
                            Button(role: .destructive) {
                                settings.snippets.removeAll { $0.id == snippet.id }
                            } label: { Image(systemName: "trash") }
                                .buttonStyle(.borderless)
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            Button {
                settings.snippets.append(Snippet(trigger: "", expansion: ""))
            } label: { Label("Add Snippet", systemImage: "plus") }
        }
        .padding(20)
    }
}

// MARK: - History

private struct HistoryTab: View {
    @EnvironmentObject private var history: HistoryStore

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 28) {
                Stat(value: "\(history.entries.count)", label: "dictations")
                Stat(value: history.totalWords.formatted(), label: "words")
                Stat(value: "\(Int(history.minutesSaved.rounded()))", label: "minutes saved vs. typing")
                Spacer()
                Button("Clear History", role: .destructive) { history.clear() }
                    .disabled(history.entries.isEmpty)
            }
            List(history.entries) { entry in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        if entry.isCommand { Image(systemName: "wand.and.stars").foregroundStyle(.purple) }
                        Text(entry.appName.isEmpty ? "—" : entry.appName).font(.caption.weight(.semibold))
                        Text(entry.date, format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                    }
                    Text(entry.text).textSelection(.enabled).lineLimit(4)
                }
                .padding(.vertical, 3)
                .contextMenu {
                    Button("Copy") { copy(entry.text) }
                    Button("Copy Original Transcript") { copy(entry.raw) }
                    Divider()
                    Button("Delete", role: .destructive) { history.delete(entry) }
                }
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            .overlay {
                if history.entries.isEmpty {
                    Text("Your dictations will show up here.").foregroundStyle(.secondary)
                }
            }
        }
        .padding(20)
    }

    private func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

private struct Stat: View {
    var value: String
    var label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Permissions

private struct PermissionsTab: View {
    let controller: DictationController
    @EnvironmentObject private var settings: AppSettings
    @State private var tick = 0
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        Form {
            Section {
                PermissionRow(title: "Microphone", detail: "To hear you while you hold the key.",
                              granted: Permissions.microphoneGranted) {
                    if Permissions.microphoneDenied {
                        Permissions.openSettings(.microphone)
                    } else {
                        Task { _ = await Permissions.requestMicrophone() }
                    }
                }
                PermissionRow(title: "Accessibility", detail: "To paste text into the app you're using.",
                              granted: Permissions.accessibilityGranted) {
                    Permissions.requestAccessibility()
                    Permissions.openSettings(.accessibility)
                }
                PermissionRow(title: "Input Monitoring", detail: "To notice when you hold \(settings.hotkey.shortLabel). WeFlow never records keystrokes.",
                              granted: Permissions.inputMonitoringGranted) {
                    Permissions.requestInputMonitoring()
                    Permissions.openSettings(.inputMonitoring)
                }
            } header: { Text("Permissions") }

            Section {
                HStack {
                    Image(systemName: controller.isMonitoring ? "checkmark.circle.fill" : "hourglass")
                        .foregroundStyle(controller.isMonitoring ? .green : .orange)
                    Text(controller.isMonitoring
                         ? "Listening for \(settings.hotkey.shortLabel). Try it in any text field."
                         : "Waiting for permissions…")
                    Spacer()
                    Button("Relaunch WeFlow") { Permissions.relaunch() }
                }
                hint("If you just granted a permission and the key still doesn't work, relaunch WeFlow.")
                if settings.hotkey == .fn, Permissions.fnKeyDoesSomethingElse {
                    Warning(text: "Set System Settings → Keyboard → \"Press 🌐 key to\" → **Do Nothing**, or pick another key in General.",
                            button: "Open Keyboard Settings") { Permissions.openKeyboardSettings() }
                }
            } header: { Text("Status") }
        }
        .formStyle(.grouped)
        .id(tick)
        .onReceive(timer) { _ in
            if !controller.isMonitoring { controller.startMonitoring() }
            tick += 1
        }
    }
}

private struct PermissionRow: View {
    var title: String
    var detail: String
    var granted: Bool
    var action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle.dashed")
                .font(.title3)
                .foregroundStyle(granted ? .green : .secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if granted {
                Text("Granted").foregroundStyle(.secondary)
            } else {
                Button("Grant…", action: action)
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Shared bits

private struct Warning: View {
    var text: LocalizedStringKey
    var button: String
    var action: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            Text(text).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(button, action: action)
        }
    }
}

private func hint(_ text: LocalizedStringKey) -> some View {
    Text(text)
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
}
