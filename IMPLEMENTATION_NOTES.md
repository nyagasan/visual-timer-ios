# Implementation notes — Visual Timer iOS v1

**Status: written on Linux, never compiled.** There is no Swift toolchain or Xcode in this
environment (`swift`, `swiftc` and `xcodegen` are all missing). Python couldn't run either, so
`beep.wav` and the icon PNG still need generating (README step 1). Nothing below has been
built, tested or run. "Implemented" means the code is written, not that it works.

## SPEC v1 completion criteria → where they live

| Criterion | Implementation |
|---|---|
| 3-mode state machine as pure, testable logic | `Shared/TimerCore` (SwiftPM package): `TimerEngine`, `TimerSnapshot`, `AlertPlanner`, `LiveTimerState` + XCTest tests |
| 40 bars + LCD digits, HTML palette | `App/Views/ContentView.swift`, `Shared/Sources/TimerViews.swift`, `Shared/Sources/Palette.swift` (every HTML colour, verbatim) |
| Presets, ±adjust, persistence | `ContentView` (presets 1/3/5/10/15/25/30/60, −1/＋1/＋5/＋10 分) → `TimerCoordinator` → `SharedStore` (App Group `UserDefaults`) |
| Widgets + Live Activity (lock screen / Dynamic Island / StandBy) | `Widgets/TimerWidget.swift` (small/medium/large + 3 accessory families), `Widgets/TimerLiveActivity.swift` (ActivityKit), `Widgets/AlarmLiveActivity.swift` (AlarmKit UI), `Widgets/LiveActivityViews.swift` |
| AlarmKit for countdown/interval + notification fallback | `App/Services/AlarmKitScheduler.swift`, `App/Services/NotificationScheduler.swift`; the policy is in `TimerCore/AlertPlanner.swift` |
| Project definition + README | `project.yml` (XcodeGen), `README.md`; `BUILD_MAC.md` (Japanese, added separately) has a device checklist |

## Files created

```
project.yml                                   XcodeGen: app, widget extension, unit-test target, local package, scheme
README.md / IMPLEMENTATION_NOTES.md / .gitignore
tools/generate_assets.py                      beep.wav (820 Hz × 3, HTML envelope) + placeholder 1024 px icon

Shared/TimerCore/Package.swift
Shared/TimerCore/Sources/TimerCore/
  TimerConfig.swift      Settings = HTML cfg (mode/down/work/rest/cycles/sound/reverse), tolerant decoding, clamps
  TimerEngine.swift      State machine: start/pause/toggle/reset/setTime/adjust/setMode/setInterval/advance,
                         remainingSegments (future phase timeline), timelineDates (widget entries)
  TimerSnapshot.swift    Display model: HH:MM:SS, %, READY/RUN/PAUSE/END, labels, button titles, bar-fill formula
  LiveTimerState.swift   Date-only Live Activity/widget state (ActivityKit ContentState), < 512 B encoded
  AlertPlanner.swift     Pure policy: AlarmKit vs notifications, 8 h Live Activity cap, alert caps, alert text
  TimeFormat.swift       HH:MM:SS, ceil/floor with float-noise epsilon
Shared/TimerCore/Tests/TimerCoreTests/
  TimerEngineTests.swift      ~35 tests: defaults, deadlines, pause/resume, adjust, interval chaining, stopwatch, bars
  AlertPlannerTests.swift     Planner policy + LiveTimerState ranges / size tests

Shared/Sources/          (compiled into BOTH app and widget extension)
  SharedStore.swift      App Group id, engine persistence, AlarmRecord bookkeeping
  Palette.swift          HTML colours
  TimerViews.swift       BarMeter (static 40 bars), LiveBarMeter (system-ticking 40 bars), TimerBar, LiveTimerText, ScaleLabels
  ActivityModels.swift   VisualTimerAttributes (ActivityKit), VisualTimerAlarmMetadata (AlarmKit), AlarmKit → LiveTimerState mapping
  TimerIntents.swift     Pause/Resume/Toggle/Reset/AlarmStopped LiveActivityIntents + router

App/
  VisualTimerApp.swift, TimerCoordinator.swift
  Views/ContentView.swift, Views/ButtonStyles.swift
  Services/AlarmKitScheduler.swift, NotificationScheduler.swift, LiveActivityController.swift, BeepPlayer.swift
  Info.plist (NSSupportsLiveActivities, NSAlarmKitUsageDescription), VisualTimer.entitlements
  Resources/Assets.xcassets (AppIcon, AccentColor = #354330)   [beep.wav + icon PNG: run tools/generate_assets.py]

Widgets/
  VisualTimerWidgetsBundle.swift, TimerWidget.swift, TimerLiveActivity.swift, AlarmLiveActivity.swift,
  LiveActivityViews.swift, Info.plist, VisualTimerWidgets.entitlements
```

