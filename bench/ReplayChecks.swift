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
    }
}
