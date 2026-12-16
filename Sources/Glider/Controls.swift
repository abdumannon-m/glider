import AppKit
import ApplicationServices
import GliderCore

enum AX {
    static func get(_ e: AXUIElement, _ key: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(e, key as CFString, &result) == .success else { return nil }
        return result
    }
    static func element(_ e: AXUIElement, _ key: String) -> AXUIElement? {
        guard let v = get(e, key), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return (v as! AXUIElement)
    }
    static func text(_ e: AXUIElement, _ key: String) -> String? { get(e, key) as? String }
    static func rect(_ e: AXUIElement) -> CGRect? {
        var p = CGPoint.zero
        var s = CGSize.zero
        guard let a = get(e, "AXPosition"), let b = get(e, "AXSize"),
            CFGetTypeID(a) == AXValueGetTypeID(), CFGetTypeID(b) == AXValueGetTypeID(),
            AXValueGetValue(a as! AXValue, .cgPoint, &p), AXValueGetValue(b as! AXValue, .cgSize, &s),
            s.width > 0, s.height > 0
        else { return nil }
        return CGRect(origin: p, size: s)
    }
    static func bool(_ e: AXUIElement, _ key: String) -> Bool? { (get(e, key) as? NSNumber)?.boolValue }
    static func state(_ e: AXUIElement) -> Bool? {
        guard let n = get(e, "AXValue") as? NSNumber, [0, 1].contains(n.intValue) else { return nil }
        return n.boolValue
    }
    static func title(_ e: AXUIElement) -> String {
        for key in ["AXTitle", "AXDescription", "AXPlaceholderValue"] {
            if let s = text(e, key), !s.isEmpty { return s }
        }
        if let label = element(e, "AXTitleUIElement"), let s = text(label, "AXValue") { return s }
        if text(e, "AXRole") == "AXStaticText" { return text(e, "AXValue") ?? "" }
        return ""
    }
    static func hit(_ p: CGPoint) -> AXUIElement? {
        var result: AXUIElement?
        AXUIElementCopyElementAtPosition(AXUIElementCreateSystemWide(), Float(p.x), Float(p.y), &result)
        return result
    }
    static func focusedElement() -> AXUIElement? {
        element(AXUIElementCreateSystemWide(), "AXFocusedUIElement")
    }
    static func ownerBundle(_ e: AXUIElement) -> String? {
        var pid: pid_t = 0
        guard AXUIElementGetPid(e, &pid) == .success else { return nil }
        return NSRunningApplication(processIdentifier: pid)?.bundleIdentifier
    }
    static func owns(_ e: AXUIElement, _ hit: AXUIElement) -> Bool {
        var current: AXUIElement? = hit
        for _ in 0..<10 {
            guard let c = current else { break }
            if CFEqual(c, e) { return true }
            current = element(c, "AXParent")
        }
        return false
    }
    static func role(_ e: AXUIElement) -> Role? {
        if text(e, "AXSubrole") == "AXSecureTextField" { return nil }
        return roleNamed(text(e, "AXRole"))
    }
    static func roleNamed(_ name: String?) -> Role? {
        switch name {
        case "AXButton", "AXMenuButton", "AXPopUpButton", "AXMenuItem": return .button
        case "AXRadioButton", "AXTab": return .tab
        case "AXTextField", "AXTextArea", "AXComboBox": return .field
        case "AXCheckBox", "AXSwitch": return .toggle
        case "AXRow": return .row
        case "AXLink": return .link
        default: return nil
        }
    }
    private static let unlockLock = NSLock()
    private static var unlockedPIDs = Set<pid_t>()
    static func enableManualAccessibility(pid: pid_t, app: AXUIElement) {
        let shouldSet = unlockLock.withLock { unlockedPIDs.insert(pid).inserted }
        guard shouldSet else { return }
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }
    static func actions(_ e: AXUIElement) -> [String] {
        var a: CFArray?
        AXUIElementCopyActionNames(e, &a)
        return a as? [String] ?? []
    }
    static func primaryWindow(pid: pid_t) -> AXUIElement? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.35)
        for key in ["AXFocusedWindow", "AXMainWindow"] {
            if let w = element(app, key),
                text(w, "AXSubrole") == "AXStandardWindow" || rect(w) != nil
            {
                return w
            }
        }
        if let list = get(app, "AXWindows") as? [AXUIElement] {
            if let standard = list.first(where: { text($0, "AXSubrole") == "AXStandardWindow" }) {
                return standard
            }
            if let sized = list.first(where: { rect($0) != nil }) {
                return sized
            }
            return list.first
        }
        return nil
    }
    static func windowFrame(pid: pid_t) -> CGRect? {
        primaryWindow(pid: pid).flatMap(rect)
    }
    static func windowTitle(pid: pid_t) -> String? {
        primaryWindow(pid: pid).flatMap { text($0, "AXTitle") }
    }
    /// Collects readable text snippets from the focused window (articles, tables, emails) for Q&A,
    /// skipping password fields and obvious secrets. Bounded for speed (<80 ms).
    static func visiblePageText(pid: pid_t, maxChars: Int = 2400) -> String {
        guard let root = primaryWindow(pid: pid) else { return "" }
        var queue: [AXUIElement] = [root]
        var visited = 0
        var chunks: [String] = []
        var seen = Set<String>()
        var total = 0
        let deadline = ProcessInfo.processInfo.systemUptime + 0.12
        while !queue.isEmpty && visited < 450 && total < maxChars && ProcessInfo.processInfo.systemUptime < deadline {
            let node = queue.removeFirst()
            visited += 1
            let role = text(node, "AXRole") ?? ""
            let subrole = text(node, "AXSubrole") ?? ""
            if role == "AXSecureTextField" || subrole == "AXSecureTextField" { continue }
            if ["AXStaticText", "AXTextArea", "AXHeading", "AXCell", "AXLink"].contains(role) {
                let raw = (text(node, "AXValue") ?? title(node))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: "\n", with: " ")
                if raw.count >= 2 && !raw.lowercased().contains("sk-") && !raw.contains("••••") && seen.insert(raw).inserted {
                    chunks.append(raw)
                    total += raw.count + 1
                }
            }
            if let children = get(node, "AXChildren") as? [AXUIElement] {
                for c in children.prefix(40) where queue.count < 500 {
                    queue.append(c)
                }
            }
        }
        return String(chunks.joined(separator: " · ").prefix(maxChars))
    }
    static func isEditableFocusedElement(pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        guard let el = element(app, "AXFocusedUIElement") ?? focusedElement() else { return false }
        let role = text(el, "AXRole") ?? ""
        let subrole = text(el, "AXSubrole") ?? ""
        if role == "AXSecureTextField" || subrole == "AXSecureTextField" { return false }
        if ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role) || subrole == "AXSearchField" {
            return true
        }
        // Web/Electron contentEditable boxes (e.g. Telegram, Claude, ChatGPT, Notion) often report AXGroup/AXWebArea
        // with a valid AXSelectedTextRange or AXInsertionPointLineNumber.
        if role == "AXGroup" || role == "AXWebArea" || role == "AXStaticText" {
            if get(el, "AXInsertionPointLineNumber") != nil { return true }
            var settable: DarwinBoolean = false
            if AXUIElementIsAttributeSettable(el, "AXValue" as CFString, &settable) == .success && settable.boolValue {
                return true
            }
        }
        return false
    }
    /// Reads current text of the focused editable non-password element (if exposed by the app).
    static func focusedEditableText(pid: pid_t, maxChars: Int = 1200) -> String? {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        guard let el = element(app, "AXFocusedUIElement") ?? focusedElement() else { return nil }
        let role = text(el, "AXRole") ?? ""
        let subrole = text(el, "AXSubrole") ?? ""
        if role == "AXSecureTextField" || subrole == "AXSecureTextField" { return nil }
        guard let val = text(el, "AXValue"), !val.isEmpty else { return nil }
        return String(val.suffix(maxChars))
    }
    static func exitFullScreenIfNeeded(pid: pid_t) -> Bool {
        guard let win = primaryWindow(pid: pid) else { return false }
        if bool(win, "AXFullScreen") == true {
            AXUIElementSetAttributeValue(win, "AXFullScreen" as CFString, kCFBooleanFalse)
            return true
        }
        return false
    }
    @discardableResult
    static func minimizeWindow(pid: pid_t) -> Bool {
        guard let win = primaryWindow(pid: pid) else { return false }
        return AXUIElementSetAttributeValue(win, "AXMinimized" as CFString, kCFBooleanTrue) == .success
    }
    @discardableResult
    static func setWindowFrame(pid: pid_t, frame: CGRect) -> Bool {
        guard let win = primaryWindow(pid: pid) else { return false }
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.4)
        if bool(win, "AXMinimized") == true {
            AXUIElementSetAttributeValue(win, "AXMinimized" as CFString, kCFBooleanFalse)
        }
        let hadEnhancedUI = bool(app, "AXEnhancedUserInterface") == true
        if hadEnhancedUI {
            AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
        }
        defer {
            if hadEnhancedUI {
                AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            }
        }
        var size = frame.size
        var origin = frame.origin
        var ok = false
        if let sVal = AXValueCreate(.cgSize, &size),
            AXUIElementSetAttributeValue(win, "AXSize" as CFString, sVal) == .success
        {
            ok = true
        }
        if let pVal = AXValueCreate(.cgPoint, &origin),
            AXUIElementSetAttributeValue(win, "AXPosition" as CFString, pVal) == .success
        {
            ok = true
        }
        if let sVal2 = AXValueCreate(.cgSize, &size),
            AXUIElementSetAttributeValue(win, "AXSize" as CFString, sVal2) == .success
        {
            ok = true
        }
        AXUIElementPerformAction(win, "AXRaise" as CFString)
        return ok
    }
    static func recentVisibleAppPIDs(excluding: Set<pid_t>, preferredOrder: [pid_t] = []) -> [pid_t] {
        func collect(options: CGWindowListOption, allowHidden: Bool) -> [pid_t] {
            guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
            var seen = excluding
            var pids: [pid_t] = []
            for w in list {
                guard (w[kCGWindowLayer as String] as? Int) == 0,
                    let pid = w[kCGWindowOwnerPID as String] as? pid_t,
                    !seen.contains(pid),
                    let boundsDict = w[kCGWindowBounds as String] as? [String: Any],
                    let rect = CGRect(dictionaryRepresentation: boundsDict as CFDictionary),
                    rect.width >= 140, rect.height >= 140,
                    let app = NSRunningApplication(processIdentifier: pid),
                    app.activationPolicy == .regular, !app.isTerminated,
                    (allowHidden || !app.isHidden)
                else { continue }
                seen.insert(pid)
                pids.append(pid)
            }
            return pids
        }
        var pids = collect(options: [.optionOnScreenOnly, .excludeDesktopElements], allowHidden: false)
        // With Stage Manager or minimized/other-space windows, only 1 app is on-screen at a time.
        // Fall back to all regular app windows, preferring exact MRU activation history first.
        if pids.count < 2 {
            let allWindowPIDs = collect(options: [.excludeDesktopElements], allowHidden: true)
            let available = Set(allWindowPIDs)
            for mru in preferredOrder where available.contains(mru) && !excluding.contains(mru) && !pids.contains(mru) {
                pids.append(mru)
            }
            for pid in allWindowPIDs where !pids.contains(pid) {
                pids.append(pid)
            }
        }
        return pids
    }
}

