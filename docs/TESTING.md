# Testing

## Model checks

`sh scripts/test.sh` checks valid and malformed durations, clock times, ring-time
wording, bounds, countdown formatting, wall-clock expiry, persistence, and
removal of cancelled state.
The test store is a unique temporary directory, not the user's app data.

## Native checks (2026-11-25)

The development app ran in an isolated macOS 26.5.2 VM. Audio output was verified
muted before any timer was started. No sound was played on the host Mac.

- Enter on `10m` created one native pending notification with sound and a saved
  deadline. A second Enter removed both the pending notification and state file.
- A 20-second countdown finished and displayed the native “Time's up” banner.
- A 60-second timer restored after process termination and relaunch. Enter then
  cancelled the restored timer; native pending count returned to zero.
- A ten-second timer created one sound-enabled pending request. The app process
  was terminated. macOS then reported zero pending requests and one delivered
  notification whose sound was present.
- The initial notification permission banner was allowed inside the VM. Native
  diagnostics reported authorized notifications and enabled notification sound.
- The window's glass backing was clipped to its 26pt silhouette and checked from
  a fresh desktop capture. The README screenshot uses only a generated duration.

Sound attachment and delivery were checked through UserNotifications, not by
listening to the muted VM. Sleep/reboot delivery and physical audio output have
not been exercised. Those remain subject to macOS notification and Focus settings.

## Ringing alarm checks (2026-12-15)

The alarm ran in a muted macOS VM. Native accessibility events drove the app,
including a separate fullscreen fixture. ScreenCaptureKit recorded the VM audio
mix before the muted output. The other test app was silent.

- The labeled alarm appeared above the fullscreen app and took focus once.
  Switching away left the alarm visible without repeated focus stealing.
- Clicking Dismiss, Enter, keypad Enter and Escape stopped the alarm and cleared
  its saved state. Stale and repeated keys did not dismiss a fresh alarm.
- With notifications allowed, the recording contained audio in eight separate
  alarm-second buckets. With notifications denied, it contained nine. Both
  recordings became silent after dismissal, with a measured peak of zero.
- After the app quit, macOS delivered its sound-enabled backup notification.
- Background relaunch rang an expired saved 12-second timer. Saved timers with
  deadlines three seconds ahead and five seconds in the past also rang.

`AlarmE2E.swift`, `AlarmFocusApp.swift`, `AlarmAudioCapture.swift` and
`check_alarm_audio.py` implement the native checks. `run_alarm_vm.py` runs both
permission phases against disposable QA bundles in a supplied directory. It
requires `TIMEGLASS_VM_TEST=1` and changes only notification settings for bundle
identifiers beginning with `com.moritz.timeglass.alarmqa.`. The UI driver needs
Accessibility permission; the capture helper needs Screen Recording permission.

Build the QA app with `-D TIMEGLASS_VM_TEST` and supply `TIMEGLASS_TEST_STATE`
when launching it. This compile-only option isolates the timer file. Ordinary
builds always use the normal application-support directory. Do not fake `HOME`
or `CFFIXED_USER_HOME`: doing so interfered with macOS audio services in the VM.
The app uses an `NSPanel` because a regular window failed the fullscreen test.
Stale keys use direct PID delivery because the HID tap restamps synthetic keys.

The capture proves generated audio, not physical speaker output. No test alarm
played on the host Mac. Sleep, reboot and waking the computer remain outside
these checks.
