import Foundation
import AVFoundation
import Observation

/// One selectable end sound.
struct SoundItem: Identifiable, Hashable, Codable {
    enum Source: String, Codable {
        case builtin
        case imported
    }

    let id: String
    var name: String
    let source: Source
    /// Bundle file (`bell.wav`) for built-ins, `Library/Sounds` file (`custom-<uuid>.caf`) for imports.
    /// `UNNotificationSound(named:)` and AlarmKit's `.named` look in both places.
    let fileName: String

    var isImported: Bool { source == .imported }
}

enum SoundImportError: LocalizedError {
    case unreadable
    case empty
    case tooManyChannels

    var errorDescription: String? {
        switch self {
        case .unreadable: return "この音声ファイルは読み込めませんでした。"
        case .empty: return "音声データが空でした。"
        case .tooManyChannels: return "3チャンネル以上の音声には対応していません。"
        }
    }
}

struct SoundImportResult {
    let item: SoundItem
    let duration: TimeInterval
    /// `true` when the source was longer than `SoundLibrary.maxSeconds` and was cut.
    let wasTrimmed: Bool
}

/// The end sounds the user can choose from, and the current choice.
///
/// The choice is app-wide (one sound for timer, stopwatch limit and interval phases) and is kept in
/// `UserDefaults`; it is deliberately not part of `TimerEngine`, so `TimerCore` is unchanged.
/// Imported files are converted to linear-PCM CAF and stored in `Library/Sounds`, the folder the
/// system looks in for notification sounds, which also limits them to 30 s.
@MainActor
@Observable
final class SoundLibrary {
    static let shared = SoundLibrary()

    /// Notification sounds must be 30 s or shorter.
    nonisolated static let maxSeconds: Double = 30

    static let builtins: [SoundItem] = [
        SoundItem(id: "builtin.beep", name: "ビープ", source: .builtin, fileName: "beep.wav"),
        SoundItem(id: "builtin.bell", name: "ベル", source: .builtin, fileName: "bell.wav"),
        SoundItem(id: "builtin.chime", name: "チャイム", source: .builtin, fileName: "chime.wav"),
        SoundItem(id: "builtin.digital", name: "デジタル", source: .builtin, fileName: "digital.wav"),
        SoundItem(id: "builtin.soft", name: "やわらかい", source: .builtin, fileName: "soft.wav"),
    ]
    static let defaultItem = builtins[0]

    private(set) var imported: [SoundItem]
    private(set) var selectedID: String

    /// Called after the effective selection changed (select, or deleting the selected sound),
    /// so alarms and notifications already scheduled with the old sound can be rebuilt.
    @ObservationIgnored var onSelectionChange: (() -> Void)?

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let directory: URL

    private enum Key {
        static let selected = "visual-timer.sound.selected.v1"
        static let imported = "visual-timer.sound.imported.v1"
    }

    init(defaults: UserDefaults = .standard, directory: URL? = nil) {
        self.defaults = defaults
        self.directory = directory ?? Self.soundsDirectory
        let stored = defaults.data(forKey: Key.imported)
            .flatMap { try? JSONDecoder().decode([SoundItem].self, from: $0) } ?? []
        // Drop entries whose file disappeared (e.g. restored from a backup without Library/Sounds).
        let dir = self.directory
        imported = stored.filter { FileManager.default.fileExists(atPath: dir.appendingPathComponent($0.fileName).path) }
        selectedID = defaults.string(forKey: Key.selected) ?? Self.defaultItem.id
        if item(withID: selectedID) == nil {
            selectedID = Self.defaultItem.id
        }
    }

    static var soundsDirectory: URL {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        return library.appendingPathComponent("Sounds", isDirectory: true)
    }

    var items: [SoundItem] { Self.builtins + imported }

    var selected: SoundItem { item(withID: selectedID) ?? Self.defaultItem }

    /// Name passed to `UNNotificationSound(named:)` and AlarmKit.
    var selectedFileName: String { selected.fileName }

