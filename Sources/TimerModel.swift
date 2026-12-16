import Foundation

struct StartupOptions {
    let showsWindow: Bool

    init(arguments: [String]) {
        showsWindow = !arguments.contains("--background")
    }
}

// Only the clock prefix is normalized. Keep the user's description verbatim.
struct ClockInput {
    let time: String
    let label: String?

    static func parse(_ input: String) -> ClockInput? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let regex = try! NSRegularExpression(pattern: #"^(\d{1,2}(?::\d{1,2}(?::\d{1,2})?)?(?:\s*[ap]\.?m?\.?)?)(?:\s+(.+))?$"#, options: [.caseInsensitive])
        let source = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: source.length)) else { return nil }
        let time = source.substring(with: match.range(at: 1)).lowercased()
        guard time.contains(":") || time.contains("a") || time.contains("p") else { return nil }
        let range = match.range(at: 2)
        return ClockInput(time: time, label: range.location == NSNotFound ? nil : source.substring(with: range))
    }
}

enum DurationParser {
    static func seconds(_ input: String, now: Date = Date(), calendar: Calendar = .current) -> TimeInterval? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !text.isEmpty else { return nil }
        if let clock = ClockInput.parse(input) { return clockSeconds(clock.time, now: now, calendar: calendar) }
        if let minutes = Double(text), minutes.isFinite {
            return valid(minutes * 60)
        }
        let regex = try! NSRegularExpression(pattern: #"(\d+(?:\.\d+)?)\s*([hms])"#)
        let source = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: source.length))
        guard !matches.isEmpty else { return nil }
        var end = 0
        var total = 0.0
        var units = Set<String>()
        for match in matches {
            let gap = source.substring(with: NSRange(location: end, length: match.range.location - end))
            guard gap.trimmingCharacters(in: .whitespaces).isEmpty,
                  let amount = Double(source.substring(with: match.range(at: 1))) else { return nil }
            let unit = source.substring(with: match.range(at: 2))
            guard units.insert(unit).inserted else { return nil }
            total += amount * (unit == "h" ? 3600 : unit == "m" ? 60 : 1)
            end = match.range.location + match.range.length
        }
        guard source.substring(from: end).trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        return valid(total)
    }

    // No am/pm means the sooner of the two, so 8:30 in the evening is 8:30 PM.
    private static func clockSeconds(_ text: String, now: Date, calendar: Calendar) -> TimeInterval? {
        let regex = try! NSRegularExpression(pattern: #"^(\d{1,2})(?::(\d{1,2})(?::(\d{1,2}))?)?(?:\s*([ap])\.?m?\.?)?$"#)
        let source = text as NSString
        guard let match = regex.firstMatch(in: text, range: NSRange(location: 0, length: source.length)) else { return nil }
        func piece(_ index: Int) -> String? {
            let range = match.range(at: index)
            return range.location == NSNotFound ? nil : source.substring(with: range)
        }
        guard let hour = piece(1).flatMap(Int.init),
              let minute = Int(piece(2) ?? "0"),
              (0...59).contains(minute) else { return nil }
        let second = piece(3).flatMap(Int.init) ?? 0
        guard (0...59).contains(second) else { return nil }
        let hours: [Int]
        if let meridiem = piece(4) {
            guard (1...12).contains(hour) else { return nil }
            if hour == 12 { hours = [meridiem == "a" ? 0 : 12] }
            else { hours = [meridiem == "a" ? hour : hour + 12] }
        } else if hour == 0 || (13...23).contains(hour) {
            hours = [hour]
        } else if (1...12).contains(hour) {
            hours = [hour == 12 ? 0 : hour, hour == 12 ? 12 : hour + 12]
        } else {
            return nil
        }
        let deadlines = hours.compactMap {
            nextDeadline(hour: $0, minute: minute, second: second, now: now, calendar: calendar)
        }
        guard let deadline = deadlines.min() else { return nil }
        return valid(max(deadline.timeIntervalSince(now), 1))
    }

    private static func nextDeadline(hour: Int, minute: Int, second: Int, now: Date, calendar: Calendar) -> Date? {
        // Match local clock components on the next day, not a fixed 24-hour offset.
        // A missing spring-forward time keeps its minutes (2:30 becomes 3:30).
        calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: minute, second: second),
                          matchingPolicy: .nextTimePreservingSmallerComponents, repeatedTimePolicy: .first)
    }

    private static func valid(_ seconds: Double) -> Double? {
        seconds.isFinite && seconds >= 1 && seconds <= 365 * 86400 ? seconds : nil
    }
}

