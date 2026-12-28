import AppKit
import GliderCore

/// These numbers are separate from "click control N" and expire with their originating window.
struct FileResults {
    struct Match {
        let url:URL
        let identity:AnyHashable
        init?(_ path:String) {
            let url = URL(fileURLWithPath:path)
            guard let id = try? url.resourceValues(forKeys:[.fileResourceIdentifierKey]).fileResourceIdentifier as? AnyHashable else {return nil}
            self.url = url
            identity = id
        }
        var valid:Bool {Match(url.path)?.identity == identity}
    }
    let focus:Focus
    let matches:[Match]
    let created = ProcessInfo.processInfo.systemUptime
    var valid:Bool {ProcessInfo.processInfo.systemUptime-created < 60 && focus.valid()}
}

extension Agent {
    static let browserIDs: Set<String> = [
        "com.apple.Safari", "com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac",
        "org.mozilla.firefox", "company.thebrowser.Browser"
    ]
    /// Why a command may not run while Private mode is locked to one app, or nil when it may.
    func privateModeRefusal(_ intent: NaturalIntent) -> String? {
        guard !privateModeBundleID.isEmpty,
            intent.leavesApp(privateModeAppName, isBrowser: Self.browserIDs.contains(privateModeBundleID))
        else { return nil }
        return "Private mode is locked to \(privateModeAppName). Turn it off in Settings to leave \(privateModeAppName)."
    }

    /// Every local action passes here, whoever asked for it: a spoken command, another action, or the AI model.
    func natural(_ intent: NaturalIntent, _ focus: Focus?, _ token: UInt64) async throws -> String {
        try await timed(intent.timingLabel, token, verify: true) {
            try await performNatural(intent, focus, token)
        }
    }

