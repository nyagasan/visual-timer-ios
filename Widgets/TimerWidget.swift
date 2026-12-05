import SwiftUI
import WidgetKit
import TimerCore

// MARK: - Timeline

struct TimerEntry: TimelineEntry {
    let date: Date
    let snapshot: TimerSnapshot
    let live: LiveTimerState

    static func make(engine: TimerEngine, at date: Date) -> TimerEntry {
        TimerEntry(date: date, snapshot: engine.snapshot(at: date), live: LiveTimerState(engine: engine, at: date))
    }
}

/// Reads the shared engine and emits one entry now plus one per future discrete change
/// (interval phase boundaries / finish / stopwatch limit). Seconds in between are drawn by
/// `Text(timerInterval:)` and `ProgressView(timerInterval:)`, so no per-second reloads.
/// The app calls `WidgetCenter.reloadAllTimelines()` after every state change.
struct TimerProvider: TimelineProvider {
    func placeholder(in context: Context) -> TimerEntry {
        TimerEntry.make(engine: TimerEngine(config: TimerConfig()), at: Date())
    }

    func getSnapshot(in context: Context, completion: @escaping (TimerEntry) -> Void) {
        completion(TimerEntry.make(engine: SharedStore.shared.loadEngine(), at: Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<TimerEntry>) -> Void) {
        let engine = SharedStore.shared.loadEngine()
        let now = Date()
        var entries = [TimerEntry.make(engine: engine, at: now)]
        for date in engine.timelineDates(after: now, limit: 40) {
            entries.append(TimerEntry.make(engine: engine, at: date))
        }
        completion(Timeline(entries: entries, policy: .never))
    }
}

// MARK: - Widget

/// Home screen (small/medium/large), StandBy (small, background removed) and
/// lock screen accessory (circular/rectangular/inline) widget.
struct TimerWidget: Widget {
    let kind = "VisualTimerWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: TimerProvider()) { entry in
            TimerWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    WidgetBackground()
                }
        }
        .configurationDisplayName("Visual Timer")
        .description("残り時間と40本バーを表示します。一時停止・再開もできます。")
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge,
            .accessoryCircular, .accessoryRectangular, .accessoryInline,
        ])
    }
}

private struct WidgetBackground: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryCircular, .accessoryRectangular, .accessoryInline:
            Color.clear
        default:
            Palette.lcd
        }
    }
}

struct TimerWidgetView: View {
    let entry: TimerEntry

    @Environment(\.widgetFamily) private var family
    /// False in StandBy (and some tinted contexts): the LCD background is removed, so ink
    /// switches to the light LCD colour to stay readable on black.
    @Environment(\.showsWidgetContainerBackground) private var showsBackground

    private var live: LiveTimerState { entry.live }
    private var ink: Color { showsBackground ? Palette.dark : Palette.lcd }
    private var track: Color { ink.opacity(showsBackground ? Double(0x18) / 255 : 0.2) }

    var body: some View {
        switch family {
        case .accessoryCircular:
            circular
        case .accessoryRectangular:
            rectangular
        case .accessoryInline:
            inline
        case .systemSmall:
            small
        case .systemMedium:
            medium
        default:
            large
        }
    }

    // MARK: System families

