import AppKit
import GliderCore

/// Short-lived, local evidence only. Never retain an executable action from partial speech.
struct Preparation {
    let intent:QuickIntent
    let focus:Focus
    let created = ProcessInfo.processInfo.systemUptime
    let items:[Candidate]
    let matches:[Int]
    let ranked:[Int]
    var ocr: LocalRead?
    func current(_ final:QuickIntent?, _ f:Focus) -> Bool {
        guard intent == final, ProcessInfo.processInfo.systemUptime - created < 1.5,
              focus.pid == f.pid,focus.display == f.display,focus.bounds == f.bounds else {return false}
        return focus.valid()
    }
    struct LocalRead {
        let mapping: ScreenMapping
        let pixels: Data
        let items:[Candidate]
        static func data(_ frame:Frame)->Data? {
            guard let data = frame.image.dataProvider?.data, CFDataGetLength(data) <= 12_000_000 else {return nil}
            return data as Data
        }
        func verified(_ frame:Frame)->[Candidate]? {
            guard mapping == frame.mapping, !pixels.isEmpty, Self.data(frame) == pixels else {return nil}
            return items
        }
    }
}

extension Agent {
    func prepare(_ text:String) {
        guard isOn, mode != .live,phase == .listening else {return}
        prediction?.cancel()
        prediction = nil
        preview = nil
        let target = permissions.control && text.count >= 3 ? Focus() : nil
        if warmingDisplay && (target?.window == nil || QuickIntent(text)?.visual != true) {
            preparationCapture.stop()
            warmingDisplay = false
        }
        guard let f = target, f.window != nil else {return}
        windowIndex.prepare(f)
        guard let intent = QuickIntent(text) else {return}
        prediction = Task { [weak self] in
            defer {
                if !Task.isCancelled && self?.warmingDisplay == true {
                    self?.preparationCapture.stop()
                    self?.warmingDisplay = false
                }
            }
            try? await Task.sleep(for:.milliseconds(65))
            guard !Task.isCancelled,let self, self.isOn,self.phase == .listening,f.valid(),
                  let idx = try? await self.windowIndex.read(f),idx.complete,!Task.isCancelled else {return}
            let items = idx.items
            let matched = intent.request.matches(items)
            let choices = matched.isEmpty ? Planner.ranked(intent.request,in:items) : []
            var result = Preparation(intent:intent,focus:f,items:items,matches:matched,ranked:choices)
            self.preview = result
            self.recorder.recordPrepared(intent: intent, matches: matched.count, ranked: choices.count, ocr: nil)
            if matched.isEmpty,intent.visual,self.dictating,self.primeVision,self.permissions.screen {
                self.warmingDisplay = true
                guard let frame = try? await self.preparationCapture.capture().crop(f.bounds) else {return}
                guard !Task.isCancelled,f.valid(),self.dictating else {return}
                let observed = await Task.detached(priority:.utility) { () -> Preparation.LocalRead? in
                    guard let pixels = Preparation.LocalRead.data(frame),let found = try? LocalVision.read(frame) else {return nil}
                    return Preparation.LocalRead(mapping:frame.mapping,pixels:pixels,items:found)
                }.value
                guard !Task.isCancelled,self.dictating,f.valid() else {return}
                result.ocr = observed
                self.preview = result
                self.recorder.recordPrepared(intent: intent, matches: matched.count, ranked: choices.count, ocr: observed?.items.count)
            } else if self.warmingDisplay {
                self.preparationCapture.stop()
                self.warmingDisplay = false
            }
            try? await Task.sleep(for:.milliseconds(1500))
            guard !Task.isCancelled else {return}
            self.preview = nil
        }
    }
}