struct Focus {
    let pid: pid_t
    let app: AXUIElement
    let window: AXUIElement?
    let bounds: CGRect?
    let display: CGDirectDisplayID
    let displayBounds: CGRect
    let bundle: String
    init?() {
        guard let front = NSWorkspace.shared.frontmostApplication,
            front.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return nil }
        pid = front.processIdentifier
        bundle = front.bundleIdentifier ?? front.localizedName ?? "app"
        app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        if AXIsProcessTrusted() { AX.enableManualAccessibility(pid: pid, app: app) }
        window = AXIsProcessTrusted() ? AX.element(app, "AXFocusedWindow") : nil
        bounds = window.flatMap(AX.rect)
        display = ScreenCapturer.displayUnderPointer()
        displayBounds = CGDisplayBounds(display)
    }
    func valid() -> Bool {
        guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid,
            ScreenCapturer.displayUnderPointer() == display, CGDisplayBounds(display) == displayBounds
        else { return false }
        guard let window else { return !AXIsProcessTrusted() || AX.element(app, "AXFocusedWindow") == nil }
        guard let now = AX.element(app, "AXFocusedWindow") else { return false }
        return CFEqual(now, window) && bounds == AX.rect(now)
    }
    func hit(_ p: CGPoint) -> AXUIElement? {
        guard valid(), displayBounds.contains(p), let node = AX.hit(p) else { return nil }
        var owner: pid_t = 0
        guard AXUIElementGetPid(node, &owner) == .success, owner == pid else { return nil }
        if let window, let w = AX.element(node, "AXWindow"), !CFEqual(window, w) { return nil }
        return node
    }
}

