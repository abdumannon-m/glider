import Foundation

/// Compares spoken words with written ones, allowing for small mishearings.
enum FuzzyText {
    /// Edit distance, capped at 3 because anything further apart is a different word.
    static func distance(_ a: [Character], _ b: [Character]) -> Int {
        if abs(a.count - b.count) > 2 { return 3 }
        guard !a.isEmpty, !b.isEmpty else { return min(3, max(a.count, b.count)) }
        var previous = Array(0...b.count)
        for i in 1...a.count {
            var current = [i] + Array(repeating: 0, count: b.count)
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                current[j] = min(previous[j] + 1, current[j - 1] + 1, previous[j - 1] + cost)
            }
            previous = current
        }
        return previous[b.count]
    }

    /// Total distance when every spoken word appears in the title, otherwise nil.
    static func score(spoken: String, title: String) -> Int? {
        let filler: Set<String> = ["the", "a", "an", "of", "and", "with", "from", "by", "about", "in", "on", "video"]
        let all = Request.normalize(spoken).split(separator: " ").map(String.init)
        let meaningful = all.filter { !filler.contains($0) }
        let wanted = meaningful.isEmpty ? all : meaningful
        let words = Request.normalize(title).split(separator: " ").map(String.init)
        guard !wanted.isEmpty, !words.isEmpty else { return nil }
        var total = 0
        for word in wanted {
            if words.contains(word) { continue }
            let allowed = word.count >= 7 ? 2 : word.count >= 4 ? 1 : 0
            guard allowed > 0, !word.contains(where: \.isNumber),
                let best = words.map({ distance(Array(word), Array($0)) }).min(), best <= allowed
            else { return nil }
            total += best
        }
        return total
    }
}

/// A website Glider can search directly. To support another one, add a line to `all`.
public struct SearchSite: Equatable, Sendable {
    public let id: String
    public let label: String
    let spokenNames: [String]
    let domain: String
    let searchPrefix: String

    public static let all: [SearchSite] = [
        .init("google", "Google", ["google", "the web", "web", "the internet", "internet"], "google.com", "https://www.google.com/search?q="),
        .init("youtube", "YouTube", ["youtube", "you tube"], "youtube.com", "https://www.youtube.com/results?search_query="),
        .init("amazon", "Amazon", ["amazon"], "amazon.com", "https://www.amazon.com/s?k="),
        .init("wikipedia", "Wikipedia", ["wikipedia"], "wikipedia.org", "https://en.wikipedia.org/w/index.php?search="),
        .init("github", "GitHub", ["github"], "github.com", "https://github.com/search?q="),
        .init("reddit", "Reddit", ["reddit"], "reddit.com", "https://www.reddit.com/search/?q="),
        .init("x", "X", ["x", "twitter"], "x.com", "https://x.com/search?q="),
        .init("maps", "Google Maps", ["google maps", "maps"], "maps.google.com", "https://www.google.com/maps/search/"),
        .init("ebay", "eBay", ["ebay"], "ebay.com", "https://www.ebay.com/sch/i.html?_nkw="),
        .init("stackoverflow", "Stack Overflow", ["stack overflow", "stackoverflow"], "stackoverflow.com", "https://stackoverflow.com/search?q="),
        .init("duckduckgo", "DuckDuckGo", ["duckduckgo", "duck duck go"], "duckduckgo.com", "https://duckduckgo.com/?q="),
        .init("bing", "Bing", ["bing"], "bing.com", "https://www.bing.com/search?q="),
    ]

    /// Pages whose headings are the results the person means by "the first one".
    static let searchEngines: Set<String> = ["google", "duckduckgo", "bing"]

    private init(_ id: String, _ label: String, _ spokenNames: [String], _ domain: String, _ searchPrefix: String) {
        (self.id, self.label, self.spokenNames, self.domain, self.searchPrefix) = (id, label, spokenNames, domain, searchPrefix)
    }

    public static func named(_ name: String) -> SearchSite? {
        let key = name.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " .?!,"))
        return all.first { $0.id == key || $0.spokenNames.contains(key) }
    }

    /// The site a page belongs to. `youtube.com.example.org` is not YouTube.
    public static func at(_ url: URL) -> SearchSite? {
        guard let host = url.host?.lowercased() else { return nil }
        return all.first { host == $0.domain || host.hasSuffix("." + $0.domain) }
    }

    public func url(for query: String) -> URL? {
        let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")
        guard let encoded = query.addingPercentEncoding(withAllowedCharacters: plain) else { return nil }
        return URL(string: searchPrefix + encoded)
    }
}

