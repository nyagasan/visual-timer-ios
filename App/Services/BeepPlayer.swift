import Foundation
import AVFoundation

/// In-app end sound: plays the bundled `beep.wav` (820 Hz sine, 3 × 0.18 s with
/// exponential decay at 0 / 0.25 / 0.5 s — the HTML `beep()` rendered to a file).
/// Used only while the app is in the foreground and AlarmKit is not ringing anyway.
@MainActor
final class BeepPlayer {
    private var player: AVAudioPlayer?

    func prepare() {
        // .ambient: respects the Silent switch and mixes with other audio, like a web page.
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        guard player == nil,
              let url = Bundle.main.url(forResource: "beep", withExtension: "wav") else { return }
        player = try? AVAudioPlayer(contentsOf: url)
        player?.prepareToPlay()
    }

    func play() {
        prepare()
        guard let player else { return }
        player.currentTime = 0
        player.play()
    }
}