struct Control {
    let node: AXUIElement
    let item: Candidate
    let labelNode: AXUIElement
    var id = 0
    func valid(in focus: Focus) -> Bool {
        guard let hit = focus.hit(item.center), AX.owns(node, hit), AX.rect(node) == item.rect,
            AX.bool(node, "AXEnabled") != false, AX.role(node) == item.role,
            AX.title(labelNode) == item.label
        else { return false }
        return item.role != .toggle || AX.state(node) == item.state
    }
    enum Operation { case press, select, focus, open, already, physical }
    func operation(_ verb: Request.Verb) -> Operation {
        switch item.role {
        case .field: return .focus
        case .row:
            if verb == .open { return AX.actions(node).contains("AXOpen") ? .open : .physical }
            return .select
        case .toggle:
            if case .toggle(let desired) = verb, let desired, item.state == desired { return .already }
        default: break
        }
        return AX.actions(node).contains("AXPress") ? .press : .physical
    }
    func perform(_ op: Operation) -> AXError {
        switch op {
        case .press: return AXUIElementPerformAction(node, "AXPress" as CFString)
        case .open: return AXUIElementPerformAction(node, "AXOpen" as CFString)
        case .select: return AXUIElementSetAttributeValue(node, "AXSelected" as CFString, kCFBooleanTrue)
        case .focus: return AXUIElementSetAttributeValue(node, "AXFocused" as CFString, kCFBooleanTrue)
        case .already: return .success
        case .physical: return .actionUnsupported
        }
    }
    func verified(_ op: Operation, in focus: Focus) -> Bool {
        if op == .already { return valid(in: focus) }
        if item.role == .toggle, let state = item.state { return AX.state(node) == !state }
        if op == .focus { return AX.bool(node, "AXFocused") == true }
        if op == .select { return AX.bool(node, "AXSelected") == true }
        if item.role == .tab { return AX.bool(node, "AXSelected") == true || AX.state(node) == true }
        if item.role == .row, op == .open || op == .physical {
            let stem = Request.normalize((item.label as NSString).deletingPathExtension)
            if let app = NSWorkspace.shared.frontmostApplication,
                let w = AX.element(AXUIElementCreateApplication(app.processIdentifier), "AXFocusedWindow")
            {
                return !stem.isEmpty && Request.normalize(AX.title(w)).contains(stem) && !focus.valid()
            }
        }
        return false
    }
}