/// The web page in front, as far as Glider knows it.
public struct PageContext: Equatable, Sendable {
    public let url: URL?
    public let isBlank: Bool
    public init(url: URL?, isBlank: Bool) {
        self.url = url
        self.isBlank = isBlank
    }
}

/// "the third video", "the video with Dr. Comet", "the first one".
public struct PickRequest: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case video, result, link, any }
    public enum Target: Equatable, Sendable {
        /// 1 is the first; -1 is the last.
        case position(Int)
        case title(String)
    }
    public let kind: Kind
    public let target: Target
    /// Search YouTube when the page in front does not show it.
    public let orSearch: Bool
    public init(_ kind: Kind, _ target: Target, orSearch: Bool = false) {
        self.kind = kind
        self.target = target
        self.orSearch = orSearch
    }
}

/// One link on the page in front, read through Accessibility.
public struct PageLink: Equatable, Sendable {
    public let title: String
    public let url: URL
    public let rect: CGRect
    /// The link is a heading, which is how search pages mark a result's title.
    public let isHeading: Bool
    public init(title: String, url: URL, rect: CGRect, isHeading: Bool) {
        self.title = title
        self.url = url
        self.rect = rect
        self.isHeading = isHeading
    }

    /// The video this link plays, or nil. Shorts and channels are not videos here.
    public var videoID: String? {
        guard SearchSite.at(url)?.id == "youtube", url.path == "/watch" else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "v" }?.value
    }
}

/// Chooses a link without an AI model. It returns nil rather than guess.
public enum PageLinks {
    public static func videos(in links: [PageLink], page: URL?) -> [PageLink] {
        let playing = page.flatMap { PageLink(title: "", url: $0, rect: .zero, isHeading: false).videoID }
        var order: [String] = []
        var best: [String: PageLink] = [:]
        for link in links {
            guard let id = link.videoID, id != playing, !link.title.hasPrefix("Mix - ") else { continue }
            // The thumbnail's own label is only a duration, so the title link wins.
            guard let known = best[id] else {
                best[id] = link
                order.append(id)
                continue
            }
            if isBetterTitle(link, than: known) { best[id] = link }
        }
        return inReadingOrder(order.compactMap { best[$0] }.filter { $0.title.contains(where: \.isLetter) })
    }

    static func results(in links: [PageLink], page: URL?) -> [PageLink] {
        guard let page, let engine = SearchSite.at(page), SearchSite.searchEngines.contains(engine.id) else { return [] }
        var seen = Set<URL>()
        return inReadingOrder(
            links.filter { link in
                guard link.isHeading, !link.title.isEmpty, let host = link.url.host?.lowercased() else { return false }
                let isAd = host.hasSuffix("googleadservices.com") || host.hasSuffix("doubleclick.net") || link.url.path.hasPrefix("/aclk")
                return !isAd && SearchSite.at(link.url) != engine && seen.insert(link.url).inserted
            })
    }

    /// Whether the browser really left for a new page. A press of Return alone proves nothing.
    public static func hasArrived(at target: URL, from before: URL?, now: URL?) -> Bool {
        guard let now else { return false }
        return now != before || now == target
    }

    /// Whether a page shows YouTube's results for this search, not an earlier one.
    public static func isYouTubeResults(_ url: URL, for query: String) -> Bool {
        guard SearchSite.at(url)?.id == "youtube", url.path == "/results",
            let shown = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?
                .first(where: { $0.name == "search_query" })?.value
        else { return false }
        return Request.normalize(shown.replacingOccurrences(of: "+", with: " ")) == Request.normalize(query)
    }

