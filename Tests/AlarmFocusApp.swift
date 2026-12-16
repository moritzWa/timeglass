// A disposable fullscreen app for native alarm attention tests. VM only.
import Cocoa
@MainActor final class FocusDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var window: NSWindow!
    func applicationDidFinishLaunching(_ notification: Notification) {
        window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 640, height: 400),
                          styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false)
        window.title = "Timeglass fullscreen QA"
        window.delegate = self
        window.collectionBehavior = [.fullScreenPrimary]
        let label = NSTextField(labelWithString: "Timeglass should appear above this fullscreen test app.")
        label.frame = NSRect(x: 24, y: 180, width: 600, height: 30)
        window.contentView?.addSubview(label)
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.window.toggleFullScreen(nil) }
    }
    func windowDidEnterFullScreen(_ notification: Notification) {
        try! FileHandle.standardOutput.write(contentsOf: Data("READY_FULLSCREEN\n".utf8))
    }
}
@main enum AlarmFocusApp {
    @MainActor static func main() {
        precondition(ProcessInfo.processInfo.environment["TIMEGLASS_VM_TEST"] == "1", "VM only")
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = FocusDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
