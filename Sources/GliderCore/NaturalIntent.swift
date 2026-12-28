import Foundation

/// Natural, conversational everyday Mac intents that resolve locally in <20 ms with $0 API cost,
/// mirroring how people naturally talk to Skydive ("open Chrome", "go to YouTube", "new tab", "scroll down").
public enum NaturalIntent: Equatable, Sendable {
    /// Names that commonly appear as BOTH a macOS app AND an in-app sidebar/tab item.
    /// When the user says "open the messages" or "open settings", Glider checks the active screen first.
    private static let uiAmbiguousApps: Set<String> = [
        "Messages", "System Settings", "Notes", "Calendar", "Mail", "Contacts", "Photos", "Music",
        "Terminal", "Preview", "Reminders",
    ]

    /// When non-nil, this `openApp` phrase could refer to an on-screen sidebar/tab label (e.g. "Messages", "Settings").
    /// Explicit phrases like "switch to Messages" or "open Messages app" return nil and go straight to the macOS app.
    public var screenFirstLabel: String? {
        switch self {
        case .openApp(let name, let preferScreen):
            guard preferScreen else { return nil }
            if name == "System Settings" { return "Settings" }
            return Self.uiAmbiguousApps.contains(name) ? name : nil
        default:
            return nil
        }
    }

    case openApp(String, preferScreen: Bool = false)
    case openURL(URL, label: String, inCurrentTab: Bool = false)
    case playYouTube(query: String)
    /// Search a site directly. A nil site means "wherever the person is"; see `localized(on:)`.
    case search(String, site: SearchSite?)
    /// Open a video, result or link from the page in front.
    case pickItem(PickRequest)
    case switchTab(String)
    case closeTabNamed(String)
    case closeApp(String, quit: Bool)
    /// Repeat the last scroll, zoom or volume step.
    case again
    case exitFullScreen
    case browserNav(BrowserNav)
    case media(MediaKey)
    case scroll(dy: Int)
    case editKey(EditKey)
    case windowLayout(WindowLayout)
    case greeting

    public enum MediaKey: String, Equatable, Sendable {
        case playPause, nextTrack, previousTrack, volumeUp, volumeDown, mute
    }

    public enum WindowLayout: Equatable, Sendable {
        case tile(TileRegion, app: String?)
        case split(left: String?, right: String?)
        case swapSides
        case minimize(app: String?)
    }

    public enum TileRegion: String, Equatable, Sendable {
        case left, right, top, bottom, maximize, center
    }

    public enum BrowserNav: String, Equatable, Sendable {
        case newTab, closeTab, reopenTab, nextTab, previousTab, back, forward, reload, addressBar, zoomIn, zoomOut, resetZoom
    }

    public enum EditKey: String, Equatable, Sendable {
        case copy, paste, undo, selectAll
    }

    private static let appAliases: [String: String] = [
        "chrome": "Google Chrome",
        "google chrome": "Google Chrome",
        "хром": "Google Chrome",
        "гугл хром": "Google Chrome",
        "browser": "Browser",
        "браузер": "Browser",
        "safari": "Safari",
        "сафари": "Safari",
        "firefox": "Firefox",
        "brave": "Brave Browser",
        "edge": "Microsoft Edge",
        "arc": "Arc",
        "finder": "Finder",
        "mail": "Mail",
        "apple mail": "Mail",
        "почта": "Mail",
        "почту": "Mail",
        "messages": "Messages",
        "imessage": "Messages",
        "notes": "Notes",
        "apple notes": "Notes",
        "заметки": "Notes",
        "calendar": "Calendar",
        "календарь": "Calendar",
        "reminders": "Reminders",
        "contacts": "Contacts",
        "photos": "Photos",
        "music": "Music",
        "apple music": "Music",
        "spotify": "Spotify",
        "slack": "Slack",
        "discord": "Discord",
        "telegram": "Telegram",
        "телеграм": "Telegram",
        "телеграмм": "Telegram",
        "whatsapp": "WhatsApp",
        "вотсап": "WhatsApp",
        "ватсап": "WhatsApp",
        "zoom": "zoom.us",
        "зум": "zoom.us",
        "notion": "Notion",
        "obsidian": "Obsidian",
        "figma": "Figma",
        "linear": "Linear",
        "chatgpt": "ChatGPT",
        "codex": "Codex",
        "claude": "Claude",
        "клод": "Claude",
        "claude code": "Claude",
        "antigravity": "Antigravity",
        "gemini": "Antigravity",
        "джемини": "Antigravity",
        "anti gravity": "Antigravity",
        "aibo": "Aibo",
        "cursor": "Cursor",
        "warp": "Warp",
        "ghostty": "Ghostty",
        "canva": "Canva",
        "perplexity": "Perplexity",
        "raycast": "Raycast",
        "docker": "Docker",
        "postman": "Postman",
        "xcode": "Xcode",
        "terminal": "Terminal",
        "терминал": "Terminal",
        "iterm": "iTerm",
        "vscode": "Visual Studio Code",
        "vs code": "Visual Studio Code",
        "visual studio code": "Visual Studio Code",
        "excel": "Microsoft Excel",
        "microsoft excel": "Microsoft Excel",
        "word": "Microsoft Word",
        "microsoft word": "Microsoft Word",
        "powerpoint": "Microsoft PowerPoint",
        "pages": "Pages",
        "numbers": "Numbers",
        "keynote": "Keynote",
        "preview": "Preview",
        "calculator": "Calculator",
        "калькулятор": "Calculator",
        "textedit": "TextEdit",
        "settings": "System Settings",
        "system settings": "System Settings",
        "system preferences": "System Settings",
        "настройки": "System Settings",
        "activity monitor": "Activity Monitor",
        "app store": "App Store",
    ]

