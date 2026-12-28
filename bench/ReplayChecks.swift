import AppKit
import GliderCore
@main struct Checks {
    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        Task { @MainActor in
            do { try await run(); exit(0) } catch { fputs(error.localizedDescription+"\n",stderr); exit(1) }
        }
        app.run()
    }
    @MainActor static func run() async throws {
        Focus.setup(["Dark appearance","Show pages","Bookmarks","Wi-Fi","Wrap text","Name","Project"])
        let f = Focus()!
        let agent = Agent(fixturePID:f.pid)
        agent.start()
        defer { agent.stop() }
        func send(_ s:String,answers:[Bool]=[]) async throws {
            agent.send(text:s)
            var decisions = answers
            let start = ProcessInfo.processInfo.systemUptime
            while agent.phase != .listening {
                if agent.pending != nil {
                    precondition(!decisions.isEmpty)
                    agent.answer(decisions.removeFirst())
                }
                try Task.checkCancellation()
                precondition(ProcessInfo.processInfo.systemUptime-start < 3)
                await Task.yield()
            }
            precondition(decisions.isEmpty && agent.lastCost == "$0 API")
        }
        let nodes = f.app.children
        agent.prepare("Switch on Dark appearance")
        try await Task.sleep(for:.milliseconds(20))
        precondition(!nodes[0].checked && agent.pending == nil)
        print("PASS partial command cannot act")
        try await send("List controls")
        let original = agent.listing!.controls[0]
        nodes[3].unsupported = true
        try await send("Turn on Wi-Fi")
        precondition(nodes[3].writes == 0 && !nodes[3].checked && agent.completed == 0)
        print("PASS unsupported read-only switch stops before a fallback write")
        nodes[3].writableSwitch = true
        try await send("Turn on Wi-Fi")
        precondition(nodes[3].writes == 1 && nodes[3].checked && nodes[3].pressCount == 0 && agent.completed == 1)
        precondition(agent.timeline.entries.contains { $0.label == "Set switch directly" })
        print("PASS unsupported press recovers through one verified direct value write")
        nodes[3].unsupported = false
        nodes[3].writableSwitch = false
        nodes[3].onPress = { nodes[4].frame.origin.x += 5 }
        try await send("Disable Wi-Fi then enable Wrap text")
        precondition(!nodes[3].checked && nodes[4].checked && agent.completed == 2)
        precondition(agent.timeline.entries.contains { $0.label == "Relocate switch" })
        print("PASS moved switch recovered by same-node identity during a chain")
        nodes[3].onPress = nil
        try await send("Disable Wrap text")
        nodes[3].onPress = { f.app.children[4] = Node("Wrap text", .toggle, 4) }
        try await send("Enable Wi-Fi then enable Wrap text")
        precondition(agent.completed == 1 && !f.app.children[4].checked)
        print("PASS lookalike during a chain stops before a second dispatch")
        nodes[3].onPress = nil
        f.app.children[4] = nodes[4]
        try await send("Disable Wi-Fi")
        nodes[0].checked = true
        try await send("Disable Dark appearance")
        precondition(!nodes[0].checked && agent.completed == 1)
        print("PASS stale switch recovered before dispatch")
        try await send("Fill fields Name = Vera | Project = April",answers:[true,true])
        precondition(nodes[7].text == "Vera" && nodes[8].text == "April" && agent.completed == 2)
        try await send("Fill fields Name = Max | Project = June",answers:[false])
        precondition(nodes[7].text == "Vera" && nodes[8].text == "April")
        print("PASS two-field form and declined first change")
        try await send("Fill fields Name = Max | Project = June",answers:[true,false])
        precondition(nodes[7].text == "Max" && nodes[8].text == "April" && agent.completed == 1)
        print("PASS partial completion reported on second decline")
        let q = [Request("Enable night mode")!]
        let mapping = agent.workflows
        agent.rememberWorkflows = true
        mapping.record(f.bundle,q,[original])
        try await send("Enable night mode",answers:[false])
        precondition(!nodes[0].checked)
        try await send("Enable night mode",answers:[true])
        precondition(nodes[0].checked)
        let idx = try await agent.windowIndex.read(f,force:true)
        let options = [Planner.ranked(q[0],in:idx.items)]
        precondition(mapping.lookup("other",q,idx.items,options) == nil)
        mapping.clear()
        precondition(mapping.lookup(f.bundle,q,idx.items,options) == nil)
        print("PASS remembered suggestion still needs review, stays app-scoped and can be erased")
        try await send("List controls")
        f.app.children[1] = Node("Show pages",.toggle,1)
        try await send("Click control 2")
        precondition(!f.app.children[1].checked && agent.times.offsets[.dispatch] == nil)
        print("PASS lookalike replacement cannot use stale number")

        // 0.5 checks: prepared reuse, mid-sentence self-correction, stale target/window invalidation, new phrasings.
        try await send("Disable Dark appearance")
        precondition(!nodes[0].checked, "reset Dark appearance failed")
        agent.prepare("Switch on Dark appearance")
        try await Task.sleep(for:.milliseconds(100))
        precondition(!nodes[0].checked && agent.pending == nil && agent.preview != nil, "preparation should populate preview without acting")
        try await send("Switch on Dark appearance")
        precondition(nodes[0].checked && agent.completed == 1 && agent.usedPreparation, "matching prepared command should reuse preparation")
        print("PASS prepared command reuses local evidence without acting early")

        // Mid-sentence self-correction: prepared for Dark appearance off, actually submitted Bookmarks on.
        precondition(!nodes[2].checked, "Bookmarks should start off")
        agent.prepare("Disable Dark appearance")
        try await Task.sleep(for:.milliseconds(100))
        precondition(agent.preview != nil, "preview expected before self-correction")
        try await send("Check the box for Bookmarks")
        precondition(nodes[0].checked && nodes[2].checked && agent.completed == 1 && !agent.usedPreparation, "self-correction must discard stale preparation")
        print("PASS mid-sentence self-correction discards stale preparation")

        // Target changes externally between preparation and submit.
        precondition(!nodes[3].checked, "Wi-Fi should start off")
        agent.prepare("Set Wi-Fi to on")
        try await Task.sleep(for:.milliseconds(100))
        precondition(agent.preview != nil, "preview expected before external change")
        nodes[3].checked = true
        try await send("Set Wi-Fi to on")
        precondition(nodes[3].checked && !agent.usedPreparation && agent.times.offsets[.dispatch] == nil, "external target change must invalidate preparation")
        print("PASS external target change invalidates preparation before dispatch")

        // Window swaps between preparation and submit.
        precondition(!nodes[4].checked, "Wrap text should start off")
        agent.prepare("Set the Wrap text to on")
        try await Task.sleep(for:.milliseconds(100))
        precondition(agent.preview != nil, "preview expected before window swap")
        Focus.setup(["Dark appearance","Show pages","Bookmarks","Wi-Fi","Wrap text","Name","Project"])
        let freshNodes = Focus.root!.children
        try await send("Set the Wrap text to on")
        precondition(!nodes[4].checked && freshNodes[4].checked && !agent.usedPreparation, "window swap must invalidate preparation")
        print("PASS window change invalidates preparation and acts on current window")

        // New 0.5 phrasings and chains.
        try await send("Uncheck the checkbox for Wrap text")
        precondition(!freshNodes[4].checked && agent.completed == 1, "uncheck checkbox phrasing failed")
        try await send("Check the box for Dark appearance then set Show pages to on")
        precondition(freshNodes[0].checked && freshNodes[1].checked && agent.completed == 2, "0.5 chain failed")
        print("PASS 0.5 checkbox/set phrasings and chains verified")

        try await send("Turn on Bookmarks no Wrap text")
        precondition(!freshNodes[2].checked && freshNodes[4].checked && agent.completed == 1)
        try await send("Turn off Wrap text no Duplicate")
        precondition(freshNodes[4].checked && agent.times.offsets[.dispatch] == nil)
        print("PASS corrected switch action only when uniquely identified")

        // Listing controls clears any prior file search results.
        agent.fileResults = FileResults(focus: Focus()!, matches: [])
        try await send("List controls")
        precondition(agent.fileResults == nil, "listing controls must clear fileResults")
        print("PASS listing controls clears prior file results")

        func eventually(_ condition: () -> Bool) async throws {
            let start = ProcessInfo.processInfo.systemUptime
            while !condition() {
                precondition(ProcessInfo.processInfo.systemUptime - start < 4, "agent did not settle")
                try await Task.sleep(for: .milliseconds(5))
            }
        }

        agent.send(text: "Fill fields Name = Wrong | Project = Stale")
        try await eventually { agent.pending != nil }
        let previous = freshNodes[7].text
        try await send("Actually, turn on Bookmarks")
        precondition(agent.pending == nil && freshNodes[2].checked && freshNodes[7].text == previous)
        print("PASS correction revokes an outstanding approval and runs the replacement")

        agent.send(text: "Wait for Missing to appear then turn off Bookmarks")
        try await eventually { agent.queuedCount == 1 && agent.said.contains("Waiting") }
        try await send("Actually, turn off Wrap text")
        precondition(agent.queuedCount == 0 && freshNodes[2].checked && !freshNodes[4].checked)
        print("PASS correction cancels an in-flight wait and drops obsolete queued work")

        agent.send(text: "Wait for Bookmarks to appear then turn on Wrap text")
        agent.send(text: "Pause task")
        precondition(agent.queuedCount == 0 && agent.said.contains("Paused"))
        try await send("Resume task")
        precondition(freshNodes[4].checked && agent.queuedCount == 0)
        print("PASS resuming a pre-dispatch task rechecks the control before its next step")

        agent.send(text: "Wait for Missing to appear then turn off Bookmarks")
        try await eventually { agent.said.contains("Waiting") }
        agent.send(text: "Pause task")
        Focus.setup(["Dark appearance","Show pages","Bookmarks","Wi-Fi","Wrap text","Name","Project"])
        agent.send(text: "Resume task")
        precondition(agent.said.contains("window changed") && agent.queuedCount == 0)
        print("PASS a paused task cannot resume in a replacement window")

        let tree = Focus.root!.children
        agent.timeline.clearFinished()
        agent.send(text: "Wait for Missing to appear then turn on Show pages")
        try await eventually { agent.said.contains("Waiting") }
        precondition(agent.handleCorrection("actually", event: .partial, at: ProcessInfo.processInfo.systemUptime))
        precondition(agent.queuedCount == 0 && agent.phase == .listening)
        precondition(agent.timeline.entries.contains { $0.label == "Wait for control" && $0.outcome == .interrupted })
        precondition(agent.handleCorrection("actually turn on Wi-Fi", event: .partial, at: ProcessInfo.processInfo.systemUptime))
        precondition(!tree[3].checked)
        precondition(agent.handleCorrection("actually turn on Wi-Fi", event: .final, at: ProcessInfo.processInfo.systemUptime))
        try await eventually { agent.phase == .listening }
        precondition(tree[3].checked && tree[3].pressCount == 1 && !tree[1].checked)
        print("PASS partial correction invalidates the old queue before its replacement is final")

        agent.timeline.clearFinished()
        agent.send(text: "Wait for Show pages to appear then turn on Show pages")
        agent.send(text: "Interrupt with wait for Bookmarks to appear then turn on Bookmarks")
        precondition(agent.pausedCount == 1)
        agent.send(text: "Interrupt with turn on Wrap text")
        precondition(agent.pausedCount == 2)
        try await eventually { agent.phase == .listening && agent.pausedCount == 0 }
        precondition(tree[1].checked && tree[2].checked && tree[4].checked)
        let actions = agent.timeline.entries.filter { $0.outcome == .verified }.map(\.label)
        precondition(actions == ["Set switch", "Wait for control", "Set switch", "Wait for control", "Set switch"])
        precondition(agent.timeline.entries.allSatisfy { $0.ended != nil && $0.milliseconds(at: 0) >= 0 })
        print("PASS two interruptions unwind in order with queues and individual action timings intact")

        agent.send(text: "Wait for Missing to appear then turn off Bookmarks")
        agent.send(text: "Interrupt with wait for Missing to appear then turn off Wrap text")
        agent.send(text: "Interrupt with wait for Missing to appear")
        precondition(agent.pausedCount == 2)
        agent.send(text: "Drop previous task")
        agent.send(text: "Scratch that")
        precondition(agent.pausedCount == 0 && agent.queuedCount == 1)
        try await send("Actually, turn off Bookmarks")
        precondition(!tree[2].checked && tree[4].checked)
        print("PASS dropping an interrupted task discards only its own queued actions")

        agent.send(text: "Wait for Missing to appear")
        agent.send(text: "Interrupt with wait for Missing to appear")
        agent.send(text: "Interrupt with wait for Missing to appear")
        precondition(agent.pausedCount == 2)
        agent.send(text: "Stop")
        precondition(agent.pausedCount == 0 && agent.timeline.entries.allSatisfy { $0.ended != nil })
        agent.start(listen: false)
        print("PASS Stop clears all interruption levels and settles outstanding timeline rows")

        agent.send(text: "Wait for Missing to appear")
        for _ in 0..<8 { agent.send(text: "Interrupt with wait for Missing to appear") }
        precondition(agent.pausedCount == 8)
        agent.send(text: "Interrupt with turn on Bookmarks")
        precondition(agent.pausedCount == 8 && agent.said.contains("Eight tasks"))
        agent.stop()
        agent.start(listen: false)
        precondition(!tree[2].checked)
        print("PASS the depth limit preserves paused work without dispatching a ninth interruption")

        agent.timeline.clearFinished()
        try await send("Wait for Missing to appear actually turn on Bookmarks")
        precondition(tree[2].checked && !agent.timeline.entries.contains { $0.label == "Wait for control" })
        try await send("Turn off Bookmarks")
        print("PASS inline typed correction runs only its final destination")

        let switchNode = Focus.root!.children[0]
        switchNode.ignorePress = true
        switchNode.reportTimeout = true
        agent.send(text: "Turn on Dark appearance")
        try await eventually { switchNode.pressCount == 1 }
        switchNode.checked = true  // the other process completed after its AX reply timed out
        try await eventually { agent.phase == .listening }
        precondition(switchNode.pressCount == 1 && agent.completed == 1 && agent.said.contains("Verified"))
        print("PASS late success after an Accessibility timeout is recovered without another press")

        switchNode.reportTimeout = false
        try await send("Turn off Dark appearance then turn on Bookmarks")
        precondition(switchNode.pressCount == 2 && switchNode.checked && agent.completed == 0)
        precondition(!Focus.root!.children[2].checked && agent.said.contains("verify"))
        print("PASS ignored press is unverified and prevents the next action")

        agent.send(text: "Turn off Dark appearance")
        try await eventually { switchNode.pressCount == 3 }
        agent.send(text: "Pause task")
        agent.send(text: "Resume task")
        try await Task.sleep(for: .milliseconds(50))
        precondition(switchNode.pressCount == 3 && agent.said == "No task is paused.")
        print("PASS an already dispatched action cannot be replayed by pause and resume")

        agent.send(text: "Wait for Bookmarks to appear then turn on Bookmarks")
        try await eventually { agent.said.contains("Waiting") }
        agent.send(text: "Stop")
        try await Task.sleep(for: .milliseconds(100))
        precondition(!agent.isOn && agent.queuedCount == 0 && !Focus.root!.children[2].checked)
        print("PASS Stop cancels the wait and prevents late follow-up input")
    }
}