    /// - Parameter visible: the window's area. Counting starts at the first item not scrolled above it.
    public static func pick(_ request: PickRequest, in links: [PageLink], page: URL?, visible: CGRect? = nil) -> PageLink? {
        let pool: [PageLink]
        switch request.kind {
        case .video: pool = videos(in: links, page: page)
        case .result, .any:
            let videos = videos(in: links, page: page)
            pool = videos.isEmpty ? results(in: links, page: page) : videos
        case .link:
            if case .position = request.target { pool = results(in: links, page: page) } else { pool = links }
        }
        switch request.target {
        case .position(let n):
            let start = visible.flatMap { area in pool.firstIndex { $0.rect.minY >= area.minY } } ?? 0
            let pool = Array(pool[start...])
            let index = n < 0 ? pool.count + n : n - 1
            return pool.indices.contains(index) ? pool[index] : nil
        case .title(let spoken):
            let scored = pool.compactMap { link in FuzzyText.score(spoken: spoken, title: link.title).map { (link, $0) } }
            guard let lowest = scored.map(\.1).min() else { return nil }
            var matches = scored.filter { $0.1 == lowest }.map(\.0)
            // A page lists its best videos first. Ordinary links have no such order, so a tie is not a match.
            if request.kind == .video { return matches.first }
            let exact = matches.filter { Request.normalize($0.title) == Request.normalize(spoken) }
            if !exact.isEmpty { matches = exact }
            return Set(matches.map(\.url)).count == 1 ? matches.first : nil
        }
    }

    private static func isBetterTitle(_ link: PageLink, than known: PageLink) -> Bool {
        if link.isHeading != known.isHeading { return link.isHeading }
        let letters = link.title.contains(where: \.isLetter), knownLetters = known.title.contains(where: \.isLetter)
        if letters != knownLetters { return letters }
        return false
    }

    /// Left to right, then down. Links whose tops are within 40 points share a row.
    private static func inReadingOrder(_ links: [PageLink]) -> [PageLink] {
        var rows: [[PageLink]] = []
        for link in links.sorted(by: { $0.rect.minY < $1.rect.minY }) {
            if let top = rows.last?.first?.rect.minY, link.rect.minY - top <= 40 {
                rows[rows.count - 1].append(link)
            } else {
                rows.append([link])
            }
        }
        return rows.flatMap { $0.sorted { $0.rect.minX < $1.rect.minX } }
    }
}

extension NaturalIntent {
    private static let browserNames = [
        "safari": "Safari", "chrome": "Google Chrome", "google chrome": "Google Chrome", "firefox": "Firefox",
        "edge": "Microsoft Edge", "microsoft edge": "Microsoft Edge", "brave": "Brave Browser", "arc": "Arc",
    ]

    /// "open YouTube in Safari" is two steps: open Safari, then YouTube. nil when the rest is not a web request,
    /// because "open the settings in Chrome" means something inside Chrome.
    public static func browserFirst(_ text: String) -> [String]? {
        var words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        if words.last?.lowercased() == "browser" { words.removeLast() }
        guard let link = words.lastIndex(where: { ["in", "on", "with", "using"].contains($0.lowercased()) }), link >= 2 else { return nil }
        let name = words[(link + 1)...].map { $0.lowercased() }.filter { $0 != "the" && $0 != "my" }.joined(separator: " ")
        let rest = words[..<link].joined(separator: " ")
        guard let browser = browserNames[name] else { return nil }
        switch NaturalIntent(rest) {
        case .openURL, .search, .playYouTube: return ["open \(browser)", rest]
        default: return nil
        }
    }

    /// Steps that "again" and "a little more" can repeat.
    public var isRepeatable: Bool {
        switch self {
        case .scroll, .editKey(.undo), .editKey(.paste), .browserNav(.zoomIn), .browserNav(.zoomOut), .browserNav(.nextTab),
            .browserNav(.previousTab), .browserNav(.back):
            return true
        case .media(let key): return key != .playPause && key != .mute
        default: return false
        }
    }

    /// Fits a request to the page in front. nil means only the screen can answer it.
    public func localized(on page: PageContext?) -> NaturalIntent? {
        guard case .search(let query, nil) = self else { return self }
        guard let page else { return nil }
        if let url = page.url, let site = SearchSite.at(url) { return .search(query, site: site) }
        return page.isBlank ? .search(query, site: SearchSite.named("google")) : nil
    }

