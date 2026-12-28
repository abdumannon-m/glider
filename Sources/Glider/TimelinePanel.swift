import SwiftUI
import GliderCore

struct TimelinePanel: View {
    @EnvironmentObject private var agent: Agent
    @AppStorage("timelineExpanded") private var expanded = true
    private var entries: [ExecutionTimeline.Entry] { agent.timeline.entries }

    private var rows: some View {
        VStack(spacing: 0) {
            ForEach(entries.reversed()) { row in TimelineRow(row: row) }
        }
        .padding(.horizontal, 8)
    }

    var body: some View {
        VStack(spacing: 7) {
            HStack(spacing: 7) {
                Button {
                    expanded.toggle()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: expanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9, weight: .bold))
                        Text("Timeline").font(.system(size: 12, weight: .semibold))
                        Text("\(entries.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityHint(expanded ? "Hide action times" : "Show action times")
                Spacer()
                if agent.pausedCount > 0 {
                    Button {
                        agent.send(text: "resume task")
                    } label: {
                        Label("\(agent.pausedCount) paused", systemImage: "play.fill")
                            .font(.system(size: 11, weight: .medium))
                    }
                    .buttonStyle(.plain).foregroundStyle(Color.accentColor)
                    .disabled(agent.phase != .listening && agent.phase != .paused)
                    .help("Resume the most recently paused task in its original window")
                }
                Button("Clear") { agent.timeline.clearFinished() }
                    .font(.system(size: 11)).buttonStyle(.plain).foregroundStyle(Color.accentColor)
                    .disabled(!entries.contains { $0.ended != nil })
                    .help("Clear finished entries")
            }
            if expanded && !entries.isEmpty {
                Group {
                    if entries.count > 5 {
                        ScrollView { rows }
                    } else {
                        rows
                    }
                }
                .frame(height: CGFloat(min(5, entries.count)) * 28)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 10))
                .help("Newest first. Times include waiting and any nested actions.")
            }
        }
        .padding(.top, 2)
    }
}

private struct TimelineRow: View {
    let row: ExecutionTimeline.Entry

    private var style: (String, Color, String) {
        switch row.outcome {
        case .running: return ("clock", .blue, "Running")
        case .verified: return ("checkmark.circle.fill", .green, "Verified")
        case .finished: return ("circle.fill", .secondary, "Finished")
        case .interrupted: return ("arrow.triangle.branch", .orange, "Interrupted")
        case .cancelled: return ("stop.circle", .secondary, "Stopped")
        case .failed: return ("exclamationmark.circle.fill", .red, "Failed")
        }
    }

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: style.0).foregroundStyle(style.1)
                .font(.system(size: row.outcome == .finished ? 6 : 12, weight: .medium))
                .frame(width: 14)
            Text(row.label).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
            Spacer(minLength: 4)
            Text(style.2).font(.system(size: 10)).foregroundStyle(.secondary)
            if row.ended == nil {
                TimelineView(.periodic(from: .now, by: 0.1)) { _ in elapsed }
            } else {
                elapsed
            }
        }
        .frame(height: 28)
        .accessibilityElement(children: .combine)
    }

    private var elapsed: some View {
        let ms = row.milliseconds(at: ProcessInfo.processInfo.systemUptime)
        let value = ms < 1 ? "<1 ms" : ms < 1000 ? String(format: "%.0f ms", ms) : String(format: "%.2f s", ms / 1000)
        return Text(value).font(.system(size: 11, weight: .medium, design: .monospaced))
            .frame(minWidth: 61, alignment: .trailing)
    }
}

/// Compact status for the expanded island. No prompt text is displayed here.
struct SessionStrip: View {
    @EnvironmentObject private var agent: Agent

    var body: some View {
        let count = agent.aiSession.count
        if let status = agent.visualStatus {
            HStack(spacing: 6) {
                Image(systemName: "viewfinder").foregroundStyle(Color.accentColor)
                Text(status.label).lineLimit(1)
                Spacer(minLength: 0)
                Text("\(status.accepted) actions · \(status.requests)/\(VisualProgress.requestLimit)")
                    .foregroundStyle(.secondary).monospacedDigit()
                Button { agent.send(text: "pause task") } label: {
                    Image(systemName: "pause.circle.fill").font(.system(size: 15))
                }.buttonStyle(.plain).help("Pause visual task. Unconfirmed input cannot be resumed.")
            }
            .font(.system(size: 11, weight: .medium))
            .help(status.cost.map { String(format: "Estimated visual task cost $%.5f", $0) } ?? "API cost unknown")
        } else if count > 0 || agent.visualState != nil || agent.recoveryLabel != nil || !agent.lastCost.isEmpty {
            HStack(spacing: 8) {
                if let label = agent.recoveryLabel {
                    Label(label, systemImage: "arrow.triangle.2.circlepath")
                        .foregroundStyle(.orange).help("Trying a recovery step")
                } else if let state = agent.visualState {
                    Label(state.rawValue, systemImage: "viewfinder").foregroundStyle(Color.accentColor)
                } else if !agent.lastCost.isEmpty {
                    Text(agent.lastCost).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if count > 0 {
                    Label("\(count) \(count == 1 ? "turn" : "turns")", systemImage: agent.rememberSession ? "lock" : "bubble.left.and.bubble.right")
                        .foregroundStyle(.secondary)
                        .help("Recent AI context for this app and model")
                    Button("New session") { agent.resetSession() }
                        .buttonStyle(.plain).foregroundStyle(Color.accentColor)
                        .disabled(agent.phase == .thinking || agent.phase == .acting)
                        .help("Forget AI context, including the saved copy")
                }
            }
            .font(.system(size: 11, weight: .medium)).monospacedDigit().lineLimit(1)
            .task(id: count) {
                while agent.aiSession.count > 0 {
                    do { try await Task.sleep(for: .seconds(30)) } catch { return }
                    agent.expireSession()
                }
            }
        }
    }
}