    private static let siteAliases: [String: (String, String)] = [
        "youtube": ("https://www.youtube.com", "YouTube"),
        "ютуб": ("https://www.youtube.com", "YouTube"),
        "gmail": ("https://mail.google.com/mail/#inbox", "Gmail"),
        "google": ("https://www.google.com", "Google"),
        "гугл": ("https://www.google.com", "Google"),
        "google docs": ("https://docs.google.com/document/", "Google Docs"),
        "docs": ("https://docs.google.com/document/", "Google Docs"),
        "google sheets": ("https://docs.google.com/spreadsheets/", "Google Sheets"),
        "sheets": ("https://docs.google.com/spreadsheets/", "Google Sheets"),
        "google slides": ("https://docs.google.com/presentation/", "Google Slides"),
        "google drive": ("https://drive.google.com/drive/my-drive", "Google Drive"),
        "drive": ("https://drive.google.com/drive/my-drive", "Google Drive"),
        "google calendar": ("https://calendar.google.com/calendar/", "Google Calendar"),
        "github": ("https://github.com", "GitHub"),
        "twitter": ("https://x.com", "X"),
        "x": ("https://x.com", "X"),
        "reddit": ("https://www.reddit.com", "Reddit"),
        "linkedin": ("https://www.linkedin.com", "LinkedIn"),
        "netflix": ("https://www.netflix.com", "Netflix"),
        "amazon": ("https://www.amazon.com", "Amazon"),
        "wikipedia": ("https://www.wikipedia.org", "Wikipedia"),
        "stripe": ("https://dashboard.stripe.com", "Stripe"),
        "vercel": ("https://vercel.com/dashboard", "Vercel"),
        "figma web": ("https://www.figma.com", "Figma"),
        "claude ai": ("https://claude.ai", "Claude"),
    ]

