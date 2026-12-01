import Foundation

@main struct ModelTests {
    static func main() throws {
        let valid: [(String, Double)] = [("10m", 600), ("90s", 90), ("1h 30m", 5400),
            ("1h30m15s", 5415), (" 10M ", 600), ("10", 600), ("1.5m", 90), ("1s", 1), ("42", 2520)]
        for (input, expected) in valid { precondition(DurationParser.seconds(input) == expected, input) }
        for input in ["", "0", "0s", "-1m", "0.1s", "10mx", "abc10m", "1m 2m", "inf", "nan",
                      "999999999999999999h", "8:60", "8:30m", "25:00", "24:00", "13:30pm", "0:30am",
                      "8::30", "8:30xm"] {
            precondition(DurationParser.seconds(input) == nil, "Must reject: \(input)")
        }

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/New_York")!
        calendar.locale = Locale(identifier: "en_US")
        let evening = date(2026, 11, 30, 19, 50, calendar: calendar)
        func fires(_ input: String, _ expected: Date) {
            guard let seconds = DurationParser.seconds(input, now: evening, calendar: calendar) else {
                preconditionFailure("Rejected \(input)")
            }
            let deadline = evening.addingTimeInterval(seconds)
            precondition(abs(deadline.timeIntervalSince(expected)) < 0.001,
                         "\(input) -> \(deadline) not \(expected)")
        }
        let tonight = date(2026, 11, 30, 20, 30, calendar: calendar)
        fires("8:30", tonight)
        fires("8:30pm", tonight)
        fires("8:30 PM", tonight)
        fires("8:30p", tonight)
        fires("8:30 p.m.", tonight)
        fires("  8:30  ", tonight)
        fires("20:30", tonight)
        fires("08:30", tonight)
        fires("8:30:00", tonight)
        fires("8:30:30pm", date(2026, 11, 30, 20, 30, 30, calendar: calendar))
        fires("8:30am", date(2026, 12, 1, 8, 30, calendar: calendar))
        fires("7:30", date(2026, 12, 1, 7, 30, calendar: calendar))
        fires("12:00", date(2026, 12, 1, 0, 0, calendar: calendar))
        fires("12:00pm", date(2026, 12, 1, 12, 0, calendar: calendar))
        fires("0:30", date(2026, 12, 1, 0, 30, calendar: calendar))
        let morning = date(2026, 11, 30, 8, 0, calendar: calendar)
        let morningSeconds = DurationParser.seconds("8:30", now: morning, calendar: calendar)
        precondition(morningSeconds == 30 * 60, "Morning 8:30 must be 8:30 AM, not PM")
        let noon = date(2026, 11, 30, 11, 0, calendar: calendar)
        let noonSeconds = DurationParser.seconds("12:00", now: noon, calendar: calendar)
        precondition(noonSeconds == 60 * 60, "11:00 plus 12:00 must be noon")

        precondition(clockTime(tonight, calendar: calendar) == "8:30\u{202F}PM")
        precondition(ringPhrase(tonight, now: evening, calendar: calendar) == "Will ring at 8:30\u{202F}PM")
        precondition(timerHeading("42m", deadline: tonight, now: evening, calendar: calendar) == "42m timer")
        precondition(timerHeading("8:30", deadline: tonight, now: evening, calendar: calendar) == "Until 8:30\u{202F}PM")
        let tomorrowMorning = date(2026, 12, 1, 8, 30, calendar: calendar)
        precondition(ringPhrase(tomorrowMorning, now: evening, calendar: calendar) == "Will ring tomorrow at 8:30\u{202F}AM")
        precondition(timerHeading("8:30am", deadline: tomorrowMorning, now: evening, calendar: calendar) == "Until 8:30\u{202F}AM tomorrow")
        let later = date(2026, 12, 3, 20, 30, calendar: calendar)
        precondition(ringPhrase(later, now: evening, calendar: calendar) == "Will ring Dec 3 at 8:30\u{202F}PM")
        precondition(timerHeading("8:30", deadline: later, now: evening, calendar: calendar) == "Until Dec 3 at 8:30\u{202F}PM")
        let nextYear = date(2027, 12, 3, 20, 30, calendar: calendar)
        precondition(ringPhrase(nextYear, now: evening, calendar: calendar) == "Will ring Dec 3, 2027 at 8:30\u{202F}PM")
        let withSeconds = date(2026, 11, 30, 20, 30, 15, calendar: calendar)
        precondition(clockTime(withSeconds, calendar: calendar) == "8:30\u{202F}PM")
        precondition(ringPhrase(withSeconds, now: evening, calendar: calendar) == "Will ring at 8:30\u{202F}PM")

        precondition(countdown(600) == "10:00")
        precondition(countdown(3661) == "1:01:01")
        precondition(countdown(0) == "0:00")
        let now = Date(timeIntervalSince1970: 1000)
        let timer = ActiveTimer(id: "synthetic", deadline: now.addingTimeInterval(600), input: "10m")
        precondition(timer.remaining(at: now) == 600)
        precondition(timer.remaining(at: now.addingTimeInterval(599.2)) == 1)
        precondition(timer.remaining(at: now.addingTimeInterval(900)) == 0)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("timeglass-test-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = TimerStore(url: folder.appendingPathComponent("timer.json"))
        let empty = try store.load()
        precondition(empty == nil)
        try store.save(timer)
        let loaded = try store.load()
        precondition(loaded == timer)
        try store.save(nil)
        let stopped = try store.load()
        precondition(stopped == nil)
        print("PASS: duration parsing, clock times, ring wording, countdown, wall-clock deadlines, persistence and cancellation")
    }

    private static func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int, _ second: Int = 0,
                             calendar: Calendar) -> Date {
        var parts = DateComponents()
        parts.calendar = calendar
        parts.timeZone = calendar.timeZone
        parts.year = year
        parts.month = month
        parts.day = day
        parts.hour = hour
        parts.minute = minute
        parts.second = second
        return calendar.date(from: parts)!
    }
}
