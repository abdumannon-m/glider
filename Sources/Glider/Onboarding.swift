import AppKit
import GliderCore
import SwiftUI

/// Guided 4-step first-launch setup wizard: zero-permission demo -> permissions -> any AI model or $0 local -> ready.
@MainActor
final class OnboardingController {
    private var window: NSWindow?

    func show(agent: Agent, onComplete: @escaping () -> Void) {
        if let existing = window {
            existing.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let view = OnboardingView(onFinish: { [weak self] in
            UserDefaults.standard.set(true, forKey: "completedOnboardingV1")
            self?.window?.close()
            self?.window = nil
            onComplete()
        })
        .environmentObject(agent)

        let w = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 540, height: 500),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false)
        w.title = "Welcome to Glider"
        w.titlebarAppearsTransparent = true
        w.isMovableByWindowBackground = true
        w.center()
        w.contentView = NSHostingView(rootView: view)
        w.isReleasedWhenClosed = false
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = w
    }
}

struct OnboardingView: View {
    @EnvironmentObject var agent: Agent
    let onFinish: () -> Void

    @State private var step = 0
    @State private var stayLocalOnly = false
    @State private var selectedProvider: AIProvider = .openai
    @State private var apiKey = ""
    @State private var customModel = ""
    @State private var executionMode: ExecutionMode = .drive
    @State private var pollTimer: Timer?

    private static let brandLogo: NSImage? = {
        guard let url = Bundle.main.url(forResource: "GliderLogo", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            // Header with logo + step indicator
            HStack(spacing: 12) {
                if let logo = Self.brandLogo {
                    Image(nsImage: logo)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: 40, height: 40)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Glider 1.0").font(.system(size: 18, weight: .bold))
                    Text("Open-source, voice-first macOS assistant")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text("Step \(step + 1) of 4")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }

            Divider()

            Group {
                switch step {
                case 0: welcomeStep
                case 1: permissionsStep
                case 2: providerStep
                default: readyStep
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            Divider()

            HStack {
                if step > 0 {
                    Button("Back") { step -= 1 }
                } else {
                    Button("Skip Setup") { onFinish() }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if step < 3 {
                    Button("Continue") {
                        if step == 2 { applyProviderStep() }
                        step += 1
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                } else {
                    Button("Start Glider") {
                        agent.executionMode = executionMode
                        onFinish()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 540, height: 500)
        .onAppear {
            selectedProvider = agent.aiProvider
            stayLocalOnly = agent.mode == .local
            customModel = agent.customModel
            executionMode = agent.executionMode
            agent.refreshPermissions()
            pollTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { _ in
                Task { @MainActor in agent.refreshPermissions() }
            }
        }
        .onDisappear {
            pollTimer?.invalidate()
            pollTimer = nil
        }
    }

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Talk, and your Mac glides.")
                .font(.system(size: 20, weight: .bold))
            Text("Glider is a pure-Swift, MIT-licensed open-source alternative to Skydive. Everyday commands — opening apps, splitting windows, switching tabs, media keys, scrolling, and clicking visible labels — run locally on your Mac for $0.")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 8) {
                featureBullet("bolt.fill", "Instant local speed", "Safe leading actions stream while you're still finishing the sentence.")
                featureBullet("cpu", "Works with any model (or none)", "Stay 100% local, use Ollama, or plug in OpenAI, Claude, Gemini, or OpenRouter.")
                featureBullet("shield.lefthalf.filled", "Built for trust", "Zero telemetry, Keychain-only keys, opt-in logging, Dry-run & Guide modes, Esc×2 emergency stop.")
            }
            .padding(.top, 4)

            HStack(spacing: 10) {
                Button(agent.demoRunning ? "Playing demo…" : "See it work first (no permissions needed)") {
                    agent.runDemo()
                }
                .disabled(agent.demoRunning)
                .controlSize(.regular)
            }
            .padding(.top, 4)
        }
    }

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Grant macOS permissions")
                .font(.system(size: 18, weight: .bold))
            Text("Permissions belong to Glider.app itself. Turn on what you want — Glider updates these indicators automatically.")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 10) {
                permCard(
                    title: "Accessibility",
                    subtitle: "Click controls, split & resize windows, and type on your behalf.",
                    granted: agent.permissions.control
                ) {
                    InputExecutor.requestPermission()
                    Settings.open("Privacy_Accessibility")
                }
                permCard(
                    title: "Screen Recording",
                    subtitle: "Local Vision OCR and optional AI visual context. (May ask to Quit & Reopen.)",
                    granted: agent.permissions.screen
                ) {
                    ScreenCapturer.requestPermission()
                    Settings.open("Privacy_ScreenCapture")
                }
                permCard(
                    title: "Microphone",
                    subtitle: "Listen to voice commands while active. Optional local recording is off by default.",
                    granted: agent.permissions.mic
                ) {
                    Task {
                        _ = await VoiceIO.requestMic()
                        agent.refreshPermissions()
                    }
                }
            }

            HStack {
                Spacer()
                Button("Refresh Status") { agent.refreshPermissions() }
                    .controlSize(.small)
            }
        }
    }

    private var providerStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Choose your AI brain")
                .font(.system(size: 18, weight: .bold))
            Toggle("Start 100% Local Only (no API key, nothing leaves this Mac)", isOn: $stayLocalOnly)
                .font(.system(size: 13, weight: .medium))

            if !stayLocalOnly {
                Picker("Provider", selection: $selectedProvider) {
                    ForEach(AIProvider.allCases) { p in
                        Text(p.displayName).tag(p)
                    }
                }
                .labelsHidden()

                SecureField(
                    KeyStore.hasKey(for: selectedProvider)
                        ? "Saved in Keychain (\(selectedProvider.shortName)). Paste to replace."
                        : selectedProvider.keyPlaceholder,
                    text: $apiKey)

                TextField("Model (default: \(selectedProvider.defaultModel))", text: $customModel)
            }

            // Plain-English privacy disclosure
            VStack(alignment: .leading, spacing: 5) {
                Label("What leaves your Mac", systemImage: "lock.shield")
                    .font(.system(size: 12, weight: .semibold))
                Text(
                    stayLocalOnly
                        ? "Nothing. Speech recognition, Accessibility, Vision OCR, and local routing all stay strictly on your Mac."
                        : selectedProvider.privacySummary
                )
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                Text("API keys are saved only in your macOS login Keychain — never in files or logs. Password fields are always skipped.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.06)))
        }
    }

    private var readyStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("You're ready to glide!")
                .font(.system(size: 20, weight: .bold))
            Text("Choose how Glider should start acting — you can switch modes anytime from the floating island:")
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)