    func item(withID id: String) -> SoundItem? {
        items.first { $0.id == id }
    }

    /// Playable URL for in-app playback (`nil` if the file is missing).
    func url(for item: SoundItem) -> URL? {
        switch item.source {
        case .builtin:
            let name = (item.fileName as NSString)
            return Bundle.main.url(forResource: name.deletingPathExtension, withExtension: name.pathExtension)
        case .imported:
            let url = directory.appendingPathComponent(item.fileName)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
    }

    func select(_ item: SoundItem) {
        guard item.id != selectedID else { return }
        selectedID = item.id
        defaults.set(item.id, forKey: Key.selected)
        onSelectionChange?()
    }

    /// Converts a user-picked audio file and adds it to the library. `url` may be security-scoped.
    func importSound(from url: URL) async throws -> SoundImportResult {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let id = UUID().uuidString
        let fileName = "custom-\(id).caf"
        let destination = directory.appendingPathComponent(fileName)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        let source = url
        let converted: SoundConversion
        do {
            converted = try await Task.detached(priority: .userInitiated) {
                try SoundConverter.convert(from: source, to: destination, maxSeconds: Self.maxSeconds)
            }.value
        } catch {
            try? FileManager.default.removeItem(at: destination)
            throw error
        }

        let name = url.deletingPathExtension().lastPathComponent
        let item = SoundItem(id: id, name: name.isEmpty ? "取り込んだ音" : name, source: .imported, fileName: fileName)
        imported.append(item)
        persistImported()
        return SoundImportResult(item: item, duration: converted.duration, wasTrimmed: converted.wasTrimmed)
    }

    func delete(_ item: SoundItem) {
        guard item.isImported else { return }
        let wasSelected = item.id == selectedID
        imported.removeAll { $0.id == item.id }
        try? FileManager.default.removeItem(at: directory.appendingPathComponent(item.fileName))
        persistImported()
        if wasSelected {
            selectedID = Self.defaultItem.id
            defaults.set(selectedID, forKey: Key.selected)
            onSelectionChange?()
        }
    }

    private func persistImported() {
        if let data = try? JSONEncoder().encode(imported) {
            defaults.set(data, forKey: Key.imported)
        }
    }
}

struct SoundConversion {
    let duration: TimeInterval
    let wasTrimmed: Bool
}

/// Any audio file `AVAudioFile` can read (mp3, m4a, wav, aiff, caf …) → 16-bit linear-PCM CAF,
/// cut to `maxSeconds`.
enum SoundConverter {
    static func convert(from source: URL, to destination: URL, maxSeconds: Double) throws -> SoundConversion {
        let input: AVAudioFile
        do {
            input = try AVAudioFile(forReading: source)
        } catch {
            throw SoundImportError.unreadable
        }
        let format = input.processingFormat
        guard format.channelCount <= 2 else { throw SoundImportError.tooManyChannels }

        let maxFrames = AVAudioFramePosition(maxSeconds * format.sampleRate)
        let total = min(input.length, maxFrames)
        guard total > 0 else { throw SoundImportError.empty }

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let capacity: AVAudioFrameCount = 16_384
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else {
            throw SoundImportError.unreadable
        }

        var written: AVAudioFramePosition = 0
        // The output file is finalised when it is released at the end of this scope.
        do {
            let output = try AVAudioFile(
                forWriting: destination,
                settings: settings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
            while written < total {
                let want = AVAudioFrameCount(min(AVAudioFramePosition(capacity), total - written))
                try input.read(into: buffer, frameCount: want)
                if buffer.frameLength == 0 { break }
                try output.write(from: buffer)
                written += AVAudioFramePosition(buffer.frameLength)
            }
        }
        guard written > 0 else { throw SoundImportError.empty }
        return SoundConversion(
            duration: Double(written) / format.sampleRate,
            wasTrimmed: input.length > maxFrames
        )
    }
}
