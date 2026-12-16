// Native VM-only UI test. Args: app PID, isolated timer.json path, optional --restore.
import Cocoa
import ApplicationServices
precondition(ProcessInfo.processInfo.environment["TIMEGLASS_VM_TEST"] == "1", "VM only")
let pid = pid_t(CommandLine.arguments[1])!
let app = AXUIElementCreateApplication(pid)
let state = CommandLine.arguments[2]
let events = state + ".events"
var permissionHandled = false
func attr(_ e: AXUIElement, _ key: String) -> Any? {
    var result: CFTypeRef?
    AXUIElementCopyAttributeValue(e, key as CFString, &result)
    return result
}
func nodes(_ e: AXUIElement, _ depth: Int = 0) -> [AXUIElement] {
    if depth > 15 { return [] }
    return [e] + ((attr(e, "AXChildren") as? [AXUIElement]) ?? []).flatMap { nodes($0, depth + 1) }
}
func name(_ e: AXUIElement) -> String { (attr(e, "AXTitle") as? String) ?? (attr(e, "AXDescription") as? String) ?? "" }
func log(_ value: String) {
    try! FileManager.default.createDirectory(at: URL(fileURLWithPath: events).deletingLastPathComponent(), withIntermediateDirectories: true)
    let row = String(format: "%.6f,%@\n", ProcessInfo.processInfo.systemUptime, value)
    if !FileManager.default.fileExists(atPath: events) { FileManager.default.createFile(atPath: events, contents: nil) }
    let file = FileHandle(forWritingAtPath: events)!
    file.seekToEndOfFile(); file.write(Data(row.utf8)); file.closeFile()
    try! FileHandle.standardOutput.write(contentsOf: Data((value + "\n").utf8))
}
func wait(_ message: String, seconds: Double = 8, _ check: () -> Bool) {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end {
        handlePermissionPrompt()
        if check() { log("PASS " + message); return }
        RunLoop.current.run(until: Date().addingTimeInterval(0.025))
    }
    log("FAIL " + message + ": " + nodes(app).map { name($0) + "=" + String(describing: attr($0, "AXValue")) }.joined(separator: " | "))
    exit(1)
}
func pause(_ seconds: Double) { RunLoop.current.run(until: Date().addingTimeInterval(seconds)) }
func handlePermissionPrompt() {
    if permissionHandled { return }
    let policy = ProcessInfo.processInfo.environment["TIMEGLASS_NOTIFICATION_POLICY"] ?? "allow"
    for candidate in NSWorkspace.shared.runningApplications {
        guard candidate.processIdentifier == pid || (candidate.bundleIdentifier ?? "").lowercased().contains("notification") else { continue }
        let ax = AXUIElementCreateApplication(candidate.processIdentifier)
        for window in (attr(ax, "AXWindows") as? [AXUIElement]) ?? [] {
            let all = nodes(window)
            guard all.contains(where: { (name($0) + ((attr($0, "AXValue") as? String) ?? "")).contains("Timeglass") }) else { continue }
            if let button = all.first(where: { element in
                let text = name(element).lowercased()
                return ["AXButton", "AXMenuItem"].contains(attr(element, "AXRole") as? String ?? "") && (policy == "deny" ? text.contains("allow") && text.contains("don") : text == "allow")
            }) {
                precondition(AXUIElementPerformAction(button, kAXPressAction as CFString) == .success)
                permissionHandled = true
                pause(0.25)
                log("QA notification permission " + policy)
                return
            }
            if let options = all.first(where: { name($0) == "Options" && attr($0, "AXRole") as? String == "AXButton" }) {
                AXUIElementPerformAction(options, kAXPressAction as CFString)
            }
        }
    }
}
func press(_ code: CGKeyCode) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)!
        event.flags = []
        event.post(tap: .cghidEventTap)
    }
    pause(0.15)
}
func ringing() -> Bool {
    let all = nodes(app)
    return all.contains { name($0) == "Dismiss" || name($0) == "Dismiss alarm" }
        && all.contains { attr($0, "AXValue") as? String == "Time’s up" }
}
func windowVisible() -> Bool {
    let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
    return windows.contains { item in
        let bounds = item[kCGWindowBounds as String] as? [String: Double] ?? [:]
        return item[kCGWindowOwnerPID as String] as? Int == Int(pid) && (bounds["Height"] ?? 0) > 100
    }
}
func show() {
    wait("app registered") { NSRunningApplication(processIdentifier: pid) != nil }
    wait("menu ready") { nodes(app).contains { name($0) == "Show Timer" } }
    NSRunningApplication(processIdentifier: pid)!.activate(options: [])
    AXUIElementSetAttributeValue(app, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    if let menu = nodes(app).first(where: { name($0) == "Show Timer" }) { AXUIElementPerformAction(menu, kAXPressAction as CFString) }
    wait("timer window shown") { windowVisible() && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid }
}
func receiver() {
    let name = ProcessInfo.processInfo.environment["TIMEGLASS_FOCUS_EXECUTABLE"] ?? "receiver"
    let target = NSWorkspace.shared.runningApplications.first { $0.executableURL?.lastPathComponent == name }!
    target.activate(options: [])
    AXUIElementSetAttributeValue(AXUIElementCreateApplication(target.processIdentifier), kAXFrontmostAttribute as CFString, kCFBooleanTrue)
    wait("other app focused") { NSWorkspace.shared.frontmostApplication?.processIdentifier == target.processIdentifier }
}
func start(_ input: String) {
    show()
    guard let field = nodes(app).first(where: { attr($0, "AXRole") as? String == "AXTextField" }) else { fatalError("missing entry") }
    precondition(AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, input as CFString) == .success)
    press(36)
    wait("timer started") { FileManager.default.fileExists(atPath: state) && !ringing() && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid }
    press(53)
    wait("countdown hidden") { !windowVisible() }
    receiver()
}
func checkRing(_ label: String? = nil) {
    wait("alarm surfaced", seconds: 20) { ringing() && windowVisible() }
    wait("alarm took focus") { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid }
    if let label { precondition(nodes(app).contains { attr($0, "AXValue") as? String == label }, "missing label") }
    precondition(FileManager.default.fileExists(atPath: state), "ringing alarm lost saved state")
    log("RINGING")
    precondition(!nodes(app).contains { attr($0,"AXValue") as? String == "Alarm sound unavailable" }, "Audio playback failed")
}
func dismissed() {
    wait("alarm dismissed and state cleared") { !ringing() && !FileManager.default.fileExists(atPath: state) }
    log("DISMISSED")
    pause(1)
    precondition(!ringing(), "dismissed alarm resurrected")
}

