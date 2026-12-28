import AppKit
import GliderCore

/// What Glider last opened. A queued "search for rockets" may run before the browser has caught up.
struct PageHint {
    let context: PageContext
    let at = ProcessInfo.processInfo.systemUptime
    var isFresh: Bool { ProcessInfo.processInfo.systemUptime - at < 4 }
}

extension Agent {
    /// Apps with their own library, where "play X" means something in that app.
    private static let playerIDs: Set<String> = [
        "com.apple.finder", "com.apple.Photos", "com.apple.Music", "com.apple.TV", "com.apple.podcasts", "com.spotify.client",
        "com.apple.QuickTimePlayerX", "org.videolan.vlc", "com.colliderli.iina",
    ]

    static func isBrowser(_ focus: Focus?) -> Bool { focus.map { browserIDs.contains($0.bundle) } ?? false }

    static func isBlankTab(_ focus: Focus) -> Bool {
        let title = (AX.windowTitle(pid: focus.pid) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let blank = [
            "start page", "new tab", "untitled", "favorites", "speed dial", "safari", "google chrome", "arc", "brave", "firefox",
            "microsoft edge",
        ]
        return title.isEmpty || blank.contains(title) || title.hasPrefix("start page") || title.hasPrefix("new tab")
    }

    /// Runs a local command. nil means the words fit, but only the screen can answer them, so routing goes on.
    func attempt(_ intent: NaturalIntent, _ focus: Focus?, _ token: UInt64) async throws -> String? {
        switch intent {
        case .search:
            guard case .search(let query, let site?)? = intent.localized(on: pageContext(focus)) else { return nil }
            return try await search(query, on: site, focus, token)
        case .pickItem(let request):
            return try await pick(request, focus, token)
        case .closeTabNamed(let name):
            return try await closeTab(named: name, focus, token)
        case .closeApp(let name, let quit):
            return try await closeApp(name, quit: quit, token)
        case .again:
            guard let last = lastRepeatable, ProcessInfo.processInfo.systemUptime - last.at < 60 else { return nil }
            return try await attempt(last.intent, focus, token)
        default:
            if intent.isRepeatable { lastRepeatable = (intent, ProcessInfo.processInfo.systemUptime) }
            return try await natural(intent, focus, token)
        }
    }

    func pageContext(_ focus: Focus?) -> PageContext? {
        let current = Self.isBrowser(focus) && permissions.control ? focus : nil
        let url = current.flatMap { PageReader(pid: $0.pid)?.url }.flatMap { $0.scheme?.hasPrefix("http") == true ? $0 : nil }
        if let hint = pageHint, hint.isFresh {
            // Trust the page itself once it is on the site we opened.
            if let url, let site = SearchSite.at(url), site == hint.context.url.flatMap(SearchSite.at) {
                return PageContext(url: url, isBlank: false)
            }
            return hint.context
        }
        guard let current else { return nil }
        if let url { return PageContext(url: url, isBlank: false) }
        if (AX.windowTitle(pid: current.pid) ?? "").lowercased().contains("youtube") {
            return PageContext(url: URL(string: "https://www.youtube.com"), isBlank: false)
        }
        return PageContext(url: nil, isBlank: Self.isBlankTab(current))
    }

    /// The browser once it is in front. Opening a page hands over focus a moment later.
    private func browserInFront(within seconds: Double, _ token: UInt64) async throws -> Focus? {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        while true {
            try check(token)
            if let focus = Focus(), Self.isBrowser(focus), focus.window != nil { return focus }
            guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
            try await Task.sleep(for: .milliseconds(50))
        }
    }

    private func search(_ query: String, on site: SearchSite, _ focus: Focus?, _ token: UInt64) async throws -> String {
        guard let url = site.url(for: query) else { return "Couldn’t build a search for “\(query)”." }
        let context = pageContext(focus)
        let stays = context?.isBlank == true || context?.url.flatMap(SearchSite.at) == site
        let browser = pageHint?.isFresh == true ? try await browserInFront(within: 2, token) : focus
        return try await natural(
            .openURL(url, label: "\(site.label) search: \(query)", inCurrentTab: stays && Self.isBrowser(browser)), browser, token)
    }

    /// "play the third video": press the link the page shows, or search YouTube for a named one.
    private func pick(_ request: PickRequest, _ focus: Focus?, _ token: UInt64) async throws -> String? {
        let justOpened = pageHint?.isFresh == true
        let browser = justOpened ? try await browserInFront(within: 2, token) : (Self.isBrowser(focus) ? focus : nil)
        // A page that has only just opened has nothing the person could have read a title from.
        if let browser, permissions.control, !(justOpened && request.orSearch),
            let message = try await openFromPage(request, browser, waiting: justOpened ? 5 : 0.6, token)
        {
            return message
        }
        guard request.orSearch, case .title(let title) = request.target, !Self.playerIDs.contains(focus?.bundle ?? "") else {
            return nil
        }
        return try await natural(.playYouTube(query: title), browser ?? focus, token)
    }

    /// Opens YouTube's results and starts the first video. No AI model is involved.
    func playFromYouTube(_ query: String, _ focus: Focus?, _ token: UInt64) async throws -> String {
        guard let youtube = SearchSite.named("youtube") else { return "YouTube search is unavailable." }
        _ = try await search(query, on: youtube, focus, token)
        try check(token)
        guard permissions.control, let browser = try await browserInFront(within: 3, token) else {
            return "Opened YouTube search for “\(query)”."
        }
        if let message = try await openFromPage(PickRequest(.video, .position(1)), browser, results: query, waiting: 6, token) {
            return message
        }
        // Browsers that hide their pages from Accessibility still have pixels to look at.
        // The model can call play_video itself, so never start it from inside that search.
        if !isChoosingVideo, permissions.screen, mode == .budget, let config = activeRouterConfig() {
            isChoosingVideo = true
            defer { isChoosingVideo = false }
            screenSnapshot = nil
            let now = Focus()
            if let snap = try? await currentScreenSnapshot(focus: now, axSeed: [], token: token),
                let reply = try await screenMapLoop(config, "Click and play the top video matching \(query)", snap, now, token)
            {
                return reply
            }
        }
        return "Opened YouTube search for “\(query)”, but couldn’t read its videos."
    }

    /// - Parameter results: wait for YouTube's results for this search, not whatever was open before.
    private func openFromPage(
        _ request: PickRequest, _ focus: Focus, results: String? = nil, waiting seconds: Double, _ token: UInt64
    ) async throws -> String? {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        while true {
            try check(token)
            if let page = PageReader(pid: focus.pid), let url = page.url,
                results.map({ PageLinks.isYouTubeResults(url, for: $0) }) ?? true
            {
                var found = page.headingLinks()
                var choice = PageLinks.pick(request, in: found.map(\.link), page: url, visible: focus.bounds)
                if choice == nil {
                    found = page.allLinks()
                    choice = PageLinks.pick(request, in: found.map(\.link), page: url, visible: focus.bounds)
                }
                if let choice, let hit = found.first(where: { $0.link == choice }) {
                    return try await open(hit, from: url, focus, token)
                }
            }
            guard ProcessInfo.processInfo.systemUptime < deadline else { return nil }
            try await Task.sleep(for: .milliseconds(100))
        }
    }

    private func open(_ hit: PageReader.Found, from page: URL, _ focus: Focus, _ token: UInt64) async throws -> String {
        try await timed("Open result", token, verify: true) {
            try await performOpen(hit, from: page, focus, token)
        }
    }

    private func performOpen(_ hit: PageReader.Found, from page: URL, _ focus: Focus, _ token: UInt64) async throws -> String {
        let title = String(hit.link.title.prefix(90))
        if executionMode == .dryRun {
            overlay.previewAction(at: CGPoint(x: hit.link.rect.midX, y: hit.link.rect.midY), label: title)
            return "Dry run: would open “\(title)”."
        }
        if strictConfirmations { try await review("Open “\(title)”?", token) }
        try check(token)
        phase = .acting
        windowIndex.reset()
        times.mark(.dispatch)
        recorder.recordRoute("page_link", detail: SessionRedactor.sanitize(title))
        pageHint = PageHint(context: PageContext(url: hit.link.url, isBlank: false))
        guard focus.valid(), PageReader(pid: focus.pid)?.url == page else { throw CancellationError() }
        if focus.bundle == "com.apple.Safari", hit.press() {
            // An accepted press might be slow, redirected or already committed. Never press twice.
            try await confirmDestination(hit.link.url, browser: focus.bundle, token, pinned: focus)
            times.mark(.verified)
            completed += 1
            return "Opened “\(title)”."
        }
        // The link has no usable press action. Navigate directly only on the original page.
        guard focus.valid(), PageReader(pid: focus.pid)?.url == page else { throw CancellationError() }
        recorder.recordRoute("recovery", detail: "Use the link address")
        return try await natural(.openURL(hit.link.url, label: title, inCurrentTab: true), focus, token)
    }

    func confirmDestination(_ url: URL, browser: String?, _ token: UInt64, pinned: Focus? = nil) async throws {
        guard permissions.control else {
            throw CaptureError.failed("Requested the page. Allow Accessibility to verify the result.")
        }
        var observed: URL?
        let arrived = try await verify(token, within: 3) {
            if let pinned, !pinned.valid() { throw CancellationError() }
            guard let front = NSWorkspace.shared.frontmostApplication, let bundle = front.bundleIdentifier,
                Self.browserIDs.contains(bundle), browser == nil || bundle == browser else { return false }
            let pid = front.processIdentifier
            let current = await Task.detached { PageReader(pid: pid)?.url }.value
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid, pinned?.valid() != false
            else { throw CancellationError() }
            observed = current
            return PageLinks.matchesDestination(url, observed: current)
        }
        guard arrived else {
            recorder.recordRoute("unverified", detail: "Browser destination")
            throw CaptureError.failed(observed == nil
                ? "Couldn’t read the browser address. Stopped without retrying."
                : "The browser shows a different destination. Check the page before continuing.")
        }
    }

    /// Retry only the preparation. Never type into an unknown field or resubmit after Return.
    func navigate(to url: URL, in focus: Focus, _ token: UInt64) async throws {
        let hands = InputExecutor()
        for attempt in 0..<2 {
            try check(token)
            guard focus.valid() else { throw CancellationError() }
            if attempt > 0 { recorder.recordRoute("recovery", detail: "Refocus address bar") }
            hands.press(try KeyCombo.parse("cmd+l"))
            let ready = try await verify(token, within: 0.5) {
                guard focus.valid() else { throw CancellationError() }
                return PageReader.addressFieldIsFocused(pid: focus.pid)
            }
            guard ready, PageReader.fillAddress(url, pid: focus.pid) else { continue }
            try check(token)
            guard focus.valid() else { throw CancellationError() }
            hands.press(KeyCombo(keyCode: 36))
            try await confirmDestination(url, browser: focus.bundle, token, pinned: focus)
            return
        }
        throw CaptureError.failed("Couldn’t verify the address bar. Nothing was submitted.")
    }

    private func closeTab(named name: String, _ focus: Focus?, _ token: UInt64) async throws -> String? {
        try await timed("Close tab", token, verify: true) {
            try await performCloseTab(named: name, focus, token)
        }
    }

    private func performCloseTab(named name: String, _ focus: Focus?, _ token: UInt64) async throws -> String? {
        guard let focus, Self.isBrowser(focus), permissions.control else { return nil }
        let index = await Task.detached { ControlIndex.scan(focus, scope: .browser) }.value
        try check(token)
        let tabs = index.controls.filter { $0.item.role == .tab }
        guard let i = NaturalIntent.matchTab(query: name, in: tabs.map(\.item.label)) else {
            throw CaptureError.failed("Couldn’t find a tab matching “\(name)”.")
        }
        let tab = tabs[i]
        if strictConfirmations { try await review("Close the tab “\(tab.item.label)”?", token) }
        try check(token)
        phase = .acting
        windowIndex.reset()
        times.mark(.dispatch)
        // The shortcut operates on the selected tab. Recheck even after approval.
        guard index.complete, focus.valid(), AX.title(tab.labelNode) == tab.item.label else { throw CancellationError() }
        if !tab.verified(.press, in: focus) { _ = tab.perform(.press) }
        guard try await verify(token, within: 1, {
            focus.valid() && AX.title(tab.labelNode) == tab.item.label && tab.verified(.press, in: focus)
        }) else {
            throw CaptureError.failed("Couldn’t select “\(tab.item.label)”. Nothing was closed.")
        }
        InputExecutor().press(try KeyCombo.parse("cmd+w"))
        recorder.recordRoute("exec", detail: "Close tab · \(SessionRedactor.sanitize(tab.item.label))")
        let closed = try await verify(token, within: 1.5) {
            guard focus.valid() else { return false }
            let fresh = await Task.detached { ControlIndex.scan(focus, scope: .browser) }.value
            let remaining = fresh.controls.filter { $0.item.role == .tab }
            return focus.valid() && fresh.complete && remaining.count == tabs.count - 1
                && !remaining.contains { CFEqual($0.node, tab.node) }
        }
        guard closed else { throw CaptureError.failed("Couldn’t confirm the tab closed. Stopped without retrying.") }
        times.mark(.verified)
        completed += 1
        return "Closed “\(tab.item.label)”. Say “reopen tab” to get it back."
    }

    private func closeApp(_ name: String, quit: Bool, _ token: UInt64) async throws -> String? {
        try await timed(quit ? "Quit app" : "Close window", token, verify: true) {
            try await performCloseApp(name, quit: quit, token)
        }
    }

    private func performCloseApp(_ name: String, quit: Bool, _ token: UInt64) async throws -> String? {
        let running = NSWorkspace.shared.runningApplications.first {
            $0.activationPolicy == .regular && !$0.isTerminated && $0.localizedName?.caseInsensitiveCompare(name) == .orderedSame
        }
        guard let app = running else {
            // "close settings" may mean a panel on screen.
            let mayBeOnScreen = NaturalIntent.openApp(name, preferScreen: true).screenFirstLabel != nil
            return mayBeOnScreen ? nil : "\(name) isn’t open."
        }
        if !privateModeBundleID.isEmpty, app.bundleIdentifier?.caseInsensitiveCompare(privateModeBundleID) != .orderedSame {
            return "Private mode is locked to \(privateModeAppName). Turn it off in Settings to close other apps."
        }
        if strictConfirmations { try await review(quit ? "Quit \(name)?" : "Close the \(name) window?", token) }
        try check(token)
        phase = .acting
        windowIndex.reset()
        times.mark(.dispatch)
        recorder.recordRoute("exec", detail: "\(quit ? "Quit" : "Close window") · \(name)")
        guard quit else {
            guard permissions.control else { return "Allow Accessibility to close windows." }
            guard PageReader.closeFrontWindow(pid: app.processIdentifier) else { return "\(name) has no open window to close." }
            completed += 1
            return "Closed the \(name) window."
        }
        // The polite way to quit: the app can still ask to save.
        app.terminate()
        for _ in 0..<40 {
            try check(token)
            if app.isTerminated {
                times.mark(.verified)
                completed += 1
                return "Quit \(name)."
            }
            try await Task.sleep(for: .milliseconds(50))
        }
        return "\(name) is still open. It may be asking to save your work."
    }

    /// Waits for the screen to catch up with an action by watching it, not by guessing a time.
    func settle(after intent: NaturalIntent, _ token: UInt64) async throws {
        try await Task.sleep(for: .milliseconds(60))
        let started = ProcessInfo.processInfo.systemUptime
        func waited() -> Double { ProcessInfo.processInfo.systemUptime - started }
        switch intent {
        case .openURL, .search, .playYouTube, .pickItem, .browserNav(.back), .browserNav(.forward), .browserNav(.reload):
            guard permissions.control else { return try await Task.sleep(for: .milliseconds(400)) }
            guard let browser = try await browserInFront(within: 1.5, token) else { return }
            visualState = .loading
            defer { if (try? check(token)) != nil { visualState = nil } }
            while waited() < 3 {
                try check(token)
                if let page = PageReader(pid: browser.pid), let url = page.url, page.isLoaded,
                    pageHint?.isFresh != true || url.host == pageHint?.context.url?.host
                {
                    return
                }
                try await Task.sleep(for: .milliseconds(80))
            }
            if PageReader(pid: browser.pid)?.isLoaded == false {
                throw CaptureError.failed("The page is still loading. Stopped before the next action.")
            }
        default:
            while waited() < 0.4, Focus()?.window == nil {
                try check(token)
                try await Task.sleep(for: .milliseconds(40))
            }
        }
    }
}
