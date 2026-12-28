import AppKit
import GliderCore

extension Agent {
    // Return nil only for a single unresolved request eligible for the visual route.
    func resolve(
        _ steps: [PlanStep], focus: Focus, token: UInt64, index: ControlIndex, allowModel: Bool,
        allowCloudModel: Bool = true, prepared: Preparation? = nil
    ) async throws -> String? {
        guard index.complete, !steps.isEmpty else { return nil }
        let requests = steps.compactMap(\.query)
        guard requests.count == steps.count else { return nil }
        let items = index.items
        var lists = [[Int]]()
        var suggested = Set<Int>()
        for (i, req) in requests.enumerated() {
            let matches = prepared?.matches ?? req.matches(items)
            if matches.count > 1 { return "Several controls match. Specify which one." }
            if matches.count == 1 {
                lists.append(matches)
                continue
            }
            if case .edit = steps[i] { return "Couldn’t match the field. Nothing changed." }
            guard allowModel, !req.query.contains(where: \.isNumber) else { return nil }
            let choices = prepared?.ranked ?? Planner.ranked(req, in: items)
            guard !choices.isEmpty else { return nil }
            lists.append(choices)
            suggested.insert(i)
        }
        var ids = lists.map { $0[0] }
        if !suggested.isEmpty {
            var selected = rememberWorkflows ? workflows.lookup(focus.bundle, requests, items, lists) : nil
            if selected != nil { recorder.recordRoute("workflow_memory") }
            let decision = Decision(requests, items: items, lists: lists)
            if selected == nil, useAppleModel {
                recorder.recordRoute("apple_model")
                selected = try? await decision.local()
                try check(token)
                times.mark(.reply)
            }
            if selected == nil, allowCloudModel, mode == .budget, let cfg = activeRouterConfig() {
                recorder.recordRoute("selector", detail: "\(cfg.provider.rawValue):\(cfg.effectiveModel)")
                let reply = try await decision.cloud(cfg)
                try check(token)
                bill(reply.dollars)
                times.mark(.reply)
                selected = decision.parse(reply.text)
            }
            guard let selected,
                let checked = Planner.choices(
                    String(decoding: try JSONEncoder().encode(selected), as: UTF8.self), lists: lists,
                    items: items)
            else { return nil }
            ids = checked
        }
        let controls = ids.map { index.controls[$0] }
        var originalFields = [Int: String]()
        for (i, c) in controls.enumerated() {
            guard !controls.prefix(i).contains(where: { CFEqual(c.node, $0.node) }) else {
                return "Conflicting steps. Nothing changed."
            }
            if steps.count > 1 {
                guard c.valid(in: focus), c.operation(requests[i].verb) != .physical else {
                    return "A step is unavailable. Nothing changed."
                }
                if c.item.role == .toggle, c.item.state == nil {
                    return "Unknown switch state. Nothing changed."
                }
                if case .edit(let label, _) = steps[i] {
                    guard c.item.label.caseInsensitiveCompare(label) == .orderedSame,
                        let original = c.editableText(in: focus)
                    else { return "Field unavailable. Nothing changed." }
                    originalFields[i] = original
                }
            }
        }
        var message = ""
        for i in steps.indices {
            try check(token)
            var c = controls[i]
            guard focus.valid() else { throw CancellationError() }
            if i > 0 || !suggested.isEmpty {
                let current = try await windowIndex.read(focus, force: true)
                try check(token)
                let matches = current.controls.filter {
                    $0.item.role == c.item.role
                        && Request.normalize($0.item.label) == Request.normalize(c.item.label)
                }
                guard current.complete, matches.count == 1, let match = matches.first, match.id == c.id,
                      CFEqual(match.node, c.node), CFEqual(match.labelNode, c.labelNode),
                      match.item.label == c.item.label, match.item.state == c.item.state, match.valid(in: focus)
                else { return "Stopped after \(i) steps. The next target changed." }
                if match.item.rect != c.item.rect {
                    guard case .control = steps[i], match.item.role == .toggle,
                          match.operation(requests[i].verb) == .press else {
                        return "Stopped after \(i) steps. The next target moved."
                    }
                    c = try await recover("Relocate switch", token: token) { match }
                }
            }
            let count = completed
            switch steps[i] {
            case .edit(let name, let value):
                if let original = originalFields[i], c.editableText(in: focus) != original {
                    return "Stopped after \(i) steps. Field contents changed."
                }
                message = try await windowAction(.replace(label: name, value: value), focus, token)
            case .control:
                if suggested.isEmpty { recorder.recordRoute("native_ax") }
                message = try await native(c, requests[i], focus, token, suggested: suggested.contains(i))
            }
            if completed == count { return i == 0 ? message : "Completed \(i) steps. \(message)" }
        }
        if rememberWorkflows && !suggested.isEmpty && steps.allSatisfy({ $0.kind != "edit" }) {
            workflows.record(focus.bundle, requests, controls)
        }
        return steps.count == 1 ? message : "Verified \(steps.count) steps."
    }
}