    /// Requests whose words are free text: searches, things to play, and links picked by position or title.
    static func parseWebCommand(_ command: String) -> NaturalIntent? {
        let text = command.trimmingCharacters(in: CharacterSet(charactersIn: " .?!,"))
        let low = text.lowercased()
        guard text.count <= 180, !low.contains(" then "), !startsAnotherCommand(low), !UtteranceJoiner.endsMidPhrase(low)
        else { return nil }
        return parsePick(text) ?? parsePlay(text) ?? parseSearch(text)
    }

    /// "search for rockets and play the first one" is two commands; "salt and pepper" is one phrase.
    private static func startsAnotherCommand(_ low: String) -> Bool {
        let words = low.split(whereSeparator: \.isWhitespace).map(String.init)
        return zip(words, words.dropFirst()).contains { $0 == "and" && StreamingClauseSplitter.actionStarters.contains($1) }
    }

    private static func dropping(_ prefixes: [String], from text: String) -> String? {
        let low = text.lowercased()
        guard let p = prefixes.first(where: low.hasPrefix) else { return nil }
        let rest = text.dropFirst(p.count).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? nil : rest
    }

    private static func droppingSuffix(_ suffixes: [String], from text: String) -> String? {
        let low = text.lowercased()
        guard let s = suffixes.first(where: low.hasSuffix) else { return nil }
        let rest = text.dropLast(s.count).trimmingCharacters(in: .whitespaces)
        return rest.isEmpty ? nil : rest
    }

    // MARK: Picking

    private static let ordinals: [String: Int] = [
        "first": 1, "1st": 1, "second": 2, "2nd": 2, "third": 3, "3rd": 3, "fourth": 4, "4th": 4, "fifth": 5, "5th": 5,
        "sixth": 6, "seventh": 7, "eighth": 8, "ninth": 9, "tenth": 10, "last": -1, "top": 1,
    ]
    private static let numbers: [String: Int] = [
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
    ]
    private static func pickKind(_ word: String) -> PickRequest.Kind? {
        switch word {
        case "video", "videos", "clip": return .video
        case "result", "results": return .result
        case "link": return .link
        case "one": return .any
        default: return nil
        }
    }

    private static func parsePick(_ text: String) -> NaturalIntent? {
        let playVerbs = ["play ", "watch "]
        let verbs = playVerbs + ["open up ", "open ", "click on ", "click ", "select ", "choose ", "pick "]
        guard var rest = dropping(verbs, from: text) else { return nil }
        let plays = playVerbs.contains { text.lowercased().hasPrefix($0) }
        rest = dropping(["the "], from: rest) ?? rest
        let words = rest.lowercased().split(separator: " ").map(String.init)

        // "first video", "second one", "video number 4"
        if words.count == 2, let n = ordinals[words[0]], let kind = pickKind(words[1]) { return .pickItem(.init(kind, .position(n))) }
        if (2...3).contains(words.count), let kind = pickKind(words[0]), kind != .any,
            words.count == 2 || words[1] == "number",
            let n = Int(words[words.count - 1]) ?? numbers[words[words.count - 1]], (1...30).contains(n)
        {
            return .pickItem(.init(kind, .position(n)))
        }

        // "video with Dr. Comet", "link about pricing". "with the green car" describes a picture, not a title.
        if words.count >= 3, let kind = pickKind(words[0]), kind != .any,
            ["with", "about", "called", "named", "titled", "by", "from", "of"].contains(words[1]),
            !(words[1] == "with" && ["the", "a", "an"].contains(words[2]))
        {
            let title = rest.split(separator: " ").dropFirst(2).joined(separator: " ")
            guard !pointsAtScreen(title) else { return nil }
            return .pickItem(.init(kind, .title(title), orSearch: plays && kind == .video))
        }
        // "Polestar 4 video"
        if let title = droppingSuffix([" video"], from: rest), !pointsAtScreen(title), ordinals[words[0]] == nil {
            return .pickItem(.init(.video, .title(title), orSearch: plays && !namesAColour(title)))
        }
        return nil
    }

    private static func namesAColour(_ text: String) -> Bool {
        let colours: Set<String> = [
            "red", "green", "blue", "yellow", "orange", "purple", "pink", "white", "black", "silver", "gold", "grey", "gray", "brown",
        ]
        return text.lowercased().split(separator: " ").contains { colours.contains(String($0)) }
    }

