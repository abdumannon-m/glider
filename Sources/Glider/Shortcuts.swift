import AppKit
import GliderCore

extension Agent {
    func shortcut(_ action: Shortcut, _ focus: Focus?, _ token: UInt64) async throws -> String {
        try await timed("Run shortcut", token) {
            try await performShortcut(action, focus, token)
        }
    }

    private func performShortcut(_ action: Shortcut, _ focus: Focus?, _ token: UInt64) async throws -> String {
        func allow(_ details: String, risky: Bool = false) async throws {
            if strictConfirmations || risky {
                try await review(details, token)
                try check(token)
                if let focus { guard focus.valid() else { throw CancellationError() } }
            }
            phase = .acting
            windowIndex.reset()
        }
        let opened: NaturalIntent? =
            switch action {
            case .launch(let name): .openApp(name)
            case .website, .drive, .gmail, .calendar, .draft: .openURL(URL(fileURLWithPath: "/"), label: "")
            default: nil
            }
        if let refusal = opened.flatMap(privateModeRefusal) { return refusal }
        switch action {
        case .invalid: return "Check the shortcut format. No action taken."
        case .launch(let name):
            let dirs = [
                "/Applications", "/System/Applications", "/System/Applications/Utilities",
                NSHomeDirectory() + "/Applications",
            ]
            let apps = dirs.map { URL(fileURLWithPath: $0).appendingPathComponent(name + ".app") }.filter {
                Bundle(url: $0)?.bundleIdentifier != nil
            }
            guard apps.count == 1, let app = apps.first else {
                return "I need one installed application with that exact name."
            }
            try await allow("Launch \(app.path)?")
            times.mark(.dispatch)
            let running = try await NSWorkspace.shared.openApplication(at: app, configuration: .init())
            try check(token)
            guard running.bundleURL?.standardizedFileURL == app.standardizedFileURL, !running.isTerminated
            else { return "Launch requested. Result unverified." }
            times.mark(.verified)
            completed += 1
            return "Opened \(name)."
        case .files(let name):
            fileResults = nil
            clearListing()
            let query = NSMetadataQuery()
            query.searchScopes = [NSMetadataQueryLocalComputerScope]
            query.predicate = NSPredicate(format: "%K CONTAINS[cd] %@", NSMetadataItemFSNameKey, name)
            guard query.start() else { return "Spotlight is unavailable." }
            defer { query.stop() }
            for _ in 0..<80 where query.isGathering { try await Task.sleep(for: .milliseconds(40)) }
            try check(token)
            if let focus { guard focus.valid() else { throw CancellationError() } }
            query.disableUpdates()
            let results = (0..<min(query.resultCount, 30)).compactMap { i in
                (query.result(at: i) as? NSMetadataItem)?.value(forAttribute: NSMetadataItemPathKey) as? String
            }
            let matches = results.compactMap(FileResults.Match.init)
            if let focus { fileResults = FileResults(focus:focus,matches:matches) }
            listedControls = matches.enumerated().map{"\($0.offset+1)   \($0.element.url.path)"}
            if !matches.isEmpty { times.mark(.verified) }
            return matches.isEmpty
                ? "No indexed files found."
                : "Found \(query.resultCount) files. Say “Reveal result 1” to show one in Finder."
        case .tab(let name):
            guard let focus, permissions.control,
                [
                    "com.apple.Safari", "com.google.Chrome", "com.microsoft.edgemac", "org.mozilla.firefox",
                    "com.brave.Browser",
                ].contains(focus.bundle)
            else { return "Click your browser first." }
            let key = try KeyCombo.parse(
                name.hasPrefix("new") ? "cmd+t" : name.hasPrefix("next") ? "ctrl+tab" : "ctrl+shift+tab")
            try await allow("\(focus.bundle) · \(name)?")
            times.mark(.dispatch)
            InputExecutor().press(key)
            completed += 1
            return "Done."
        case .cell(let address):
            guard let focus, focus.bundle == "com.microsoft.Excel", permissions.control else {
                return "Focus a Microsoft Excel workbook first."
            }
            let idx = try await windowIndex.read(focus, force: true)
            let boxes = idx.controls.filter {
                $0.item.role == .field && Request.normalize($0.item.label) == "name box"
            }
            guard idx.complete, boxes.count == 1, let box = boxes.first, let old = box.editableText(in: focus)
            else { return "Excel’s Name Box is unavailable." }
            try await allow("Excel · Navigate to \(address) using the Name Box?", risky: true)
            guard box.editableText(in: focus) == old, box.perform(.focus) == .success,
                box.verified(.focus, in: focus)
            else { throw CancellationError() }
            times.mark(.dispatch)
            guard box.replace(address, ifUnchanged: old, in: focus), box.editableText(in: focus) == address,
                box.verified(.focus, in: focus), focus.valid()
            else { return "Stopped before Return. Check the Name Box." }
            InputExecutor().press(try KeyCombo.parse("return"))
            return "Navigated to \(address)."
        default:
            guard let url = action.url else { return "Invalid destination." }
            let details: String
            let risky: Bool
            switch action {
            case .drive(let q): (details, risky) = ("Search Google Drive online for “\(q)”?", false)
            case .gmail(let q): (details, risky) = ("Search Gmail online for “\(q)”?", false)
            case .calendar(let title): (details, risky) = ("Open a Google Calendar draft online titled “\(title)”?", true)
            case .draft(let recipient, let body): (details, risky) = ("Open email draft to \(recipient) · \(body)?", true)
            default: (details, risky) = ("Open \(url.absoluteString)?", false)
            }
            try await allow(details, risky: risky)
            times.mark(.dispatch)
            guard NSWorkspace.shared.open(url) else { return "Couldn’t open that link." }
            times.mark(.verified)
            completed += 1
            return "Opened."
        }
    }
}
