import Foundation

struct Station: Codable, Identifiable, Equatable {
    let id: String
    var nom: String
    var url: String
    var logo: String
    var info: String

    static func radioFrance(_ nom: String, _ code: String) -> Station {
        Station(id: "rf-\(code)", nom: nom,
                url: "https://icecast.radiofrance.fr/\(code)-midfi.mp3",
                logo: "", info: "Radio France")
    }

    /// Affichées si l'annuaire en ligne est injoignable.
    static let secours: [Station] = [
        .radioFrance("France Inter", "franceinter"),
        .radioFrance("franceinfo", "franceinfo"),
        .radioFrance("France Culture", "franceculture"),
        .radioFrance("France Musique", "francemusique"),
        .radioFrance("FIP", "fip"),
        .radioFrance("FIP Rock", "fiprock"),
        .radioFrance("FIP Jazz", "fipjazz"),
        .radioFrance("FIP Groove", "fipgroove"),
        .radioFrance("FIP Monde", "fipworld")
    ]
}

/// Favoris enregistrés sur l'iPhone.
final class Favoris: ObservableObject {
    @Published var liste: [Station] = [] {
        didSet {
            if let d = try? JSONEncoder().encode(liste) {
                UserDefaults.standard.set(d, forKey: "favoris")
            }
        }
    }

    init() {
        if let d = UserDefaults.standard.data(forKey: "favoris"),
           let l = try? JSONDecoder().decode([Station].self, from: d) {
            liste = l
        }
    }

    func contient(_ s: Station) -> Bool {
        liste.contains { $0.id == s.id }
    }

    func bascule(_ s: Station) {
        if contient(s) {
            liste.removeAll { $0.id == s.id }
        } else {
            liste.append(s)
        }
    }
}