    private func performNatural(_ intent: NaturalIntent, _ focus: Focus?, _ token: UInt64) async throws -> String {
        try check(token)
        if executionMode == .dryRun { return "Dry run: nothing was opened or pressed." }
        if let refusal = privateModeRefusal(intent) { return refusal }
        let lockedToBrowser = Self.browserIDs.contains(privateModeBundleID)
        switch intent {
        case .openApp(let requestedName, _):
            let apps = NSWorkspace.shared.runningApplications.filter {
                $0.activationPolicy == .regular && !$0.isTerminated
            }
            // "open browser" / "открой браузер" activates whichever browser is already running, or Safari.
            let name: String = {
                guard requestedName == "Browser" else { return requestedName }
                if let runningBrowser = apps.first(where: { Self.browserIDs.contains($0.bundleIdentifier ?? "") }),
                    let loc = runningBrowser.localizedName, !loc.isEmpty
                {
                    return loc
                }
                return "Safari"
            }()
            if let i = DirectIntent.exact(name, in: apps.map { $0.localizedName ?? "" }) {
                let app = apps[i]
                if app.isActive { return "\(name) is already open." }
                windowIndex.reset()
                phase = .acting
                times.mark(.dispatch)
                _ = app.activate(options: [])
                guard try await verify(token, within: 1.5, { app.isActive }) else {
                    throw CaptureError.failed("Couldn’t verify the switch to \(name). Stopped.")
                }
                times.mark(.verified)
                completed += 1
                return "Switched to \(name)."
            }
            let dirs = [
                "/Applications", "/System/Applications", "/System/Applications/Utilities",
                NSHomeDirectory() + "/Applications",
            ]
            let found = dirs.map { URL(fileURLWithPath: $0).appendingPathComponent(name + ".app") }.filter {
                Bundle(url: $0)?.bundleIdentifier != nil
            }
            guard let appURL = found.first else {
                throw CaptureError.failed("Couldn’t find \(name) installed on this Mac.")
            }
            windowIndex.reset()
            phase = .acting
            times.mark(.dispatch)
            let running = try await NSWorkspace.shared.openApplication(at: appURL, configuration: .init())
            try check(token)
            guard try await verify(token, within: 2, { running.isActive && !running.isTerminated }) else {
                throw CaptureError.failed("Couldn’t confirm \(name) came to the front. Stopped.")
            }
            times.mark(.verified)
            completed += 1
            return "Opened \(name)."

        case .openURL(let url, let label, let inCurrentTab):
            if strictConfirmations {
                try await review("Open \(label)?", token)
                try check(token)
            }
            windowIndex.reset()
            phase = .acting
            times.mark(.dispatch)
            pageHint = PageHint(context: PageContext(url: url, isBlank: false))
            // When already inside a supported browser on a blank/Start Page tab (or when the user explicitly
            // asked "in this tab" / "in the tab"), navigate the current tab directly instead of spawning another tab!
            if let focus, permissions.control, Self.browserIDs.contains(focus.bundle),
                !lockedToBrowser || focus.bundle == privateModeBundleID
            {
                let isBlankTab = Self.isBlankTab(focus)
                if inCurrentTab || isBlankTab {
                    try await navigate(to: url, in: focus, token)
                    recorder.recordRoute("exec", detail: "Navigate current tab · \(label)")
                    times.mark(.verified)
                    completed += 1
                    return "Opened \(label)."
                }
            }
            // Stay in the browser in front (or the one Private mode is locked to), even when another is the default.
            let bundle = lockedToBrowser ? privateModeBundleID : focus.map(\.bundle).flatMap { Self.browserIDs.contains($0) ? $0 : nil }
            if let browser = bundle.flatMap({ NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }) {
                _ = try await NSWorkspace.shared.open([url], withApplicationAt: browser, configuration: .init())
            } else {
                guard NSWorkspace.shared.open(url) else { throw CaptureError.failed("Couldn’t open \(label).") }
            }
            try check(token)
            try await confirmDestination(url, browser: bundle, token)
            times.mark(.verified)
            completed += 1
            return "Opened \(label)."

        case .switchTab(let query):
            guard let focus, permissions.control, Self.browserIDs.contains(focus.bundle) else {
                throw CaptureError.failed("Focus a browser first to switch tabs.")
            }
            let idx = await Task.detached { ControlIndex.scan(focus, scope: .browser) }.value
            try check(token)
            times.mark(.controls)
            let tabs = idx.controls.filter { $0.item.role == .tab }
            guard !tabs.isEmpty,
                let hitIdx = NaturalIntent.matchTab(query: query, in: tabs.map { $0.item.label })
            else {
                throw CaptureError.failed("Couldn’t find a tab matching “\(query)”.")
            }
            let tab = tabs[hitIdx]
            phase = .acting
            windowIndex.reset()
            times.mark(.dispatch)
            recorder.recordRoute("exec", detail: "Switch tab · \(tab.item.label)")
            guard focus.valid() else { throw CancellationError() }
            if !tab.verified(.press, in: focus) {
                if tab.operation(.press) == .press {
                    guard tab.perform(.press) == .success else {
                        throw CaptureError.failed("The browser didn’t confirm the tab switch. Stopped.")
                    }
                } else {
                    try await InputExecutor().click(at: tab.item.center, button: .left, count: 1) {
                        (try? self.check(token)) != nil && tab.valid(in: focus)
                    }
                }
            }
            guard try await verify(token, within: 1.2, { focus.valid() && tab.verified(.press, in: focus) }) else {
                throw CaptureError.failed("Couldn’t confirm that “\(tab.item.label)” is selected. Stopped.")
            }
            times.mark(.verified)
            completed += 1
            return "Switched to \(tab.item.label)."

        case .browserNav(let nav):
            let zoomOnly = (nav == .zoomIn || nav == .zoomOut || nav == .resetZoom)
            guard permissions.control else {
                return zoomOnly ? "Allow Accessibility to zoom." : "Allow Accessibility for browser shortcuts."
            }
            if pending == nil, let panel = NSApp.windows.first(where: { $0 is GliderPanel }) as? GliderPanel, panel.isKeyWindow {
                panel.allowKey = false
                panel.resignKey()
            }
            var activeFocus = focus
            if !zoomOnly && (activeFocus == nil || !Self.browserIDs.contains(activeFocus!.bundle)) {
                if nav == .newTab,
                    let runningBrowser = NSWorkspace.shared.runningApplications.first(where: {
                        $0.activationPolicy == .regular && !$0.isTerminated && Self.browserIDs.contains($0.bundleIdentifier ?? "")
                    })
                {
                    _ = runningBrowser.activate(options: [])
                    for _ in 0..<10 {
                        try check(token)
                        if runningBrowser.isActive { break }
                        try await Task.sleep(for: .milliseconds(25))
                    }
                    activeFocus = Focus()
                }
            }
            guard let activeFocus, (zoomOnly || Self.browserIDs.contains(activeFocus.bundle)) else {
                return "Focus a supported browser first."
            }
            let combo: String
            switch nav {
            case .newTab: combo = "cmd+t"
            case .closeTab: combo = "cmd+w"
            case .reopenTab: combo = "cmd+shift+t"
            case .nextTab: combo = "ctrl+tab"
            case .previousTab: combo = "ctrl+shift+tab"
            case .back: combo = "cmd+["
            case .forward: combo = "cmd+]"
            case .reload: combo = "cmd+r"
            case .addressBar: combo = "cmd+l"
            case .zoomIn: combo = "cmd+="
            case .zoomOut: combo = "cmd+-"
            case .resetZoom: combo = "cmd+0"
            }
            if strictConfirmations {
                try await review("Press \(combo)?", token)
                try check(token)
            }
            guard activeFocus.valid() else { throw CancellationError() }
            phase = .acting
            windowIndex.reset()
            times.mark(.dispatch)
            InputExecutor().press(try KeyCombo.parse(combo))
            if nav == .newTab { pageHint = PageHint(context: PageContext(url: nil, isBlank: true)) }
            completed += 1
            switch nav {
            case .newTab: return "Opened a new tab."
            case .closeTab: return "Closed the tab. Say “reopen tab” to get it back."
            case .reopenTab: return "Reopened the last tab."
            case .nextTab: return "Went to the next tab."
            case .previousTab: return "Went to the previous tab."
            case .back: return "Went back."
            case .forward: return "Went forward."
            case .reload: return "Reloaded the page."
            case .addressBar: return "Selected the address bar."
            case .zoomIn: return "Zoomed in."
            case .zoomOut: return "Zoomed out."
            case .resetZoom: return "Reset the zoom."
            }

        case .scroll(let dy):
            guard permissions.control else { return "Allow Accessibility to scroll." }
            let p: CGPoint
            if let b = focus?.bounds {
                p = CGPoint(x: b.midX, y: b.midY)
            } else {
                p = CGEvent(source: nil)?.location ?? CGPoint(x: 640, y: 400)
            }
            phase = .acting
            times.mark(.dispatch)
            guard focus?.valid() == true else { throw CancellationError() }
            InputExecutor().scroll(at: p, dx: 0, dy: dy)
            return dy > 0 ? "Scrolled down." : "Scrolled up."

        case .editKey(let edit):
            guard permissions.control else { return "Allow Accessibility for keyboard actions." }
            let combo: String
            switch edit {
            case .copy: combo = "cmd+c"
            case .paste: combo = "cmd+v"
            case .undo: combo = "cmd+z"
            case .selectAll: combo = "cmd+a"
            }
            guard let focus, focus.valid(), let field = AX.element(focus.app, "AXFocusedUIElement"),
                  AX.text(field,"AXRole") != "AXSecureTextField", AX.text(field,"AXSubrole") != "AXSecureTextField"
            else { return "Focus an editable, non-password control first." }
            if strictConfirmations { try await review("Press \(combo)?", token) }
            try check(token)
            guard focus.valid(), let current = AX.element(focus.app,"AXFocusedUIElement"), CFEqual(current,field)
            else { throw CancellationError() }
            phase = .acting
            times.mark(.dispatch)
            InputExecutor().press(try KeyCombo.parse(combo))
            return "Sent \(combo). Check the result."

        case .media(let key):
            guard permissions.control else { return "Allow Accessibility for media controls." }
            phase = .acting
            times.mark(.dispatch)
            InputExecutor().pressMediaKey(key)
            recorder.recordRoute("exec", detail: "Media · \(key.rawValue)")
            times.mark(.verified)
            completed += 1
            switch key {
            case .playPause: return "Toggled play/pause."
            case .nextTrack: return "Skipped to the next track."
            case .previousTrack: return "Went to the previous track."
            case .volumeUp: return "Turned volume up."
            case .volumeDown: return "Turned volume down."
            case .mute: return "Toggled mute."
            }

        case .playYouTube(let query):
            return try await playFromYouTube(query, focus, token)

        case .windowLayout(let layout):
            return try await applyWindowLayout(layout, focus: focus, token: token)

        case .exitFullScreen:
            guard let focus, permissions.control else { return "Allow Accessibility for window controls." }
            phase = .acting
            times.mark(.dispatch)
            // A video fills the screen in its own way, and leaves it on Escape.
            if !AX.exitFullScreenIfNeeded(pid: focus.pid) { InputExecutor().press(try KeyCombo.parse("escape")) }
            completed += 1
            return "Left full screen."

        case .search, .pickItem, .closeTabNamed, .closeApp, .again:
            return try await attempt(intent, focus, token) ?? "Couldn’t find that on the page in front."

        case .greeting:
            lastTurnWasAnswer = true
            return "I can hear you loud and clear — go ahead!"
        }
    }

