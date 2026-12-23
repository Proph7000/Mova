import AppKit

/// The switch sound. `NSSound(named:)` returns one shared instance whose
/// `play()` is ignored while it is still playing, so quick presses would lose
/// their sound. Rotating through copies lets them overlap instead.
@MainActor
final class SwitchSound {
    private let voices: [NSSound]
    private var next = 0

    init(name: String = "Tink", voices count: Int = 6) {
        let sound = NSSound(named: name)
        voices = (0..<count).compactMap { _ in sound?.copy() as? NSSound }
    }

    @discardableResult
    func play() -> Bool {
        guard !voices.isEmpty else { return false }
        let voice = voices[next]
        next = (next + 1) % voices.count
        if voice.isPlaying { voice.stop() }
        return voice.play()
    }
}
