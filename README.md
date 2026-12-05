# Visual Timer (iOS)

A native SwiftUI port of `original/visual-timer.html`, following `SPEC.md` v1: countdown,
stopwatch, and interval modes; the 40-bar meter with an LCD-style HH:MM:SS display; presets
and ±adjust buttons; settings that persist. It also adds home and lock screen widgets, Live
Activities (lock screen, Dynamic Island, StandBy), and AlarmKit alarms, with local notifications
as a fallback.

> **⚠️ This code has not been built or run.**
> It was written on Linux, which has no Xcode and no Swift toolchain, so nothing here has
> been compiled, unit-tested, signed, or run on a simulator or device. Expect some compile
> fixes on the first Mac build. `IMPLEMENTATION_NOTES.md` lists the APIs most likely to need
> them. Treat the project as a complete first draft, not a verified build.

## Requirements

- A Mac with **Xcode 26** (iOS 26 SDK; AlarmKit requires iOS 26)
- An **iPhone running iOS 26** (the target device is an iPhone 17 Pro). AlarmKit, Live
  Activities, the Dynamic Island and StandBy should be checked on a real device.
- An Apple ID / developer team for signing. A free Personal Team can probably run it on your own
  device, but App Groups and Time Sensitive notifications may need a paid account.
  See "Signing & capabilities" below.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.42 or later (`brew install xcodegen`)
- Python 3 (comes with the Xcode Command Line Tools). It runs the asset script once.

## Generate and open the project

```bash
cd visual-timer-ios

# 1. Create the bundled sounds (App/Resources/{beep,bell,chime,digital,soft}.wav; beep is the
#    820 Hz × 3 of the HTML beep()) and the placeholder app icon. Python couldn't run in the Linux authoring session, so
#    these files don't exist yet. Standard library only.
python3 tools/generate_assets.py

# 2. Optional: put your Team ID in project.yml → settings.base.DEVELOPMENT_TEAM
#    (or set it later in Xcode).

# 3. Generate the Xcode project and open it
xcodegen generate
open VisualTimer.xcodeproj
```

`VisualTimer.xcodeproj` is generated and gitignored. Edit `project.yml`, not the project, and
run `xcodegen generate` again after you add or move files.

## Signing & capabilities

The project uses Automatic signing. For **both** the `VisualTimer` and `VisualTimerWidgets`
targets:

1. Open **Signing & Capabilities** and choose your **Team**.
2. Check the bundle IDs: `com.naga.visualtimer` (app) and `com.naga.visualtimer.widgets`
   (extension). If those IDs are taken or you want your own prefix, change them in
   `project.yml` (the widget ID must stay `<app id>.widgets`).
3. **App Groups**: both targets need the same group, `group.com.naga.visualtimer`. The
   entitlements files already declare it. Xcode should register it when you select the team.
   If it doesn't, add it under the App Groups capability with the + button. **If you rename
   the group, change it in all three places:**
   - `App/VisualTimer.entitlements`
   - `Widgets/VisualTimerWidgets.entitlements`
   - `Shared/Sources/SharedStore.swift` → `AppGroup.identifier`

   If the group is wrong or missing, the app still runs, but the widgets won't see its state.
4. **Time Sensitive Notifications** (app target only, `App/VisualTimer.entitlements`): this
   lets the fallback notifications break through Focus. If your account can't provision it,
   delete the key from the entitlements file. The app still works.
5. **Live Activities** and **AlarmKit** don't need an entitlement. They are enabled by the
   Info.plist keys `NSSupportsLiveActivities = YES` and `NSAlarmKitUsageDescription`, which are
   already in `App/Info.plist`.

## Run

- Select the **VisualTimer** scheme and your iPhone, then press Run (⌘R).
- The first time you press Start in Timer or Interval mode, iOS asks for **AlarmKit**
  permission, then for notification permission. If you deny AlarmKit, end-of-phase alerts fall
  back to local notifications. You can grant it later under Options → アラーム（AlarmKit）.
- Widgets: long-press the Home Screen → Edit → Add Widget → "Visual Timer" (small, medium or
  large). For the lock screen, add the circular, rectangular or inline widget. For StandBy,
  add the **small** widget to a StandBy stack (StandBy shows small widgets).

## Tests

The timer logic (`TimerEngine`, the snapshot/display model, `AlertPlanner`, and
`LiveTimerState`) is a dependency-free Swift package with XCTest tests.

```bash
cd Shared/TimerCore
swift test            # on a Mac
```

In Xcode, ⌘U runs the same test files through the `VisualTimerTests` target.

## Layout

```
project.yml                 XcodeGen definition (app, widget extension, tests, local package)
App/                        App target: SwiftUI UI, TimerCoordinator, AlarmKit/notification/ActivityKit services
Widgets/                    Widget extension: widgets, ActivityKit Live Activity, AlarmKit Live Activity UI
Shared/Sources/             Compiled into BOTH targets: App Group store, palette, bar views, attributes, App Intents
Shared/TimerCore/           Swift package: pure TimerEngine state machine + tests
tools/generate_assets.py    Generates the bundled end sounds and the placeholder icon
original/visual-timer.html  The HTML original
SPEC.md                     Port specification (v1)
IMPLEMENTATION_NOTES.md     What was built, design decisions, known risks / TODOs
```