if let marker = CommandLine.arguments.firstIndex(of: "--notification-settings") {
    let bundleID = CommandLine.arguments[marker + 1]
    precondition(bundleID.hasPrefix("com.moritz.timeglass.alarmqa."), "Only change disposable QA notification settings")
    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=\(bundleID)")!)
    pause(4)
    for running in NSWorkspace.shared.runningApplications where running.bundleIdentifier == "com.apple.systempreferences" {
        running.activate(options: [.activateAllWindows])
        let settingsApp = AXUIElementCreateApplication(running.processIdentifier)
        AXUIElementSetAttributeValue(settingsApp,kAXFrontmostAttribute as CFString,kCFBooleanTrue)
        wait("QA notification settings loaded", seconds: 20) { nodes(settingsApp).contains { attr($0,"AXValue") as? String == "Allow notifications" } }
        let desired = CommandLine.arguments[marker + 2] == "allow" ? 1 : 0
        let toggle = nodes(settingsApp).first { attr($0,"AXRole") as? String == "AXCheckBox" }
        guard let toggle else { fatalError("Missing QA notification toggle for \(bundleID)") }
        if (attr(toggle,"AXValue") as? NSNumber)?.intValue != desired {
            precondition(AXUIElementPerformAction(toggle,kAXPressAction as CFString) == .success)
        }
        wait("QA notification policy configured") { (attr(toggle,"AXValue") as? NSNumber)?.intValue == desired }
        running.terminate()
    }
    exit(0)
}
if CommandLine.arguments.contains("--ready") {
    show(); press(53)
    exit(0)
}
if CommandLine.arguments.contains("--start-and-hide") {
    start("12s")
    exit(0)
}
if CommandLine.arguments.contains("--prime-permission") { start("90s"); exit(0) }
if CommandLine.arguments.contains("--cancel") { show(); press(36); dismissed(); exit(0) }
if CommandLine.arguments.contains("--restore") {
    let marker = CommandLine.arguments.firstIndex(of: "--restored-label")
    let label = marker.map { CommandLine.arguments[$0 + 1] } ?? "Restored meeting"
    checkRing(label)
    press(36); dismissed()
    exit(0)
}
let formatter = DateFormatter(); formatter.dateFormat = "h:mm:ssa"; formatter.locale = Locale(identifier: "en_US_POSIX")
start(formatter.string(from: Date().addingTimeInterval(10)) + " Alhay call")
checkRing("Alhay call")
pause(6)
receiver(); pause(2)
precondition(windowVisible() && ringing(), "ringing window hid on focus loss")
precondition(NSWorkspace.shared.frontmostApplication?.processIdentifier != pid, "alarm repeatedly stole focus")
let button = nodes(app).first { name($0) == "Dismiss" || name($0) == "Dismiss alarm" }!
precondition(AXUIElementPerformAction(button, kAXPressAction as CFString) == .success)
dismissed()
pause(3)
for key: CGKeyCode in [36, 76, 53] {
    start("4s")
    let stale = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true)!
    stale.flags = []
    // Post directly to the app to preserve the original timestamp. The HID
    // tap restamps synthetic events when they enter the hardware event queue.
    stale.timestamp = CGEventTimestamp(ProcessInfo.processInfo.systemUptime * 1_000_000_000)
    checkRing()
    stale.postToPid(pid)
    pause(0.15)
    let repeated = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true)!
    repeated.flags = []
    repeated.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
    repeated.post(tap: .cghidEventTap)
    pause(0.15)
    precondition(ringing(), "old or repeated key dismissed alarm")
    press(key); dismissed()
}
log("PASS full native alarm lifecycle")
