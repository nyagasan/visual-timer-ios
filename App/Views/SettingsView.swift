import SwiftUI
import UIKit
import UniformTypeIdentifiers
import TimerCore

/// Settings sheet: end sound, bar direction, AlarmKit status. Standard grouped `Form`.
struct SettingsView: View {
    @Environment(TimerCoordinator.self) private var timer
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Form {
                soundSection
                displaySection
                alarmSection
                Section {
                } footer: {
                    Text("ハードウェアキーボード：Space で開始・停止、R でリセット")
                }
            }
            .navigationTitle("設定")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完了") { dismiss() }
                }
            }
        }
    }

    private var soundSection: some View {
        Section {
            Toggle("終了音", isOn: Binding(
                get: { timer.config.sound },
                set: { newValue in
                    if newValue != timer.config.sound { timer.toggleSound() }
                }
            ))
            NavigationLink {
                SoundPickerView()
            } label: {
                LabeledContent("音の種類", value: SoundLibrary.shared.selected.name)
            }
            .disabled(!timer.config.sound)
        } header: {
            Text("サウンド")
        } footer: {
            Text("選んだ音は、タイマー・インターバルの終了時にアプリ内、通知、アラームで使われます。")
        }
    }

    private var displaySection: some View {
        Section("表示") {
            Picker("バーの向き", selection: Binding(
                get: { timer.config.reverse },
                set: { newValue in
                    if newValue != timer.config.reverse { timer.toggleReverse() }
                }
            )) {
                Text("右から左 ←").tag(false)
                Text("左から右 →").tag(true)
            }
        }
    }

    @ViewBuilder
    private var alarmSection: some View {
        Section {
            switch timer.alarmAuthorization {
            case .authorized:
                LabeledContent("アラーム", value: "許可済み")
            case .notDetermined:
                Button("アラームを許可する") {
                    Task { await timer.requestAlarmAuthorization() }
                }
            case .denied:
                Button("設定アプリで許可する") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
            }
        } header: {
            Text("アラーム")
        } footer: {
            Text(alarmExplanation)
        }
    }

    private var alarmExplanation: String {
        switch timer.alarmAuthorization {
        case .authorized:
            return "タイマー/インターバルの終了はシステムのアラームとして鳴ります（消音・集中モード中も）。終了音がオフの場合は無音の通知になります。"
        case .notDetermined:
            return "許可すると、消音・集中モード中でも終了時にアラームが鳴ります。"
        case .denied:
            return "未許可のため、終了は通常の通知でお知らせします（消音・集中モードでは鳴らない場合があります）。"
        }
    }
}

/// Choose the end sound: tap a row to select and preview; add audio files; swipe to delete imports.
struct SoundPickerView: View {
    private let library = SoundLibrary.shared
    @State private var player = BeepPlayer()
    @State private var showingImporter = false
    @State private var isImporting = false
    @State private var notice: String?
    @State private var errorMessage: String?

    var body: some View {
        List {
            Section("内蔵") {
                ForEach(SoundLibrary.builtins) { row($0) }
            }
            Section {
                ForEach(library.imported) { row($0) }
                    .onDelete { offsets in
                        let targets = offsets.map { library.imported[$0] }
                        targets.forEach { library.delete($0) }
                        notice = nil
                    }
                Button {
                    showingImporter = true
                } label: {
                    Label("ファイルから追加…", systemImage: "plus")
                }
                .disabled(isImporting)
            } header: {
                Text("取り込んだ音")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if let notice {
                        Text(notice).foregroundStyle(.orange)
                    }
                    Text("mp3・m4a・wav・aiff などを追加できます。通知で使える長さの上限により、30秒を超える音は先頭30秒に切り詰めます。")
                }
            }
        }
        .navigationTitle("音の種類")
        .navigationBarTitleDisplayMode(.inline)
        .overlay {
            if isImporting { ProgressView().controlSize(.large) }
        }
        .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.audio]) { result in
            switch result {
            case .success(let url):
                importFile(url)
            case .failure(let error):
                errorMessage = error.localizedDescription
            }
        }
        .alert("追加できませんでした", isPresented: Binding(
            get: { errorMessage != nil },
            set: { if !$0 { errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(errorMessage ?? "")
        }
        .onDisappear { player.stop() }
    }

    private func row(_ item: SoundItem) -> some View {
        let isSelected = item.id == library.selectedID
        return Button {
            library.select(item)
            player.preview(item)
        } label: {
            HStack {
                Text(item.name)
                    .foregroundStyle(.primary)
                Spacer()
                if isSelected {
                    Image(systemName: "checkmark")
                        .foregroundStyle(.tint)
                        .fontWeight(.semibold)
                }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func importFile(_ url: URL) {
        isImporting = true
        notice = nil
        Task {
            defer { isImporting = false }
            do {
                let result = try await library.importSound(from: url)
                library.select(result.item)
                player.preview(result.item)
                if result.wasTrimmed {
                    notice = "「\(result.item.name)」は30秒を超えていたため、先頭30秒に切り詰めました。"
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