    /// Also the StandBy layout: big digits, full-width bars.
    private var small: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Text(live.phaseLabel)
                    .font(.system(size: 10, design: .monospaced))
                    .tracking(1)
                Spacer(minLength: 4)
                WidgetControls(live: live, ink: ink, size: 28)
            }
            Spacer(minLength: 0)
            LiveTimerText(state: live)
                .font(.system(size: 34, weight: .regular, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            TimerBar(state: live, gap: 1.5, height: 22, fill: ink, track: track)
            Text(metaLine)
                .font(.system(size: 10, design: .monospaced))
                .lineLimit(1)
        }
        .foregroundStyle(ink)
    }

    private var medium: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(metaLine)
                Spacer()
                Text(live.phaseLabel)
            }
            .font(.system(size: 11, design: .monospaced))
            .tracking(1)
            HStack(alignment: .center) {
                LiveTimerText(state: live)
                    .font(.system(size: 44, weight: .regular, design: .monospaced))
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                Spacer(minLength: 8)
                WidgetControls(live: live, ink: ink, size: 36)
            }
            TimerBar(state: live, gap: 2, height: 26, fill: ink, track: track)
        }
        .foregroundStyle(ink)
    }

    private var large: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(metaLine)
                Spacer()
                if !live.isRunning {
                    Text("\(entry.snapshot.percent)%")
                }
            }
            .font(.system(size: 12, design: .monospaced))
            .tracking(1)
            Spacer(minLength: 0)
            LiveTimerText(state: live)
                .font(.system(size: 64, weight: .regular, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity)
            Spacer(minLength: 0)
            TimerBar(state: live, gap: 3, height: 56, fill: ink, track: track)
            ScaleLabels()
            HStack {
                Text("VISUAL BAR TIMER")
                Spacer()
                Text(live.phaseLabel)
            }
            .font(.system(size: 10, design: .monospaced))
            .tracking(2)
            HStack {
                Spacer()
                WidgetControls(live: live, ink: ink, size: 44)
                Spacer()
            }
        }
        .foregroundStyle(ink)
    }

    /// `TIMER · RUN` — percent is omitted while running because it cannot tick in a widget.
    private var metaLine: String {
        live.isRunning ? live.statusLine : live.statusLine + " · \(entry.snapshot.percent)%"
    }

    // MARK: Accessory families (lock screen)

    private var circular: some View {
        Group {
            if let range = live.progressRange {
                ProgressView(timerInterval: range, countsDown: live.countsDown) {
                    EmptyView()
                } currentValueLabel: {
                    Image(systemName: live.symbolName)
                }
                .progressViewStyle(.circular)
            } else {
                Gauge(value: live.isFinished && live.countsDown ? 0 : live.frozenFraction) {
                    Image(systemName: live.symbolName)
                }
                .gaugeStyle(.accessoryCircularCapacity)
            }
        }
        .widgetAccentable()
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(live.phaseLabel + " · " + live.statusWord)
                .font(.system(size: 11, design: .monospaced))
            LiveTimerText(state: live)
                .font(.system(size: 22, weight: .regular, design: .monospaced))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            TimerBar(state: live, gap: 1, height: 6, fill: .primary, track: Color.primary.opacity(0.25))
        }
    }

    private var inline: some View {
        Label {
            if let range = live.timerRange {
                Text(timerInterval: range, countsDown: live.countsDown)
            } else {
                Text(live.frozenText + " " + live.statusWord)
            }
        } icon: {
            Image(systemName: live.symbolName)
        }
    }
}

/// Interactive pause/resume/reset buttons (iOS 17+ App Intents). Starting from READY is
/// intentionally left to the app (tap the widget) so alarm permission prompts can appear.
struct WidgetControls: View {
    let live: LiveTimerState
    var ink: Color
    var size: CGFloat

    var body: some View {
        HStack(spacing: 6) {
            if live.isRunning {
                Button(intent: PauseTimerIntent()) { icon("pause.fill") }
                    .accessibilityLabel("一時停止")
            } else if live.status == .paused {
                Button(intent: ResumeTimerIntent()) { icon("play.fill") }
                    .accessibilityLabel("再開")
            }
            if live.status == .paused || live.isFinished {
                Button(intent: ResetTimerIntent()) { icon("arrow.counterclockwise") }
                    .accessibilityLabel("リセット")
            }
        }
        .buttonStyle(.plain)
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(ink == Palette.dark ? Color.white : Palette.dark)
            .frame(width: size, height: size)
            .background(Circle().fill(ink))
    }
}