    /// Resolves common conversational phrases without stealing compound multi-part requests
    /// (e.g. "open Chrome and search for flights" stays nil so the AI visual planner handles the full task).
    public init?(_ input: String) {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 220, !trimmed.contains(where: \.isNewline) else { return nil }
        let stripped = Self.stripFiller(trimmed)
        let lower = stripped.lowercased()
        let bare = lower.trimmingCharacters(in: CharacterSet(charactersIn: ".?! "))

        if Self.isLeavingFullScreen(bare) {
            self = .exitFullScreen
            return
        }

        // Split view & window tiling (checked before the generic " and " guard so
        // two-app split commands like "split view with Chrome and Telegram" work naturally).
        if let layout = Self.parseWindowLayout(stripped) {
            self = .windowLayout(layout)
            return
        }

        // Never hijack multi-step conversational requests ("open chrome and find ...", "go to youtube then play ...").
        // Free text may contain "and" ("play Simon and Garfunkel"), so web requests check it themselves.
        if lower.contains(" and ") || lower.contains(" then ") {
            guard let web = Self.parseWebCommand(stripped) else { return nil }
            self = web
            return
        }

        // Direct everyday navigation, media, volume, scroll, and edit gestures (English + Russian)
        switch bare {
        case "hello", "hello hello", "hi", "hi there", "hey", "hey there", "test", "testing", "test test",
            "mic check", "testing 1 2 3", "can you hear me", "do you hear me", "hear me",
            "привет", "ты меня слышишь":
            self = .greeting; return
        case "pause", "pause it", "pause music", "pause the music", "pause video", "pause the video",
            "put on pause", "put it on pause", "play", "resume", "resume music", "resume video",
            "play pause", "unpause", "пауза", "поставь на паузу", "на паузу", "продолжи музыку", "продолжи видео":
            self = .media(.playPause); return
        case "next song", "next track", "skip song", "skip track", "следующий трек", "следующая песня":
            self = .media(.nextTrack); return
        case "previous song", "previous track", "last song", "предыдущий трек", "предыдущая песня":
            self = .media(.previousTrack); return
        case "volume up", "turn up volume", "turn up the volume", "turn it up", "louder", "increase volume",
            "make it louder", "громче", "сделай громче", "прибавь звук":
            self = .media(.volumeUp); return
        case "volume down", "turn down volume", "turn down the volume", "turn it down", "quieter", "softer",
            "make it quieter", "make it softer", "decrease volume", "lower volume", "lower the volume",
            "тише", "сделай тише", "убавь звук":
            self = .media(.volumeDown); return
        case "mute", "mute volume", "mute sound", "mute audio", "unmute sound", "unmute audio",
            "выключи звук", "без звука":
            self = .media(.mute); return
        case "new tab", "open a new tab", "open new tab", "open up a new tab", "open up new tab",
            "new tab in safari", "open a new tab in safari", "open new tab in safari",
            "open up a new tab in safari", "open up a new tab in the safari", "open a new tab in the safari",
            "new tab in chrome", "open a new tab in chrome", "open new tab in chrome",
            "новая вкладка", "открой новую вкладку":
            self = .browserNav(.newTab); return
        case "close tab", "close this tab", "close the tab", "закрой вкладку", "закрой эту вкладку":
            self = .browserNav(.closeTab); return
        case "reopen tab", "reopen closed tab", "reopen last tab", "reopen the last tab", "restore tab":
            self = .browserNav(.reopenTab); return
        case "next tab", "switch to next tab", "следующая вкладка":
            self = .browserNav(.nextTab); return
        case "previous tab", "last tab", "prev tab", "switch to previous tab", "предыдущая вкладка":
            self = .browserNav(.previousTab); return
        case "go back", "back", "previous page", "go back to previous page", "go back to the previous page",
            "назад", "вернись назад":
            self = .browserNav(.back); return
        case "go forward", "forward", "next page", "вперед", "вперёд":
            self = .browserNav(.forward); return
        case "refresh", "reload", "refresh page", "reload page", "refresh the page", "reload the page",
            "обнови", "обнови страницу":
            self = .browserNav(.reload); return
        case "address bar", "focus address bar", "url bar", "go to address bar":
            self = .browserNav(.addressBar); return
        case "zoom in", "zoom in a bit", "приблизь":
            self = .browserNav(.zoomIn); return
        case "zoom out", "zoom out a bit", "отдали":
            self = .browserNav(.zoomOut); return
        case "reset zoom", "actual size":
            self = .browserNav(.resetZoom); return
        case "scroll down a bit", "scroll down a little", "scroll down a little bit", "scroll a little":
            self = .scroll(dy: 3); return
        case "scroll up a bit", "scroll up a little", "scroll up a little bit":
            self = .scroll(dy: -3); return
        case "scroll down", "page down", "scroll down more", "прокрути вниз", "листай вниз":
            self = .scroll(dy: 6); return
        case "scroll up", "page up", "scroll up more", "прокрути вверх", "листай вверх":
            self = .scroll(dy: -6); return
        case "scroll to bottom", "scroll all the way down", "go to bottom":
            self = .scroll(dy: 20); return
        case "scroll to top", "scroll all the way up", "go to top":
            self = .scroll(dy: -20); return
        case "again", "more", "a little more", "a bit more", "do it again", "do that again", "one more time", "once more",
            "keep going", "ещё", "еще", "ещё раз", "еще раз":
            self = .again; return
        case "copy", "copy that", "copy this", "скопируй":
            self = .editKey(.copy); return
        case "paste", "paste it", "paste that", "paste here", "вставь":
            self = .editKey(.paste); return
        case "undo", "undo that", "отмени":
            self = .editKey(.undo); return
        case "select all", "выдели все", "выдели всё":
            self = .editKey(.selectAll); return
        default: break
        }

        // A name on its own ("Safari", "YouTube", "x.com") means "open it", unless it is also an everyday word.
        if let opened = Self.parseBareName(bare) {
            self = opened
            return
        }

        // One-shot YouTube music / song auto-play:
        // "play music from A Star Is Born", "play lo-fi beats on YouTube", "включи музыку из фильма A Star Is Born"
        let playMusicPrefixes = [
            "play music from ", "play song ", "play the song ", "play track ",
            "включи мне музыку из ", "включи музыку из ", "включи мне музыку ", "включи музыку ",
            "включи песню ",
        ]
        for p in playMusicPrefixes where bare.hasPrefix(p) {
            var q = String(stripped.dropFirst(p.count)).trimmingCharacters(in: CharacterSet(charactersIn: ".?! "))
            for lead in ["the movie ", "movie ", "the film ", "film ", "кинофильма ", "фильма "] where q.lowercased().hasPrefix(lead) {
                q = String(q.dropFirst(lead.count)).trimmingCharacters(in: CharacterSet(charactersIn: " \"'«»"))
                break
            }
            q = q.trimmingCharacters(in: CharacterSet(charactersIn: " \"'«»"))
            if !q.isEmpty && q.count <= 140 {
                self = .playYouTube(query: q)
                return
            }
        }
        if (bare.hasPrefix("play ") || bare.hasPrefix("включи "))
            && (bare.hasSuffix(" on youtube") || bare.hasSuffix(" на ютубе") || bare.hasSuffix(" на youtube"))
        {
            let leadLen = bare.hasPrefix("play ") ? 5 : 7
            var q = String(stripped.dropFirst(leadLen)).trimmingCharacters(in: CharacterSet(charactersIn: ".?! "))
            for suf in [" on youtube", " на ютубе", " на youtube"] where q.lowercased().hasSuffix(suf) {
                q = String(q.dropLast(suf.count)).trimmingCharacters(in: .whitespaces)
                break
            }
            if !q.isEmpty && q.count <= 140 {
                self = .playYouTube(query: q)
                return
            }
        }

        // "go back to the previous YouTube page" / "back to previous page"
        if (bare.hasPrefix("go back to the previous ") || bare.hasPrefix("go back to previous ")
            || bare.hasPrefix("back to the previous ") || bare.hasPrefix("back to previous "))
            && bare.hasSuffix(" page")
        {
            self = .browserNav(.back)
            return
        }

        // Natural browser tab switching: "switch to the cobalt tab", "open the YouTube tab", "go to the github tab"
        // Skip "open X in this/the/a new tab" so those resolve as URL/link actions instead of tab switching.
        let isInTabPhrase = [" in the tab", " in this tab", " in current tab", " in that tab", " in the current tab", " in a new tab", " in new tab"]
            .contains { bare.hasSuffix($0) }
        if bare.hasSuffix(" tab") && !isInTabPhrase {
            for prefix in ["switch to ", "switch back to ", "open ", "go to ", "go back to ", "show "] where bare.hasPrefix(prefix) {
                var q = String(stripped.dropFirst(prefix.count))
                    .trimmingCharacters(in: CharacterSet(charactersIn: ".?! "))
                if q.lowercased().hasSuffix(" tab") {
                    q = String(q.dropLast(4)).trimmingCharacters(in: .whitespaces)
                }
                if q.lowercased().hasPrefix("the ") { q = String(q.dropFirst(4)).trimmingCharacters(in: .whitespaces) }
                let ql = q.lowercased()
                let reserved: Set<String> = [
                    "", "a", "new", "a new", "next", "previous", "prev", "last", "closed", "this", "that",
                    "current", "first", "second", "third", "browser",
                ]
                if !reserved.contains(ql), q.split(whereSeparator: \.isWhitespace).count <= 4 {
                    self = .switchTab(q)
                    return
                }
            }
        }

        if let closing = Self.parseClose(stripped) {
            self = closing
            return
        }

        // Web searches: "search google for ...", "google ...", "search youtube for ..."
        for (prefix, base, label) in [
            ("search google for ", "https://www.google.com/search?q=", "Google"),
            ("google ", "https://www.google.com/search?q=", "Google"),
            ("search the web for ", "https://www.google.com/search?q=", "Google"),
            ("search youtube for ", "https://www.youtube.com/results?search_query=", "YouTube"),
            ("youtube ", "https://www.youtube.com/results?search_query=", "YouTube"),
        ] where lower.hasPrefix(prefix) {
            let query = String(stripped.dropFirst(prefix.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: ".?! "))
            guard !query.isEmpty, query.count <= 180,
                let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                let url = URL(string: base + encoded)
            else { return nil }
            self = .openURL(url, label: "\(label) search: \(query)")
            return
        }

        if let web = Self.parseWebCommand(stripped) {
            self = web
            return
        }

        // Open / go to app or site: "open Chrome", "go to youtube.com", "switch to Slack", "open YouTube in the tab", "открой браузер"
        for prefix in [
            "open ", "go to ", "goto ", "switch to ", "switch back to ", "go back to ", "start ", "show ",
            "открой ", "переключись на ", "переключи на ", "зайди в ", "зайди на ",
        ] where lower.hasPrefix(prefix) {
            var target = String(stripped.dropFirst(prefix.count))
                .trimmingCharacters(in: CharacterSet(charactersIn: ".?! "))
            // Websites open in a new tab anyway, so the hint only needs removing.
            for hint in [" in a new tab", " in new tab"] where target.lowercased().hasSuffix(hint) {
                target = String(target.dropLast(hint.count)).trimmingCharacters(in: .whitespaces)
            }
            var inCurrentTab = false
            for tabHint in [" in this tab", " in the tab", " in current tab", " in that tab", " in the current tab", " here"]
            where target.lowercased().hasSuffix(tabHint) {
                target = String(target.dropLast(tabHint.count)).trimmingCharacters(in: .whitespaces)
                inCurrentTab = true
                break
            }
            let hadLeadingThe = target.lowercased().hasPrefix("the ")
            if hadLeadingThe { target = String(target.dropFirst(4)) }
            let explicitApp = target.lowercased().hasSuffix(" app") || prefix == "switch to " || prefix == "switch back to " || prefix == "start "
            if target.lowercased().hasSuffix(" app") {
                target = String(target.dropLast(4)).trimmingCharacters(in: .whitespaces)
            }
            for lead in ["a new ", "new "] where target.lowercased().hasPrefix(lead) {
                let named = String(target.dropFirst(lead.count))
                if Self.siteAliases[named.lowercased()] != nil || Self.appAliases[named.lowercased()] != nil { target = named }
                break
            }
            let key = target.lowercased()
            guard !key.isEmpty else { return nil }

            // Avoid hijacking "open my drafts" / "open the email from..." / "open invoice 1034"
            if prefix == "open " && (key.hasPrefix("my ") || key.hasPrefix("email ") || key.hasPrefix("message ")) {
                return nil
            }
            // Known app aliases first when the user says "open/switch to/start/show" (unless they asked for a browser tab)
            if !inCurrentTab, prefix != "go to " && prefix != "goto ", let app = Self.appAliases[key] {
                let preferScreen = app != "Browser" && !explicitApp && (hadLeadingThe || Self.uiAmbiguousApps.contains(app))
                self = .openApp(app, preferScreen: preferScreen)
                return
            }
            // Known site aliases ("open youtube", "open youtube in the tab", "go to gmail", "go to github")
            if let (urlString, label) = Self.siteAliases[key], let url = URL(string: urlString) {
                self = .openURL(url, label: label, inCurrentTab: inCurrentTab)
                return
            }
            // "go to Safari": no website has that name, so it is the app.
            if !inCurrentTab, prefix == "go to " || prefix == "goto ", let app = Self.appAliases[key] {
                self = .openApp(app, preferScreen: app != "Browser" && (hadLeadingThe || Self.uiAmbiguousApps.contains(app)))
                return
            }
            // Bare domain name ("go to openai.com", "open news.ycombinator.com")
            if let url = Self.domainURL(target) {
                self = .openURL(url, label: url.host ?? target, inCurrentTab: inCurrentTab)
                return
            }
        }

        return nil
    }

