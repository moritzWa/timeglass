import AppKit
import AVFAudio
import UserNotifications

// Match Clipglass's native AppKit glass, 26pt corners, light veil and typography.
@MainActor final class GlassVeil: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.windowBackgroundColor.withAlphaComponent(0.18).setFill()
        bounds.fill()
    }
}

@MainActor final class TimerWindow: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextFieldDelegate, UNUserNotificationCenterDelegate {
    private var window: TimerWindow!
    private let entry = NSTextField()
    private let title = NSTextField(labelWithString: "Timeglass")
    private let clock = NSTextField(labelWithString: "10:00")
    private let ring = NSTextField(labelWithString: "")
    private let hint = NSTextField(labelWithString: "Enter to start · Esc to hide")
    private let settings = NSButton(title: "Notification settings…", target: nil, action: nil)
    private let dismiss = NSButton(title: "Dismiss", target: nil, action: nil)
    private let center = UNUserNotificationCenter.current()
    #if TIMEGLASS_VM_TEST
    // Isolate saved state without changing HOME, which also redirects macOS
    // audio and notification service preferences in native GUI tests.
    private let store = TimerStore(url: URL(fileURLWithPath: ProcessInfo.processInfo.environment["TIMEGLASS_TEST_STATE"]!))
    #else
    private let store = TimerStore()
    #endif
    private var active: ActiveTimer?
    private var pendingID: String?
    private var generation = UUID()
    private var pulse: Timer?
    private var keys: Any?
    private var ringingID: String?
    private var ringingSince: TimeInterval = 0
    private var alarmSound: AVAudioPlayer?
    private var attentionRequest: Int?

