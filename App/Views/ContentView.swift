import SwiftUI
import UIKit
import TimerCore

/// Main screen — a SwiftUI port of `original/visual-timer.html`:
/// header (sound / fullscreen), mode tabs, LCD device (status · %, HH:MM:SS, 40 bars,
/// scale, brand row), hint, ±adjust, start/reset, quick presets, interval settings, options.
struct ContentView: View {
    @Environment(TimerCoordinator.self) private var timer
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @State private var isFullscreen = false
    @State private var lcdWidth: CGFloat = 300

    // Inline HH:MM:SS editing (HTML: inputs + commit on blur).
    @FocusState private var focus: Field?
    @State private var digitDraft = ["00", "00", "00"]
    @State private var editingDigits = false
    @State private var digitsDirty = false

    // Interval settings text fields.
    @State private var workText = ""
    @State private var restText = ""
    @State private var cyclesText = ""

    enum Field: Hashable {
        case hours, minutes, seconds, work, rest, cycles

        var digitIndex: Int? {
            switch self {
            case .hours: return 0
            case .minutes: return 1
            case .seconds: return 2
            default: return nil
            }
        }
    }

    var body: some View {
        let snap = timer.snapshot
        let shouldTick = snap.isRunning && scenePhase == .active

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header(snap)
                    if !isFullscreen {
                        tabs(snap)
                    }
                    device(snap)
                        .padding(.top, isFullscreen ? 24 : 0)
                    if !isFullscreen {
                        hint(snap)
                        if snap.mode != .stopwatch {
                            adjustRow(snap)
                        }
                    }
                    controls(snap)
                    if !isFullscreen {
                        if snap.mode != .stopwatch {
                            presetSection(snap)
                        }
                        if snap.mode == .interval {
                            intervalSection(snap)
                        }
                        optionsSection(snap)
                    }
                }
                .padding(.horizontal, isFullscreen ? 12 : 20)
                .padding(.vertical, 12)
                .frame(maxWidth: isFullscreen ? .infinity : 720)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Palette.background.ignoresSafeArea())
            .foregroundStyle(Palette.text)
            .toolbar(.hidden, for: .navigationBar)
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("完了") { focus = nil }
                }
            }
        }
        .statusBarHidden(isFullscreen)
        .persistentSystemOverlays(isFullscreen ? .hidden : .automatic)
        .onChange(of: focus) { old, new in
            focusChanged(from: old, to: new)
        }
        .onChange(of: isFullscreen) { _, full in
            UIApplication.shared.isIdleTimerDisabled = full
        }
        .onChange(of: timer.config) { _, _ in
            syncIntervalTexts()
        }
        .onAppear { syncIntervalTexts() }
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

    // MARK: - Header / tabs

    private func header(_ snap: TimerSnapshot) -> some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Visual Timer")
                    .font(.system(size: 25, weight: .bold))
                Text("TIME MANAGEMENT")
                    .font(.system(size: 13))
                    .foregroundStyle(Palette.secondary)
            }
            Spacer()
            Button(snap.sound ? "♫" : "♩") { timer.toggleSound() }
                .buttonStyle(CardButtonStyle(fillsWidth: false))
                .accessibilityLabel("終了音")
            Button("⛶") { isFullscreen.toggle() }
                .buttonStyle(CardButtonStyle(fillsWidth: false))
                .accessibilityLabel("全画面")
        }
    }

    private func tabs(_ snap: TimerSnapshot) -> some View {
        HStack(spacing: 4) {
            ForEach(TimerMode.allCases, id: \.self) { mode in
                let active = mode == snap.mode
                Button {
                    focus = nil
                    timer.setMode(mode)
                } label: {
                    Text(mode.tabTitle)
                        .font(.system(size: 14))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(active ? Color.white : Color.clear)
                                .shadow(color: .black.opacity(active ? 0.07 : 0), radius: 2, y: 1)
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(snap.isRunning)
                .opacity(snap.isRunning && !active ? 0.45 : 1)
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        .padding(4)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Palette.tabs))
        .padding(.top, 26)
        .padding(.bottom, 18)
        .accessibilityLabel("計測モード")
    }

    // MARK: - Device / LCD

    private var isCompact: Bool { lcdWidth < 440 }

    /// HTML uses `clamp(36px, 10vw, 82px)`; on a phone that leaves the LCD half empty, so the
    /// size is fitted to the LCD width instead (same 36…82 clamp, larger in fullscreen).
    private var digitFontSize: CGFloat {
        let fitted = lcdWidth / 5.0
        return isFullscreen ? max(36, min(140, fitted)) : max(36, min(82, fitted))
    }

    private func device(_ snap: TimerSnapshot) -> some View {
        VStack(spacing: 0) {
            lcd(snap)
            HStack {
                Text("VISUAL BAR TIMER")
                Spacer()
                Text(snap.phaseLabel)
            }
            .font(.system(size: 10, design: .monospaced))
            .tracking(2)
            .padding(.top, 13)
        }
        .padding(16)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Palette.deviceEdge)
                    .offset(y: 5)
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Palette.device)
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Palette.deviceEdge, lineWidth: 1)
            }
        }
        .padding(.bottom, 5)
    }

    private func lcd(_ snap: TimerSnapshot) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(snap.statusText)
                Spacer()
                Text("\(snap.percent)%")
            }
            .font(.system(size: 12, design: .monospaced))
            .tracking(1)

            digits(snap)
                .padding(.vertical, 22)

            BarMeter(fraction: snap.fraction, reverse: snap.reverse, gap: isCompact ? 2 : 3)
                .frame(height: isFullscreen ? 72 : (isCompact ? 36 : 46))
                .onGeometryChange(for: CGFloat.self) { proxy in
                    proxy.size.width
                } action: { width in
                    // Ignore sub-point jitter: the digit font size is derived from this width, so
                    // reacting to every fractional change feeds back into layout without end.
                    if abs(width - lcdWidth) > 2 { lcdWidth = width }
                }

            ScaleLabels()
                .padding(.top, 8)
        }
        .padding(isCompact ? 12 : 20)
        .background {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Palette.lcd)
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Palette.lcdEdge, lineWidth: 2)
                )
        }
        // HTML `.flash { animation: flash .8s alternate infinite }` → opacity 1 ↔ 0.5 when END.
        .phaseAnimator([1.0, 0.5]) { content, value in
            content.opacity(snap.isFinished ? value : 1)
        } animation: { _ in
            .easeInOut(duration: 0.8)
        }
    }

    private func digits(_ snap: TimerSnapshot) -> some View {
        HStack(spacing: 0) {
            digitField(0, snap: snap)
            Text(":")
            digitField(1, snap: snap)
            Text(":")
            digitField(2, snap: snap)
        }
        .font(.system(size: digitFontSize, weight: .regular, design: .monospaced))
        .tracking(-3 * digitFontSize / 82)
        .lineLimit(1)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: snap.isEditable ? .contain : .ignore)
        .accessibilityLabel(snap.isEditable ? "" : snap.timeText)
    }

    @ViewBuilder
    private func digitField(_ index: Int, snap: TimerSnapshot) -> some View {
        let field: Field = [Field.hours, .minutes, .seconds][index]
        if snap.isEditable {
            TextField(
                snap.digits[index],
                text: Binding(
                    get: { editingDigits ? digitDraft[index] : snap.digits[index] },
                    set: { newValue in
                        digitDraft[index] = String(newValue.filter { $0.isASCII && $0.isNumber }.prefix(2))
                        digitsDirty = true
                    }
                )
            )
            .keyboardType(.numberPad)
            .multilineTextAlignment(.center)
            .focused($focus, equals: field)
            .frame(width: digitFontSize * 1.35)
            .accessibilityLabel(["時間", "分", "秒"][index])
        } else {
            Text(snap.digits[index])
                .frame(width: digitFontSize * 1.35)
        }
    }

    // MARK: - Hint / adjust / controls

    private func hint(_ snap: TimerSnapshot) -> some View {
        Text(snap.hint)
            .font(.system(size: 12))
            .foregroundStyle(Palette.secondary)
            .frame(maxWidth: .infinity)
            .padding(.top, 17)
            .padding(.bottom, 10)
    }

    private func adjustRow(_ snap: TimerSnapshot) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(TimerConfig.adjustSteps, id: \.self) { step in
                Button(adjustLabel(step)) {
                    commitPendingEdits()
                    timer.adjust(by: step)
                }
                .buttonStyle(CardButtonStyle())
            }
        }
    }

    private func adjustLabel(_ seconds: Int) -> String {
        seconds < 0 ? "−\(-seconds / 60)分" : "＋\(seconds / 60)分"
    }

    private func controls(_ snap: TimerSnapshot) -> some View {
        HStack(spacing: 8) {
            Button(snap.primaryButtonTitle) {
                commitPendingEdits()
                timer.toggle()
            }
            .buttonStyle(PrimaryButtonStyle())
            .keyboardShortcut(.space, modifiers: [])

            Button("↺ リセット") {
                focus = nil
                timer.reset()
            }
            .buttonStyle(CardButtonStyle(fillsWidth: false, padding: 16))
            .keyboardShortcut("r", modifiers: [])
            .accessibilityLabel("リセット")
        }
        .padding(.top, 12)
    }

    // MARK: - Sections

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle()
                .fill(Palette.divider)
                .frame(height: 1)
            Text(title)
                .font(.system(size: 14, weight: .semibold))
                .padding(.top, 18)
                .padding(.bottom, 12)
            content()
        }
        .padding(.top, 26)
    }

    private func settingRow<Trailing: View>(_ label: String, @ViewBuilder trailing: () -> Trailing) -> some View {
        HStack {
            Text(label)
            Spacer()
            trailing()
        }
        .padding(.vertical, 10)
    }

    private func presetSection(_ snap: TimerSnapshot) -> some View {
        let selectedSeconds = snap.mode == .interval ? timer.config.work : timer.config.down
        return section("クイック設定") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                ForEach(TimerConfig.presetMinutes, id: \.self) { minutes in
                    Button {
                        focus = nil
                        timer.applyPreset(minutes: minutes)
                    } label: {
                        VStack(spacing: 0) {
                            Text("\(minutes)").font(.system(size: 20))
                            Text("min").font(.system(size: 11))
                        }
                    }
                    .buttonStyle(CardButtonStyle(selected: minutes * 60 == selectedSeconds))
                    .disabled(snap.isRunning)
                }
            }
        }
    }

    private func intervalSection(_ snap: TimerSnapshot) -> some View {
        section("インターバル設定") {
            settingRow("作業時間（分）") { numberField($workText, field: .work, decimal: true, running: snap.isRunning) }
            settingRow("休憩時間（分）") { numberField($restText, field: .rest, decimal: true, running: snap.isRunning) }
            settingRow("繰り返し回数") { numberField($cyclesText, field: .cycles, decimal: false, running: snap.isRunning) }
            Text(timer.config.intervalSummary)
                .font(.system(size: 13))
                .foregroundStyle(Palette.secondary)
        }
    }

    private func numberField(_ text: Binding<String>, field: Field, decimal: Bool, running: Bool) -> some View {
        TextField("", text: text)
            .keyboardType(decimal ? .decimalPad : .numberPad)
            .multilineTextAlignment(.trailing)
            .focused($focus, equals: field)
            .padding(8)
            .frame(width: 85)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.white))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Palette.border))
            .disabled(running)
            .opacity(running ? 0.45 : 1)
    }

    private func optionsSection(_ snap: TimerSnapshot) -> some View {
        section("オプション") {
            settingRow("終了音") {
                Toggle("終了音", isOn: Binding(get: { snap.sound }, set: { _ in timer.toggleSound() }))
                    .labelsHidden()
                    .tint(Palette.dark)
            }
            settingRow("バーの表示方向") {
                Button(timer.config.directionLabel) { timer.toggleReverse() }
                    .buttonStyle(CardButtonStyle(fillsWidth: false, padding: 10))
            }
            alarmRow
            Text("Space：開始・停止　/　R：リセット（ハードウェアキーボード）")
                .font(.system(size: 12))
                .foregroundStyle(Palette.secondary)
                .padding(.top, 4)
                .padding(.bottom, 24)
        }
    }

    @ViewBuilder
    private var alarmRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            settingRow("アラーム（AlarmKit）") {
                switch timer.alarmAuthorization {
                case .authorized:
                    Text("許可済み").foregroundStyle(Palette.secondary)
                case .notDetermined:
                    Button("許可する") {
                        Task { await timer.requestAlarmAuthorization() }
                    }
                    .buttonStyle(CardButtonStyle(fillsWidth: false, padding: 10))
                case .denied:
                    Button("設定を開く") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                    }
                    .buttonStyle(CardButtonStyle(fillsWidth: false, padding: 10))
                }
            }
            Text(alarmExplanation)
                .font(.system(size: 12))
                .foregroundStyle(Palette.secondary)
        }
    }

    private var alarmExplanation: String {
        switch timer.alarmAuthorization {
        case .authorized:
            return "タイマー/インターバルの終了はシステムのアラームとして鳴ります（消音・集中モード中も）。終了音 OFF の場合は無音の通知になります。"
        case .notDetermined:
            return "許可すると、消音・集中モード中でも終了時にアラームが鳴ります。"
        case .denied:
            return "未許可のため、終了は通常の通知でお知らせします（消音・集中モードでは鳴らない場合があります）。"
        }
    }

    // MARK: - Editing

    private func focusChanged(from old: Field?, to new: Field?) {
        if let old {
            if old.digitIndex != nil {
                commitDigitsIfNeeded()
            } else {
                commitIntervalField(old)
            }
        }
        if let new, let index = new.digitIndex {
            editingDigits = true
            digitsDirty = false
            digitDraft = timer.snapshot.digits
            // Emulates the HTML `select()` on focus: typing replaces the value;
            // the old value stays visible as the placeholder.
            digitDraft[index] = ""
        }
    }

    /// HTML `start()` calls `commit()` first; mirror that before start/adjust.
    private func commitPendingEdits() {
        if let current = focus {
            if current.digitIndex != nil {
                commitDigitsIfNeeded()
            } else {
                commitIntervalField(current)
            }
        }
        focus = nil
    }

    private func commitDigitsIfNeeded() {
        defer {
            editingDigits = false
            digitsDirty = false
        }
        guard editingDigits, digitsDirty else { return }
        let current = timer.snapshot.digits
        let values = (0..<3).map { index in
            Int(digitDraft[index]) ?? Int(current[index]) ?? 0
        }
        timer.commitDigits(hours: values[0], minutes: values[1], seconds: values[2])
    }

    private func commitIntervalField(_ field: Field) {
        let config = timer.config
        switch field {
        case .work:
            if let minutes = parseMinutes(workText), minutes * 60 != config.work {
                timer.setInterval(workMinutes: minutes)
            }
        case .rest:
            if let minutes = parseMinutes(restText), minutes * 60 != config.rest {
                timer.setInterval(restMinutes: minutes)
            }
        case .cycles:
            let value = Int(cyclesText.trimmingCharacters(in: .whitespaces)) ?? 1
            if value != config.cycles {
                timer.setInterval(cycles: value)
            }
        default:
            break
        }
        syncIntervalTexts()
    }

    /// HTML: `Math.round(+value || 1)` minutes.
    private func parseMinutes(_ text: String) -> Int? {
        let normalized = text.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)
        guard let value = Double(normalized), value > 0 else { return 1 }
        return Int(value.rounded())
    }

    private func syncIntervalTexts() {
        let config = timer.config
        if focus != .work { workText = minutesText(config.work) }
        if focus != .rest { restText = minutesText(config.rest) }
        if focus != .cycles { cyclesText = String(config.cycles) }
    }

    /// HTML shows `cfg.work / 60`, which can be fractional after a seconds-level edit.
    private func minutesText(_ seconds: Int) -> String {
        seconds % 60 == 0 ? String(seconds / 60) : String(format: "%.1f", Double(seconds) / 60)
    }
}
