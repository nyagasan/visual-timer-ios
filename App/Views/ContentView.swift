import SwiftUI
import UIKit
import TimerCore

/// Main screen, built from standard iOS components (Human Interface Guidelines):
/// segmented mode picker, a large time readout with the 40-bar meter, standard bordered
/// buttons, steppers for the interval settings and a wheel-picker sheet for editing the time.
/// Settings (sound, bar direction, alarm permission) live in a sheet behind the toolbar gear.
struct ContentView: View {
    @Environment(TimerCoordinator.self) private var timer
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    @State private var isFullscreen = false
    @State private var showingSettings = false
    @State private var showingTimeEditor = false
    @ScaledMetric(relativeTo: .largeTitle) private var timeFontSize: CGFloat = 64

    var body: some View {
        let snap = timer.snapshot
        let shouldTick = snap.isRunning && scenePhase == .active

        NavigationStack {
            ScrollView {
                VStack(spacing: 20) {
                    if !isFullscreen {
                        modePicker(snap)
                    }
                    timeCard(snap)
                    if !isFullscreen {
                        if snap.mode != .stopwatch {
                            adjustButtons(snap)
                            presetGrid(snap)
                        }
                        if snap.mode == .interval {
                            intervalCard(snap)
                        }
                    }
                }
                .padding(.horizontal)
                .padding(.top, 8)
                .padding(.bottom, 24)
                .frame(maxWidth: 560)
                .frame(maxWidth: .infinity)
            }
            .background(Color(.systemGroupedBackground))
            .safeAreaInset(edge: .bottom) {
                controls(snap)
            }
            .navigationTitle("Visual Timer")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        isFullscreen.toggle()
                    } label: {
                        Image(systemName: isFullscreen
                              ? "arrow.down.right.and.arrow.up.left"
                              : "arrow.up.left.and.arrow.down.right")
                    }
                    .accessibilityLabel(isFullscreen ? "全画面を終了" : "全画面")

                    Button {
                        showingSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("設定")
                }
            }
        }
        .statusBarHidden(isFullscreen)
        .persistentSystemOverlays(isFullscreen ? .hidden : .automatic)
        .onChange(of: isFullscreen) { _, full in
            UIApplication.shared.isIdleTimerDisabled = full
        }
        .sheet(isPresented: $showingSettings) {
            SettingsView()
        }
        .sheet(isPresented: $showingTimeEditor) {
            TimeEditorSheet(initial: timer.snapshot.displaySeconds) { hours, minutes, seconds in
                timer.commitDigits(hours: hours, minutes: minutes, seconds: seconds)
            }
            .presentationDetents([.height(340)])
        }
        // ~10 Hz refresh while running. Values are derived from dates on every frame,
        // so a late/missed tick never causes drift.
        .task(id: shouldTick) {
            guard shouldTick else { return }
            while !Task.isCancelled {
                timer.tick()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
    }

    // MARK: - Mode

    private func modePicker(_ snap: TimerSnapshot) -> some View {
        Picker("計測モード", selection: Binding(
            get: { snap.mode },
            set: { timer.setMode($0) }
        )) {
            ForEach(TimerMode.allCases, id: \.self) { mode in
                Text(mode.tabTitle).tag(mode)
            }
        }
        .pickerStyle(.segmented)
    }

    // MARK: - Time readout

    private func timeCard(_ snap: TimerSnapshot) -> some View {
        VStack(spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text(statusText(snap))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(snap.percent)%")
                    .font(.subheadline.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            timeReadout(snap)

            BarMeter(
                fraction: snap.fraction,
                reverse: snap.reverse,
                gap: 2,
                fill: .accentColor,
                track: Color(.tertiarySystemFill)
            )
            .frame(height: isFullscreen ? 64 : 36)
            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

            Text(snap.hint)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(maxWidth: .infinity)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .phaseAnimator(snap.isFinished ? [1.0, 0.55] : [1.0]) { content, value in
            content.opacity(value)
        } animation: { _ in
            .easeInOut(duration: 0.8)
        }
    }

    @ViewBuilder
    private func timeReadout(_ snap: TimerSnapshot) -> some View {
        let size = isFullscreen ? timeFontSize * 1.6 : timeFontSize
        let text = Text(snap.timeText)
            .font(.system(size: size, weight: .light, design: .rounded))
            .monospacedDigit()
            .minimumScaleFactor(0.4)
            .lineLimit(1)
            .frame(maxWidth: .infinity)

        if snap.isEditable {
            Button {
                showingTimeEditor = true
            } label: {
                text
            }
            .buttonStyle(.plain)
            .accessibilityLabel("残り時間 \(snap.timeText)")
            .accessibilityHint("ダブルタップで時間を編集")
        } else {
            text
                .accessibilityLabel(snap.mode == .stopwatch ? "経過時間 \(snap.timeText)" : "残り時間 \(snap.timeText)")
        }
    }

    private func statusText(_ snap: TimerSnapshot) -> String {
        let state: String
        switch snap.status {
        case .ready: state = "待機中"
        case .running: state = "実行中"
        case .paused: state = "一時停止中"
        case .finished: state = "終了"
        }
        if snap.mode == .interval {
            let phase = snap.phase == .work ? "作業" : "休憩"
            return "\(phase) \(snap.cycle)/\(snap.cycles) ・ \(state)"
        }
        return state
    }

    // MARK: - Adjust / presets

    /// 4 columns normally, 2 at accessibility text sizes so labels are not truncated.
    private var gridColumns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: 8), count: dynamicTypeSize.isAccessibilitySize ? 2 : 4)
    }

    private func adjustButtons(_ snap: TimerSnapshot) -> some View {
        LazyVGrid(columns: gridColumns, spacing: 8) {
            ForEach(TimerConfig.adjustSteps, id: \.self) { step in
                Button {
                    timer.adjust(by: step)
                } label: {
                    Text(step < 0 ? "−\(-step / 60)分" : "＋\(step / 60)分")
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .buttonBorderShape(.capsule)
            }
        }
    }

    private func presetGrid(_ snap: TimerSnapshot) -> some View {
        let selectedSeconds = snap.mode == .interval ? timer.config.work : timer.config.down
        return VStack(alignment: .leading, spacing: 10) {
            Text("クイック設定")
                .font(.headline)
            LazyVGrid(columns: gridColumns, spacing: 8) {
                ForEach(TimerConfig.presetMinutes, id: \.self) { minutes in
                    let isSelected = minutes * 60 == selectedSeconds
                    Button {
                        timer.applyPreset(minutes: minutes)
                    } label: {
                        VStack(spacing: 0) {
                            Text("\(minutes)")
                                .font(.title3.weight(isSelected ? .bold : .regular))
                            Text("分")
                                .font(.caption2)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.roundedRectangle(radius: 14))
                    .controlSize(.large)
                    .tint(isSelected ? Color.accentColor : Color.secondary)
                    .disabled(snap.isRunning)
                    .accessibilityLabel("\(minutes)分")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Interval

    private func intervalCard(_ snap: TimerSnapshot) -> some View {
        let config = timer.config
        let locked = snap.isRunning
        return VStack(spacing: 0) {
            Stepper(
                value: Binding(
                    get: { max(1, Int((Double(config.work) / 60).rounded())) },
                    set: { timer.setInterval(workMinutes: $0) }
                ),
                in: 1...TimerConfig.maxPhaseMinutes
            ) {
                LabeledContent("作業", value: "\(Int((Double(config.work) / 60).rounded())) 分")
            }
            .padding(.vertical, 10)
            Divider()
            Stepper(
                value: Binding(
                    get: { max(1, Int((Double(config.rest) / 60).rounded())) },
                    set: { timer.setInterval(restMinutes: $0) }
                ),
                in: 1...TimerConfig.maxPhaseMinutes
            ) {
                LabeledContent("休憩", value: "\(Int((Double(config.rest) / 60).rounded())) 分")
            }
            .padding(.vertical, 10)
            Divider()
            Stepper(
                value: Binding(
                    get: { config.cycles },
                    set: { timer.setInterval(cycles: $0) }
                ),
                in: 1...TimerConfig.maxCycles
            ) {
                LabeledContent("繰り返し", value: "\(config.cycles) 回")
            }
            .padding(.vertical, 10)
            Divider()
            Text(config.intervalSummary)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.top, 10)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 6)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .disabled(locked)
        .opacity(locked ? 0.5 : 1)
    }

    // MARK: - Controls

    private func controls(_ snap: TimerSnapshot) -> some View {
        let primary = primaryLabel(snap)
        return HStack(spacing: 12) {
            Button {
                timer.toggle()
            } label: {
                Label(primary.title, systemImage: primary.symbol)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .keyboardShortcut(.space, modifiers: [])

            Button {
                timer.reset()
            } label: {
                Label("リセット", systemImage: "arrow.counterclockwise")
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 24)
            }
            .buttonStyle(.bordered)
            .keyboardShortcut("r", modifiers: [])
            .accessibilityLabel("リセット")
        }
        .controlSize(.extraLarge)
        .buttonBorderShape(.capsule)
        .padding(.horizontal)
        .padding(.vertical, 12)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    private func primaryLabel(_ snap: TimerSnapshot) -> (title: String, symbol: String) {
        if snap.isRunning { return ("一時停止", "pause.fill") }
        if snap.isFinished { return ("もう一度", "play.fill") }
        if snap.status == .paused { return ("再開", "play.fill") }
        return ("スタート", "play.fill")
    }
}

/// Wheel pickers for hours / minutes / seconds.
private struct TimeEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    let onCommit: (Int, Int, Int) -> Void

    @State private var hours: Int
    @State private var minutes: Int
    @State private var seconds: Int

    init(initial: Int, onCommit: @escaping (Int, Int, Int) -> Void) {
        self.onCommit = onCommit
        _hours = State(initialValue: min(99, initial / 3600))
        _minutes = State(initialValue: (initial % 3600) / 60)
        _seconds = State(initialValue: initial % 60)
    }

    var body: some View {
        NavigationStack {
            HStack(spacing: 0) {
                wheel("時間", value: $hours, range: 0...99)
                wheel("分", value: $minutes, range: 0...59)
                wheel("秒", value: $seconds, range: 0...59)
            }
            .padding(.horizontal)
            .navigationTitle("時間を設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("キャンセル") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") {
                        onCommit(hours, minutes, seconds)
                        dismiss()
                    }
                }
            }
        }
    }

    private func wheel(_ unit: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        Picker(unit, selection: value) {
            ForEach(Array(range), id: \.self) { number in
                Text("\(number) \(unit)").tag(number)
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity)
    }
}
