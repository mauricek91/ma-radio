import AVFoundation
import Combine
import MediaPlayer

/// Lecture des flux, y compris écran verrouillé.
final class Lecteur: ObservableObject {
    @Published private(set) var station: Station?
    @Published private(set) var actif = false
    @Published private(set) var etat = "Choisissez une station"
    @Published private(set) var file: [Station] = []
    @Published private(set) var finVeille: Date?

    private let player = AVPlayer()
    private var suivis = Set<AnyCancellable>()
    private var suiviItem = Set<AnyCancellable>()
    private var relance: DispatchWorkItem?
    private var minuterie: Timer?
    private var essais = 0

    init() {
        if let d = UserDefaults.standard.data(forKey: "derniere"),
           let s = try? JSONDecoder().decode(Station.self, from: d) {
            station = s
            etat = "Dernière station écoutée"
        }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)

        player.publisher(for: \.timeControlStatus)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] s in
                guard let self = self, self.actif else { return }
                if s == .playing {
                    self.essais = 0
                    self.etat = "En direct"
                } else if s == .waitingToPlayAtSpecifiedRate {
                    self.etat = "Connexion…"
                }
            }
            .store(in: &suivis)

        let centre = NotificationCenter.default
        centre.publisher(for: AVAudioSession.interruptionNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] n in self?.interruption(n) }
            .store(in: &suivis)
        centre.publisher(for: AVAudioSession.routeChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] n in
                let v = n.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                if v == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                    self?.arrete()   // casque débranché
                }
            }
            .store(in: &suivis)
        telecommande()
    }

    // MARK: Commandes

    func joue(_ s: Station, dans liste: [Station]? = nil) {
        if let l = liste { file = l }
        station = s
        actif = true
        essais = 0
        if let d = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(d, forKey: "derniere")
        }
        lance()
    }

    func arrete(_ texte: String = "En pause") {
        actif = false
        relance?.cancel()
        suiviItem.removeAll()
        player.pause()
        player.replaceCurrentItem(with: nil)
        regleVeille(minutes: 0)
        etat = texte
        infosEcran()
    }

    func bascule() {
        if actif {
            arrete()
        } else if let s = station {
            joue(s)
        }
    }

    func saute(_ pas: Int) {
        guard !file.isEmpty else { return }
        if let i = file.firstIndex(where: { $0.id == station?.id }) {
            joue(file[(i + pas + file.count) % file.count])
        } else {
            joue(file[0])
        }
    }

    /// Garde précédent/suivant à jour quand les favoris changent.
    func remplaceFile(_ ancienne: [Station], par nouvelle: [Station]) {
        if file.isEmpty || file == ancienne { file = nouvelle }
    }

    func regleVeille(minutes: Int) {
        minuterie?.invalidate()
        minuterie = nil
        guard minutes > 0 else {
            finVeille = nil
            return
        }
        let duree = TimeInterval(minutes * 60)
        finVeille = Date().addingTimeInterval(duree)
        let t = Timer(timeInterval: duree, repeats: false) { [weak self] _ in
            self?.arrete("Arrêt automatique")
        }
        RunLoop.main.add(t, forMode: .common)
        minuterie = t
    }

    // MARK: Interne

    private func lance() {
        relance?.cancel()
        suiviItem.removeAll()
        guard let s = station, let url = URL(string: s.url) else {
            arrete("Adresse de station incorrecte")
            return
        }
        etat = "Connexion…"
        try? AVAudioSession.sharedInstance().setActive(true)

        let item = AVPlayerItem(url: url)
        item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] st in
                if st == .failed { self?.coupure() }
            }
            .store(in: &suiviItem)
        for nom in [Notification.Name.AVPlayerItemFailedToPlayToEndTime,
                    Notification.Name.AVPlayerItemDidPlayToEndTime] {
            NotificationCenter.default.publisher(for: nom, object: item)
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.coupure() }
                .store(in: &suiviItem)
        }
        player.replaceCurrentItem(with: item)
        player.play()
        infosEcran()
    }

    private func coupure() {
        guard actif else { return }
        essais += 1
        if essais > 3 {
            arrete("Cette station ne répond pas")
            return
        }
        etat = "Reconnexion…"
        relance?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.lance() }
        relance = w
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(essais) * 1.5, execute: w)
    }

    private func interruption(_ n: Notification) {
        guard actif,
              let v = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              let type = AVAudioSession.InterruptionType(rawValue: v) else { return }
        if type == .began {
            etat = "Interrompu"
        } else {
            let o = n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            if AVAudioSession.InterruptionOptions(rawValue: o).contains(.shouldResume) {
                lance()
            } else {
                arrete()
            }
        }
    }

    private func telecommande() {
        let c = MPRemoteCommandCenter.shared()
        c.playCommand.addTarget { [weak self] _ in
            guard let self = self, let s = self.station else { return .commandFailed }
            self.joue(s)
            return .success
        }
        c.pauseCommand.addTarget { [weak self] _ in
            self?.arrete()
            return .success
        }
        c.togglePlayPauseCommand.addTarget { [weak self] _ in
            self?.bascule()
            return .success
        }
        c.nextTrackCommand.addTarget { [weak self] _ in
            self?.saute(1)
            return .success
        }
        c.previousTrackCommand.addTarget { [weak self] _ in
            self?.saute(-1)
            return .success
        }
    }

    private func infosEcran() {
        guard let s = station else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: s.nom,
            MPMediaItemPropertyArtist: "Ma Radio",
            MPNowPlayingInfoPropertyIsLiveStream: true,
            MPNowPlayingInfoPropertyPlaybackRate: actif ? 1.0 : 0.0
        ]
    }
}
