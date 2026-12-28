import AppKit
import Combine
import GliderCore
import SwiftUI

/// A floating voice pill that stays above all apps without pulling focus away from your work.
/// Only becomes key window when an approval prompt or Settings sheet explicitly needs keyboard input.
final class GliderPanel: NSPanel {
    var allowKey = false
    override var canBecomeKey: Bool { allowKey }
    override var canBecomeMain: Bool { false }
}

/// Hover and expansion state shared by the window controller and the SwiftUI view.
@MainActor
final class PanelUIState: ObservableObject {
    @Published var hovered = false
    @Published var settingsOpen = false
    @Published var typingOpen = false
    var onOpenOnboarding: (() -> Void)?
    /// The part of the panel that is actually drawn, in window coordinates (top-left origin).
    var hitRect: CGRect = .zero
    /// The island itself. Only hovering here opens the card; the pill and reply bubble just take clicks.
    var hoverRect: CGRect = .zero
    var onHitRectChange: (() -> Void)?
    private var collapseTask: Task<Void, Never>?

    func setHovering(_ inside: Bool) {
        if inside {
            collapseTask?.cancel()
            collapseTask = nil
            if !hovered { hovered = true }
        } else if hovered && collapseTask == nil {
            // A short grace period, so a pointer that slips past the edge doesn't snap it shut.
            collapseTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(180))
                guard !Task.isCancelled, let self else { return }
                self.collapseTask = nil
                self.hovered = false
            }
        }
    }
}

/// Lets the first click land even though Glider never becomes the active app.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

@MainActor
final class PanelController {
    /// The window never changes size. Everything moves inside it, driven by one SwiftUI animation,
    /// so there is no window jump to hide. Clicks pass straight through wherever nothing is drawn.
    static let canvas = CGSize(width: 680, height: 640)

    let panel: GliderPanel
    let uiState = PanelUIState()
    private var monitors: [Any] = []

    init(agent: Agent) {
        panel = GliderPanel(
            contentRect: CGRect(origin: .zero, size: Self.canvas),
            styleMask: [.nonactivatingPanel, .borderless, .fullSizeContentView],
            backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.isMovableByWindowBackground = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.acceptsMouseMovedEvents = true
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let host = FirstMouseHostingView(rootView: AnyView(
            PanelView()
                .environmentObject(agent)
                .environmentObject(uiState)))
        host.sizingOptions = []
        panel.contentView = host

        uiState.onHitRectChange = { [weak self] in self?.trackPointer() }
        // Watch the pointer everywhere (it works while another app is active, and needs no permission).
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.trackPointer() }
        }) { monitors.append(m) }
        if let m = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { [weak self] e in
            MainActor.assumeIsolated { self?.trackPointer() }
            return e
        }) { monitors.append(m) }
    }

    /// Top centre of the display the pointer is on.
    func show() {
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main!
        let x = round(screen.visibleFrame.midX - Self.canvas.width / 2)
        let y = round(screen.visibleFrame.maxY - 4 - Self.canvas.height)
        panel.setFrameOrigin(CGPoint(x: x, y: y))
        panel.orderFrontRegardless()
        trackPointer()
    }

    func toggleVisible() { panel.isVisible ? panel.orderOut(nil) : show() }

    /// Takes clicks only over the drawn part, and opens or closes the drawer on hover.
    private func trackPointer() {
        guard panel.isVisible else { return }
        let hit = uiState.hitRect
        guard hit.width > 0 else { return }
        let f = panel.frame
        func onScreen(_ r: CGRect) -> CGRect {
            CGRect(x: f.minX + r.minX, y: f.maxY - r.maxY, width: r.width, height: r.height).insetBy(dx: -4, dy: -4)
        }
        let p = NSEvent.mouseLocation
        let inside = onScreen(hit).contains(p)
        if panel.ignoresMouseEvents == inside { panel.ignoresMouseEvents = !inside }
        let hover = uiState.hoverRect.width > 0 ? uiState.hoverRect : hit
        uiState.setHovering(onScreen(hover).contains(p))
    }
}

struct PanelView: View {
    @EnvironmentObject var agent: Agent
    @EnvironmentObject var uiState: PanelUIState
    @AppStorage("showActivityLog") private var showActivityLog = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let brandLogo: NSImage? = {
        guard let url = Bundle.main.url(forResource: "GliderLogo", withExtension: "png") else { return nil }
        return NSImage(contentsOf: url)
    }()

    @State private var askedAt = Date()
    @State private var replyShown = false
    @State private var replyTimer: Task<Void, Never>?
    @State private var typedCommand = ""
    @FocusState private var typedFieldFocused: Bool

    private var isVoiceLive: Bool {
        agent.dictating || (agent.mode == .live && agent.isOn && agent.phase == .listening && agent.micOn)
    }

    private var mustShowDetails: Bool {
        agent.pending != nil
            || agent.inputMutedDevice != nil
            || !agent.permissions.allGood
            || !agent.listedControls.isEmpty
            || uiState.settingsOpen
            || uiState.typingOpen
    }

    private var isExpanded: Bool {
        uiState.hovered || mustShowDetails
    }

    private var isWorking: Bool { agent.isOn || agent.demoRunning }

    /// Colours that sweep around the edge while Glider works; they hint at what it is doing.
    private var liveColors: [Color] {
        switch agent.phase {
        case .needsYou, .paused: return [.orange, .yellow, .orange.opacity(0.35), .orange]
        case .failed: return [.red, .red.opacity(0.4), .red]
        case .thinking, .connecting: return [.purple, .accentBlue, .pink, .purple]
        case .listening: return [.accentBlue, .cyan, .mint, .accentBlue]
        default: return [.accentBlue, .cyan, .white.opacity(0.9), .accentBlue]
        }
    }