## Design decisions

1. **The pure engine is a local Swift package (`TimerCore`), not loose files.** It uses only
   Foundation, so `swift test` runs without a simulator, and the app, the widget extension and the
   test target all link one module. The spec says "Shared/TimerEngine". The type is
   `TimerEngine`, but the module is called `TimerCore` because Swift handles a module and a type
   with the same name badly.
2. **Time always comes from dates.** The engine stores `endDate` (countdown/interval),
   `startDate` (the stopwatch's virtual start), `pausedAt`, `finishedAt`, `total`, `phase`,
   `cycle` and `plan`. Remaining and elapsed time are derived each time. Resuming moves both
   dates forward by the length of the pause. `advance(to:)` replays every deadline that has
   passed, linking each one to the previous deadline (the HTML `deadline += total` loop), so
   catching up after a suspension is exact. The 10 Hz UI loop only refreshes `now`.
3. **HTML behaviour kept on purpose:** countdown digits use ceil and the stopwatch uses floor.
   The status reads READY whenever the value equals its starting value, even while paused.
   Adjusting while running changes only the current phase (`remaining ≥ 1`,
   `total = max(remain, total+d)`); adjusting while stopped changes the setting and resets. There
   is no rest after the last work phase. The stopwatch tops out at 99:59:59. Its bar and %
   fill over the *countdown* duration, an HTML quirk kept for fidelity. Adjusting while paused
   in a REST phase changes the work setting and resets, as in the HTML.
4. **The interval plan is copied at reset**, so settings edits can't affect a running session.
5. **`AlertPlanner` is pure.** Choosing AlarmKit or notifications, the 8-hour Live Activity cap,
   the caps on alert counts and the alert text are all unit-tested. The app's schedulers only
   bring the system in line with the plan, one reconciliation at a time on a task chain.
6. **How AlarmKit is used:** the *current* phase is a countdown alarm, which shows AlarmKit's
   Live Activity with our 40-bar UI. Later interval boundaries are fixed-date alarms, so they
   still ring if the app never runs again. When the user stops a phase alarm,
   `AlarmStoppedIntent` (the alarm's `stopIntent`) wakes the app, which plans again: the new
   phase becomes a countdown alarm. Pause and resume use `AlarmManager.pause/resume` on the same
   alarm, tracked by `scheduleToken`, which only changes on start, reset, adjust and phase
   changes. Pausing or resuming from the system UI or Apple Watch is copied back into the
   engine through `alarmUpdates`. Reconciliation never cancels an alarm that is **ringing**.
7. **Sound OFF means silent notifications instead of AlarmKit.** AlarmKit alarms always make
   sound, and the HTML "終了音 OFF" setting means a silent end.
8. **Fallback** (AlarmKit denied, or sound off): local notifications for every remaining
   boundary, capped at 60 (iOS allows 64 pending), plus our own ActivityKit Live Activity whose
   `staleDate` is the end of the current phase.
9. **8-hour limit:** if the current phase has more than 8 hours left, there is no Live Activity.
   AlarmKit then uses a fixed-date alarm; the fallback uses a notification only. The Live
   Activity comes back on the next re-plan (any interaction, or the next phase) once less than
   8 hours remain. The stopwatch still starts a Live Activity, which the system ends after 8 hours.
10. **Live Activities and widgets never get per-second updates.** Digits use
    `Text(timerInterval:countsDown:showsHours:)`. The bar is
    `ProgressView(timerInterval:countsDown:)` stretched to bar height and masked by 40
    segments, so the system animates the partial bars. Widget timelines add entries only at
    discrete changes (phase boundaries, finish, the stopwatch limit), and the app calls
    `reloadAllTimelines()` after every change. The ActivityKit content state is a few dozen
    bytes; a test checks it stays under 512 B, against ActivityKit's 4 KB limit.
11. **StandBy:** there is no API for it. Live Activities appear there automatically, and the
    **small** widget is laid out for StandBy (big digits, full-width bar, ink colour switches
    when `showsWidgetContainerBackground == false`). *Spec deviation:* the spec mentions a
    `.systemLarge`-like layout, but StandBy stacks use small-family widgets. A large widget is
    offered separately for the Home Screen.
12. **Intents are `LiveActivityIntent`s**, so they run in the app process even when started from
    a widget or Live Activity. The same file is compiled into the extension, where the
    `WIDGET_EXTENSION` branch is a safety net: it applies the pure state change to the shared
    store and sets `needsReconcile`, so the app re-plans alarms on its next activation. Widgets
    offer pause, resume and reset, but **not start from READY**, so permission prompts always
    come from inside the app.
13. **In-app beep** (`beep.wav` played with AVAudioPlayer, `.ambient` category) plays only in the
    foreground, only for events less than 2 seconds old, and not when AlarmKit is the active
    backend (the system alarm already rings). Notifications shown while the app is in the
    foreground display a banner with no sound.
14. **UI fidelity:** the layout and colours follow the HTML. Inline HH:MM:SS editing commits
    when focus leaves a field; select-on-focus is imitated by clearing the field and showing the
    old value as the placeholder. The END state flashes (opacity 1↔0.5, 0.8 s). Fullscreen (⛶)
    hides the same sections as HTML `:fullscreen` and keeps the screen awake. Space and R work
    as hardware-keyboard shortcuts. One deliberate change: the digit size fits the LCD width
    (36–82 pt, up to 140 in fullscreen) instead of `10vw`, which looks too small on a phone.
    Light mode is forced so the palette stays as designed.
15. **The whole engine is persisted**, settings and running state, so unlike the HTML version a
    running timer survives the app being killed. `TimerConfig` decodes leniently, like
    `Object.assign(cfg, saved)`.
16. **Swift 5 language mode** (`SWIFT_VERSION 5.0`) with the Xcode 26 compiler. Strict Swift 6
    concurrency checking couldn't be done without a compiler.

## Known risks / TODOs for the Mac build

Ordered by how likely they are to need attention.

### Likely compile-time adjustments (API details written from memory and not checked against the SDK)
- **AlarmKit signatures**, mostly in `AlarmKitScheduler.swift`, `ActivityModels.swift` and
  `AlarmLiveActivity.swift`:
  - `AlarmPresentation.Alert(title:stopButton:)`. Later iOS 26.x SDKs may deprecate or remove
    `stopButton`; switch to the current initializer if so.
  - `AlarmPresentation.Countdown(title:pauseButton:)`, `AlarmPresentation.Paused(title:resumeButton:)`,
    `AlarmButton(text:textColor:systemImageName:)`.
  - `AlarmManager.AlarmConfiguration(countdownDuration:schedule:attributes:stopIntent:secondaryIntent:sound:)`,
    `Alarm.CountdownDuration(preAlert:postAlert:)`, `Alarm.Schedule.fixed(_:)`,
    `AlertConfiguration.AlertSound.named(_:)`.
  - `AlarmPresentationState.mode` cases `.countdown/.paused/.alert` and the fields `fireDate`,
    `totalCountdownDuration`, `previouslyElapsedDuration`; also `context.state.alarmID`.
  - Whether `AlarmManager.pause/resume/cancel/stop` are synchronous `throws` (written as
    `try?` with no `await`), `try manager.alarms`, and whether `Alarm.State` is `Equatable`.
- `ProgressView(timerInterval:countsDown:label:currentValueLabel:)` with `EmptyView` closures.
- `@Environment(\.activityFamily)` and `.supplementalActivityFamilies([.small, .medium])`.
- XcodeGen: Info.plist and `.entitlements` files sit inside source folders. XcodeGen normally
  keeps them out of build phases. If Xcode warns about copying Info.plist, add an `excludes:`.
  Package test files are also compiled by the `VisualTimerTests` target. If that clashes, remove
  the target and use `swift test`.

### Behaviour to verify on the device
- **The 40-bar Live Activity look:** a linear `ProgressView` scaled by `height/4` and masked.
  Rounded caps or the system track colour may look off. Adjust `LiveBarMeter`.
- **Whether `LiveActivityIntent` runs in the app process when tapped in a home screen widget.**
  The extension fallback covers the state, but alarms won't be re-planned until the app opens.
- **AlarmKit while the app is in the foreground:** check that the system alarm UI appears.
  Otherwise turn the in-app beep back on for the AlarmKit backend (`TimerCoordinator.handle(events:at:)`).
- **AlarmKit sound:** `.named("beep.wav")` must be found in the main bundle. The alarm probably
  repeats until stopped, unlike the HTML's single 3-beep burst; that is a product decision.
  If the system can't find the file it may use its default sound.
- **Fallback interval Live Activity:** without AlarmKit, nothing can update the ActivityKit
  activity at a phase boundary while the app is suspended. It goes stale at the end of the phase
  and shows "→ REST n/m に進みました · タップして更新" until the app is opened, though the
  notifications still fire. A push server or ActivityKit scheduling could fix this. Not done for v1.
- **Interval alarms in AlarmKit mode** need the user to stop each phase alarm for the next
  phase's countdown Live Activity to appear. The fixed-date alarms still ring on time either way.
  `maxAlarmKitAlarms = 24` is a guess; no documented limit was checked.
- `keyboardShortcut(.space/"r", modifiers: [])` may take keystrokes from focused text fields.
  The fields are numeric-only, but check.
- The `.phaseAnimator` on the LCD runs all the time (it only changes opacity in the END state).
  Swap in a trigger-based animation if profiling shows it costs anything.
- Time Sensitive notification entitlement: remove it if your team can't provision it.
- Signing with a free Personal Team: App Groups / Time Sensitive may fail to provision.
  `BUILD_MAC.md` assumes a free account works.

### Not done in v1
- Custom alarm sound recreated exactly at runtime (a pre-rendered WAV is used instead).
- App Shortcuts / Siri phrases (the intents exist; an `AppShortcutsProvider` would expose them).
- Localisation beyond the Japanese UI strings and English status words taken from the HTML.
- iPad layout tuning (`TARGETED_DEVICE_FAMILY = 1`, iPhone only).
- The app icon is a generated placeholder.

## Suggested first session on the Mac
1. `python3 tools/generate_assets.py && xcodegen generate && open VisualTimer.xcodeproj`
2. `cd Shared/TimerCore && swift test`. This checks the core logic on its own, before any UI.
3. Build the `VisualTimerWidgets` target, then `VisualTimer`, and fix AlarmKit/ActivityKit
   signature errors (see above).
4. Run on the iPhone and work through the device checklist in `BUILD_MAC.md`.