    /// `openai.com` or `https://openai.com/docs` → an https URL. File names such as `report.pdf` are not websites.
    static func domainURL(_ target: String) -> URL? {
        guard !target.contains(where: \.isWhitespace), !target.contains("\\"),
            target.contains("."), !target.hasPrefix("."), !target.hasSuffix(".")
        else { return nil }
        let ext = target.split(separator: ".").last?.lowercased() ?? ""
        let fileExts: Set<String> = [
            "pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "txt", "md", "jpg", "jpeg", "png",
            "csv", "zip", "swift", "py", "js", "ts", "json", "pages", "numbers", "key",
        ]
        guard !fileExts.contains(ext),
            let url = URL(string: target.contains("://") ? target : "https://" + target),
            url.scheme == "https", url.user == nil, url.password == nil, let host = url.host,
            host.contains(".")
        else { return nil }
        return url
    }

    /// App and site names that are also everyday words. Hearing one of these alone must not open anything.
    private static let everydayWords: Set<String> = [
        "word", "pages", "numbers", "preview", "edge", "arc", "linear", "cursor", "messages", "notes", "music",
        "mail", "photos", "settings", "contacts", "calendar", "reminders", "terminal", "browser", "brave", "zoom",
        "warp", "drive", "docs", "sheets", "x", "stripe", "notion", "почта", "почту", "заметки", "календарь",
        "настройки", "браузер",
    ]

    private static func parseBareName(_ bare: String) -> NaturalIntent? {
        var name = bare
        for lead in ["in a new tab open ", "in new tab open ", "new tab open "] where name.hasPrefix(lead) {
            return NaturalIntent("open " + name.dropFirst(lead.count))
        }
        if name.hasPrefix("the ") { name = String(name.dropFirst(4)) }
        if let url = domainURL(name) { return .openURL(url, label: url.host ?? name) }
        guard !everydayWords.contains(name) else { return nil }
        if ["you tube", "u tube", "tube"].contains(name) { name = "youtube" }
        if let app = appAliases[name] { return .openApp(app) }
        if let (address, label) = siteAliases[name], let url = URL(string: address) { return .openURL(url, label: label) }
        return nil
    }

