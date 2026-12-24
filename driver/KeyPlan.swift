// From a row's key string to the events the driver posts. Pure: nothing here opens a window, posts an event or touches
// an input source.
//
// Derived from KoukeNeko/Project-Key tools/fair-eval/mac/imedrive.swift @ fedaa5ce (keyCodes, and a plain key as a key-down
// and a key-up with no flags). MIT, see LICENSE-Project-Key.txt at the top of this branch. New here: {SW}, Shift with a letter, Caps Lock.
import CoreGraphics

// ANSI virtual key codes for the keys the Daqian layout uses: every lower-case letter, digit, and , . / ; - and space.
let keyCodes: [Character: UInt16] = [
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13,
    "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26,
    "-": 27, "8": 28, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, ";": 41, ",": 43,
    "/": 44, "n": 45, "m": 46, ".": 47, " ": 49,
]
let returnKey: UInt16 = 36
let leftShiftKey: UInt16 = 56, rightShiftKey: UInt16 = 60, capsLockKey: UInt16 = 57
let switchMarker = "{SW}"

/// What {SW} does. `source` selects another input source, which is what macOS does on Caps Lock for its own Zhuyin.
enum SwitchKey: String, CaseIterable {
    case leftShift = "left-shift", rightShift = "right-shift", capsLock = "caps-lock", source
}

enum Action: Equatable {
    case down(UInt16, flags: UInt64), up(UInt16, flags: UInt64)
    case modifier(UInt16, flags: UInt64)  // a flags-changed event
    case selectEnglishSource, selectTestedSource
}

/// The actions posted together; the driver waits --key-delay after each stroke.
typealias Stroke = [Action]

enum PlanError: Error, Equatable {
    case noKey(Character), markerWithoutSwitchKey, unbalancedMarkers, badRow(Int), repeatedID(String)
}

// The device bits say which Shift it was; input methods that tell left from right read them.
func shiftFlags(_ code: UInt16) -> UInt64 {
    CGEventFlags.maskShift.rawValue | (code == rightShiftKey ? 0x4 : 0x2)
}

func plan(_ keys: String, switchKey: SwitchKey?) throws -> [Stroke] {
    var strokes: [Stroke] = [], rest = Substring(keys), english = false, shifted = false
    let shift = shiftFlags(leftShiftKey)
    func releaseShift() { if shifted { strokes.append([.modifier(leftShiftKey, flags: 0)]); shifted = false } }
    while let k = rest.first {
        if rest.hasPrefix(switchMarker) {
            guard let switchKey else { throw PlanError.markerWithoutSwitchKey }
            releaseShift()
            english.toggle()
            switch switchKey {
            case .leftShift, .rightShift:  // two strokes, so the tap lasts one key delay
                let code = switchKey == .leftShift ? leftShiftKey : rightShiftKey
                strokes += [[.modifier(code, flags: shiftFlags(code))], [.modifier(code, flags: 0)]]
            case .capsLock:
                strokes.append([.modifier(capsLockKey, flags: english ? CGEventFlags.maskAlphaShift.rawValue : 0)])
            case .source:
                strokes.append([english ? .selectEnglishSource : .selectTestedSource])
            }
            rest = rest.dropFirst(switchMarker.count)
            continue
        }
        let lower = Character(k.lowercased()), capital = k != lower
        guard let code = keyCodes[lower] else { throw PlanError.noKey(k) }
        if capital, !shifted { strokes.append([.modifier(leftShiftKey, flags: shift)]); shifted = true }
        if !capital { releaseShift() }
        // Outside {SW} with Caps Lock and capitals the flags are empty, as in the original driver.
        let caps = english && switchKey == .capsLock ? CGEventFlags.maskAlphaShift.rawValue : 0
        let flags = caps | (capital ? shift : 0)
        strokes.append([.down(code, flags: flags), .up(code, flags: flags)])
        rest = rest.dropFirst()
    }
    releaseShift()
    if english { throw PlanError.unbalancedMarkers }  // the mode would leak into the next row
    return strokes
}

struct Row: Equatable { let id, before, keys: String; let strokes: [Stroke] }

/// Reads and plans the whole file, so a key the driver cannot type is found before the first row is typed.
func readRows(_ text: String, switchKey: SwitchKey?) throws -> [Row] {
    var rows: [Row] = [], seen = Set<String>()
    for (n, line) in text.split(separator: "\n", omittingEmptySubsequences: true).enumerated() {
        let f = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        if f[0] == "id" { continue }
        guard f.count == 3, !f[0].isEmpty, !f[2].isEmpty else { throw PlanError.badRow(n + 1) }
        guard seen.insert(f[0]).inserted else { throw PlanError.repeatedID(f[0]) }
        rows.append(Row(id: f[0], before: f[1], keys: f[2], strokes: try plan(f[2], switchKey: switchKey)))
    }
    return rows
}

/// The event for an action, not yet posted; nil for the two that select an input source.
func makeEvent(_ action: Action, source: CGEventSource?) -> CGEvent? {
    let (code, isDown, flags, isModifier): (UInt16, Bool, UInt64, Bool)
    switch action {
    case .down(let c, let f): (code, isDown, flags, isModifier) = (c, true, f, false)
    case .up(let c, let f): (code, isDown, flags, isModifier) = (c, false, f, false)
    case .modifier(let c, let f): (code, isDown, flags, isModifier) = (c, f != 0, f, true)
    case .selectEnglishSource, .selectTestedSource: return nil
    }
    let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: isDown)!
    if isModifier { event.type = .flagsChanged }
    event.flags = CGEventFlags(rawValue: flags)
    return event
}

/// Rows of a switched run wait here until a probe sentence shows the input method is still in Chinese mode: one missed
/// {SW} would otherwise turn every later row into garbage that looks like the input method's own mistakes.
struct HeldRows {
    private var lines: [String] = []
    mutating func add(_ line: String) { lines.append(line) }
    mutating func release() -> [String] { defer { lines = [] }; return lines }
}

func hasHan(_ text: String) -> Bool { text.unicodeScalars.contains { (0x4E00...0x9FFF).contains($0.value) } }
