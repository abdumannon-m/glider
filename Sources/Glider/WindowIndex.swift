import AppKit
import GliderCore

/// One session, one window. AX notifications are advisory. Actual targets are always revalidated.
@MainActor final class WindowIndex {
    private var focus: Focus?
    private var observer: AXObserver?
    private var snapshot = ControlIndex()
    private var lastScan = -Double.infinity
    private var nextID = 1
    private var revision = 0
    private var pending: Task<ControlIndex, Never>?
    private var began = 0.0
    private var now: Double { ProcessInfo.processInfo.systemUptime }
    private var fresh: Bool { snapshot.complete && now - lastScan < 0.65 && observer != nil }
    func reset() {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
        observer = nil
        focus = nil
        nextID = 1
        snapshot = ControlIndex()
        invalidate()
    }
    deinit {
        if let observer {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .commonModes)
        }
    }
    func invalidate() {
        revision += 1
        pending?.cancel()
        pending = nil
        lastScan = -.infinity
    }
    func changed(_ element: AXUIElement, _ event: String) {
        if event == "AXValueChanged", pending == nil, fresh,
            let i = snapshot.controls.firstIndex(where: { CFEqual($0.node, element) })
        {
            let c = snapshot.controls[i]
            if c.item.role == .field { return }
            if c.item.role == .toggle {
                update(c)
                return
            }
        }
        invalidate()
    }
    func update(_ c: Control) {
        guard c.item.role == .toggle, let state = AX.state(c.node),
            let i = snapshot.controls.firstIndex(where: {
                CFEqual($0.node, c.node) && $0.item.label == c.item.label
            })
        else {
            invalidate()
            return
        }
        let current = snapshot.controls[i]
        snapshot.controls[i] = Control(
            node: current.node, item: Candidate(current.item.label, .toggle, current.item.rect, state: state),
            labelNode: current.labelNode, id: current.id)
    }
    private func attach(_ f: Focus) {
        if let prior = focus, prior.pid == f.pid, prior.display == f.display, prior.bounds == f.bounds,
            let a = prior.window, let b = f.window, CFEqual(a, b)
        {
            return
        }
        reset()
        focus = f
        var obs: AXObserver?
        let status = AXObserverCreate(
            f.pid,
            { _, node, name, ptr in
                guard let ptr else { return }
                MainActor.assumeIsolated {
                    Unmanaged<WindowIndex>.fromOpaque(ptr).takeUnretainedValue().changed(node, name as String)
                }
            }, &obs)
        guard status == .success, let obs else { return }
        var registered = false
        for key in [
            "AXFocusedWindowChanged", "AXUIElementDestroyed", "AXLayoutChanged", "AXCreated", "AXTitleChanged",
            "AXValueChanged", "AXMoved", "AXResized", "AXSelectedChildrenChanged", "AXRowCountChanged",
        ] {
            if AXObserverAddNotification(obs, f.app, key as CFString, Unmanaged.passUnretained(self).toOpaque())
                == .success
            {
                registered = true
            }
        }
        guard registered else { return }
        observer = obs
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .commonModes)
    }
    func prepare(_ f: Focus) {
        attach(f)
        if pending != nil, now - began >= 0.65 { invalidate() }
        guard !fresh, pending == nil else { return }
        began = now
        pending = Task.detached(priority: .userInitiated) { ControlIndex.scan(f) }
    }
    func read(_ f: Focus, force: Bool = false) async throws -> ControlIndex {
        if force { invalidate() }
        for _ in 0..<2 {
            try Task.checkCancellation()
            prepare(f)
            guard let task = pending else { return snapshot }
            let observed = revision
            var index = await task.value
            try Task.checkCancellation()
            guard f.valid() else { throw CancellationError() }
            if observed != revision { continue }
            pending = nil
            if !index.complete {
                invalidate()
                return index
            }
            var byNode = [CFHashCode: [Control]]()
            for c in snapshot.controls { byNode[CFHash(c.node), default: []].append(c) }
            for i in index.controls.indices {
                let c = index.controls[i]
                if let old = byNode[CFHash(c.node)]?.first(where: {
                    CFEqual($0.node, c.node) && CFEqual($0.labelNode, c.labelNode)
                        && $0.item.label == c.item.label && $0.item.role == c.item.role
                }) {
                    index.controls[i].id = old.id
                } else {
                    index.controls[i].id = nextID
                    nextID += 1
                }
            }
            snapshot = index
            lastScan = began
            return index
        }
        throw CancellationError()
    }
}