    // Opening springs out with a little life; closing is quicker and doesn't bounce.
    private var openMotion: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.26, dampingFraction: 0.84)
    }
    private var closeMotion: Animation {
        reduceMotion ? .easeOut(duration: 0.1) : .spring(response: 0.18, dampingFraction: 1)
    }

    /// Content fades in just after the shape starts growing, and leaves before it shrinks.
    private var reveal: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .offset(y: -4)).animation(.easeOut(duration: 0.18).delay(0.05)),
            removal: .opacity.animation(.easeOut(duration: 0.07)))
    }

    /// Which parts of the card are showing. The island eases to its new size when this changes.
    private var layoutKey: [Int] {
        [agent.pending == nil ? 0 : 1, agent.inputMutedDevice == nil ? 0 : 1, agent.permissions.allGood ? 0 : 1,
         min(3, (agent.said.count + 47) / 48),           // roughly how many lines the message takes
         min(6, agent.listedControls.count),
         showActivityLog ? min(5, agent.activity.count) : 0, min(5, agent.timeline.entries.count),
         isWorking ? 1 : 0, isVoiceLive ? 1 : 0]
    }

    // MARK: Listening / working pill and the reply bubble (shown while the card is closed)

    private enum PillKind: Equatable { case listening, thinking, working }

    private var pillKind: PillKind? {
        guard !isExpanded, agent.pending == nil else { return nil }
        switch agent.phase {
        case .connecting, .thinking: return .thinking
        case .acting: return .working
        default: break
        }
        if agent.dictating || isVoiceLive { return .listening }
        return nil
    }

    private var showReplyBubble: Bool {
        replyShown && agent.replyIsAnswer && !agent.reply.isEmpty && !isExpanded && agent.pending == nil
    }

    private var popIn: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(
            insertion: .opacity.combined(with: .scale(scale: 0.82, anchor: .top)).combined(with: .offset(y: -8)),
            removal: .opacity.combined(with: .scale(scale: 0.92, anchor: .top)))
    }

    /// Shows the reply card ONLY for real ChatGPT-style answers and explanations — stays pinned until dismissed.
    private func presentReply(_ text: String) {
        replyTimer?.cancel()
        guard agent.replyIsAnswer, !text.isEmpty else { replyShown = false; return }
        replyShown = true
    }

    private var statusPill: some View {
        HStack(spacing: 8) {
            if pillKind == .listening {
                MicBars(level: CGFloat(min(1, agent.micLevel)), still: reduceMotion)
            } else {
                BusyDots(still: reduceMotion)
            }
            Text(
                pillKind == .listening
                    ? ((agent.wakeWordRequired && !agent.wakeActive) ? "Hey Glider" : "Listening")
                    : pillKind == .thinking ? "Thinking" : "Working"
            )
            .font(.system(size: 13, weight: .semibold))
            .contentTransition(.opacity)
            if pillKind != .listening && agent.dictating {
                Circle()
                    .fill(Color.green)
                    .frame(width: 6, height: 6)
                    .help("Still listening for follow-up commands")
            }
            if agent.queuedCount > 0 {
                Text("+\(agent.queuedCount)")
                    .font(.system(size: 11, weight: .bold).monospacedDigit())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Color.accentBlue))
                    .help("\(agent.queuedCount) queued command\(agent.queuedCount == 1 ? "" : "s")")
            }
            Button(action: { agent.stop(reason: "") }) {
                Circle()
                    .fill(.primary)
                    .frame(width: 20, height: 20)
                    .overlay(RoundedRectangle(cornerRadius: 1.5, style: .continuous).fill(.background).frame(width: 7, height: 7))
            }
            .buttonStyle(OrbPressStyle())
            .help("Stop (or press Esc twice)")
            .accessibilityLabel("Stop")
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .padding(.top, 10)          // part of the pill tucks under the logo ring
        .padding(.bottom, 6)
        .background(Capsule().fill(.ultraThickMaterial).shadow(color: .black.opacity(0.25), radius: 10, y: 4))
        .overlay(Capsule().strokeBorder(.white.opacity(0.12), lineWidth: 1))
        .accessibilityElement(children: .contain)
    }

    private func styleColor(_ hex: String, fallback: Color) -> Color {
        guard let (r, g, b) = ReplyStyle.rgb(hex) else { return fallback }
        return Color(red: r, green: g, blue: b)
    }

    private func styleFontDesign(_ name: String) -> Font.Design {
        switch name {
        case "rounded": return .rounded
        case "serif": return .serif
        case "monospaced": return .monospaced
        default: return .default
        }
    }

    private func formattedReplyText(_ raw: String) -> Text {
        if let attr = try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attr)
        }
        return Text(raw)
    }

    private var replyBubble: some View {
        let s = agent.replyStyle
        let bg = styleColor(s.backgroundHex, fallback: Color(red: 0.06, green: 0.07, blue: 0.11)).opacity(s.opacity)
        let fg = styleColor(s.textHex, fallback: .white)
        let accent = styleColor(s.accentHex, fallback: .accentBlue)
        let border = s.isLightBackground ? accent.opacity(0.26) : accent.opacity(0.32)
        let centered = s.alignment == "center"
        let shape = RoundedRectangle(cornerRadius: CGFloat(s.cornerRadius), style: .continuous)
        let charsPerLine = max(18.0, (s.cardWidth - 36.0) / (s.fontSize * 0.54))
        let lineCount = agent.reply
            .split(separator: "\n", omittingEmptySubsequences: false)
            .reduce(0.0) { $0 + max(1.0, ceil(Double($1.count) / charsPerLine)) }
        let fitsWithoutScroll = (lineCount * (s.fontSize * 1.48)) < (s.cardMaxHeight - 16)

        let bodyText = formattedReplyText(agent.reply)
            .font(.system(size: CGFloat(s.fontSize), weight: .regular, design: styleFontDesign(s.fontDesign)))
            .foregroundStyle(fg)
            .lineSpacing(max(3, CGFloat(s.fontSize) * 0.22))
            .multilineTextAlignment(centered ? .center : .leading)
            .frame(maxWidth: .infinity, alignment: centered ? .center : .leading)
            .fixedSize(horizontal: false, vertical: true)

        return Group {
            if fitsWithoutScroll {
                bodyText
            } else {
                ScrollView { bodyText }
                    .frame(height: CGFloat(s.cardMaxHeight))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
        .frame(width: CGFloat(s.cardWidth), alignment: centered ? .center : .leading)
        .background(shape.fill(bg))
        .overlay(shape.strokeBorder(border, lineWidth: 1.0))
        .shadow(color: .black.opacity(s.isLightBackground ? 0.16 : 0.28), radius: 14, y: 6)
        .contentShape(shape)
        .onTapGesture {
            replyTimer?.cancel()
            replyShown = false
            agent.dismissReply()
        }
        .help("Click or say “close reply” to dismiss")
        .accessibilityLabel("Glider says: \(agent.reply)")
    }

    var body: some View {
        VStack(spacing: 0) {
            island
                .background(GeometryReader { g in
                    Color.clear
                        .onAppear { uiState.hoverRect = g.frame(in: .global) }
                        .onChange(of: g.frame(in: .global)) { _, r in uiState.hoverRect = r }
                })
                .zIndex(2)
            if pillKind != nil {
                statusPill
                    .padding(.top, -8)
                    .transition(popIn)
                    .zIndex(1)
            }
            if showReplyBubble {
                replyBubble
                    .padding(.top, 6)
                    .transition(popIn)
            }
        }
            .background(GeometryReader { g in
                Color.clear
                    .onAppear { reportDrawn(g.frame(in: .global)) }
                    .onChange(of: g.frame(in: .global)) { _, r in reportDrawn(r) }
            })
            .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.8), value: pillKind)
            .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.82), value: showReplyBubble)
            .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.82), value: agent.replyStyle)
            .onChange(of: agent.replyID) { _, _ in presentReply(agent.reply) }
            .onChange(of: agent.reply) { _, r in presentReply(r) }
            .padding(.top, 8)
            .frame(width: PanelController.canvas.width, height: PanelController.canvas.height, alignment: .top)
            .animation(isExpanded ? openMotion : closeMotion, value: isExpanded)
            .animation(reduceMotion ? nil : .smooth(duration: 0.2), value: layoutKey)
            .animation(.easeOut(duration: 0.3), value: isWorking)
            .sheet(isPresented: $uiState.settingsOpen) {
                SettingsView(onOpenOnboarding: {
                    uiState.settingsOpen = false
                    uiState.onOpenOnboarding?()
                })
                .environmentObject(agent)
            }
            .onAppear { agent.refreshPermissions() }
            .onChange(of: uiState.settingsOpen) { _, open in
                syncPanelKeyWindow(needsKey: open || uiState.typingOpen || agent.pending != nil)
                if !open { uiState.onHitRectChange?() }
            }
            .onChange(of: uiState.typingOpen) { _, open in
                syncPanelKeyWindow(needsKey: open || uiState.settingsOpen || agent.pending != nil)
                if open {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { typedFieldFocused = true }
                } else {
                    typedFieldFocused = false
                    uiState.onHitRectChange?()
                }
            }
            .onChange(of: agent.pending?.id) { _, id in
                if id == nil {
                    syncPanelKeyWindow(needsKey: uiState.settingsOpen || uiState.typingOpen)
                } else {
                    askedAt = Date()
                    syncPanelKeyWindow(needsKey: true)
                    AccessibilityNotification.Announcement("Glider needs approval. Return allows, Escape declines.").post()
                }
            }
    }

    private func syncPanelKeyWindow(needsKey: Bool) {
        guard let panel = NSApp.windows.first(where: { $0 is GliderPanel }) as? GliderPanel else { return }
        panel.allowKey = needsKey
        if needsKey {
            panel.makeKey()
        } else if panel.isKeyWindow {
            panel.resignKey()
        }
    }

    private func submitTypedCommand() {
        let cleaned = typedCommand.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else {
            uiState.typingOpen = false
            return
        }
        typedCommand = ""
        uiState.typingOpen = false
        syncPanelKeyWindow(needsKey: false)
        agent.send(text: cleaned)
    }

    private func reportDrawn(_ r: CGRect) {
        uiState.hitRect = r
        uiState.onHitRectChange?()
    }

    /// One shape: a ring around the logo when closed, a card grown out of it when open.
    /// The logo never moves; the shape grows around it.
    private var island: some View {
        let shape = RoundedRectangle(cornerRadius: isExpanded ? 22 : 26, style: .continuous)
        return VStack(alignment: .leading, spacing: 10) {
            header
            if isExpanded { details.transition(reveal) }
        }
        .padding(.top, 5)
        .padding(.horizontal, isExpanded ? 12 : 5)
        .padding(.bottom, isExpanded ? 12 : 5)
        .frame(width: isExpanded ? 386 : 52, alignment: .top)
        .background(shape.fill(.ultraThickMaterial).shadow(color: .black.opacity(0.35), radius: 14, y: 6))
        .clipShape(shape)
        .overlay(shape.strokeBorder(.white.opacity(isWorking ? 0 : 0.14), lineWidth: 1))
        .overlay(LiveEdge(shape: shape, colors: liveColors, active: isWorking,
                          level: isVoiceLive ? CGFloat(min(1, agent.micLevel)) : 0, still: reduceMotion))
        .contentShape(shape)
    }

    private var header: some View {
        HStack(spacing: 8) {
            if isExpanded {
                statusSide.frame(maxWidth: .infinity, alignment: .leading).transition(reveal)
            }
            logoButton
            if isExpanded {
                controlsSide.frame(maxWidth: .infinity, alignment: .trailing).transition(reveal)
            }
        }
    }

    private var statusSide: some View {
        HStack(spacing: 7) {
            Circle().fill(statusColor).frame(width: 7, height: 7)
            Text(isWorking ? statusText : "Glider")
                .font(.system(size: 13, weight: .semibold))
                .lineLimit(1)
                .help(statusText)
                if isVoiceLive {
                HStack(spacing: 2.5) {
                    ForEach(0..<5, id: \.self) { i in
                        let threshold = Float(i) * 0.16 + 0.03
                        let active = agent.micLevel > threshold
                        let barHeight: CGFloat = active
                            ? CGFloat(6 + i * 2) + CGFloat(min(1, agent.micLevel)) * 4
                            : CGFloat(5 + (i % 2) * 2)
                        Capsule()
                            .fill(active ? Color.green : Color.secondary.opacity(0.28))
                            .frame(width: 3, height: 18)
                            .scaleEffect(x: 1, y: barHeight / 18, anchor: .center)
                            .animation(.smooth(duration: 0.08), value: agent.micLevel)
                    }
                }
                .padding(.leading, 2)
            }
        }
    }

    private var controlsSide: some View {
        HStack(spacing: 5) {
            iconButton(uiState.typingOpen ? "keyboard.fill" : "keyboard", help: "Type a command") {
                uiState.typingOpen.toggle()
            }
            iconButton("gearshape", help: "Settings") { uiState.settingsOpen = true }
            if isWorking {
                if !agent.dictating && agent.mode != .live && !agent.demoRunning
                    && (agent.phase == .listening || agent.phase == .paused) {
                    iconButton("mic.fill", help: "Listen for another command") {
                        agent.dictate()
                    }
                }
                Button(action: { agent.stop(reason: "") }) { Label("Stop", systemImage: "stop.fill") }
                    .buttonStyle(IslandPill(fill: Color(red: 0.78, green: 0.15, blue: 0.12)))
                    .help("Stop (or press Esc twice)")
            } else {
                Button(action: { agent.start() }) { Label("Start", systemImage: "mic.fill") }
                    .buttonStyle(IslandPill(fill: Color(red: 0.11, green: 0.42, blue: 0.85)))
                    .help("Start talking (\(agent.hotkeyConfig.displayString))")
            }
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 9) {
            if let p = agent.pending {
                confirm(p)
            } else if agent.dictating {
                HStack(alignment: .center, spacing: 8) {
                    Text(agent.said.isEmpty ? "Listening… just speak." : agent.said)
                        .font(.system(size: 12.5))
                        .foregroundStyle(agent.said.isEmpty ? Color.secondary : Color.primary.opacity(0.92))
                        .lineLimit(3)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Button("Finish") { agent.dictate() }
                        .buttonStyle(IslandPill(fill: Color(red: 0.11, green: 0.42, blue: 0.85)))
                        .help("Finish speaking and run now")
                }
            }
            if uiState.typingOpen {
                HStack(spacing: 6) {
                    TextField("Type a command or question…", text: $typedCommand)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12.5))
                        .focused($typedFieldFocused)
                        .onSubmit { submitTypedCommand() }
                        .onExitCommand { uiState.typingOpen = false }
                    Button("Run") { submitTypedCommand() }
                        .buttonStyle(IslandPill(fill: Color.accentBlue))
                        .disabled(typedCommand.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            if let mutedDevice = agent.inputMutedDevice { mutedMicRow(mutedDevice) }
            if !agent.permissions.allGood { permissionRow }

            if !agent.dictating && !agent.said.isEmpty {
                Text(agent.said)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.primary.opacity(0.9))
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            } else if !agent.isOn && !agent.demoRunning && !uiState.typingOpen {
                Text("Click orb or \(agent.hotkeyConfig.displayString) to talk · Esc twice to stop")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            // Compact 4-mode switcher + active AI provider / Private-mode pill
            if agent.pending == nil {
                HStack(spacing: 5) {
                    ForEach(ExecutionMode.allCases) { m in
                        let selected = agent.executionMode == m
                        Button(m.shortLabel) { agent.executionMode = m }
                            .buttonStyle(.plain)
                            .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                            .foregroundStyle(selected ? .white : .secondary)
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(
                                Capsule().fill(selected ? Color.accentBlue : Color.primary.opacity(0.08))
                            )
                            .help(m.summary)
                    }
                    Spacer(minLength: 4)
                    if !agent.privateModeBundleID.isEmpty {
                        Label(agent.privateModeAppName.isEmpty ? "Private" : agent.privateModeAppName, systemImage: "lock.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.orange)
                            .lineLimit(1)
                            .help("Private Mode: only capturing \(agent.privateModeAppName)")
                    } else {
                        Text(agent.activeProviderBadge)
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().strokeBorder(Color.secondary.opacity(0.3), lineWidth: 0.75))
                            .help("Active AI backend (change in Settings)")
                    }
                }
            }

            if !agent.listedControls.isEmpty {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 5) {
                        ForEach(Array(agent.listedControls.enumerated()), id: \.offset) { _, line in
                            Text(line).font(.system(size: 11.5, design: .monospaced)).lineLimit(1)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(height: min(CGFloat(agent.listedControls.count) * 20, 120))
            }

            if agent.pending == nil && (!agent.dictating || agent.visualStatus != nil) {
                SessionStrip()
            }
            if agent.pending == nil && (!agent.timeline.entries.isEmpty || agent.pausedCount > 0) {
                TimelinePanel()
            }
            if showActivityLog && !agent.activity.isEmpty && agent.pending == nil && agent.listedControls.isEmpty { activityList }
        }
        .padding(.horizontal, 2)
    }

    /// The logo. Click to start or stop; hover to open the card.
    private var logoButton: some View {
        Button(action: { agent.toggle() }) {
            ZStack {
                if let logo = Self.brandLogo {
                    Image(nsImage: logo)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFill()
                        .frame(width: 42, height: 42)
                        .clipShape(Circle())
                } else {
                    Circle()
                        .fill(Color.accentBlue.gradient)
                        .frame(width: 42, height: 42)
                        .overlay(
                            Image(systemName: "paperplane.fill")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.white)
                                .rotationEffect(.degrees(-20)))
                }
                if isWorking {
                    Circle()
                        .fill(statusColor)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().stroke(Color.black.opacity(0.65), lineWidth: 1.5))
                        .offset(x: 15, y: 15)
                        .transition(.scale(scale: 0.3).combined(with: .opacity))
                }
            }
            .frame(width: 42, height: 42)
            .animation(reduceMotion ? nil : .spring(response: 0.22, dampingFraction: 0.72), value: isWorking)
            .contentShape(Circle())
        }
        .buttonStyle(OrbPressStyle())
        .help(agent.isOn ? "Click to stop Glider (or Esc twice)" : "Click to start Glider (or ⌃⌥Space)")
    }

    private func confirm(_ p: Agent.Pending) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                TimelineView(.periodic(from: askedAt, by: 1)) { context in
                    let remaining = max(0, 30 - Int(context.date.timeIntervalSince(askedAt)))
                    Text("Confirm action · \(remaining)s").font(.system(size: 12, weight: .semibold))
                }
                Text(p.reason).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(
                    horizontal: false, vertical: true)
            }
            Spacer()
            Button("Cancel") { agent.answer(false) }.controlSize(.small).keyboardShortcut(.cancelAction)
            Button("Allow") {
                guard Date().timeIntervalSince(askedAt) >= 1 else { NSSound.beep(); return }
                agent.answer(true)
            }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.14)))
    }

    private func mutedMicRow(_ device: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "mic.slash.fill").foregroundStyle(.orange)
            Text("\(device) is muted on your Mac.")
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            Spacer()
            Button("Unmute") { agent.unmuteInput() }
                .buttonStyle(.borderedProminent)
                .tint(.orange)
                .controlSize(.small)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.orange.opacity(0.14)))
    }

    private var permissionRow: some View {
        HStack(spacing: 6) {
            Image(systemName: "lock.shield").foregroundStyle(.secondary)
            Text("Permissions").font(.system(size: 11.5)).foregroundStyle(.secondary)
            if !agent.permissions.screen {
                chip("Screen") {
                    ScreenCapturer.requestPermission()
                    Settings.open("Privacy_ScreenCapture")
                }
            }
            if !agent.permissions.control {
                chip("Accessibility") {
                    InputExecutor.requestPermission()
                    Settings.open("Privacy_Accessibility")
                }
            }
            if !agent.permissions.mic {
                chip("Microphone") {
                    Task {
                        _ = await VoiceIO.requestMic()
                        agent.refreshPermissions()
                    }
                }
            }
            Spacer()
            Button("Refresh") { agent.refreshPermissions() }.controlSize(.small).buttonStyle(.borderless)
        }
    }

    private var activityList: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(agent.activity.suffix(5).enumerated()), id: \.offset) { _, line in
                Text(line).font(.system(size: 10.5, design: .monospaced)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .padding(.top, 2)
    }

    private func chip(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(title, action: action).controlSize(.small).buttonStyle(.bordered)
    }

    private func iconButton(_ symbol: String, help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13)).frame(width: 24, height: 24)
        }
        .buttonStyle(.plain).foregroundStyle(.secondary).help(help)
    }

    private var statusText: String {
        switch agent.phase {
        case .idle: return agent.demoRunning ? "Demo" : "Ready"
        case .connecting: return "Connecting…"
        case .listening: return isVoiceLive ? "Listening" : "Ready"
        case .thinking: return "Thinking…"
        case .acting: return agent.demoRunning ? "Demo" : "Working…"
        case .paused: return "Paused"
        case .needsYou: return "Needs approval"
        case .failed(let why): return why
        }
    }

    private var statusColor: Color {
        switch agent.phase {
        case .idle: return .gray
        case .connecting, .thinking: return .yellow
        case .listening: return .green
        case .acting: return .accentBlue
        case .paused, .needsYou: return .orange
        case .failed: return .red
        }
    }
}