    private func visibleWorkArea(for focus: Focus?, referenceFrame: CGRect? = nil) -> CGRect {
        let primaryHeight = CGDisplayBounds(CGMainDisplayID()).height
        func toAX(_ appKitRect: CGRect) -> CGRect {
            CGRect(
                x: appKitRect.minX,
                y: primaryHeight - appKitRect.maxY,
                width: appKitRect.width,
                height: appKitRect.height)
        }
        func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : max(0, r.width) * max(0, r.height) }

        let screens = NSScreen.screens
        if let target = referenceFrame ?? focus?.bounds {
            let center = CGPoint(x: target.midX, y: target.midY)
            if let screen = screens.first(where: { toAX($0.frame).contains(center) }) {
                return toAX(screen.visibleFrame)
            }
            if let best = screens.max(by: {
                area(toAX($0.frame).intersection(target)) < area(toAX($1.frame).intersection(target))
            }), area(toAX(best.frame).intersection(target)) > 0 {
                return toAX(best.visibleFrame)
            }
        }
        let mouse = NSEvent.mouseLocation
        if let screen = screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main ?? screens.first {
            return toAX(screen.visibleFrame)
        }
        return CGRect(x: 0, y: 25, width: 1440, height: 875)
    }

    private func tileRect(_ region: NaturalIntent.TileRegion, in area: CGRect) -> CGRect {
        let halfW = floor(area.width / 2)
        let halfH = floor(area.height / 2)
        switch region {
        case .left:
            return CGRect(x: area.minX, y: area.minY, width: halfW, height: area.height)
        case .right:
            return CGRect(x: area.minX + halfW, y: area.minY, width: area.width - halfW, height: area.height)
        case .top:
            return CGRect(x: area.minX, y: area.minY, width: area.width, height: halfH)
        case .bottom:
            return CGRect(x: area.minX, y: area.minY + halfH, width: area.width, height: area.height - halfH)
        case .maximize:
            return area
        case .center:
            let w = round(area.width * 0.72)
            let h = round(area.height * 0.80)
            return CGRect(
                x: round(area.minX + (area.width - w) / 2),
                y: round(area.minY + (area.height - h) / 2),
                width: w,
                height: h)
        }
    }

    private func findAppBundleURL(named rawName: String) -> URL? {
        let canonical = NaturalIntent.resolveAppAlias(rawName) ?? rawName
        let candidates = Array(Set([canonical, rawName]))
        let dirs = [
            "/Applications", "/System/Applications", "/System/Applications/Utilities",
            NSHomeDirectory() + "/Applications",
        ]
        for dir in dirs {
            for name in candidates {
                let exact = URL(fileURLWithPath: dir).appendingPathComponent(name + ".app")
                if Bundle(url: exact)?.bundleIdentifier != nil { return exact }
            }
            if let entries = try? FileManager.default.contentsOfDirectory(atPath: dir) {
                for entry in entries where entry.hasSuffix(".app") {
                    let base = String(entry.dropLast(4))
                    if candidates.contains(where: { $0.caseInsensitiveCompare(base) == .orderedSame }) {
                        let url = URL(fileURLWithPath: dir).appendingPathComponent(entry)
                        if Bundle(url: url)?.bundleIdentifier != nil { return url }
                    }
                }
            }
        }
        return nil
    }

    private func ensureApp(named rawName: String, token: UInt64) async throws -> NSRunningApplication? {
        let canonical = NaturalIntent.resolveAppAlias(rawName) ?? rawName
        let running = NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && !$0.isTerminated
        }
        let names = running.map { $0.localizedName ?? "" }
        var matched: NSRunningApplication?
        if let i = DirectIntent.exact(canonical, in: names) ?? DirectIntent.exact(rawName, in: names) {
            matched = running[i]
        }

        if let app = matched {
            if app.isHidden { app.unhide() }
            _ = app.activate(options: [])
            if AX.windowFrame(pid: app.processIdentifier) == nil, let url = app.bundleURL {
                _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: .init())
            }
            for _ in 0..<20 {
                try check(token)
                if AX.windowFrame(pid: app.processIdentifier) != nil { return app }
                try await Task.sleep(for: .milliseconds(40))
            }
            return app
        }

        guard let appURL = findAppBundleURL(named: canonical) else { return nil }
        let launched = try await NSWorkspace.shared.openApplication(at: appURL, configuration: .init())
        for _ in 0..<50 {
            try check(token)
            if AX.windowFrame(pid: launched.processIdentifier) != nil { return launched }
            try await Task.sleep(for: .milliseconds(50))
        }
        return launched
    }

    private func positionApp(_ app: NSRunningApplication, to rect: CGRect, token: UInt64) async throws -> Bool {
        if app.isHidden { app.unhide() }
        _ = app.activate(options: [])
        if AX.exitFullScreenIfNeeded(pid: app.processIdentifier) {
            try await Task.sleep(for: .milliseconds(450))
            try check(token)
        }
        try check(token)
        guard AX.setWindowFrame(pid: app.processIdentifier, frame: rect) else { return false }
        for delay in [0, 25, 60, 100, 160] {
            if delay > 0 { try await Task.sleep(for: .milliseconds(delay)) }
            try check(token)
            if LayoutCheck.matches(AX.windowFrame(pid: app.processIdentifier), rect) { return true }
        }
        return false
    }

    private func applyWindowLayout(_ layout: NaturalIntent.WindowLayout, focus: Focus?, token: UInt64) async throws -> String {
        guard permissions.control else { return "Allow Accessibility so Glider can arrange windows." }
        if strictConfirmations {
            try await review("Arrange windows?", token)
            try check(token)
        }
        let myPID = ProcessInfo.processInfo.processIdentifier
        windowIndex.reset()
        phase = .acting
        times.mark(.dispatch)

        switch layout {
        case .tile(let region, let appName):
            let targetApp: NSRunningApplication
            if let appName {
                guard let resolved = try await ensureApp(named: appName, token: token) else {
                    return "Couldn’t find \(appName) on this Mac."
                }
                targetApp = resolved
            } else if let focus, let app = NSRunningApplication(processIdentifier: focus.pid) {
                targetApp = app
            } else if let firstPID = AX.recentVisibleAppPIDs(excluding: [myPID], preferredOrder: recentAppPIDs).first,
                let app = NSRunningApplication(processIdentifier: firstPID)
            {
                targetApp = app
            } else {
                return "No active window found to move."
            }
            let refFrame = AX.windowFrame(pid: targetApp.processIdentifier) ?? focus?.bounds
            let area = visibleWorkArea(for: focus, referenceFrame: refFrame)
            let dest = tileRect(region, in: area)
            let ok = try await positionApp(targetApp, to: dest, token: token)
            let name = targetApp.localizedName ?? appName ?? "window"
            recorder.recordRoute("exec", detail: "Tile \(region.rawValue) · \(name)")
            guard ok else { return "Couldn’t resize \(name) — that window may not allow resizing." }
            times.mark(.verified)
            completed += 1
            switch region {
            case .left: return "Moved \(name) to the left half."
            case .right: return "Moved \(name) to the right half."
            case .top: return "Moved \(name) to the top half."
            case .bottom: return "Moved \(name) to the bottom half."
            case .maximize: return "Maximized \(name)."
            case .center: return "Centered \(name)."
            }

        case .split(let leftName, let rightName):
            // Capture the current frontmost window BEFORE activating or launching another app.
            let initialFrontApp: NSRunningApplication? = {
                if let focus, focus.pid != myPID, let app = NSRunningApplication(processIdentifier: focus.pid) {
                    return app
                }
                if let pid = AX.recentVisibleAppPIDs(excluding: [myPID], preferredOrder: recentAppPIDs).first {
                    return NSRunningApplication(processIdentifier: pid)
                }
                return nil
            }()
            let area = visibleWorkArea(for: focus, referenceFrame: focus?.bounds)
            let leftRect = tileRect(.left, in: area)
            let rightRect = tileRect(.right, in: area)

            let leftApp: NSRunningApplication
            let rightApp: NSRunningApplication

            if let leftName, let rightName {
                guard let l = try await ensureApp(named: leftName, token: token) else {
                    return "Couldn’t find \(leftName) on this Mac."
                }
                guard let r = try await ensureApp(named: rightName, token: token) else {
                    return "Couldn’t find \(rightName) on this Mac."
                }
                leftApp = l
                rightApp = r
            } else if let rightName {
                guard let r = try await ensureApp(named: rightName, token: token) else {
                    return "Couldn’t find \(rightName) on this Mac."
                }
                if let cur = initialFrontApp, cur.processIdentifier != r.processIdentifier {
                    leftApp = cur
                } else if let otherPID = AX.recentVisibleAppPIDs(excluding: [myPID, r.processIdentifier], preferredOrder: recentAppPIDs).first,
                    let other = NSRunningApplication(processIdentifier: otherPID)
                {
                    leftApp = other
                } else {
                    // Only one app available: still snap the requested app to the right cleanly.
                    guard try await positionApp(r, to: rightRect, token: token) else { return "Couldn’t verify the window size." }
                    let name = r.localizedName ?? rightName
                    recorder.recordRoute("exec", detail: "Tile right · \(name)")
                    times.mark(.verified)
                    completed += 1
                    return "Moved \(name) to the right half."
                }
                rightApp = r
            } else if let leftName {
                guard let l = try await ensureApp(named: leftName, token: token) else {
                    return "Couldn’t find \(leftName) on this Mac."
                }
                if let cur = initialFrontApp, cur.processIdentifier != l.processIdentifier {
                    rightApp = cur
                } else if let otherPID = AX.recentVisibleAppPIDs(excluding: [myPID, l.processIdentifier], preferredOrder: recentAppPIDs).first,
                    let other = NSRunningApplication(processIdentifier: otherPID)
                {
                    rightApp = other
                } else {
                    guard try await positionApp(l, to: leftRect, token: token) else { return "Couldn’t verify the window size." }
                    let name = l.localizedName ?? leftName
                    recorder.recordRoute("exec", detail: "Tile left · \(name)")
                    times.mark(.verified)
                    completed += 1
                    return "Moved \(name) to the left half."
                }
                leftApp = l
            } else {
                var pids = AX.recentVisibleAppPIDs(excluding: [myPID], preferredOrder: recentAppPIDs)
                if let cur = initialFrontApp, !pids.contains(cur.processIdentifier) {
                    pids.insert(cur.processIdentifier, at: 0)
                }
                guard pids.count >= 2,
                    let l = NSRunningApplication(processIdentifier: pids[0]),
                    let r = NSRunningApplication(processIdentifier: pids[1])
                else {
                    return "Open a second app window, or say “split view with Chrome and Telegram”."
                }
                leftApp = l
                rightApp = r
            }

            guard leftApp.processIdentifier != rightApp.processIdentifier else {
                return "Choose two different apps for split view."
            }
            let leftOK = try await positionApp(leftApp, to: leftRect, token: token)
            try await Task.sleep(for: .milliseconds(45))
            try check(token)
            let rightOK = try await positionApp(rightApp, to: rightRect, token: token)
            let lName = leftApp.localizedName ?? leftName ?? "Left app"
            let rName = rightApp.localizedName ?? rightName ?? "Right app"
            recorder.recordRoute("exec", detail: "Split view · \(lName) (left) + \(rName) (right)")
            let observedLeft = AX.windowFrame(pid: leftApp.processIdentifier)
            let observedRight = AX.windowFrame(pid: rightApp.processIdentifier)
            if leftOK && rightOK && LayoutCheck.matches(observedLeft, leftRect) && LayoutCheck.matches(observedRight, rightRect) {
                times.mark(.verified)
                completed += 1
                return "Split view: \(lName) on the left, \(rName) on the right."
            }
            // Some apps (e.g. Electron IDEs on laptop displays) enforce a minimum window width slightly wider than half.
            if let ol = observedLeft, let orr = observedRight,
                abs(ol.minX - leftRect.minX) <= 10,
                abs(orr.maxX - rightRect.maxX) <= 10,
                ol.midX < orr.midX
            {
                times.mark(.verified)
                completed += 1
                return "Split view: \(lName) (left) and \(rName) (right) — one window kept its minimum width."
            }
            return "Couldn’t verify both halves. Check the window sizes."

        case .minimize(let appName):
            let targetApp: NSRunningApplication
            if let appName {
                guard let resolved = try await ensureApp(named: appName, token: token) else {
                    return "Couldn’t find \(appName) on this Mac."
                }
                targetApp = resolved
            } else if let focus, let app = NSRunningApplication(processIdentifier: focus.pid) {
                targetApp = app
            } else if let firstPID = AX.recentVisibleAppPIDs(excluding: [myPID], preferredOrder: recentAppPIDs).first,
                let app = NSRunningApplication(processIdentifier: firstPID)
            {
                targetApp = app
            } else {
                return "No active window found to minimize."
            }
            let name = targetApp.localizedName ?? appName ?? "window"
            let ok = AX.minimizeWindow(pid: targetApp.processIdentifier)
            recorder.recordRoute("exec", detail: "Minimize · \(name)")
            guard ok else { return "Couldn’t minimize \(name)." }
            times.mark(.verified)
            completed += 1
            return "Minimized \(name)."

        case .swapSides:
            let pids = AX.recentVisibleAppPIDs(excluding: [myPID], preferredOrder: recentAppPIDs)
            guard pids.count >= 2,
                let appA = NSRunningApplication(processIdentifier: pids[0]),
                let appB = NSRunningApplication(processIdentifier: pids[1])
            else {
                return "Need two visible windows to swap sides."
            }
            let frameA = AX.windowFrame(pid: pids[0])
            let frameB = AX.windowFrame(pid: pids[1])
            let aIsLeft = (frameA?.midX ?? 0) <= (frameB?.midX ?? 1)
            let newLeft = aIsLeft ? appB : appA
            let newRight = aIsLeft ? appA : appB
            let area = visibleWorkArea(for: focus, referenceFrame: frameA ?? frameB)
            let leftOK = try await positionApp(newLeft, to: tileRect(.left, in: area), token: token)
            try await Task.sleep(for: .milliseconds(45))
            try check(token)
            let rightOK = try await positionApp(newRight, to: tileRect(.right, in: area), token: token)
            guard leftOK, rightOK else { return "Couldn’t verify both windows after swapping." }
            let lName = newLeft.localizedName ?? "Left"
            let rName = newRight.localizedName ?? "Right"
            recorder.recordRoute("exec", detail: "Swap sides · \(lName) (left) + \(rName) (right)")
            times.mark(.verified)
            completed += 1
            return "Swapped sides: \(lName) on the left, \(rName) on the right."
        }
    }

    func direct(_ command:DirectIntent,_ f:Focus?,_ token:UInt64) async throws -> String {
        try await timed("App shortcut", token) {
            try await performDirect(command, f, token)
        }
    }

    private func performDirect(_ command:DirectIntent,_ f:Focus?,_ token:UInt64) async throws -> String {
        try check(token)
        func confirm(_ text:String, alwaysAsk: Bool = false) async throws {
            if strictConfirmations || alwaysAsk {
                try await review(text,token)
                try check(token)
                if let f { guard f.valid() else {throw CancellationError()} }
            }
        }
        let browser = f.map { Self.browserIDs.contains($0.bundle) } ?? false
        let opened: NaturalIntent? =
            switch command {
            case .running(let name): .openApp(name)
            case .reveal: .openApp("Finder")
            case .mailSearch: .openApp("Mail")
            default: nil
            }
        if let refusal = opened.flatMap(privateModeRefusal) { return refusal }
        switch command {
        case .invalid: return "Use one exact app or tab name, a short search, or a listed result number."
        case .running(let name):
            let apps = NSWorkspace.shared.runningApplications.filter{$0.activationPolicy == .regular && !$0.isTerminated}
            guard let i = DirectIntent.exact(name,in:apps.map{$0.localizedName ?? ""}) else {return "I need one exact running application name."}
            let app = apps[i]
            if app.isActive {return "Already in \(app.localizedName ?? name)."}
            try await confirm("Switch to \(app.localizedName ?? name)?")
            guard !app.isTerminated, app.localizedName?.caseInsensitiveCompare(name) == .orderedSame else {throw CancellationError()}
            windowIndex.reset()
            phase = .acting
            times.mark(.dispatch)
            guard app.activate(options:[]) else {return "Couldn’t activate that app."}
            for _ in 0..<12 {
                try check(token)
                if app.isActive && NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier {
                    times.mark(.verified)
                    completed += 1
                    return "Switched to \(app.localizedName ?? name)."
                }
                try await Task.sleep(for:.milliseconds(25))
            }
            return "Switched to \(app.localizedName ?? name)."
        case .reveal(let n):
            guard let results = fileResults, results.valid else {
                fileResults = nil
                return "Run Search files for … again first."
            }
            guard results.matches.indices.contains(n - 1) else { return "Run Search files for … again first." }
            let match = results.matches[n-1]
            try await confirm("Show \(match.url.path) in Finder?")
            guard results.valid,match.valid else {return "The result changed. Search again."}
            phase = .acting
            times.mark(.dispatch)
            NSWorkspace.shared.activateFileViewerSelecting([match.url])
            fileResults = nil
            return "Revealed in Finder."
        case .browserTab(let title):
            guard let f, browser,permissions.control else {return "Focus a supported browser with Accessibility enabled."}
            let idx = await Task.detached {ControlIndex.scan(f,scope:.browser)}.value
            try check(token)
            times.mark(.controls)
            let tabs = idx.controls.filter{$0.item.role == .tab}
            guard idx.complete,let i = DirectIntent.exact(title,in:tabs.map{$0.item.label}),
                let req = Request("Click browser tab"),tabs[i].valid(in:f),tabs[i].operation(.press) == .press
            else {return "I need one visible browser tab with that exact title."}
            return try await native(tabs[i],req,f,token,suggested:strictConfirmations)
        case .mailSearch(let query),.find(let query):
            guard let f else { return "Click the app window you want to search first." }
            let mail = f.bundle == "com.apple.mail"
            if case .find = command {
                guard browser else {return "Focus a supported browser first."}
            } else if !mail {return "Focus Apple Mail first."}
            guard permissions.control else {return "Allow Accessibility for search."}
            let label = mail ? "Apple Mail" : "this page"
            try await confirm("Search \(label) for “\(query)”? This replaces the current search.")
            phase = .acting
            let key = try KeyCombo.parse(mail ? "cmd+option+f":"cmd+f")
            times.mark(.dispatch)
            InputExecutor().press(key)
            // The application must focus its native search field. Never type into page content.
            for _ in 0..<8 {
                try await Task.sleep(for:.milliseconds(40))
                try check(token)
                guard f.valid() else {throw CancellationError()}
                guard let node = AX.element(f.app,"AXFocusedUIElement"),
                    AX.role(node) == .field,AX.text(node,"AXRole") == "AXTextField",
                    let rect = AX.rect(node), AX.bool(node,"AXFocused") == true else {continue}
                let name = AX.title(node)
                let role = AX.text(node,"AXSubrole")
                guard (mail && role == "AXSearchField") ||
                    (!mail && ["find","find in page","find in page search","find in page search field"].contains(Request.normalize(name))) else {continue}
                var parent = AX.element(node,"AXParent")
                var native = false
                for _ in 0..<18 {
                    guard let p = parent else {break}
                    if AX.text(p,"AXRole") == "AXWebArea" {break}
                    if let win = f.window,CFEqual(p,win) {native = true;break}
                    parent = AX.element(p,"AXParent")
                }
                let field = Control(node:node,item:Candidate(name,.field,rect),labelNode:node)
                guard native,let old = field.editableText(in:f),AX.bool(node,"AXFocused") == true else {continue}
                guard old == query || field.replace(query,ifUnchanged:old,in:f) else {return "Search entry unverified. Stopped."}
                try await Task.sleep(for:.milliseconds(45))
                try check(token)
                guard field.editableText(in:f) == query else {return "Check the search field. No retry."}
                times.mark(.verified)
                completed += 1
                return "Searching for “\(query)”."
            }
            return "Couldn’t find the search bar."
        }
    }
}
