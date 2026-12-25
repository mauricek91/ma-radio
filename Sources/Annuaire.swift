import Foundation

/// Recherche dans l'annuaire public Radio Browser.
final class Annuaire: ObservableObject {
    @Published var stations: [Station] = []
    @Published var message: String?
    @Published var encore = false

    private let serveurs = ["de1", "de2", "fi1", "all"]
    private let parPage = 60
    private var page = 0

    private struct Fiche: Decodable {
        let stationuuid: String
        let name: String
        let url: String
        let url_resolved: String?
        let favicon: String?
        let country: String?
        let tags: String?
    }

    @MainActor
    func cherche(nom: String, pays: String, genre: String, suite: Bool = false) async {
        page = suite ? page + 1 : 0
        if !suite {
            stations = []
            encore = false
            message = "Recherche des stations…"
        }
        var q = [
            URLQueryItem(name: "limit", value: String(parPage)),
            URLQueryItem(name: "offset", value: String(page * parPage)),
            URLQueryItem(name: "hidebroken", value: "true"),
            URLQueryItem(name: "order", value: "clickcount"),
            URLQueryItem(name: "reverse", value: "true")
        ]
        if !nom.isEmpty { q.append(URLQueryItem(name: "name", value: nom)) }
        if !pays.isEmpty { q.append(URLQueryItem(name: "countrycode", value: pays)) }
        if !genre.isEmpty { q.append(URLQueryItem(name: "tag", value: genre)) }

        let fiches = await telecharge(q)
        if Task.isCancelled { return }

        guard let fiches = fiches else {
            if suite {
                page -= 1
                message = "Annuaire injoignable. Réessayez dans un instant."
            } else {
                stations = Station.secours.filter {
                    nom.isEmpty || $0.nom.localizedCaseInsensitiveContains(nom)
                }
                message = "Annuaire injoignable : voici les radios enregistrées dans l’appli."
            }
            return
        }

        var vus = Set(stations.map { $0.nom.lowercased() })
        for f in fiches {
            let n = f.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if n.isEmpty || !vus.insert(n.lowercased()).inserted { continue }
            let resolue = f.url_resolved ?? ""
            let tags = (f.tags ?? "").split(separator: ",").prefix(2).joined(separator: ", ")
            let details = [f.country ?? "", tags].filter { !$0.isEmpty }
            stations.append(Station(id: f.stationuuid, nom: n,
                                    url: resolue.isEmpty ? f.url : resolue,
                                    logo: f.favicon ?? "",
                                    info: details.joined(separator: " · ")))
        }
        encore = fiches.count == parPage
        message = stations.isEmpty ? "Aucune station trouvée. Essayez un autre nom, un autre genre ou « Monde entier »." : nil
    }

    private func telecharge(_ q: [URLQueryItem]) async -> [Fiche]? {
        for s in serveurs {
            if Task.isCancelled { return nil }
            var c = URLComponents()
            c.scheme = "https"
            c.host = "\(s).api.radio-browser.info"
            c.path = "/json/stations/search"
            c.queryItems = q
            guard let url = c.url else { continue }
            var r = URLRequest(url: url, timeoutInterval: 8)
            r.setValue("MaRadio/1.0", forHTTPHeaderField: "User-Agent")
            if let (d, rep) = try? await URLSession.shared.data(for: r),
               (rep as? HTTPURLResponse)?.statusCode == 200,
               let f = try? JSONDecoder().decode([Fiche].self, from: d) {
                return f
            }
        }
        return nil
    }
}