struct ControlIndex {
    var controls: [Control] = []
    var complete = true
    var items: [Candidate] { controls.map(\.item) }
    enum Scope {case all,browser}
    static func scan(_ focus: Focus,scope:Scope = .all) -> Self {
        var index = Self()
        guard let window = focus.window else {
            index.complete = false
            return index
        }
        let limit = ProcessInfo.processInfo.systemUptime + 0.20
        var visited = 0
        func visit(_ node: AXUIElement, depth: Int, row: AXUIElement?) {
            if !index.complete { return }
            guard depth < 24, visited < 650, ProcessInfo.processInfo.systemUptime < limit, !Task.isCancelled
            else {
                index.complete = false
                return
            }
            visited += 1
            let raw = AX.text(node, "AXRole")
            if scope == .browser && raw == "AXWebArea" {return}
            if raw == "AXSecureTextField" || AX.text(node, "AXSubrole") == "AXSecureTextField" { return }
            let role = AX.roleNamed(raw)
            let parent = role == .row ? node : row
            if role != nil || (row != nil && raw == "AXStaticText") {
                let target = role == nil ? row! : node
                if let rect = AX.rect(target), focus.displayBounds.intersects(rect),
                    focus.bounds?.intersects(rect) != false, AX.bool(target, "AXEnabled") != false
                {
                    let label = AX.title(node)
                    if !label.isEmpty, label.count <= 180,
                        !index.controls.contains(where: { CFEqual($0.node, target) && $0.item.label == label })
                    {
                        let item = Candidate(
                            label, role ?? .row, rect, state: role == .toggle ? AX.state(node) : nil)
                        index.controls.append(Control(node: target, item: item, labelNode: node))
                    }
                }
            }
            if role == .field || raw == "AXStaticText" { return }
            var values: CFArray?
            let status = AXUIElementCopyAttributeValues(node, "AXChildren" as CFString, 0, 651, &values)
            if status == .cannotComplete {
                index.complete = false
                return
            }
            for child in values as? [AXUIElement] ?? [] {
                visit(child, depth: depth + 1, row: parent)
                if !index.complete { break }
            }
        }
        visit(window, depth: 0, row: nil)
        return index
    }
}
