// Types each row into a text view through an installed macOS input method and records what it inserts.
// It takes over the keyboard focus and the input source: run it only on a throwaway machine such as a CI runner.
//
// Derived from KoukeNeko/Project-Key tools/fair-eval/mac/imedrive.swift @ fedaa5ce. MIT, see LICENSE-Project-Key.txt at the top of this branch.
// Kept: how a plain key is posted, the waits, the check of the window and the input source before each row (exit 3), and
// resuming. Changed: key planning is in KeyPlan.swift; every row is planned before anything is typed (exit 2); {SW} and
// capitals; --check; the source and still_marked columns; --shots; and, with --switch, a probe sentence every --probe-every rows (exit 4).
//
//   imedrive --check --rows keys.tsv [--switch KEY]      plans every row and stops; no window, no input source
//   open -W -n imedrive.app --args --source <id> --rows <abs keys.tsv> --out <abs out.tsv> [--context] [--key-delay 25]
//        [--commit return|none] [--commit-wait 200] [--switch left-shift|right-shift|caps-lock|source]
//        [--english-source com.apple.keylayout.ABC] [--probe-every 20] [--source-wait 300] [--shots <abs dir>]
//
// keys.tsv: id \t text_before \t keys. Output: id \t output \t ms \t late \t source \t still_marked;
// late is as in the original, source is the input source read back right after the row, still_marked says text was left uncommitted.
// Events go to this app's own queue, never to the system, so no key or Caps Lock stays down when the driver stops.
// --switch source changes the real input source; it is put back after each row and on every exit after typing starts.
import AppKit
import Carbon

let usage = "usage: imedrive --list | --check --rows <keys.tsv> [--switch key] | --source <id> --rows <keys.tsv> --out <out.tsv> [--context] [--key-delay ms] [--commit return|none] [--commit-wait ms] [--switch key] [--english-source id] [--probe-every n]"
func say(_ text: String) { FileHandle.standardError.write((text + "\n").data(using: .utf8)!) }

func arg(_ name: String) -> String? {
    let a = CommandLine.arguments
    guard let i = a.firstIndex(of: name), i + 1 < a.count else { return nil }
    return a[i + 1]
}

func inputSources() -> [TISInputSource] {
    let list = TISCreateInputSourceList(nil, false).takeRetainedValue() as! [TISInputSource]
    return list.filter { src in
        guard let p = TISGetInputSourceProperty(src, kTISPropertyInputSourceIsSelectCapable) else { return false }
        return CFBooleanGetValue(Unmanaged<CFBoolean>.fromOpaque(p).takeUnretainedValue())
    }
}

func property(_ src: TISInputSource, _ key: CFString) -> String {
    guard let p = TISGetInputSourceProperty(src, key) else { return "" }
    return Unmanaged<CFString>.fromOpaque(p).takeUnretainedValue() as String
}

func select(_ id: String) -> Bool {
    guard let src = inputSources().first(where: { property($0, kTISPropertyInputSourceID) == id }) else { return false }
    return TISSelectInputSource(src) == noErr
}

func currentSource() -> String {
    property(TISCopyCurrentKeyboardInputSource().takeRetainedValue(), kTISPropertyInputSourceID)
}

/// Runs the main loop for `ms` milliseconds so the window and the input method can process what was posted.
// RunLoop.run(until:) alone never dequeues NSEvents, so posted keys would never reach the text view.
func pump(_ ms: Double) {
    let until = Date(timeIntervalSinceNow: ms / 1000)
    while let e = NSApp.nextEvent(matching: .any, until: until, inMode: .default, dequeue: true) { NSApp.sendEvent(e) }
}

final class Driver {
    let window: NSWindow
    let view: NSTextView