/// A glow that sweeps around the island's edge while Glider works. Speaking louder makes it brighter.
private struct LiveEdge<S: InsettableShape>: View {
    let shape: S
    let colors: [Color]
    let active: Bool
    let level: CGFloat
    let still: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !active || still)) { ctx in
            let turn = still ? 0 : (ctx.date.timeIntervalSinceReferenceDate * 150).truncatingRemainder(dividingBy: 360)
            let sweep = AngularGradient(colors: colors, center: .center, angle: .degrees(turn))
            ZStack {
                shape.stroke(sweep, lineWidth: 6 + level * 6).blur(radius: 9).opacity(0.5 + level * 0.4)
                shape.strokeBorder(sweep, lineWidth: 1.6 + level * 1.4)
            }
            .animation(.smooth(duration: 0.12), value: level)
        }
        .opacity(active ? 1 : 0)
        .allowsHitTesting(false)
    }
}

/// Four bars that follow the microphone level.
private struct MicBars: View {
    let level: CGFloat
    let still: Bool
    var body: some View {
        HStack(spacing: 2.5) {
            ForEach(0..<4, id: \.self) { i in
                let shape: [CGFloat] = [0.55, 1, 0.75, 0.45]
                let h = still ? 0.5 : max(0.22, min(1, level * 1.4) * shape[i])
                Capsule()
                    .fill(.primary)
                    .frame(width: 3, height: 16)
                    .scaleEffect(x: 1, y: h, anchor: .center)
            }
        }
        .frame(height: 16)
        .animation(.smooth(duration: 0.09), value: level)
        .accessibilityHidden(true)
    }
}