    /// "close Telegram", "quit Notes", "close the pricing tab". "close it" needs the screen.
    private static func parseClose(_ text: String) -> NaturalIntent? {
        let low = text.lowercased()
        guard let verb = ["close ", "quit ", "exit ", "закрой "].first(where: low.hasPrefix) else { return nil }
        var name = text.dropFirst(verb.count).trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        if name.lowercased().hasPrefix("the ") { name = String(name.dropFirst(4)) }
        if verb == "close ", name.lowercased().hasSuffix(" tab") {
            name = String(name.dropLast(4))
            let reserved: Set<String> = [
                "this", "that", "other", "current", "next", "previous", "last", "first", "second", "third", "new", "every", "each",
            ]
            return name.isEmpty || reserved.contains(name.lowercased()) ? nil : .closeTabNamed(name)
        }
        if let app = resolveAppAlias(name) {
            return app == "Browser" ? nil : .closeApp(app, quit: verb == "quit " || verb == "exit ")
        }
        let key = name.lowercased()
        if verb == "close ", !everydayWords.contains(key), let (_, label) = siteAliases[key] { return .closeTabNamed(label) }
        return nil
    }

    /// "google" could still become "google docs", so a pause after it is not yet the end.
    static func couldGrow(_ name: String) -> Bool {
        let start = name.lowercased() + " "
        return appAliases.keys.contains { $0.hasPrefix(start) } || siteAliases.keys.contains { $0.hasPrefix(start) }
    }

    private static func stripFiller(_ raw: String) -> String {
        ScreenMap.stripConversational(raw)
    }

    /// A known app or website, ignoring names that are also everyday words.
    static func isAppOrSiteName(_ name: String) -> Bool {
        !everydayWords.contains(name) && (appAliases[name] != nil || siteAliases[name] != nil)
    }

    public static func resolveAppAlias(_ raw: String) -> String? {
        var cleaned = raw.trimmingCharacters(in: CharacterSet(charactersIn: " .?!,\"'"))
        let low = cleaned.lowercased()
        if low.hasPrefix("the ") { cleaned = String(cleaned.dropFirst(4)) }
        if cleaned.lowercased().hasSuffix(" app") {
            cleaned = String(cleaned.dropLast(4)).trimmingCharacters(in: .whitespaces)
        }
        if cleaned.lowercased().hasSuffix(" window") {
            cleaned = String(cleaned.dropLast(7)).trimmingCharacters(in: .whitespaces)
        }
        let key = cleaned.lowercased().trimmingCharacters(in: .whitespaces)
        return appAliases[key]
    }

    private static func parseAppTarget(_ raw: String) -> (isValid: Bool, app: String?) {
        var s = raw.trimmingCharacters(in: CharacterSet(charactersIn: " .?!,\"'"))
        guard !s.isEmpty else { return (false, nil) }
        let low0 = s.lowercased()
        if ["this", "it", "this window", "the window", "window", "current", "current window",
            "active window", "this app", "current app", "my window", "screen"].contains(low0)
        {
            return (true, nil)
        }
        if low0.hasPrefix("the ") { s = String(s.dropFirst(4)) }
        if s.lowercased().hasSuffix(" app") {
            s = String(s.dropLast(4)).trimmingCharacters(in: .whitespaces)
        } else if s.lowercased().hasSuffix(" window") {
            s = String(s.dropLast(7)).trimmingCharacters(in: .whitespaces)
        }
        let key = s.lowercased().trimmingCharacters(in: .whitespaces)
        guard !key.isEmpty else { return (false, nil) }
        if let known = appAliases[key] { return (true, known) }
        // Reject non-app phrases (verbs, pointers, long clauses) so we never hijack real commands.
        let words = key.split(whereSeparator: \.isWhitespace).map(String.init)
        guard (1...3).contains(words.count) else { return (false, nil) }
        let forbidden: Set<String> = [
            "cursor", "mouse", "pointer", "text", "tab", "tabs", "line", "page", "button",
            "click", "type", "write", "search", "find", "send", "scroll", "delete", "close",
            "left", "right", "top", "bottom", "half", "split", "view", "screen", "side",
            "file", "folder", "bill", "them", "both", "all",
            "with", "and", "then", "потом", "затем", "и", "to", "for", "of", "in", "on", "at", "the", "a", "an", "my",
        ]
        if words.contains(where: { forbidden.contains($0) }) { return (false, nil) }
        return (true, s)
    }

    /// "exit full screen", "get out of the full screen". Without this, "exit" would be read as an app's name.
    static func isLeavingFullScreen(_ low: String) -> Bool {
        let words = low.replacingOccurrences(of: "full screen", with: "fullscreen").split(whereSeparator: \.isWhitespace)
            .map(String.init).filter { !["the", "this", "mode", "now"].contains($0) }
        return ["exit fullscreen", "leave fullscreen", "close fullscreen", "stop fullscreen", "end fullscreen", "quit fullscreen",
            "get out of fullscreen", "go out of fullscreen", "exit out of fullscreen"].contains(words.joined(separator: " "))
    }

    /// "make a full screen", "I'll make it a full screen", "go full screen": filler around the same request.
    private static func isPlainFullScreenRequest(_ low: String) -> Bool {
        guard low.contains("full screen") || low.contains("fullscreen") else { return false }
        let words = low.replacingOccurrences(of: "full screen", with: "fullscreen")
            .replacingOccurrences(of: "’", with: "'").split(whereSeparator: \.isWhitespace).map(String.init)
        let filler: Set<String> = [
            "make", "go", "put", "do", "turn", "it", "this", "that", "you", "i", "i'll", "i'd", "will", "let's", "to",
            "in", "into", "on", "a", "the", "window", "now", "fullscreen",
        ]
        return words.last == "fullscreen" && words.count <= 8 && words.allSatisfy(filler.contains)
    }