    init() {
        window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 900, height: 200),
                          styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "imedrive"
        view = NSTextView(frame: window.contentView!.bounds)
        view.isRichText = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        window.contentView!.addSubview(view)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        NSApp.activate(ignoringOtherApps: true)
        pump(500)
    }

    // Input Method Kit ignores events made with NSEvent.keyEvent(with:...); events backed by a CGEvent reach the input method.
    // They are posted to this app's own queue, so no Accessibility permission is needed.
    let eventSource = CGEventSource(stateID: .hidSystemState)
    func post(_ code: UInt16) { perform([.down(code, flags: 0), .up(code, flags: 0)]) }

    var testedSource = "", englishSource = ""
    func perform(_ stroke: Stroke) {
        for action in stroke {
            switch action {
            // Input Method Kit hands over asynchronously, so wait before the next key.
            case .selectEnglishSource: _ = select(englishSource); pump(sourceWait)
            case .selectTestedSource: _ = select(testedSource); pump(sourceWait)
            default: NSApp.postEvent(NSEvent(cgEvent: makeEvent(action, source: eventSource)!)!, atStart: false)
            }
        }
    }

    /// Waits until the text and what of it is marked (being composed) have not changed for `quiet` ms, at most 4 s.
    func settle(_ quiet: Double = 500) {
        func state() -> String { view.string + "\u{0}" + NSStringFromRange(view.markedRange()) }
        let start = Date()
        var last = state(), since = Date()
        while Date().timeIntervalSince(start) < 4 {
            pump(10)
            let now = state()
            if now != last { last = now; since = Date() }
            if Date().timeIntervalSince(since) >= quiet / 1000 { return }
        }
    }

    /// True when this window is key and `source` is the input source; otherwise tries once to make them so.
    func ready(for source: String) -> Bool {
        func ok() -> Bool { NSApp.isActive && window.isKeyWindow && currentSource() == source }
        if ok() { return true }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
        if currentSource() != source { _ = select(source) }
        pump(300)
        return ok()
    }

    /// What the view holds after `before`, as one line.
    func typed(after before: String) -> String {
        var out = view.string
        if out.hasPrefix(before) { out.removeFirst(before.count) }
        return out.replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\t", with: " ")
    }

    func type(before: String, strokes: [Stroke], delay: Double, commit: Bool, commitWait: Double) -> String {
        view.inputContext?.discardMarkedText()
        view.string = before
        view.setSelectedRange(NSRange(location: (before as NSString).length, length: 0))
        pump(30)
        for stroke in strokes {
            perform(stroke)
            pump(delay)
        }
        if commit {
            settle()
            if view.hasMarkedText() { post(returnKey); pump(delay) }
            settle(commitWait)
        } else {
            settle()
        }
        return typed(after: before)
    }
}

if CommandLine.arguments.contains("--list") {
    for src in inputSources() {
        print("\(property(src, kTISPropertyInputSourceID))\t\(property(src, kTISPropertyLocalizedName))")
    }
    exit(0)
}
var switchKey: SwitchKey?
if let name = arg("--switch") {
    switchKey = SwitchKey(rawValue: name)
    if switchKey == nil { say(usage); exit(2) }
}
guard let rowsPath = arg("--rows") else { say(usage); exit(2) }
let rows: [Row]
do { rows = try readRows(String(contentsOfFile: rowsPath, encoding: .utf8), switchKey: switchKey) } catch {
    say("\(rowsPath): \(error); nothing was typed")
    exit(2)
}
if CommandLine.arguments.contains("--check") {
    print("\(rows.count) rows, \(rows.reduce(0) { $0 + $1.strokes.count }) strokes")
    exit(0)
}
guard let source = arg("--source"), let outPath = arg("--out") else { say(usage); exit(2) }
let delay = Double(arg("--key-delay") ?? "25")!
let commit = (arg("--commit") ?? "return") == "return"
let commitWait = Double(arg("--commit-wait") ?? "200")!
let withContext = CommandLine.arguments.contains("--context")
// Only a switched run can be left in the wrong mode, so only a switched run is probed.
let probeEvery = switchKey == nil ? 0 : max(1, Int(arg("--probe-every") ?? "20")!)
let sourceWait = Double(arg("--source-wait") ?? "300")!
let probeStrokes = try! plan("rup wu0 wu0 fu4cp3cl3", switchKey: nil)  // 今天天氣很好, the original driver's warm-up sentence

