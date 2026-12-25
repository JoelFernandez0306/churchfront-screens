// Drives a Mac app through accessibility and takes pictures of it, for the how-to guides.
// Usage: tour <steps file> <pictures folder>. One step per line, parts split by " | ".
import AppKit
import ApplicationServices

setbuf(stdout, nil)
let steps = try! String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).components(separatedBy: "\n")
let out = CommandLine.arguments[2]
try? FileManager.default.createDirectory(atPath: out, withIntermediateDirectories: true)
var app: Process?
var misses = 0
var pid: pid_t = 0
var root: AXUIElement { AXUIElementCreateApplication(pid) }

func rest(_ s: Double) { RunLoop.current.run(until: Date().addingTimeInterval(s)) }
func attr(_ e: AXUIElement, _ n: String) -> AnyObject? { var v: AnyObject?; return AXUIElementCopyAttributeValue(e, n as CFString, &v) == .success ? v : nil }
func str(_ e: AXUIElement, _ n: String) -> String { (attr(e, n) as? String) ?? "" }
func kids(_ e: AXUIElement) -> [AXUIElement] { (attr(e, "AXChildren") as? [AXUIElement]) ?? [] }
func frame(_ e: AXUIElement) -> CGRect {
    var p = CGPoint.zero, s = CGSize.zero
    if let v = attr(e, "AXPosition") { AXValueGetValue(v as! AXValue, .cgPoint, &p) }
    if let v = attr(e, "AXSize") { AXValueGetValue(v as! AXValue, .cgSize, &s) }
    return CGRect(origin: p, size: s)
}
func names(_ e: AXUIElement) -> [String] { ["AXTitle", "AXDescription", "AXValue", "AXHelp", "AXPlaceholderValue", "AXIdentifier"].map { str(e, $0) }.filter { !$0.isEmpty } }
func windows() -> [AXUIElement] { (attr(root, "AXWindows") as? [AXUIElement]) ?? [] }
func window(_ t: String) -> AXUIElement? {
    let ws = windows()
    return t.isEmpty ? (attr(root, "AXMainWindow").map { $0 as! AXUIElement } ?? ws.first) : (ws.first { str($0, "AXTitle") == t } ?? ws.first { str($0, "AXTitle").contains(t) })
}
func walk(_ e: AXUIElement, _ depth: Int = 0, _ f: (AXUIElement, Int) -> Bool) -> Bool {
    if f(e, depth) { return true }
    if depth > 60 { return false }
    for c in kids(e) where walk(c, depth + 1, f) { return true }
    return false
}
// "text", "text#2" for the second match, "AXRole:text" to ask for a role.
func find(_ q: String) -> AXUIElement? {
    var text = q, nth = 1, role = ""
    if let r = text.range(of: "#", options: .backwards), let n = Int(text[r.upperBound...]) { nth = n; text = String(text[..<r.lowerBound]) }
    if text.hasPrefix("AX"), let r = text.range(of: ":") { role = String(text[..<r.lowerBound]); text = String(text[r.upperBound...]) }
    let focused = attr(root, "AXFocusedWindow").map { [$0 as! AXUIElement] } ?? []
    let tops = focused + windows().filter { w in !focused.contains { CFEqual($0, w) } } + kids(root).filter { !["AXWindow", "AXMenuBar"].contains(str($0, "AXRole")) }
    for exact in [true, false] {
        var n = 0, hit: AXUIElement?
        for t in tops {
            if walk(t, 0, { e, _ in
                if !role.isEmpty && str(e, "AXRole") != role { return false }
                let ok = text.isEmpty ? true : exact ? names(e).contains(text) : names(e).contains { $0.localizedCaseInsensitiveContains(text) }
                guard ok, frame(e).width > 0 else { return false }
                n += 1
                if n == nth { hit = e; return true }
                return false
            }) { return hit }
        }
    }
    return nil
}
func mouse(_ p: CGPoint, _ types: [CGEventType], button: CGMouseButton = .left, clicks: Int64 = 1) {
    for t in types {
        let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: button)
        e?.setIntegerValueField(.mouseEventClickState, value: clicks); e?.post(tap: .cghidEventTap); rest(0.06)
    }
}
func click(_ p: CGPoint) { mouse(p, [.mouseMoved, .leftMouseDown, .leftMouseUp]) }
let codes: [String: CGKeyCode] = ["return": 36, "escape": 53, "space": 49, "tab": 48, "delete": 51, "left": 123, "right": 124, "down": 125, "up": 126, ",": 43, ".": 47,
    "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9, "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "1": 18, "2": 19, "3": 20, "4": 21, "5": 23, "6": 22, "7": 26, "8": 28, "9": 25, "0": 29, "o": 31, "u": 32, "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46]
func key(_ s: String) {
    var flags: CGEventFlags = []
    let parts = s.split(separator: "+").map(String.init)
    for m in parts.dropLast() { flags.insert(["cmd": .maskCommand, "shift": .maskShift, "opt": .maskAlternate, "ctrl": .maskControl][m]!) }
    guard let c = codes[parts.last!] else { print("no key \(s)"); return }
    for down in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: c, keyDown: down); e?.flags = flags; e?.post(tap: .cghidEventTap); rest(0.05) }
}
func type(_ s: String) {
    for ch in s { for down in [true, false] { let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down); var u = Array(String(ch).utf16); e?.keyboardSetUnicodeString(stringLength: u.count, unicodeString: &u); e?.post(tap: .cghidEventTap) }; rest(0.02) }
}
func capture(_ name: String, _ r: CGRect?) {
    let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x"] + (r.map { ["-R\(Int($0.minX)),\(Int($0.minY)),\(Int($0.width)),\(Int($0.height))"] } ?? []) + ["\(out)/\(name).png"]
    try? p.run(); p.waitUntilExit()
}
func dump(_ e: AXUIElement) {
    _ = walk(e, 0) { x, d in
        let n = names(x).map { $0.count > 90 ? String($0.prefix(90)) + "~" : $0 }
        let role = str(x, "AXRole")
        if !n.isEmpty || ["AXSheet", "AXPopover", "AXWindow"].contains(role) { let f = frame(x); print("T " + String(repeating: " ", count: min(d, 30)) + "\(role.dropFirst(2)) \(n) @\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height))") }
        return false
    }
}

