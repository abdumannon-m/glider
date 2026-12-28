// Test-only control tree. No screens, real apps, CGEvents, or network calls.
import AppKit
import GliderCore

final class Node: NSObject {
    let label:String
    let role:Role?
    var frame:CGRect
    var onPress: (() -> Void)?
    var unsupported = false
    var writableSwitch = false
    var writes = 0
    var checked = false
    var pressCount = 0
    var ignorePress = false
    var reportTimeout = false
    var text = "Initial"
    var children:[Node] = []
    init(_ label:String, _ role:Role?, _ i:Int){
        self.label = label
        self.role = role
        self.frame = CGRect(x:10,y:10+i*36,width:270,height:30)
    }
}
enum AX {
    static var focused:Node?
    static func title(_ node:Node)->String { node.label }
    static func state(_ node:Node)->Bool? { node.checked }
    static func rect(_ node:Node)->CGRect? {node.frame}
    static func get(_ node:Node, _ key:String)->Any? { key == "AXChildren" ? node.children : nil }
    static func role(_ node:Node)->Role? {node.role}
    static func roleNamed(_ s:String?)->Role? {s == "AXTextField" ? .field : s == "AXCheckBox" ? .toggle : nil}
    static func actions(_ node:Node)->[String] {node.role == .toggle ? ["AXPress"] : []}
    static func bool(_ node:Node,_ key:String)->Bool? {key == "AXEnabled" || (key == "AXFocused" && focused === node)}
    static func text(_ node:Node,_ key:String)->String? {
        if key == "AXValue" {return node.text}
        if key == "AXRole" {return node.role == .field ? "AXTextField" : node.role == .toggle ? "AXCheckBox" : "AXWindow"}
        return nil
    }
    static func element(_ node:Node,_ key:String)->Node? {focused}
    static func owns(_ node:Node,_ hit:Node)->Bool {node === hit}
    static func hit(_ p:CGPoint)->Node? {Focus.root?.children.first{$0.frame.contains(p)}}
    static func focusedElement()->Node? {focused}
    static func ownerBundle(_ node:Node)->String? {"app.glider.Test"}
    static func windowFrame(pid: pid_t) -> CGRect? { nil }
    static func windowTitle(pid: pid_t) -> String? { nil }
    static func visiblePageText(pid: pid_t, maxChars: Int = 2400) -> String { "" }
    static func isEditableFocusedElement(pid: pid_t) -> Bool { false }
    static func focusedEditableText(pid: pid_t, maxChars: Int = 1200) -> String? { nil }
    static func exitFullScreenIfNeeded(pid: pid_t) -> Bool { false }
    @discardableResult static func minimizeWindow(pid: pid_t) -> Bool { true }
    @discardableResult static func setWindowFrame(pid: pid_t, frame: CGRect) -> Bool { true }
    static func recentVisibleAppPIDs(excluding: Set<pid_t>, preferredOrder: [pid_t] = []) -> [pid_t] { [] }
}
struct Focus {
    static var root:Node?
    static func setup(_ labels:[String]) {
        let w = Node("Glider 04 isolated test",nil,0)
        w.children = (Array(labels.prefix(5)) + ["Duplicate","Duplicate"] + Array(labels.suffix(2))).enumerated().map { Node($0.element,$0.offset < 7 ? .toggle:.field,$0.offset) }
        root = w
    }
    let pid = ProcessInfo.processInfo.processIdentifier
    let bundle = "app.glider.Test"
    let display:CGDirectDisplayID = 0
    let displayBounds = CGRect(x:0,y:0,width:520,height:388)
    let window = Self.root
    var app:Node {window!}
    var bounds:CGRect? {displayBounds}
    init?(){guard window != nil else {return nil}}
    func valid()->Bool {window === Self.root}
    func hit(_ point:CGPoint)->Node? {window?.children.first{$0.frame.contains(point)}}
}
func AXUIElementCopyAttributeValues(_ node:Node,_ key:CFString,_ start:Int,_ count:Int,_ result:inout CFArray?)->AXError {
    result = node.children as CFArray
    return .success
}
func AXUIElementPerformAction(_ node:Node,_ name:CFString)->AXError {
    guard name as String == "AXPress",node.role == .toggle else {return .actionUnsupported}
    if node.unsupported { return .actionUnsupported }
    node.pressCount += 1
    node.onPress?()
    if !node.ignorePress { node.checked.toggle() }
    return node.reportTimeout ? .cannotComplete : .success
}
func AXUIElementIsAttributeSettable(_ node:Node,_ key:CFString,_ flag:inout DarwinBoolean)->AXError {
    flag = DarwinBoolean(node.role == .field || node.writableSwitch)
    return .success
}
func AXUIElementSetAttributeValue(_ node:Node,_ key:CFString,_ value:CFTypeRef)->AXError {
    if node.writableSwitch, key as String == "AXValue", let flag = value as? NSNumber {
        node.checked = flag.boolValue
        node.writes += 1
        return .success
    }
    guard node.role == .field else {return .attributeUnsupported}
    if key as String == "AXFocused" {AX.focused = node;return .success}
    if key as String == "AXValue",let s = value as? String {node.text = s;return .success}
    return .attributeUnsupported
}