/// Three dots that ripple while Glider thinks or works.
private struct BusyDots: View {
    let still: Bool
    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: still)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: 3.5) {
                ForEach(0..<3, id: \.self) { i in
                    let wave = still ? 0.6 : 0.5 + 0.5 * sin(t * 6 - Double(i) * 0.9)
                    Circle()
                        .fill(.primary)
                        .frame(width: 5, height: 5)
                        .opacity(0.35 + 0.65 * wave)
                        .scaleEffect(0.75 + 0.3 * wave)
                }
            }
        }
        .frame(height: 16)
        .accessibilityHidden(true)
    }
}

/// A coloured pill that keeps its colour when the panel isn't focused.
private struct IslandPill: ButtonStyle {
    let fill: Color
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fixedSize()
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(fill.opacity(configuration.isPressed ? 0.75 : 1)))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }
}

private struct OrbPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1.0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SettingsView: View {
    @EnvironmentObject var agent: Agent
    @Environment(\.dismiss) private var dismiss
    var onOpenOnboarding: (() -> Void)? = nil
    @AppStorage("showActivityLog") private var showActivityLog = false
    @State private var provider: AIProvider = .openai
    @State private var key = ""
    @State private var hasKey = KeyStore.hasKey(for: .openai)
    @State private var customModel = ""
    @State private var customDetailModel = ""
    @State private var customBaseURL = ""
    @State private var pingStatus = ""
    @State private var pingOK: Bool?
    @State private var pinging = false
    @State private var executionMode: ExecutionMode = .drive
    @State private var speed: Agent.ActionSpeed = .fast
    @State private var speechLanguage: SpeechLanguage = .english
    @State private var wakeWordRequired = false
    @State private var continuousVoice = true
    @State private var autoFinish = true
    @State private var speakResults = false
    @State private var preferOfflineTTS = false
    @State private var hotkeyPresetIndex = 0
    @State private var isPushToTalk = false
    @State private var privateBundle = ""
    @State private var privateAppName = ""
    @State private var appNotesEnabled = true
    @State private var noteAppInput = ""
    @State private var noteTextInput = ""
    @State private var primeVision = true
    @State private var preferDetail = false
    @State private var confirmEveryAction = false
    @State private var sessionRecording = false
    @State private var rememberSession = false
    @State private var apple = false
    @State private var remember = false
    @State private var mode: Engine = .budget
    @State private var model = ""
    @State private var voice = ""
    @State private var showPrivacy = false
    @State private var showAdvanced = false