let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.finishLaunching()
let driver = Driver()
driver.testedSource = source
driver.englishSource = arg("--english-source") ?? "com.apple.keylayout.ABC"
if switchKey == .source, !inputSources().contains(where: { property($0, kTISPropertyInputSourceID) == driver.englishSource }) {
    say("\(driver.englishSource) is not enabled; nothing was typed")
    exit(2)
}
guard select(source) else { say("cannot select input source \(source)"); exit(1) }
pump(300)

/// Every exit after typing has started: back to the input source under test.
func stop(_ code: Int32, _ message: String) -> Never {
    if currentSource() != source { _ = select(source); pump(100) }
    say(message)
    exit(code)
}
/// Asks the shell that started the run for a screenshot (it holds the permission) and waits for it, at most 5 s.
func requestShot(_ dir: String, _ id: String) {
    let request = "\(dir)/\(id).request"
    FileManager.default.createFile(atPath: request, contents: nil)
    let until = Date(timeIntervalSinceNow: 5)
    while FileManager.default.fileExists(atPath: request), Date() < until { pump(50) }
}
func guardWindow(_ id: String) {
    guard driver.ready(for: source) else {
        stop(3, "guard: before \(id) the window is \(driver.window.isKeyWindow ? "" : "not ")key, app \(NSApp.isActive ? "" : "not ")active, source \(currentSource())")
    }
}

// A run stopped earlier left its finished rows here: keep them and type only the rest.
let previous = (try? String(contentsOfFile: outPath, encoding: .utf8)) ?? ""
let done = Set(previous.split(separator: "\n").dropFirst().map { String($0.prefix(while: { $0 != "\t" })) })
if previous.isEmpty { FileManager.default.createFile(atPath: outPath, contents: "id\toutput\tms\tlate\tsource\tstill_marked\n".data(using: .utf8)) }
let out = FileHandle(forWritingAtPath: outPath)!
out.seekToEndOfFile()
if !done.isEmpty { say("resuming: \(done.count) rows already in \(outPath)") }
var held = HeldRows(), sinceProbe = 0

/// Writes the rows typed since the last probe, once this one shows the input method still writes Chinese.
func probe(_ last: String) {
    guardWindow("the probe after \(last)")
    let text = driver.type(before: "", strokes: probeStrokes, delay: delay, commit: true, commitWait: 500)
    guard hasHan(text), !text.contains(where: { $0.isASCII }) else {
        try? held.release().joined().write(toFile: outPath + ".unverified", atomically: true, encoding: .utf8)
        stop(4, "probe after \(last): \(text.debugDescription) is not Chinese; a switch was missed. The rows since the last probe are in the .unverified file")
    }
    out.write(held.release().joined().data(using: .utf8)!)
    out.synchronizeFile()
    sinceProbe = 0
}

let todo = rows.filter { !done.contains($0.id) }
if probeEvery > 0, !todo.isEmpty { probe("the start") }
for (n, row) in todo.enumerated() {
    guardWindow(row.id)
    let before = withContext ? row.before : ""
    let t0 = Date()
    var text = driver.type(before: before, strokes: row.strokes, delay: delay, commit: commit, commitWait: commitWait)
    let ms = Int(Date().timeIntervalSince(t0) * 1000)
    // The check on --commit-wait: would the wait of 500 ms have read another text?
    var late = ""
    if n % 10 == 0 {
        driver.settle()
        let after = driver.typed(after: before)
        late = after == text ? "0" : "1"
        text = after
    }
    let line = "\(row.id)\t\(text)\t\(ms)\t\(late)\t\(currentSource())\t\(driver.view.hasMarkedText() ? 1 : 0)\n"
    if let dir = arg("--shots") { requestShot(dir, row.id) }
    if probeEvery == 0 {
        out.write(line.data(using: .utf8)!)
        out.synchronizeFile()
    } else {
        held.add(line)
        sinceProbe += 1
        if sinceProbe == probeEvery || n == todo.count - 1 { probe(row.id) }
    }
    if n % 50 == 0 { say("\(n)/\(todo.count) \(row.id) \(text)") }
}
out.closeFile()
