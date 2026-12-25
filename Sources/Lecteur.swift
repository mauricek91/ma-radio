import AVFoundation
import Combine
import MediaPlayer

/// Une radio supplémentaire sur la table de mixage.
struct Voie: Identifiable, Equatable {
    let station: Station
    var niveau: Float = 0.7
    var muet = false
    var enPanne = false
    var id: String { station.id }
}

private final class MoteurVoie {
    let player = AVPlayer()
    var suivis = Set<AnyCancellable>()
    var essais = 0
}

/// Lecture des flux, y compris écran verrouillé.
final class Lecteur: ObservableObject {
    @Published private(set) var station: Station?
    @Published private(set) var actif = false
    @Published private(set) var etat = "Choisissez une station"
    @Published private(set) var file: [Station] = []
    @Published private(set) var finVeille: Date?

    // Table de mixage
    static let maxVoies = 3
    @Published private(set) var voies: [Voie] = [] { didSet { appliqueVolumes() } }
    @Published var niveau: Float = 1 { didSet { appliqueVolumes() } }
    @Published var muet = false { didSet { appliqueVolumes() } }
    @Published var volume: Float = 1 {
        didSet {
            UserDefaults.standard.set(volume, forKey: "volume")
            appliqueVolumes()
        }
    }
    private var moteurs: [String: MoteurVoie] = [:]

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
        if let v = UserDefaults.standard.object(forKey: "volume") as? Float { volume = v }
        appliqueVolumes()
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
        retireVoie(s.id)
        station = s
        actif = true
        essais = 0
        if let d = try? JSONEncoder().encode(s) {
            UserDefaults.standard.set(d, forKey: "derniere")
        }
        lance()
        for v in voies where moteurs[v.id] == nil { demarreVoie(v.station) }
    }

    func arrete(_ texte: String = "En pause") {
        actif = false
        relance?.cancel()
        suiviItem.removeAll()
        player.pause()
        player.replaceCurrentItem(with: nil)
        arreteVoies()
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

    // MARK: Table de mixage

    func ajouteVoie(_ s: Station) {
        guard station != nil else {
            joue(s)
            return
        }
        guard voies.count < Lecteur.maxVoies, s.id != station?.id,
              !voies.contains(where: { $0.id == s.id }) else { return }
        voies.append(Voie(station: s))
        if actif { demarreVoie(s) }
    }

    func retireVoie(_ id: String) {
        stoppe(moteurs.removeValue(forKey: id))
        if voies.contains(where: { $0.id == id }) {
            voies.removeAll { $0.id == id }
        }
    }

    func regleVoie(_ id: String, _ change: (inout Voie) -> Void) {
        guard let i = voies.firstIndex(where: { $0.id == id }) else { return }
        change(&voies[i])
    }

    private func appliqueVolumes() {
        player.volume = muet ? 0 : niveau * volume
        for v in voies {
            moteurs[v.id]?.player.volume = v.muet ? 0 : v.niveau * volume
        }
    }

    private func stoppe(_ m: MoteurVoie?) {
        m?.suivis.removeAll()
        m?.player.pause()
        m?.player.replaceCurrentItem(with: nil)
    }

    private func arreteVoies() {
        for m in moteurs.values { stoppe(m) }
        moteurs.removeAll()
    }

    private func demarreVoie(_ s: Station) {
        let m = MoteurVoie()
        moteurs[s.id] = m
        regleVoie(s.id) { $0.enPanne = false }
        lanceVoie(s, m)
    }

    private func lanceVoie(_ s: Station, _ m: MoteurVoie) {
        guard let url = URL(string: s.url) else {
            regleVoie(s.id) { $0.enPanne = true }
            return
        }
        m.suivis.removeAll()
        let item = AVPlayerItem(url: url)
        item.publisher(for: \.status)
            .receive(on: DispatchQueue.main)
            .sink { [weak self, weak m] st in
                guard let self = self, let m = m else { return }
                if st == .readyToPlay { m.essais = 0 }
                if st == .failed { self.coupureVoie(s, m) }
            }
            .store(in: &m.suivis)
        for nom in [Notification.Name.AVPlayerItemFailedToPlayToEndTime,
                    Notification.Name.AVPlayerItemDidPlayToEndTime] {
            NotificationCenter.default.publisher(for: nom, object: item)
                .receive(on: DispatchQueue.main)
                .sink { [weak self, weak m] _ in
                    guard let self = self, let m = m else { return }
                    self.coupureVoie(s, m)
                }
                .store(in: &m.suivis)
        }
        m.player.replaceCurrentItem(with: item)
        appliqueVolumes()
        m.player.play()
    }

    private func coupureVoie(_ s: Station, _ m: MoteurVoie) {
        guard moteurs[s.id] === m else { return }
        m.essais += 1
        if m.essais > 3 {
            stoppe(moteurs.removeValue(forKey: s.id))
            regleVoie(s.id) { $0.enPanne = true }
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self, weak m] in
            guard let self = self, let m = m, self.moteurs[s.id] === m else { return }
            self.lanceVoie(s, m)
        }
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
                arreteVoies()
                for v in voies { demarreVoie(v.station) }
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
