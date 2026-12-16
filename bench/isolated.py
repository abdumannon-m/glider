"""Make temporary replay targets. No adapter code goes into the release app."""
from pathlib import Path
import sys,re
source, dest = map(Path, sys.argv[1:])
dest.mkdir(exist_ok=True)
bench = Path(__file__).parent
def read(name):
    return (source/(name+".swift")).read_text()
def write(name,text):
    (dest/(name+".swift")).write_text(text)
s = read("Controls")
s = s[s.index("struct Control {"):]
a = s.index("        if item.role == .row, op == .open")
b = s.index("        return false\n    }\n}",a)
s = re.sub(r"\bAXUIElement\b", "Node", s[:a] + s[b:])
write("Controls",(bench/"Replay.swift").read_text()+"\n"+s)
if (source/"WindowIndex.swift").exists():
    s = read("WindowIndex")
    # No OS notifications exist in replay. Mutations are synchronous.
    a = s.index("        var obs: AXObserver?")
    b = s.index("    func prepare(",a)
    s = (s[:a]+"    }\n"+s[b:]).replace(" && observer != nil","")
    write("WindowIndex",s.replace("element: AXUIElement","element: Node"))
s = read("Executor")
assert "event.post(tap: .cghidEventTap)" in s and "AXIsProcessTrusted()" in s
s = s.replace("event.post(tap: .cghidEventTap)",'fatalError("Physical input prohibited in fixture")')
s = s.replace("AXIsProcessTrusted()", "true")
write("Executor", s)
s = read("Agent")
s = s.replace("overlay.rebuild()", "()").replace("overlay.setActive(true)", "()")
# Preserve the production permissions check timing and disable all visual fallbacks.
s = s.replace("let useVision = permissions.screen", "let useVision = false")
assert "let useVision = false" in s
write("Agent",s)
s = (bench/"Suite.swift").read_text()
a,b = s.index("        let process = Process()"), s.index("        func ensure")
s = s[:a]+"        Focus.setup(labels)\n        let pid = ProcessInfo.processInfo.processIdentifier\n"+s[b:]
s = s.replace("[AXUIElement]","[Node]").replace("try await Task.sleep(for: .milliseconds(350))","")
s = s.replace("try await Task.sleep(for: .milliseconds(1))","await Task.yield()")
write("Suite",s)
