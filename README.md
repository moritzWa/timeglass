# Timeglass

<img src="assets/Timeglass.png" width="88" height="88" alt="Timeglass hourglass icon">

A small native macOS timer with the same glass styling as Clipglass.

![Timeglass with a ten-minute duration ready to start](docs/timeglass.png)

1. Open Timeglass.
2. Type `10m` or `8:30` and press **Enter**.
3. Press **Enter** again while Timeglass is focused to stop the countdown.

**Escape** hides a countdown without stopping it. Click its Dock icon or
launch Timeglass again to see the countdown. Only one timer runs at a time.
While a timer runs, the bottom line says when it will ring.

Durations include `90s`, `10m`, `1h` and `1h 30m`. A bare number means minutes.
Decimals work too: `1.5m` is 90 seconds. Durations range from one second to one year.

A clock time rings at that time. `8:30` means the next 8:30, so in the evening
it is 8:30 PM. `8:30am`, `8:30pm` and `20:30` pick one. `8:30:15` includes seconds.
Hours alone work with am/pm: `2pm`, `2 PM` or `12am`. Add a description after
any clock time, such as `2pm alhay call`, `2:15pm Alhay call` or `14:15 Alhay call`.
The bottom line previews when it will ring and the description before you press
Enter. The description keeps its spelling, appears above the countdown and is
shown in the alarm popup and used in the backup notification.
A time that has passed uses its next occurrence in your local time zone.
Across daylight saving changes it keeps the local clock time. A missing
spring-forward time keeps its minutes (`2:30am` becomes `3:30am`); a repeated
fall-back time uses its first occurrence. Parsing is local, without a model or network call.

## Alarms

When time is up, Timeglass comes to the front and plays a repeating alarm. The
window shows the meeting description and stays visible even if you switch apps.
Click **Dismiss**, or press **Enter** or **Escape** while Timeglass is focused,
to stop the sound. Holding a key down does not dismiss a newly raised alarm.

Alarm audio uses your Mac's normal output volume and mute setting. Notification
permission is not required for the local sound and popup. Keep Timeglass running
for this alarm; hiding or closing its countdown window leaves it running.

## Backup notifications

Allow notifications when macOS asks on the first timer for a backup alert. macOS schedules the
notification with its default notification sound. It can deliver the alert even
after you explicitly quit Timeglass, but the repeating sound and popup require
the app to be running. Reopening an expired, undismissed alarm starts it ringing.

Backup sound, Focus modes, and banner presentation follow macOS notification
settings. If permission is denied, the local alarm still works; the countdown
shows that backup notifications are unavailable.

The countdown uses a saved wall-clock deadline, so hiding the app or sleeping
does not reset it. A sleeping Mac may show the notification when it wakes;
Timeglass does not wake the computer. It cannot alert while the Mac is shut down.

## Download and install

**[Download Timeglass for Apple Silicon](https://github.com/moritzWa/timeglass/releases/download/v0.1.0/Timeglass-0.1.0-macos-arm64.zip)** · [All releases](https://github.com/moritzWa/timeglass/releases)

Requires **macOS 26 or later** and an **Apple Silicon Mac** (M1 or newer).

1. Download and unzip the archive.
2. Drag **Timeglass.app** into **Applications**, then open it.
3. Type a duration and press Enter. Allow notifications when macOS asks.

The download is Developer ID signed, notarized by Apple, and includes a stapled
notarization ticket. No developer tools or account are needed. Checksums are
provided on the release page. To update, replace the app with a newer download.

## Build from source

Requires Apple Silicon, macOS 26+, and Xcode Command Line Tools.
The app uses Swift, AppKit's native `NSGlassEffectView`, and UserNotifications.
No webview, account, network client, package dependency or background server.

```sh
git clone https://github.com/moritzWa/timeglass.git
cd timeglass
sh scripts/test.sh
sh scripts/build.sh
sh scripts/install.sh
```

Packaging uses an available Developer ID certificate, or ad-hoc signing if none
exists. Source builds are for local development. Official release archives are
notarized; see [release instructions](docs/RELEASING.md) for signing and verification.

The editable icon is `assets/Timeglass.svg`. Rebuild it with
`python3 scripts/build-icon.py` (Pillow, ImageMagick and macOS iconutil).

## Local state and diagnostics

One small file, `~/Library/Application Support/Timeglass/timer.json`, records the
current timer's deadline, input, description and notification identifier. Stopping
the countdown or dismissing its alarm removes it. There is no history, telemetry
or clipboard access.

To inspect notification authorization and pending/delivered counts without
starting a timer:

```sh
/Applications/Timeglass.app/Contents/MacOS/timeglass --notification-status
```

To start without showing or activating the panel, use
`open -g -a /Applications/Timeglass.app --args --background`. Saved timers and
notifications still work. Clicking its Dock icon shows the panel normally.

Model tests cover duration validation, countdown formatting, elapsed deadlines,
state round-trips and clearing stopped timers. Native checks run in a muted
macOS VM, never through sound playback on the user's desktop.
See [test results](docs/TESTING.md).

## License

[MIT](LICENSE). Contributions are welcome; see [CONTRIBUTING.md](CONTRIBUTING.md).
