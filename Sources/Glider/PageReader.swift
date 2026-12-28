import AppKit
import ApplicationServices
import GliderCore

/// The web page in front, read through Accessibility: its address and its links. Nothing leaves the Mac.
struct PageReader {
    struct Found {
        let link: PageLink
        fileprivate let element: AXUIElement
        /// Presses the link itself, so the page reacts exactly as it does to a click.
        func press() -> Bool { AXUIElementPerformAction(element, kAXPressAction as CFString) == .success }
    }

    private let area: AXUIElement

    init?(pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let area = Self.areaAroundFocus(app) ?? Self.firstArea(in: app) else { return nil }
        self.area = area
    }

    var url: URL? { Self.value(area, "AXURL") as? URL }

    /// False only while the browser says the page is still loading.
    var isLoaded: Bool { (Self.value(area, "AXLoaded") as? NSNumber)?.boolValue ?? true }

    /// Titles on YouTube and on search pages are headings, and there are few of them, so this takes about 10 ms.
    func headingLinks() -> [Found] {
        search("AXHeadingSearchKey", limit: 120).compactMap { heading in
            guard let link = Self.linkInside(heading, depth: 3) ?? Self.linkAround(heading) else { return nil }
            let head = Self.details(heading), body = Self.details(link)
            guard let url = body.url, let rect = head.rect ?? body.rect else { return nil }
            return Found(
                link: PageLink(title: head.title.isEmpty ? body.title : head.title, url: url, rect: rect, isHeading: true),
                element: link)
        }
    }

    /// Every link on the page. Slower, so only for what the headings do not show.
    func allLinks() -> [Found] {
        search("AXLinkSearchKey", limit: 300).compactMap { link in
            let body = Self.details(link)
            guard let url = body.url, let rect = body.rect, !body.title.isEmpty else { return nil }
            return Found(link: PageLink(title: body.title, url: url, rect: rect, isHeading: false), element: link)
        }
    }

    // MARK: Accessibility calls

    private static func value(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, key as CFString, &result) == .success ? result : nil
    }

    private static func related(_ element: AXUIElement, _ key: String) -> AXUIElement? {
        guard let value = value(element, key), CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }

    private static func children(_ element: AXUIElement) -> [AXUIElement] { value(element, "AXChildren") as? [AXUIElement] ?? [] }
    private static func role(_ element: AXUIElement) -> String { value(element, "AXRole") as? String ?? "" }

    /// One round trip for everything needed about a link.
    private static func details(_ element: AXUIElement) -> (title: String, url: URL?, rect: CGRect?) {
        var raw: CFArray?
        let keys = ["AXTitle", "AXDescription", "AXURL", "AXPosition", "AXSize"] as CFArray
        guard AXUIElementCopyMultipleAttributeValues(element, keys, [], &raw) == .success,
            let values = raw as? [AnyObject], values.count == 5
        else { return ("", nil, nil) }
        let title = [values[0], values[1]].compactMap { $0 as? String }.first { !$0.isEmpty } ?? ""
        var origin = CGPoint.zero, size = CGSize.zero
        let hasRect =
            CFGetTypeID(values[3]) == AXValueGetTypeID() && CFGetTypeID(values[4]) == AXValueGetTypeID()
            && AXValueGetValue(values[3] as! AXValue, .cgPoint, &origin) && AXValueGetValue(values[4] as! AXValue, .cgSize, &size)
        return (title, values[2] as? URL, hasRect ? CGRect(origin: origin, size: size) : nil)
    }

    private func search(_ key: String, limit: Int) -> [AXUIElement] {
        let query: [String: Any] = ["AXDirection": "AXDirectionNext", "AXResultsLimit": limit, "AXSearchKey": key]
        var result: CFTypeRef?
        let status = AXUIElementCopyParameterizedAttributeValue(
            area, "AXUIElementsForSearchPredicate" as CFString, query as CFDictionary, &result)
        return status == .success ? result as? [AXUIElement] ?? [] : []
    }

    private static func linkInside(_ element: AXUIElement, depth: Int) -> AXUIElement? {
        guard depth > 0 else { return nil }
        for child in children(element).prefix(6) {
            if role(child) == "AXLink" { return child }
            if let link = linkInside(child, depth: depth - 1) { return link }
        }
        return nil
    }

    private static func linkAround(_ element: AXUIElement) -> AXUIElement? {
        var current = element
        for _ in 0..<3 {
            guard let parent = related(current, "AXParent") else { return nil }
            if role(parent) == "AXLink" { return parent }
            current = parent
        }
        return nil
    }

    /// The outermost page around the keyboard focus. An embedded frame is a page inside it.
    private static func areaAroundFocus(_ app: AXUIElement) -> AXUIElement? {
        guard var current = related(app, "AXFocusedUIElement") else { return nil }
        var area: AXUIElement?
        for _ in 0..<40 {
            if role(current) == "AXWebArea" { area = current }
            guard let parent = related(current, "AXParent") else { break }
            current = parent
        }
        return area
    }

    private static func firstArea(in app: AXUIElement) -> AXUIElement? {
        guard let window = related(app, "AXFocusedWindow") ?? related(app, "AXMainWindow") else { return nil }
        let skipped: Set<String> = ["AXToolbar", "AXButton", "AXStaticText", "AXTextField", "AXRadioButton", "AXImage", "AXMenuButton"]
        var queue = [window], visited = 0
        while visited < queue.count, visited < 400 {
            let element = queue[visited]
            visited += 1
            let role = role(element)
            if role == "AXWebArea" { return element }
            if !skipped.contains(role) { queue += children(element).prefix(40) }
        }
        return nil
    }

    // MARK: Address bar

    static func addressFieldIsFocused(pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        guard let field = related(app, "AXFocusedUIElement") else { return false }
        return role(field) == "AXTextField" && areaAroundFocus(app) == nil
    }

    /// Set the entire address to avoid inline completion of a partially typed URL.
    static func fillAddress(_ url: URL, pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let field = related(app, "AXFocusedUIElement"), role(field) == "AXTextField",
            areaAroundFocus(app) == nil,  // a text field on the page itself is not the address bar
            AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, url.absoluteString as CFString) == .success
        else { return false }
        return value(field, "AXValue") as? String == url.absoluteString
    }

    // MARK: Windows

    /// Presses the red button of an app's front window. False when there is no window to close.
    static func closeFrontWindow(pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let window = related(app, "AXFocusedWindow") ?? related(app, "AXMainWindow"),
            let button = related(window, "AXCloseButton")
        else { return false }
        return AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
    }
}