    private static func parseSingleTile(_ raw: String) -> (TileRegion, String?)? {
        let s = raw.trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        let low = s.lowercased()
        guard !low.isEmpty, !low.contains(" then "), !low.contains(" and ") else { return nil }
        // Don't confuse moving the text/mouse cursor ("move cursor left") with tiling the Cursor IDE app.
        if low.hasPrefix("move cursor ") || low.hasPrefix("move the cursor ") { return nil }

        // Direct single-window commands (active window)
        switch low {
        case "left half", "snap left", "snap to left", "snap to the left", "snap this left", "snap window left",
            "snap the window left", "move left", "move this left", "move to left", "move to the left",
            "move this to left", "move this to the left", "move window left", "move window to left",
            "move window to the left", "move the window left", "move the window to left",
            "move the window to the left", "tile left", "tile to left", "tile to the left",
            "tile window left", "tile window to left", "tile window to the left",
            "tile the window left", "tile the window to the left", "split left", "split to left",
            "split to the left", "put on left", "put on the left", "put this on left", "put this on the left",
            "put window on left", "put window on the left", "put the window on the left", "dock left":
            return (.left, nil)
        case "right half", "snap right", "snap to right", "snap to the right", "snap this right", "snap window right",
            "snap the window right", "move right", "move this right", "move to right", "move to the right",
            "move this to right", "move this to the right", "move window right", "move window to right",
            "move window to the right", "move the window right", "move the window to right",
            "move the window to the right", "tile right", "tile to right", "tile to the right",
            "tile window right", "tile window to right", "tile window to the right",
            "tile the window right", "tile the window to the right", "split right", "split to right",
            "split to the right", "put on right", "put on the right", "put this on right", "put this on the right",
            "put window on right", "put window on the right", "put the window on the right", "dock right":
            return (.right, nil)
        case "top half", "snap top", "snap to top", "snap to the top", "move to top", "move to the top",
            "move this to top", "move this to the top", "move window to top", "move window to the top",
            "tile top", "tile to top", "tile to the top", "put this on top", "put window on top":
            return (.top, nil)
        case "bottom half", "snap bottom", "snap to bottom", "snap to the bottom", "move to bottom",
            "move to the bottom", "move this to bottom", "move this to the bottom",
            "move window to bottom", "move window to the bottom", "tile bottom", "tile to bottom",
            "tile to the bottom", "put this on bottom", "put this on the bottom", "put window on the bottom":
            return (.bottom, nil)
        case "maximize", "maximize window", "maximize this", "maximize this window", "maximize the window",
            "maximise", "maximise window", "fill screen", "fill the screen", "full screen", "fullscreen",
            "make full screen", "make it full screen", "make this full screen", "make window full screen",
            "make the window full screen", "expand window", "expand this window", "full width":
            return (.maximize, nil)
        case "center window", "center this", "center this window", "center the window", "center screen",
            "centre window", "centre this":
            return (.center, nil)
        default:
            break
        }

        if isPlainFullScreenRequest(low) { return (.maximize, nil) }

        // Maximize / center a named app ("maximize Chrome", "make Telegram full screen", "Telegram full screen")
        for (prefix, region) in [
            ("maximize ", TileRegion.maximize), ("maximise ", .maximize),
            ("center ", .center), ("centre ", .center),
        ] where low.hasPrefix(prefix) {
            let parsed = parseAppTarget(String(s.dropFirst(prefix.count)))
            if parsed.isValid { return (region, parsed.app) }
        }
        for suffix in [" full screen", " fullscreen"] where low.hasSuffix(suffix) {
            var target = String(s.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
            if target.lowercased().hasPrefix("make ") {
                target = String(target.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            }
            let parsed = parseAppTarget(target)
            if parsed.isValid { return (.maximize, parsed.app) }
        }

        // Named-app directional tiling: "put Chrome on the left", "move Telegram to the right", "snap Safari left"
        let actionPrefixes = ["put ", "move ", "snap ", "tile ", "place ", "dock ", "split ", "open "]
        var body = s
        var hadPrefix = false
        for p in actionPrefixes where low.hasPrefix(p) {
            body = String(s.dropFirst(p.count)).trimmingCharacters(in: .whitespaces)
            hadPrefix = true
            break
        }
        let bodyLow = body.lowercased()
        let sideSuffixes: [(String, TileRegion)] = [
            (" on the left half", .left), (" on the left side", .left), (" on the left", .left),
            (" to the left half", .left), (" to the left side", .left), (" to the left", .left),
            (" on left half", .left), (" on left side", .left), (" on left", .left),
            (" to left", .left), (" left half", .left), (" left", .left),
            (" on the right half", .right), (" on the right side", .right), (" on the right", .right),
            (" to the right half", .right), (" to the right side", .right), (" to the right", .right),
            (" on right half", .right), (" on right side", .right), (" on right", .right),
            (" to right", .right), (" right half", .right), (" right", .right),
            (" on the top half", .top), (" to the top half", .top), (" on the top", .top),
            (" to the top", .top), (" on top", .top), (" top half", .top),
            (" on the bottom half", .bottom), (" to the bottom half", .bottom), (" on the bottom", .bottom),
            (" to the bottom", .bottom), (" on bottom", .bottom), (" bottom half", .bottom),
        ]
        for (suffix, region) in sideSuffixes where bodyLow.hasSuffix(suffix) {
            // Bare "<app> left" without a verb only matches explicit "on the left" / "to the left" forms
            // (so "put Chrome on the left and Telegram on the right" parses the second clause cleanly).
            let explicitPreposition = suffix.hasPrefix(" on ") || suffix.hasPrefix(" to ") || suffix.hasSuffix(" half")
            guard hadPrefix || explicitPreposition else { continue }
            let appRaw = String(body.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
            let parsed = parseAppTarget(appRaw)
            if parsed.isValid { return (region, parsed.app) }
        }
        return nil
    }

    private static func parseWindowLayout(_ stripped: String) -> WindowLayout? {
        var trimmed = stripped.trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
        for prefix in ["i told you to ", "i asked you to ", "i meant "] where trimmed.lowercased().hasPrefix(prefix) {
            trimmed = String(trimmed.dropFirst(prefix.count))
            break
        }
        if trimmed.lowercased().hasPrefix("split the screen") {
            trimmed = "split screen" + trimmed.dropFirst("split the screen".count)
        } else if trimmed.lowercased().hasPrefix("раздели экран") {
            trimmed = "split screen" + trimmed.dropFirst("раздели экран".count)
        }
        let low = trimmed.lowercased()
        guard !low.isEmpty, !low.contains(" then ") else { return nil }

        // 1. Swap sides or minimize
        switch low {
        case "swap sides", "swap windows", "switch sides", "flip sides", "flip split view",
            "flip split screen", "swap split view", "swap split screen", "swap left and right",
            "switch left and right":
            return .swapSides
        case "minimize", "minimise", "minimize window", "minimise window", "minimize this",
            "minimize this window", "minimize the window":
            return .minimize(app: nil)
        default:
            break
        }
        for prefix in ["minimize ", "minimise "] where low.hasPrefix(prefix) {
            let parsed = parseAppTarget(String(trimmed.dropFirst(prefix.count)))
            if parsed.isValid { return .minimize(app: parsed.app) }
        }

        // 2. Explicit two-side phrasing: "put Chrome on the left and Telegram on the right"
        if let range = low.range(of: " and ") {
            let leftClause = String(trimmed[..<range.lowerBound])
            let rightClause = String(trimmed[range.upperBound...])
            if !rightClause.lowercased().contains(" and "),
                let a = parseSingleTile(leftClause),
                let b = parseSingleTile(rightClause)
            {
                if a.0 == .left && b.0 == .right { return .split(left: a.1, right: b.1) }
                if a.0 == .right && b.0 == .left { return .split(left: b.1, right: a.1) }
            }
        }

        // 2b. "half screen <app1> half screen <app2>" (and common speech mishearings "house screen" / "health screen"
        //     strictly when paired with two known apps, e.g. "half screen telegram house screen cloud").
        if let halfSplit = Self.parseHalfScreenSplit(trimmed) {
            return halfSplit
        }

        // 3. No-arg split view ("split view", "split screen", "side by side")
        switch low {
        case "split view", "split screen", "enter split view", "enter split screen",
            "open split view", "open split screen", "start split view", "start split screen",
            "turn on split view", "enable split view", "use split view",
            "side by side", "put side by side", "put them side by side", "tile side by side",
            "split windows", "tile windows":
            return .split(left: nil, right: nil)
        default:
            break
        }

        // 4. Split view with 1 or 2 apps:
        //    - "split view with Chrome and Telegram"
        //    - "split screen Chrome and Safari"
        //    - "open Chrome and Telegram in split view"
        //    - "put Chrome and Telegram side by side"
        //    - "split view with Telegram" (current app left + Telegram right)
        var splitRemainder: String?
        var requirePair = false

        let splitPrefixes = [
            "enter split view with ", "enter split screen with ",
            "open split view with ", "open split screen with ",
            "start split view with ", "start split screen with ",
            "split view between ", "split screen between ",
            "split view with ", "split screen with ",
            "split view of ", "split screen of ",
            "split view ", "split screen ",
            "side by side with ", "side by side ",
            "tile ", "split ",
        ]
        for prefix in splitPrefixes where low.hasPrefix(prefix) {
            splitRemainder = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            requirePair = (prefix == "split " || prefix == "tile ")
            break
        }

        if splitRemainder == nil {
            let splitSuffixes = [
                " in split view", " in split screen", " into split view", " into split screen",
                " side by side", " split view", " split screen",
            ]
            for suffix in splitSuffixes where low.hasSuffix(suffix) {
                var body = String(trimmed.dropLast(suffix.count)).trimmingCharacters(in: .whitespaces)
                let bodyLow = body.lowercased()
                for lead in ["open ", "put ", "show ", "view ", "place ", "tile ", "arrange "] where bodyLow.hasPrefix(lead) {
                    body = String(body.dropFirst(lead.count)).trimmingCharacters(in: .whitespaces)
                    break
                }
                splitRemainder = body
                break
            }
        }

        if let rawRest = splitRemainder {
            var rest = rawRest.trimmingCharacters(in: CharacterSet(charactersIn: " .?!"))
            let restLow = rest.lowercased()
            for trailing in [" side by side", " in split view", " in split screen"] where restLow.hasSuffix(trailing) {
                rest = String(rest.dropLast(trailing.count)).trimmingCharacters(in: .whitespaces)
                break
            }
            if let pair = spokenPair(rest) { return pair }
            if let sep = rest.lowercased().range(of: " and ")
                ?? rest.lowercased().range(of: " with ")
                ?? rest.lowercased().range(of: " и ")
            {
                let firstPart = String(rest[..<sep.lowerBound])
                let secondPart = String(rest[sep.upperBound...])
                if !secondPart.lowercased().contains(" and ") {
                    let a = parseAppTarget(firstPart)
                    let b = parseAppTarget(secondPart)
                    if a.isValid && b.isValid {
                        return .split(left: a.app, right: b.app)
                    }
                }
            } else if !requirePair {
                let single = parseAppTarget(rest)
                if single.isValid {
                    return .split(left: nil, right: single.app)
                }
            }
        }

        // 5. Single-window tiling / maximize / center
        if let (region, app) = parseSingleTile(trimmed) {
            return .tile(region, app: app)
        }
        return nil
    }
}

extension NaturalIntent {
    /// Parse "half screen Telegram half screen Claude" (and strict known-app mishearings like "house/health screen").
    private static func parseHalfScreenSplit(_ phrase: String) -> WindowLayout? {
        let norm = Request.normalize(phrase)
        let markers = ["half screen", "house screen", "health screen"]
        guard markers.contains(where: { norm.contains($0) }) else { return nil }
        // Split on any marker phrase into segments.
        var work = norm
        for m in markers {
            work = work.replacingOccurrences(of: m, with: "|")
        }
        let segments = work.split(separator: "|")
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        func knownApp(_ raw: String) -> String? {
            var s = raw
            for drop in ["and ", "with ", "the ", "on ", "left ", "right "] where s.hasPrefix(drop) {
                s = String(s.dropFirst(drop.count)).trimmingCharacters(in: .whitespaces)
            }
            for trail in [" and", " with"] where s.hasSuffix(trail) {
                s = String(s.dropLast(trail.count)).trimmingCharacters(in: .whitespaces)
            }
            if s == "cloud" { return "Claude" }
            return resolveAppAlias(s)
        }
        if segments.count == 2,
            let left = knownApp(segments[0]),
            let right = knownApp(segments[1]),
            left != right
        {
            return .split(left: left, right: right)
        }
        if segments.count == 1, norm.hasPrefix("half screen "), let app = knownApp(segments[0]) {
            return .tile(.left, app: app)
        }
        return nil
    }

    /// Only infer omitted conjunctions when both halves are known and there is exactly one reading.
    private static func spokenPair(_ phrase: String) -> WindowLayout? {
        let words = Request.normalize(phrase).split(separator: " ").map(String.init)
        guard (2...24).contains(words.count) else { return nil }
        func app(_ name: String) -> String? {
            return name == "cloud" ? "Claude" : resolveAppAlias(name)
        }
        // Treat spoken side markers as tokens, preserving their order relative to app names.
        var parts = [String]()
        var name = [String]()
        func flush() {
            if !name.isEmpty { parts.append(name.joined(separator: " ")); name.removeAll() }
        }
        if words.contains("left") || words.contains("right") {
            for word in words {
                switch word {
                case "left", "right": flush(); parts.append(word)
                case "on", "the", "and", "side", "hand", "half": flush()
                default: name.append(word)
                }
            }
            flush()
            guard parts.count == 4 else { return nil }
            let startsWithSide = ["left", "right"].contains(parts[0])
            let side = startsWithSide ? 0 : 1
            let first = parts[side], second = parts[side+2]
            guard Set([first,second]) == ["left","right"],
                  let a = app(parts[1-side]), let b = app(parts[3-side]), a != b else {return nil}
            return first == "left" ? .split(left: a, right: b) : .split(left: b, right: a)
        }
        var answers = [WindowLayout]()
        for i in 1..<words.count {
            let j = i + (words[i] == "and" || words[i] == "with" ? 1 : 0)
            if let a = app(words[..<i].joined(separator: " ")), let b = app(words[j...].joined(separator: " ")), a != b {
                answers.append(.split(left: a, right: b))
            }
        }
        return answers.count == 1 ? answers[0] : nil
    }

    /// Match a spoken tab query ("youtube", "cobalt", or slight speech typo "cobble") against browser tab titles.
    public static func matchTab(query: String, in titles: [String]) -> Int? {
        let q = Request.normalize(query)
        guard !q.isEmpty else { return nil }
        let normTitles = titles.map(Request.normalize)
        // 1. Exact match
        let exact = normTitles.indices.filter { normTitles[$0] == q }
        if exact.count == 1 { return exact[0] }
        // 2. Direct substring match
        let sub = normTitles.indices.filter { normTitles[$0].contains(q) }
        if sub.count == 1 { return sub[0] }
        // 3. Token overlap (all query tokens present in title)
        let qWords = q.split(separator: " ").map(String.init).filter { $0.count >= 2 }
        if !qWords.isEmpty {
            let allPresent = normTitles.indices.filter { idx in
                let tWords = Set(normTitles[idx].split(separator: " ").map(String.init))
                return qWords.allSatisfy { qw in tWords.contains(where: { $0 == qw || $0.hasPrefix(qw) }) }
            }
            if allPresent.count == 1 { return allPresent[0] }
            // 4. Fuzzy single-word/short-query edit-distance match for speech mishearings ("cobble" -> "cobalt")
            var bestIdx: Int?
            var bestDist = Int.max
            var tied = false
            for idx in normTitles.indices {
                let tWords = normTitles[idx].split(separator: " ").map(String.init).filter { $0.count >= 4 }
                var score = 0
                var matchedAll = true
                for qw in qWords {
                    guard qw.count >= 4 else { matchedAll = false; break }
                    let qChars = Array(qw)
                    let maxAllowed = qw.count >= 6 ? 2 : 1
                    var minD = Int.max
                    for tw in tWords {
                        let d = FuzzyText.distance(qChars, Array(tw))
                        if d < minD { minD = d }
                    }
                    if minD <= maxAllowed { score += minD } else { matchedAll = false; break }
                }
                if matchedAll {
                    if score < bestDist {
                        bestDist = score; bestIdx = idx; tied = false
                    } else if score == bestDist {
                        tied = true
                    }
                }
            }
            if !tied, let bestIdx { return bestIdx }
        }
        // If multiple tabs matched substring (e.g. two YouTube tabs), prefer the one whose title starts with q or the first match.
        if !sub.isEmpty {
            if let starts = sub.first(where: { normTitles[$0].hasPrefix(q) }) { return starts }
            return sub[0]
        }
        return nil
    }
}