            Picker("Execution mode", selection: $executionMode) {
                ForEach(ExecutionMode.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            Text(executionMode.summary)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 7) {
                featureBullet("command", "Talk or type anytime", "Press \(agent.hotkeyConfig.displayString), click the orb, or hover and tap the keyboard icon to type.")
                featureBullet("escape", "Instant stop", "Press Esc twice within 1 second to stop everything immediately.")
                featureBullet("sparkles", "Try saying", "“Split screen Safari and Notes”, “Summarize this page”, or switch to Dry-run to preview safely.")
            }
            .padding(.top, 4)
        }
    }

    private func applyProviderStep() {
        if stayLocalOnly {
            agent.mode = .local
        } else {
            agent.mode = .budget
            agent.aiProvider = selectedProvider
            let trimmedKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedKey.isEmpty {
                KeyStore.save(trimmedKey, for: selectedProvider)
            }
            agent.customModel = customModel.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private func featureBullet(_ icon: String, _ title: String, _ desc: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .foregroundStyle(Color.accentBlue)
                .frame(width: 18)
                .padding(.top, 2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Text(desc).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func permCard(title: String, subtitle: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(granted ? .green : .orange)
                .font(.system(size: 18))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            if granted {
                Text("Granted").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(.green)
            } else {
                Button("Enable", action: action).controlSize(.small)
            }
        }
        .padding(11)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}