func ringPhrase(_ deadline: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
    let time = clockTime(deadline, calendar: calendar)
    if calendar.isDate(deadline, inSameDayAs: now) { return "Will ring at \(time)" }
    if isTomorrow(deadline, now: now, calendar: calendar) { return "Will ring tomorrow at \(time)" }
    return "Will ring \(dayText(deadline, now: now, calendar: calendar)) at \(time)"
}

func timerHeading(_ input: String, deadline: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
    let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let clock = ClockInput.parse(text) else { return "\(text) timer" }
    if let label = clock.label { return label }
    let time = clockTime(deadline, calendar: calendar)
    if calendar.isDate(deadline, inSameDayAs: now) { return "Until \(time)" }
    if isTomorrow(deadline, now: now, calendar: calendar) { return "Until \(time) tomorrow" }
    return "Until \(dayText(deadline, now: now, calendar: calendar)) at \(time)"
}

func clockTime(_ date: Date, calendar: Calendar = .current) -> String {
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.locale = calendar.locale ?? .autoupdatingCurrent
    formatter.dateStyle = .none
    formatter.timeStyle = .short
    return formatter.string(from: date)
}

private func isTomorrow(_ date: Date, now: Date, calendar: Calendar) -> Bool {
    guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) else { return false }
    return calendar.isDate(date, inSameDayAs: tomorrow)
}

private func dayText(_ date: Date, now: Date, calendar: Calendar) -> String {
    let formatter = DateFormatter()
    formatter.calendar = calendar
    formatter.timeZone = calendar.timeZone
    formatter.locale = calendar.locale ?? .autoupdatingCurrent
    let sameYear = calendar.component(.year, from: date) == calendar.component(.year, from: now)
    formatter.setLocalizedDateFormatFromTemplate(sameYear ? "MMMd" : "yMMMd")
    return formatter.string(from: date)
}

struct ActiveTimer: Codable, Equatable {
    let id: String
    let deadline: Date
    let input: String
    var label: String? = nil

    func alarmHeading(calendar: Calendar = .current) -> String {
        if let label = label ?? ClockInput.parse(input)?.label { return label }
        return ClockInput.parse(input) != nil ? "\(clockTime(deadline, calendar: calendar)) alarm" : "\(input) timer"
    }

    func notificationBody(calendar: Calendar = .current) -> String {
        if let label = label ?? ClockInput.parse(input)?.label { return label }
        return ClockInput.parse(input) != nil ? "It is \(clockTime(deadline, calendar: calendar))."
                                              : "Your \(input) timer has finished."
    }

    func remaining(at date: Date = Date()) -> Int {
        max(0, Int(ceil(deadline.timeIntervalSince(date))))
    }
}

func countdown(_ seconds: Int) -> String {
    let hours = seconds / 3600
    let minutes = (seconds % 3600) / 60
    let rest = seconds % 60
    return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, rest)
                     : String(format: "%d:%02d", minutes, rest)
}

struct TimerStore {
    let url: URL

    init(url: URL? = nil) {
        self.url = url ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Timeglass/timer.json")
    }

    func load() throws -> ActiveTimer? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return try JSONDecoder().decode(ActiveTimer.self, from: Data(contentsOf: url))
    }

    func save(_ timer: ActiveTimer?) throws {
        guard let timer else {
            if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
            return
        }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(timer).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