    /// Words that refer to something already on screen, so no search can replace looking.
    private static func pointsAtScreen(_ text: String) -> Bool {
        let pointers: Set<String> = [
            "it", "this", "that", "these", "those", "them", "one", "here", "again", "next", "previous", "audio", "voice",
            "message", "recording", "memo", "file", "files", "chat", "game", "games", "chess", "out", "new", "my",
        ]
        return text.lowercased().split(separator: " ").contains { pointers.contains(String($0)) }
    }

    // MARK: Playing

    private static func parsePlay(_ text: String) -> NaturalIntent? {
        guard var rest = dropping(["play me ", "play ", "watch "], from: text) else { return nil }
        if let query = droppingSuffix([" on youtube", " from youtube"], from: rest) { return .playYouTube(query: query) }
        rest = dropping(["the ", "some ", "a "], from: rest) ?? rest
        if let query = musicQuery(rest) { return .playYouTube(query: query) }
        let generic: Set<String> = ["music", "song", "songs", "video", "videos", "something", "movie", "movies", "film", "pause"]
        let first = rest.lowercased().split(separator: " ").first.map(String.init) ?? ""
        // "the video with the green car" describes a picture, which only the screen can answer.
        guard !generic.contains(rest.lowercased()), pickKind(first) == nil, !pointsAtScreen(rest), !namesAPlace(rest)
        else { return nil }
        return .pickItem(.init(.video, .title(rest), orSearch: true))
    }

    /// "songs from the movie Interstellar" → "Interstellar songs"
    private static func musicQuery(_ text: String) -> String? {
        for noun in ["music", "songs", "song", "soundtrack"] {
            guard let rest = dropping(["from", "for", "of", "by"].map { "\(noun) \($0) " }, from: text) else { continue }
            let name = dropping(["the movie ", "the film ", "movie ", "film ", "the "], from: rest) ?? rest
            return pointsAtScreen(name) ? nil : "\(name) \(noun)"
        }
        return nil
    }

    /// "…in Telegram", "…on Spotify", "…in the chat": the request belongs to that place, not to a web search.
    private static func namesAPlace(_ text: String) -> Bool {
        let low = " " + text.lowercased()
        if [" in the ", " in this ", " in my ", " on the ", " on this ", " on my "].contains(where: low.contains) { return true }
        for word in [" in ", " on "] {
            guard let range = low.range(of: word, options: .backwards) else { continue }
            if resolveAppAlias(String(low[range.upperBound...])) != nil { return true }
        }
        return false
    }

    // MARK: Searching

    private static func parseSearch(_ text: String) -> NaturalIntent? {
        if let rest = dropping(["find me ", "find ", "look for "], from: text) {
            let what = dropping(["some ", "the "], from: rest) ?? rest
            if let query = musicQuery(what) { return .search(query, site: SearchSite.named("youtube")) }
            guard let (query, site) = splittingSite(rest) else { return nil }
            let controls = ["button", "tab", "menu", "icon", "field", "link", "page", "setting", "settings"]
            guard !controls.contains(where: { query.lowercased().hasSuffix(" " + $0) }) else { return nil }
            return .search(query, site: site)
        }
        guard var query = dropping(["search up ", "search ", "look up "], from: text) else { return nil }
        if let plain = dropping(["for "], from: query) {
            query = plain
        } else if let range = query.range(of: " for ", options: .caseInsensitive) {
            // "search Wikipedia for black holes", but not "search files for invoice"
            guard let site = SearchSite.named(String(query[..<range.lowerBound])) else { return nil }
            return .search(String(query[range.upperBound...]), site: site)
        }
        if let (rest, site) = splittingSite(query) { return .search(rest, site: site) }
        let first = query.lowercased().split(separator: " ").first.map(String.init) ?? ""
        guard !["", "in", "on", "bar", "field", "box", "for", "files", "mail", "email", "messages"].contains(first),
            SearchSite.named(query) == nil, !pointsAtScreen(query), !namesAPlace(query)
        else { return nil }
        return .search(query, site: nil)
    }

    private static func splittingSite(_ text: String) -> (String, SearchSite)? {
        guard let range = text.range(of: " on ", options: [.backwards, .caseInsensitive]),
            let site = SearchSite.named(String(text[range.upperBound...]))
        else { return nil }
        let query = String(text[..<range.lowerBound])
        return query.isEmpty || pointsAtScreen(query) ? nil : (query, site)
    }
}
