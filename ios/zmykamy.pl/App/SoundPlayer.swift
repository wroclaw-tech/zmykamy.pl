import AVFoundation

enum Sound: String {
    case expenseAdded = "expense_added"
    case voteCast = "vote_cast"
    case taskCompleted = "task_completed"
    case inviteScanned = "invite_scanned"
}

final class SoundPlayer {
    static let shared = SoundPlayer()
    static let enabledKey = "soundsEnabled"

    private var players: [Sound: AVAudioPlayer] = [:]

    private init() {
        try? AVAudioSession.sharedInstance().setCategory(.ambient)
    }

    func play(_ sound: Sound) {
        guard UserDefaults.standard.object(forKey: Self.enabledKey) as? Bool ?? true,
              let player = player(for: sound) else { return }
        player.currentTime = 0
        player.play()
    }

    private func player(for sound: Sound) -> AVAudioPlayer? {
        if let cached = players[sound] {
            return cached
        }
        guard let url = Bundle.main.url(forResource: sound.rawValue, withExtension: "wav"),
              let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
        player.prepareToPlay()
        players[sound] = player
        return player
    }
}
