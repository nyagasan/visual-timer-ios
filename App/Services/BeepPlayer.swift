import Foundation
import AVFoundation

/// In-app end sound: plays the sound chosen in `SoundLibrary` (default: the bundled `beep.wav`,
/// 820 Hz sine × 3 — the HTML `beep()` rendered to a file).
/// The end-of-timer beep is used only while the app is in the foreground and AlarmKit is not
/// ringing anyway. `preview(_:)` is for the sound picker.
@MainActor
final class BeepPlayer {
    private var player: AVAudioPlayer?

    func prepare() {
        // .ambient: respects the Silent switch and mixes with other audio, like a web page.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
    }

    /// End-of-timer beep with the selected sound.
    func play() {
        prepare()
        start(SoundLibrary.shared.url(for: SoundLibrary.shared.selected))
    }

    /// Preview in the picker. The user asked for it explicitly, so it ignores the Silent switch.
    func preview(_ item: SoundItem) {
        try? AVAudioSession.sharedInstance().setCategory(.playback, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        start(SoundLibrary.shared.url(for: item))
    }

    func stop() {
        player?.stop()
    }

    private func start(_ url: URL?) {
        guard let url, let next = try? AVAudioPlayer(contentsOf: url) else { return }
        player?.stop()
        player = next
        next.prepareToPlay()
        next.play()
    }
}
