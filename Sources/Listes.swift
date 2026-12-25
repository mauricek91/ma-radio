import AVKit
import SwiftUI

/// Bouton AirPlay / Bluetooth.
struct SortieAudio: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let v = AVRoutePickerView()
        v.tintColor = .white
        v.activeTintColor = .white
        return v
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

struct Vignette: View {
    let station: Station

    var body: some View {
        Group {
            if station.logo.hasPrefix("https"), let u = URL(string: station.logo) {
                AsyncImage(url: u) { phase in
                    if let image = phase.image {
                        image.resizable().scaledToFit().background(Color.white)
                    } else {
                        lettre
                    }
                }
            } else {
                lettre
            }
        }
        .frame(width: 44, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityHidden(true)
    }

    private var lettre: some View {
        ZStack {
            Color.radio
            Text(String(station.nom.prefix(1)).uppercased())
                .font(.headline)
                .foregroundColor(.white)
        }
    }
}

struct Ligne: View {
    @EnvironmentObject var lecteur: Lecteur
    @EnvironmentObject var favoris: Favoris
    let station: Station
    let liste: [Station]

    var body: some View {
        HStack(spacing: 12) {
            Button {
                lecteur.joue(station, dans: liste)
            } label: {
                HStack(spacing: 12) {
                    Vignette(station: station)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(station.nom)
                            .fontWeight(.semibold)
                            .foregroundColor(lecteur.station?.id == station.id ? .radio : .primary)
                            .lineLimit(1)
                        Text(station.info)
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button {
                let avant = favoris.liste
                favoris.bascule(station)
                lecteur.remplaceFile(avant, par: favoris.liste)
            } label: {
                Image(systemName: favoris.contient(station) ? "heart.fill" : "heart")
                    .font(.title3)
                    .foregroundColor(.radio)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel(favoris.contient(station) ? "Retirer des favoris" : "Ajouter aux favoris")
        }
    }
}

struct VueFavoris: View {
    @EnvironmentObject var lecteur: Lecteur
    @EnvironmentObject var favoris: Favoris

    var body: some View {
        NavigationStack {
            List {
                if favoris.liste.isEmpty {
                    Text("Aucun favori pour le moment. Dans « Découvrir », touchez le cœur d’une station pour la retrouver ici.")
                        .foregroundColor(.secondary)
                }
                ForEach(favoris.liste) { s in
                    Ligne(station: s, liste: favoris.liste)
                }
                .onDelete { i in
                    let avant = favoris.liste
                    favoris.liste.remove(atOffsets: i)
                    lecteur.remplaceFile(avant, par: favoris.liste)
                }
                .onMove { de, vers in
                    let avant = favoris.liste
                    favoris.liste.move(fromOffsets: de, toOffset: vers)
                    lecteur.remplaceFile(avant, par: favoris.liste)
                }
            }
            .listStyle(.plain)
            .navigationTitle("Favoris")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { EditButton() }
        }
    }
}

struct Choix: Identifiable {
    let id: String
    let nom: String
}

struct VueDecouvrir: View {
    @StateObject private var annuaire = Annuaire()
    @State private var nom = ""
    @State private var genre = ""
    @AppStorage("pays") private var pays = "FR"

    private let listePays: [Choix] = [
        Choix(id: "FR", nom: "France"), Choix(id: "BE", nom: "Belgique"),
        Choix(id: "CH", nom: "Suisse"), Choix(id: "LU", nom: "Luxembourg"),
        Choix(id: "CA", nom: "Canada"), Choix(id: "MA", nom: "Maroc"),
        Choix(id: "DZ", nom: "Algérie"), Choix(id: "TN", nom: "Tunisie"),
        Choix(id: "SN", nom: "Sénégal"), Choix(id: "CI", nom: "Côte d’Ivoire"),
        Choix(id: "IL", nom: "Israël"), Choix(id: "GB", nom: "Royaume-Uni"),
        Choix(id: "US", nom: "États-Unis"), Choix(id: "ES", nom: "Espagne"),
        Choix(id: "IT", nom: "Italie"), Choix(id: "PT", nom: "Portugal"),
        Choix(id: "DE", nom: "Allemagne"), Choix(id: "", nom: "Monde entier")
    ]
    private let genres: [Choix] = [
        Choix(id: "", nom: "Tous les genres"), Choix(id: "news", nom: "Infos"),
        Choix(id: "pop", nom: "Pop"), Choix(id: "rock", nom: "Rock"),
        Choix(id: "jazz", nom: "Jazz"), Choix(id: "classical", nom: "Classique"),
        Choix(id: "electro", nom: "Électro"), Choix(id: "80s", nom: "Années 80"),
        Choix(id: "chanson", nom: "Chanson"), Choix(id: "rap", nom: "Rap"),
        Choix(id: "sport", nom: "Sport"), Choix(id: "talk", nom: "Débats")
    ]

    private var recherche: String {
        nom.trimmingCharacters(in: .whitespaces)
    }

    var body: some View {
        NavigationStack {
            List {
                HStack {
                    Picker("Pays", selection: $pays) {
                        ForEach(listePays) { Text($0.nom).tag($0.id) }
                    }
                    Spacer()
                    Picker("Genre", selection: $genre) {
                        ForEach(genres) { Text($0.nom).tag($0.id) }
                    }
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .buttonStyle(.borderless)
                if let m = annuaire.message {
                    Text(m).foregroundColor(.secondary)
                }
                ForEach(annuaire.stations) { s in
                    Ligne(station: s, liste: annuaire.stations)
                }
                if annuaire.encore {
                    Button("Afficher plus de stations") {
                        Task {
                            await annuaire.cherche(nom: recherche, pays: pays, genre: genre, suite: true)
                        }
                    }
                }
            }
            .listStyle(.plain)
            .navigationTitle("Découvrir")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $nom, placement: .navigationBarDrawer(displayMode: .always), prompt: "Nom de la radio")
            .autocorrectionDisabled()
            .task(id: [recherche, pays, genre]) {
                try? await Task.sleep(nanoseconds: 400_000_000)
                if Task.isCancelled { return }
                await annuaire.cherche(nom: recherche, pays: pays, genre: genre)
            }
        }
    }
}

struct VueAjouter: View {
    @EnvironmentObject var favoris: Favoris
    @EnvironmentObject var lecteur: Lecteur
    @Binding var onglet: Int
    @State private var nom = ""
    @State private var adresse = ""
    @State private var erreur = ""

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nom", text: $nom)
                    TextField("https://", text: $adresse)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text(erreur.isEmpty ? "Pour une radio absente de l’annuaire, collez l’adresse de son flux audio." : erreur)
                }
                Button("Ajouter aux favoris", action: ajoute)
            }
            .navigationTitle("Ajouter une station")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func ajoute() {
        let n = nom.trimmingCharacters(in: .whitespaces)
        let a = adresse.trimmingCharacters(in: .whitespaces)
        guard !n.isEmpty else {
            erreur = "Donnez un nom à la station."
            return
        }
        guard let u = URL(string: a), let sch = u.scheme?.lowercased(),
              ["http", "https"].contains(sch), u.host != nil else {
            erreur = "L’adresse doit commencer par http:// ou https://."
            return
        }
        let s = Station(id: a, nom: n, url: a, logo: "", info: "Ajoutée par vous")
        if !favoris.contient(s) {
            let avant = favoris.liste
            favoris.bascule(s)
            lecteur.remplaceFile(avant, par: favoris.liste)
        }
        nom = ""
        adresse = ""
        erreur = ""
        onglet = 0
    }
}