    private var speedDescription: String {
        switch speed {
        case .fast:
            return "Hands-free control, including sending messages without confirmation. Flags recognized payment, deletion and account actions for review."
        case .balanced:
            return "Acts right away on clicks and drafts; asks before sending messages, posting, or deleting."
        case .careful:
            return "Asks for your approval before clicks, shortcuts, and opening links."
        }
    }

    private func languageDescription(_ lang: SpeechLanguage) -> String {
        switch lang {
        case .english:
            return "Fast on-device English with real-time action streaming."
        case .russian:
            return "Fast on-device Russian with real-time action streaming."
        case .auto:
            return "Automatically understands English, Russian, Kazakh, Arabic, French, and mixed languages (uses OpenAI key)."
        }
    }

    private func modeLabel(_ m: Engine) -> String {
        switch m {
        case .local: return "Local only"
        case .budget: return "Smart"
        case .live: return "Live voice"
        }
    }

    private var runningRegularApps: [(bundle: String, name: String)] {
        let apps = NSWorkspace.shared.runningApplications.compactMap { app -> (String, String)? in
            guard app.activationPolicy == .regular,
                let b = app.bundleIdentifier, !b.isEmpty,
                b != Bundle.main.bundleIdentifier,
                let n = app.localizedName, !n.isEmpty
            else { return nil }
            return (b, n)
        }
        var seen = Set<String>()
        return apps.filter { seen.insert($0.0).inserted }.sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    if let url = Bundle.main.url(forResource: "GliderLogo", withExtension: "png"),
                        let logo = NSImage(contentsOf: url)
                    {
                        Image(nsImage: logo)
                            .resizable()
                            .interpolation(.high)
                            .scaledToFill()
                            .frame(width: 24, height: 24)
                            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    Text("Glider 1.0 Settings").font(.headline)
                    Spacer()
                    if let onOpenOnboarding {
                        Button("Setup Wizard") { onOpenOnboarding() }
                            .controlSize(.small)
                    }
                }

                // 1. Execution Mode (Drive / Background / Dry-run / Guide)
                VStack(alignment: .leading, spacing: 6) {
                    Text("Execution mode").font(.system(size: 12.5, weight: .semibold))
                    Picker("Execution mode", selection: $executionMode) {
                        ForEach(ExecutionMode.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text(executionMode.summary)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // 2. Speed & Confirmation
                VStack(alignment: .leading, spacing: 6) {
                    Text("Speed & confirmation").font(.system(size: 12.5, weight: .semibold))
                    Picker("Speed", selection: $speed) {
                        ForEach(Agent.ActionSpeed.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    Text(speedDescription)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider()

                // 3. Multi-Provider AI Brain (Any Model)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("AI Provider (optional — local basics are $0)").font(.system(size: 12.5, weight: .semibold))
                        Spacer()
                        if provider.isLocal {
                            Text("100% Local")
                                .font(.system(size: 10.5, weight: .semibold))
                                .foregroundStyle(.green)
                        }
                    }
                    Picker("Provider", selection: $provider) {
                        ForEach(AIProvider.allCases) { p in
                            Text(p.displayName).tag(p)
                        }
                    }
                    .labelsHidden()
                    .onChange(of: provider) { _, next in
                        key = ""
                        hasKey = KeyStore.hasKey(for: next)
                        pingStatus = ""
                        pingOK = nil
                    }

                    SecureField(
                        hasKey ? "Saved in Keychain (\(provider.shortName)). Paste to replace." : provider.keyPlaceholder,
                        text: $key)

                    HStack(spacing: 8) {
                        TextField("Model (default: \(provider.defaultModel))", text: $customModel)
                        Button(pinging ? "Testing…" : "Test") {
                            Task {
                                pinging = true
                                pingStatus = ""
                                let activeKey = key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                    ? (KeyStore.load(for: provider) ?? "")
                                    : key.trimmingCharacters(in: .whitespacesAndNewlines)
                                let cfg = RouterConfig(
                                    provider: provider, apiKey: activeKey,
                                    model: customModel, detailModel: customDetailModel, baseURL: customBaseURL)
                                let res = await Router.ping(config: cfg)
                                pingOK = res.ok
                                pingStatus = res.detail
                                pinging = false
                            }
                        }
                        .controlSize(.small)
                        .disabled(pinging || (provider.requiresAPIKey && key.isEmpty && !hasKey))
                    }

                    if provider == .ollama || provider == .lmstudio || provider == .custom {
                        TextField("Base URL (default: \(provider.defaultBaseURL))", text: $customBaseURL)
                            .font(.system(size: 11.5, design: .monospaced))
                    }

                    if !pingStatus.isEmpty {
                        Text(pingStatus)
                            .font(.system(size: 11))
                            .foregroundStyle(pingOK == true ? .green : .red)
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    Text(provider.privacySummary)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Divider()

                // 4. Voice, Hotkey & Spoken Replies
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Global shortcut").font(.system(size: 12.5, weight: .semibold))
                        Spacer()
                        Picker("Shortcut", selection: $hotkeyPresetIndex) {
                            ForEach(Array(HotkeyConfig.presets.enumerated()), id: \.offset) { idx, item in
                                Text(item.name).tag(idx)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 170)
                    }
                    Toggle("Push-to-talk (hold shortcut to speak, release to run)", isOn: $isPushToTalk)
                    Toggle("Speak answers out loud", isOn: $speakResults)
                    if speakResults {
                        Toggle("Use free offline macOS voice (no API key)", isOn: $preferOfflineTTS)
                            .padding(.leading, 16)
                    }
                    Toggle("Require “Hey Glider” wake word", isOn: $wakeWordRequired)
                }
                .font(.system(size: 12.5))

                Divider()

                // 5. Privacy & Per-App Notes
                DisclosureGroup("Privacy & Per-App Notes", isExpanded: $showPrivacy) {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Private single-app mode").font(.system(size: 12, weight: .semibold))
                            Picker("Private app", selection: $privateBundle) {
                                Text("Off (Whole display)").tag("")
                                ForEach(runningRegularApps, id: \.bundle) { app in
                                    Text(app.name).tag(app.bundle)
                                }
                            }
                            .labelsHidden()
                            .onChange(of: privateBundle) { _, bid in
                                privateAppName = runningRegularApps.first(where: { $0.bundle == bid })?.name ?? ""
                            }
                            Text("When locked to one app, Glider captures only that app's windows and refuses to switch elsewhere.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        Divider()

                        VStack(alignment: .leading, spacing: 6) {
                            Toggle("Send per-app notes when active", isOn: $appNotesEnabled)
                                .font(.system(size: 12, weight: .semibold))
                            Text("Custom style notes (e.g. Mail signature) are sent only when that app is frontmost and never bypass confirmations.")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)

                            HStack(spacing: 6) {
                                TextField("App (e.g. Mail)", text: $noteAppInput).frame(width: 110)
                                TextField("Note (e.g. Sign emails 'Best, Sam')", text: $noteTextInput)
                                Button("Add") {
                                    if agent.appNotes.addNote(noteTextInput, forApp: noteAppInput) {
                                        agent.saveAppNotes()
                                        noteTextInput = ""
                                    }
                                }
                                .controlSize(.small)
                                .disabled(noteAppInput.trimmingCharacters(in: .whitespaces).isEmpty || noteTextInput.trimmingCharacters(in: .whitespaces).isEmpty)
                            }

                            ForEach(agent.appNotes.entries.keys.sorted(), id: \.self) { appKey in
                                if let list = agent.appNotes.entries[appKey] {
                                    VStack(alignment: .leading, spacing: 3) {
                                        ForEach(Array(list.enumerated()), id: \.offset) { idx, note in
                                            HStack(alignment: .top, spacing: 6) {
                                                Text("\(appKey):").font(.system(size: 11, weight: .semibold))
                                                Text(note).font(.system(size: 11)).foregroundStyle(.secondary)
                                                Spacer()
                                                Button("×") {
                                                    agent.appNotes.removeNote(at: idx, forApp: appKey)
                                                    agent.saveAppNotes()
                                                }
                                                .buttonStyle(.plain)
                                                .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(.top, 8)
                }
                .font(.system(size: 12.5, weight: .medium))

                DisclosureGroup("Advanced", isExpanded: $showAdvanced) {
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Engine").font(.system(size: 12, weight: .medium))
                            Picker("Mode", selection: $mode) {
                                ForEach(Engine.allCases, id: \.self) { Text(modeLabel($0)).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Voice recognition language").font(.system(size: 12, weight: .medium))
                            Picker("Voice language", selection: $speechLanguage) {
                                ForEach(SpeechLanguage.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                            }
                            .pickerStyle(.segmented)
                            .labelsHidden()
                            Text(languageDescription(speechLanguage))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }

                        if mode == .live {
                            HStack {
                                TextField("Live model", text: $model)
                                Picker("Voice", selection: $voice) {
                                    ForEach(
                                        [
                                            "marin", "cedar", "alloy", "ash", "ballad", "coral", "echo", "sage",
                                            "shimmer", "verse",
                                        ], id: \.self
                                    ) { Text($0) }
                                }.frame(width: 150)
                            }
                        } else {
                            Toggle("Keep listening after each command", isOn: $continuousVoice)
                            Toggle("Finish automatically when you pause speaking", isOn: $autoFinish)
                            Toggle("Confirm every click", isOn: $confirmEveryAction)
                            Toggle("Prepare screen text while speaking", isOn: $primeVision)
                            if mode == .budget {
                                Toggle("Resume AI session after quitting", isOn: $rememberSession)
                                Text("Keep up to eight short requests and results in this Mac’s Keychain. Context expires after 30 minutes and is shared only with the matching AI configuration and app.")
                                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                if agent.aiSession.count > 0 || agent.sessionStorageError {
                                    Button("Forget AI session") { agent.resetSession() }
                                }
                                if agent.sessionStorageError {
                                    Text("Keychain update failed. Unlock your Keychain and retry.").foregroundStyle(.orange)
                                }
                                Text("Try “play chess here” or “visual task” followed by a goal in Drive. These tasks use the detail model and ask before sending window images.")
                                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                Toggle("Start ordinary screenshot requests with high-detail model (\(provider.defaultDetailModel))", isOn: $preferDetail)
                                TextField("Detail model override (optional)", text: $customDetailModel)
                                    .font(.system(size: 11.5))
                            }
                            Toggle("Use Apple on-device model for unmatched controls", isOn: $apple)
                            HStack {
                                Toggle("Remember control mappings", isOn: $remember)
                                Spacer()
                                Button("Forget") { agent.workflows.clear() }.controlSize(.small)
                            }
                        }

                        Toggle("Show activity log on hover", isOn: $showActivityLog)
                        Toggle("Record local voice & session logs", isOn: $sessionRecording)
                        Text("Off by default. When enabled, saves audio and command logs privately on this Mac for debugging.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)

                        HStack {
                            Button("Play pointer demo") {
                                dismiss()
                                agent.runDemo()
                            }
                            .controlSize(.small)
                            .disabled(agent.isOn || agent.demoRunning)
                            if !agent.recordingPath.isEmpty {
                                Button("Open session logs") {
                                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: agent.recordingPath)])
                                }
                                .controlSize(.small)
                            }
                            Spacer()
                        }
                    }
                    .padding(.top, 8)
                }
                .font(.system(size: 12.5, weight: .medium))

                Divider()

                HStack(spacing: 12) {
                    Text("Open Source · MIT")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Feedback") {
                        if let url = URL(string: "https://abdumannon-m.github.io/glider/feedback.html") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 11.5))
                    Button("GitHub") {
                        if let url = URL(string: "https://github.com/abdumannon-m/glider") {
                            NSWorkspace.shared.open(url)
                        }
                    }
                    .buttonStyle(.link)
                    .font(.system(size: 11.5))
                }

                HStack {
                    if hasKey {
                        Button("Remove \(provider.shortName) key", role: .destructive) {
                            KeyStore.delete(for: provider)
                            agent.resetSession()
                            hasKey = false
                        }
                    }
                    Spacer()
                    Button("Cancel") { dismiss() }
                    Button("Save") {
                        if !key.isEmpty {
                            hasKey = KeyStore.save(key.trimmingCharacters(in: .whitespacesAndNewlines), for: provider)
                        }
                        let changedAI = agent.aiProvider != provider || agent.mode != mode || !key.isEmpty
                            || agent.customModel != customModel || agent.customDetailModel != customDetailModel
                            || agent.customBaseURL != customBaseURL
                        if agent.isOn { agent.stop(clearSession: changedAI) }
                        else if changedAI { agent.resetSession() }
                        if rememberSession != agent.rememberSession { agent.rememberSession = rememberSession }
                        agent.aiProvider = provider
                        agent.customModel = customModel.trimmingCharacters(in: .whitespacesAndNewlines)
                        agent.customDetailModel = customDetailModel.trimmingCharacters(in: .whitespacesAndNewlines)
                        agent.customBaseURL = customBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
                        agent.executionMode = executionMode
                        agent.actionSpeed = speed
                        agent.speechLanguage = speechLanguage
                        agent.wakeWordRequired = wakeWordRequired
                        agent.continuousVoice = continuousVoice
                        agent.autoFinish = autoFinish
                        agent.speakResults = speakResults
                        agent.preferOfflineTTS = preferOfflineTTS
                        agent.primeVision = primeVision
                        agent.preferDetail = preferDetail
                        agent.confirmEveryAction = confirmEveryAction
                        agent.sessionRecordingEnabled = sessionRecording
                        agent.privateModeBundleID = privateBundle
                        agent.privateModeAppName = privateAppName
                        agent.appNotesEnabled = appNotesEnabled
                        var chosenHotkey = HotkeyConfig.presets[min(hotkeyPresetIndex, HotkeyConfig.presets.count - 1)].config
                        chosenHotkey.isPushToTalk = isPushToTalk
                        agent.hotkeyConfig = chosenHotkey
                        UserDefaults.standard.set(speechLanguage.rawValue, forKey: "speechLanguage")
                        for (name, value) in [
                            ("continuousVoice", continuousVoice),
                            ("autoFinish", autoFinish),
                            ("primeVision", primeVision),
                            ("preferDetail", preferDetail),
                            ("speakResults", speakResults),
                            ("confirmEveryAction", confirmEveryAction),
                            ("wakeWordRequired", wakeWordRequired),
                            ("sessionRecordingEnabled", sessionRecording),
                        ] {
                            UserDefaults.standard.set(value, forKey: name)
                        }
                        if sessionRecording && !agent.recording {
                            agent.startRecording()
                        } else if !sessionRecording && agent.recording {
                            agent.stopRecording()
                        }
                        agent.useAppleModel = apple
                        agent.rememberWorkflows = remember
                        UserDefaults.standard.set(apple, forKey: "useAppleModel")
                        UserDefaults.standard.set(remember, forKey: "rememberWorkflows")
                        if !remember { agent.workflows.clear() }
                        agent.mode = mode
                        agent.model = model.isEmpty ? Realtime.defaultModel : model
                        agent.voice = voice
                        UserDefaults.standard.set(agent.model, forKey: "model")
                        UserDefaults.standard.set(agent.voice, forKey: "voice")
                        if case .failed = agent.phase { agent.phase = .idle }
                        dismiss()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(18)
        }
        .frame(width: 470)
        .frame(maxHeight: 590)
        .onAppear {
            provider = agent.aiProvider
            hasKey = KeyStore.hasKey(for: provider)
            customModel = agent.customModel
            customDetailModel = agent.customDetailModel
            customBaseURL = agent.customBaseURL
            executionMode = agent.executionMode
            speed = agent.actionSpeed
            speechLanguage = agent.speechLanguage
            wakeWordRequired = agent.wakeWordRequired
            model = agent.model
            voice = agent.voice
            continuousVoice = agent.continuousVoice
            autoFinish = agent.autoFinish
            speakResults = agent.speakResults
            preferOfflineTTS = agent.preferOfflineTTS
            primeVision = agent.primeVision
            preferDetail = agent.preferDetail
            confirmEveryAction = agent.confirmEveryAction
            sessionRecording = agent.sessionRecordingEnabled
            rememberSession = agent.rememberSession
            privateBundle = agent.privateModeBundleID
            privateAppName = agent.privateModeAppName
            appNotesEnabled = agent.appNotesEnabled
            isPushToTalk = agent.hotkeyConfig.isPushToTalk
            if let match = HotkeyConfig.presets.firstIndex(where: {
                $0.config.keyCode == agent.hotkeyConfig.keyCode && $0.config.modifiers == agent.hotkeyConfig.modifiers
            }) {
                hotkeyPresetIndex = match
            }
            apple = agent.useAppleModel
            remember = agent.rememberWorkflows
            mode = agent.mode
        }
    }
}

enum Settings {
    static func open(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}

extension Color {
    static let accentBlue = Color(red: 0.24, green: 0.56, blue: 1.0)
}

extension ShapeStyle where Self == Color {
    static var accentBlue: Color { Color.accentBlue }
}