print("trusted \(AXIsProcessTrusted()) screens \(NSScreen.screens.map { "\($0.frame) x\($0.backingScaleFactor)" })")
for line in steps {
    let a = line.trimmingCharacters(in: .whitespaces).components(separatedBy: " | ").map { $0.trimmingCharacters(in: .whitespaces) }
    guard let cmd = a.first, !cmd.isEmpty, !cmd.hasPrefix("#") else { continue }
    func arg(_ i: Int) -> String { a.count > i ? a[i] : "" }
    func num(_ i: Int) -> CGFloat { CGFloat(Double(arg(i)) ?? 0) }
    func at(_ i: Int) -> CGPoint { let f = window("").map(frame) ?? .zero; return CGPoint(x: f.minX + num(i), y: f.minY + num(i + 1)) }
    var ok = true
    switch cmd {
    case "launch":   // launch | binary | ENV=value | ...
        let p = Process(); p.executableURL = URL(fileURLWithPath: arg(1))
        var env = ProcessInfo.processInfo.environment
        for kv in a.dropFirst(2) { let s = kv.split(separator: "=", maxSplits: 1).map(String.init); if s.count == 2 { env[s[0]] = s[1] } }
        p.environment = env; try? p.run(); app = p; pid = p.processIdentifier; rest(8)
        NSRunningApplication(processIdentifier: pid)?.activate(options: [])
    case "quit": app?.terminate(); rest(2)
    case "sh":       // sh | command: anything the tour needs from the shell between steps
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/bash"); p.arguments = ["-c", arg(1)]
        try? p.run(); p.waitUntilExit(); ok = p.terminationStatus == 0
    case "nodialog": // nodialog | x | y: answers macOS's local network question with Don't Allow; the button's place if it can't be found
        let owners = NSWorkspace.shared.runningApplications.filter { ["com.apple.UserNotificationCenter", "com.apple.coreservices.uiagent"].contains($0.bundleIdentifier ?? "") }
        var done = false
        for o in owners {
            for w in (attr(AXUIElementCreateApplication(o.processIdentifier), "AXWindows") as? [AXUIElement]) ?? [] {
                _ = walk(w) { e, _ in
                    guard str(e, "AXRole") == "AXButton", str(e, "AXTitle").hasPrefix("Don") else { return false }
                    done = AXUIElementPerformAction(e, "AXPress" as CFString) == .success; return true
                }
            }
        }
        print("dialog closed through accessibility: \(done)")
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let showing = info.contains { ["UserNotificationCenter", "CoreServicesUIAgent"].contains(($0[kCGWindowOwnerName as String] as? String ?? "").replacingOccurrences(of: " ", with: "")) }
        print("question on screen: \(showing)")
        if !done && showing && num(1) > 0 { click(CGPoint(x: num(1), y: num(2))) }
        rest(0.5); NSRunningApplication(processIdentifier: pid)?.activate(options: [])
    case "dark":     // dark | on or off: the whole Mac's appearance; apps take it from the window server, not from defaults
        typealias SetTheme = @convention(c) (Int32) -> Void
        if let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY), let f = dlsym(lib, "SLSSetAppearanceThemeLegacy") {
            unsafeBitCast(f, to: SetTheme.self)(arg(1) == "off" ? 0 : 1); rest(1)
        } else { ok = false }
    case "display":  // display | w | h: the main display's size, or the largest one that fits in it
        let id = CGMainDisplayID(), modes = (CGDisplayCopyAllDisplayModes(id, nil) as? [CGDisplayMode]) ?? []
        print("modes \(Set(modes.map { "\($0.width)x\($0.height)" }).sorted())")
        if let m = modes.filter({ $0.width <= Int(num(1)) && $0.height <= Int(num(2)) }).max(by: { $0.width * $0.height < $1.width * $1.height }) {
            ok = CGDisplaySetDisplayMode(id, m, nil) == .success; rest(2)
        }
    case "wait": rest(Double(arg(1)) ?? 1)
    case "front": NSRunningApplication(processIdentifier: pid)?.activate(options: [])
    case "place":    // place | window | x | y | w | h
        if let w = window(arg(1)) {
            var p = CGPoint(x: num(2), y: num(3)), s = CGSize(width: num(4), height: num(5))
            AXUIElementSetAttributeValue(w, "AXPosition" as CFString, AXValueCreate(.cgPoint, &p)!)
            AXUIElementSetAttributeValue(w, "AXSize" as CFString, AXValueCreate(.cgSize, &s)!)
            AXUIElementSetAttributeValue(w, "AXPosition" as CFString, AXValueCreate(.cgPoint, &p)!)
        } else { ok = false }
    case "raise": if let w = window(arg(1)) { AXUIElementPerformAction(w, "AXRaise" as CFString); AXUIElementSetAttributeValue(w, "AXMain" as CFString, true as CFBoolean) } else { ok = false }
    case "close": if let w = window(arg(1)), let b = attr(w, "AXCloseButton") { AXUIElementPerformAction(b as! AXUIElement, "AXPress" as CFString) } else { ok = false }
    case "press": if let e = find(arg(1)) { ok = AXUIElementPerformAction(e, "AXPress" as CFString) == .success } else { ok = false }
    case "click": if let e = find(arg(1)) { let f = frame(e); click(CGPoint(x: f.midX, y: f.midY)) } else { ok = false }
    case "dclick": if let e = find(arg(1)) { let f = frame(e), p = CGPoint(x: f.midX, y: f.midY); click(p); mouse(p, [.leftMouseDown, .leftMouseUp], clicks: 2) } else { ok = false }
    case "rclick": if let e = find(arg(1)) { let f = frame(e); mouse(CGPoint(x: f.midX, y: f.midY), [.mouseMoved, .rightMouseDown, .rightMouseUp], button: .right) } else { ok = false }
    case "hover": if let e = find(arg(1)) { let f = frame(e); mouse(CGPoint(x: f.midX, y: f.midY), [.mouseMoved]) } else { ok = false }
    case "clickat": click(at(1))
    case "rclickat": mouse(at(1), [.mouseMoved, .rightMouseDown, .rightMouseUp], button: .right)
    case "dclickat": click(at(1)); mouse(at(1), [.leftMouseDown, .leftMouseUp], clicks: 2)
    case "moveto": mouse(at(1), [.mouseMoved])
    case "drag":
        let p = at(1), q = at(3); mouse(p, [.mouseMoved, .leftMouseDown])
        for i in 1...12 { let t = CGFloat(i) / 12; mouse(CGPoint(x: p.x + (q.x - p.x) * t, y: p.y + (q.y - p.y) * t), [.leftMouseDragged]) }
        mouse(q, [.leftMouseUp])
    case "menu":     // menu | File | Import...
        var e = attr(root, "AXMenuBar").map { $0 as! AXUIElement }
        for (i, n) in a.dropFirst().enumerated() {
            var next: AXUIElement?
            if let e { _ = walk(e) { x, d in if d > 0, d < 4, str(x, "AXTitle") == n { next = x; return true }; return false } }
            e = next
            if let e, i == a.count - 2 { AXUIElementPerformAction(e, "AXPress" as CFString) }
        }
        ok = e != nil
    case "showmenu": if let e = find(arg(1)) { ok = AXUIElementPerformAction(e, "AXShowMenu" as CFString) == .success } else { ok = false }
    case "key": key(arg(1))
    case "type": type(arg(1))
    case "set": if let e = find(arg(1)) { AXUIElementSetAttributeValue(e, "AXValue" as CFString, arg(2) as CFString) } else { ok = false }
    case "shot":     // shot | name | window title (empty: the main window) ; "screen" for all of it
        rest(0.5)
        if arg(2) == "screen" { capture(arg(1), nil) } else if let w = window(arg(2)) { capture(arg(1), frame(w)) } else { ok = false; capture(arg(1), nil) }
        // TREES=1 lists what is on screen with each picture, to write the next steps from
        if ProcessInfo.processInfo.environment["TREES"] != nil { for w in windows() { dump(w) } }
    case "shotel": if let e = find(arg(2)) { capture(arg(1), frame(e).insetBy(dx: -num(3), dy: -num(3))) } else { ok = false }
    case "windows": for w in windows() { print("W \(str(w, "AXTitle")) \(frame(w))") }
    case "tree": if arg(1).isEmpty { for w in windows() { dump(w) }; for k in kids(root) where str(k, "AXRole") != "AXWindow" && str(k, "AXRole") != "AXMenuBar" { dump(k) } } else if let w = window(arg(1)) { dump(w) }
    case "menus": if let m = attr(root, "AXMenuBar") { dump(m as! AXUIElement) }
    default: print("unknown step \(line)")
    }
    rest(0.45)
    print((ok ? "ok   " : "MISS ") + line)
    // what was on screen instead, for the first few steps that missed
    if !ok && ["press", "click", "rclick", "dclick", "showmenu", "menu", "set"].contains(cmd) { misses += 1; if misses <= 6 { for w in windows() { dump(w) } } }
    if app?.isRunning == false && cmd != "quit" { print("APP NOT RUNNING, code \(app?.terminationStatus ?? 0)") }
}
app?.terminate()