    func applicationDidFinishLaunching(_ notification: Notification) {
        center.delegate = self
        makeWindow()
        makeMenu()
        pulse = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(pulse!, forMode: .common)
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if modifiers.isEmpty && (event.keyCode == 36 || event.keyCode == 76) {
                if !event.isARepeat { self.toggleTimer(eventTime: event.timestamp) }
                return nil
            }
            if modifiers.isEmpty && event.keyCode == 53 {
                if self.ringingID != nil {
                    if !event.isARepeat && event.timestamp > self.ringingSince { self.stop() }
                } else { self.window.orderOut(nil) }
                return nil
            }
            return event
        }
        if StartupOptions(arguments: CommandLine.arguments).showsWindow { showWindow() }
        restore()
    }

    private func makeWindow() {
        let frame = NSRect(x: 0, y: 0, width: 480, height: 198)
        // A nonactivating panel can join another app’s fullscreen Space. A
        // regular NSWindow remains behind it even with fullScreenAuxiliary.
        window = TimerWindow(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.hidesOnDeactivate = false
        window.becomesKeyOnlyIfNeeded = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.title = "Timeglass"
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = true
        window.isMovableByWindowBackground = true
        let glass = NSGlassEffectView(frame: frame)
        glass.style = .regular
        glass.cornerRadius = 26
        glass.wantsLayer = true
        glass.layer?.cornerRadius = 26
        glass.layer?.masksToBounds = true
        let content = GlassVeil(frame: frame)
        glass.contentView = content
        window.contentView = glass
        title.frame = NSRect(x: 26, y: 151, width: 428, height: 22)
        title.font = .systemFont(ofSize: 13, weight: .medium)
        title.textColor = .secondaryLabelColor
        content.addSubview(title)
        entry.frame = NSRect(x: 24, y: 75, width: 432, height: 57)
        entry.font = .systemFont(ofSize: 42, weight: .regular)
        entry.placeholderString = "10m or 2pm call"
        entry.delegate = self
        entry.isBordered = false
        entry.drawsBackground = false
        entry.focusRingType = .none
        entry.cell?.isScrollable = true
        entry.setAccessibilityLabel("Timer duration or clock time and description")
        content.addSubview(entry)
        clock.frame = entry.frame
        clock.font = .monospacedDigitSystemFont(ofSize: 44, weight: .regular)
        clock.isHidden = true
        clock.setAccessibilityLabel("Time remaining")
        content.addSubview(clock)
        hint.frame = NSRect(x: 26, y: 30, width: 428, height: 20)
        hint.font = .systemFont(ofSize: 12)
        hint.textColor = .secondaryLabelColor
        content.addSubview(hint)
        settings.isBordered = false
        settings.font = .systemFont(ofSize: 11)
        settings.contentTintColor = .controlAccentColor
        settings.target = self
        settings.action = #selector(openNotificationSettings)
        settings.sizeToFit()
        settings.frame = NSRect(x: frame.width - 26 - settings.frame.width, y: 7,
                                 width: settings.frame.width, height: 22)
        settings.isHidden = true
        content.addSubview(settings)
        ring.frame = NSRect(x: 26, y: 8, width: settings.frame.minX - 42, height: 20)
        ring.font = hint.font
        ring.textColor = .secondaryLabelColor
        ring.isHidden = true
        ring.lineBreakMode = .byTruncatingTail
        ring.setAccessibilityLabel("When the timer rings")
        content.addSubview(ring)
        // Centered away from the glass corners; no nested corner intersection.
        dismiss.frame = NSRect(x: 160, y: 25, width: 160, height: 34)
        dismiss.bezelStyle = .rounded
        dismiss.keyEquivalent = "\r"
        dismiss.target = self
        dismiss.action = #selector(dismissAlarm)
        dismiss.setAccessibilityLabel("Dismiss alarm")
        dismiss.isHidden = true
        content.addSubview(dismiss)
        window.center()
    }

    private func makeMenu() {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let show = appMenu.addItem(withTitle: "Show Timer", action: #selector(showWindow), keyEquivalent: "")
        show.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Timeglass", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        menu.addItem(appItem)
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        let edit = NSMenu(title: "Edit")
        for (name, action, key) in [("Cut", "cut:", "x"), ("Copy", "copy:", "c"), ("Paste", "paste:", "v"), ("Select All", "selectAll:", "a")] {
            edit.addItem(withTitle: name, action: Selector(action), keyEquivalent: key)
        }
        editItem.submenu = edit
        menu.addItem(editItem)
        NSApp.mainMenu = menu
    }

    @objc func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        if active == nil && pendingID == nil { window.makeFirstResponder(entry) }
        tick()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWindow()
        return false
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if ringingID != nil { stop() }
        window.orderOut(nil)
        return false
    }
    func windowDidResignKey(_ notification: Notification) {
        if ringingID == nil { window.orderOut(nil) }
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    @objc private func openNotificationSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension")!)
    }

    func controlTextDidChange(_ notification: Notification) {
        guard active == nil, pendingID == nil else { return }
        let now = Date()
        let input = entry.stringValue
        guard let clock = ClockInput.parse(input),
              let seconds = DurationParser.seconds(input, now: now) else {
            ring.isHidden = true
            hint.stringValue = "Enter to start · Esc to hide"
            return
        }
        let phrase = ringPhrase(now.addingTimeInterval(seconds), now: now)
        ring.stringValue = clock.label.map { "\(phrase) · \($0)" } ?? phrase
        ring.toolTip = ring.stringValue
        ring.isHidden = false
        hint.stringValue = "Enter to start · Esc to hide"
    }

    private func toggleTimer(eventTime: TimeInterval) {
        if ringingID != nil {
            if eventTime > ringingSince { stop() }
            return
        }
        if let timer = active, timer.remaining() == 0 { beginRinging(timer); return }
        if active != nil || pendingID != nil { stop(); return }
        let input = entry.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let seconds = DurationParser.seconds(input) else {
            hint.stringValue = "Try 10m, 1h 30m, 8:30 or 2pm call. A number means minutes."
            return
        }
        let id = UUID().uuidString
        let token = UUID()
        generation = token
        let fired = Date()
        let interval = DurationParser.seconds(input, now: fired) ?? seconds
        let timer = ActiveTimer(id: id, deadline: fired.addingTimeInterval(interval), input: input,
                                label: ClockInput.parse(input)?.label)
        do { try store.save(timer) }
        catch {
            hint.stringValue = "Could not start timer: \(error.localizedDescription)"
            return
        }
        // Start locally before asking about optional backup notifications.
        active = timer
        pendingID = id
        entry.isEnabled = false
        settings.isHidden = true
        present(timer)
        tick()
        Task { @MainActor in
            let allowed = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            guard generation == token, active?.id == id else { return }
            if ringingID != nil { pendingID = nil; return }
            var backupAvailable = false
            if allowed, timer.remaining() > 0 {
                let request = UNNotificationRequest(identifier: id, content: alarmNotificationContent(for: timer),
                    trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(timer.deadline.timeIntervalSinceNow, 1), repeats: false))
                do { try await center.add(request); backupAvailable = true }
                catch { /* The local alarm remains active. */ }
            }
            guard generation == token, active?.id == id else {
                center.removePendingNotificationRequests(withIdentifiers: [id])
                return
            }
            pendingID = nil
            if !backupAvailable && ringingID == nil {
                hint.stringValue = "Enter to stop · Backup notifications unavailable"
                settings.isHidden = false
            }
        }
    }

    private func stop() {
        generation = UUID()
        alarmSound?.stop()
        alarmSound = nil
        ringingID = nil
        if let request = attentionRequest { NSApp.cancelUserAttentionRequest(request) }
        attentionRequest = nil
        let ids = [active?.id, pendingID].compactMap { $0 }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
        active = nil
        pendingID = nil
        reset("Timer stopped · Enter to start again")
        do { try store.save(nil) }
        catch { hint.stringValue = "Timer stopped. Could not clear its saved state." }
    }

    @objc private func dismissAlarm() { stop() }

    private func beginRinging(_ timer: ActiveTimer) {
        guard ringingID != timer.id else { return }
        // showWindow calls tick again. Establish ownership before presenting.
        ringingID = timer.id
        ringingSince = ProcessInfo.processInfo.systemUptime
        title.stringValue = timer.alarmHeading()
        title.toolTip = title.stringValue
        entry.isHidden = true
        clock.font = .systemFont(ofSize: 42, weight: .regular)
        clock.stringValue = "Time’s up"
        clock.isHidden = false
        clock.setAccessibilityLabel("Alarm status")
        ring.isHidden = true
        hint.isHidden = true
        settings.isHidden = true
        dismiss.isHidden = false
        // Own the playback buffer instead of a cached system alert sound.
        // The alarm must keep looping when a backup notification is delivered.
        for name in ["Sosumi", "Glass"] {
            if let sound = try? AVAudioPlayer(contentsOf: URL(fileURLWithPath: "/System/Library/Sounds/\(name).aiff")) {
                alarmSound = sound
                break
            }
        }
        alarmSound?.numberOfLoops = -1
        alarmSound?.volume = 1
        if alarmSound?.play() != true {
            hint.stringValue = "Alarm sound unavailable"
            hint.isHidden = false
            hint.frame.origin.y = 5
        }
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.level = .floating
        window.center()
        showWindow()
        window.makeFirstResponder(dismiss)
        window.orderFrontRegardless()
        attentionRequest = NSApp.requestUserAttention(.criticalRequest)
    }

    private func present(_ timer: ActiveTimer) {
        clock.font = .monospacedDigitSystemFont(ofSize: 44, weight: .regular)
        clock.setAccessibilityLabel("Time remaining")
        title.stringValue = timerHeading(timer.input, deadline: timer.deadline)
        title.toolTip = title.stringValue
        entry.isHidden = true
        clock.isHidden = false
        hint.stringValue = "Enter to stop · Esc to hide"
        ring.stringValue = ringPhrase(timer.deadline)
        ring.isHidden = false
    }

    private func reset(_ message: String) {
        dismiss.isHidden = true
        hint.isHidden = false
        hint.frame.origin.y = 30
        entry.isEnabled = true
        entry.isHidden = false
        clock.isHidden = true
        ring.isHidden = true
        title.stringValue = "Timeglass"
        hint.stringValue = message
        settings.isHidden = true
        if window.isKeyWindow { window.makeFirstResponder(entry); entry.selectText(nil) }
    }

    private func tick() {
        guard let timer = active else { return }
        if ringingID == timer.id { return }
        let remaining = timer.remaining()
        clock.stringValue = countdown(remaining)
        ring.stringValue = ringPhrase(timer.deadline)
        if remaining == 0 {
            beginRinging(timer)
        }
    }

    private func restore() {
        do {
            guard let timer = try store.load() else { return }
            entry.stringValue = timer.input
            let token = generation
            // Make Enter cancel the saved timer immediately, even while the
            // native notification service is still checking its pending list.
            active = timer
            present(timer)
            tick()
            Task { @MainActor in
                let requests = await center.pendingNotificationRequests()
                guard generation == token, active?.id == timer.id, ringingID == nil else { return }
                if !requests.contains(where: { $0.identifier == timer.id }), timer.remaining() > 0 {
                    let request = UNNotificationRequest(identifier: timer.id, content: alarmNotificationContent(for: timer),
                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(timer.deadline.timeIntervalSinceNow, 1), repeats: false))
                    try? await center.add(request)
                    if generation != token { center.removePendingNotificationRequests(withIdentifiers: [timer.id]) }
                }
            }
        } catch { hint.stringValue = "Could not restore the previous timer. Enter a new duration." }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        // The app owns the repeating sound. Keep the scheduled sound for quit fallback.
        completionHandler([.banner, .list])
    }
}

@main struct Timeglass {
    @MainActor static func main() {
        if CommandLine.arguments.contains("--notification-status") {
            let group = DispatchGroup()
            let center = UNUserNotificationCenter.current()
            group.enter()
            center.getNotificationSettings { settings in
                print("authorization=\(settings.authorizationStatus.rawValue) sound=\(settings.soundSetting.rawValue)")
                group.leave()
            }
            group.enter()
            center.getPendingNotificationRequests { requests in
                print("pending=\(requests.count) withSound=\(requests.filter { $0.content.sound != nil }.count)")
                group.leave()
            }
            group.enter()
            center.getDeliveredNotifications { notifications in
                print("delivered=\(notifications.count) withSound=\(notifications.filter { $0.request.content.sound != nil }.count)")
                group.leave()
            }
            if group.wait(timeout: .now() + 10) == .timedOut { exit(1) }
            return
        }
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
