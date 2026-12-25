import SwiftUI

/// Table de mixage : jusqu'à quatre radios ensemble, chacune avec son curseur.
struct VueMixage: View {
    @EnvironmentObject var lecteur: Lecteur
    @EnvironmentObject var favoris: Favoris

    private var disponibles: [Station] {
        favoris.liste.filter { s in
            s.id != lecteur.station?.id && !lecteur.voies.contains { $0.id == s.id }
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                HStack(alignment: .top, spacing: 8) {
                    if let s = lecteur.station {
                        Tranche(nom: s.nom, niveau: $lecteur.niveau, muet: $lecteur.muet,
                                enPanne: false, retire: nil)
                    }
                    ForEach(lecteur.voies) { v in
                        Tranche(nom: v.station.nom,
                                niveau: Binding(get: { v.niveau },
                                                set: { n in lecteur.regleVoie(v.id) { $0.niveau = n } }),
                                muet: Binding(get: { v.muet },
                                              set: { m in lecteur.regleVoie(v.id) { $0.muet = m } }),
                                enPanne: v.enPanne,
                                retire: { lecteur.retireVoie(v.id) })
                    }
                    Divider()
                    Tranche(nom: "Général", niveau: $lecteur.volume, muet: nil,
                            enPanne: false, retire: nil)
                }
                ajout
            }
            .padding(16)
            .navigationTitle("Table de mixage")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    @ViewBuilder private var ajout: some View {
        if lecteur.voies.count >= Lecteur.maxVoies {
            Text("La table est pleine : retirez une radio pour en ajouter une autre.")
                .font(.footnote)
                .foregroundColor(.secondary)
        } else if disponibles.isEmpty {
            Text("Ajoutez d’autres stations à vos favoris pour les mélanger ici.")
                .font(.footnote)
                .foregroundColor(.secondary)
        } else {
            Menu {
                ForEach(disponibles) { s in
                    Button(s.nom) { lecteur.ajouteVoie(s) }
                }
            } label: {
                Label("Ajouter une radio", systemImage: "plus")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }
}

struct Tranche: View {
    let nom: String
    @Binding var niveau: Float
    let muet: Binding<Bool>?
    let enPanne: Bool
    let retire: (() -> Void)?

    private var coupe: Bool { muet?.wrappedValue ?? false }

    var body: some View {
        VStack(spacing: 6) {
            Text(enPanne ? "Hors service" : nom)
                .font(.caption.weight(.semibold))
                .foregroundColor(enPanne ? .radio : .primary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .frame(height: 34)
            Curseur(valeur: $niveau, nom: nom)
                .opacity(coupe ? 0.35 : 1)
            Text("\(Int((niveau * 100).rounded())) %")
                .font(.caption.monospacedDigit())
            if let m = muet {
                Button {
                    m.wrappedValue.toggle()
                } label: {
                    Image(systemName: coupe ? "speaker.slash.fill" : "speaker.wave.2.fill")
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel(coupe ? "Rétablir le son de \(nom)" : "Couper le son de \(nom)")
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
            if let r = retire {
                Button(action: r) {
                    Image(systemName: "xmark").frame(width: 44, height: 44)
                }
                .accessibilityLabel("Retirer \(nom) de la table")
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Curseur vertical, comme sur une vraie table.
struct Curseur: View {
    @Binding var valeur: Float
    let nom: String
    private let poignee: CGFloat = 26

    var body: some View {
        GeometryReader { g in
            let course = max(1, g.size.height - poignee)
            ZStack(alignment: .top) {
                Capsule()
                    .fill(Color.primary.opacity(0.15))
                    .frame(width: 6)
                RoundedRectangle(cornerRadius: 6)
                    .fill(Color.radio)
                    .overlay(Rectangle().fill(Color.white).frame(height: 2))
                    .frame(width: 44, height: poignee)
                    .offset(y: (1 - CGFloat(valeur)) * course)
            }
            .frame(width: g.size.width, height: g.size.height, alignment: .top)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { d in
                        let p = 1 - (d.location.y - poignee / 2) / course
                        valeur = Float(min(1, max(0, p)))
                    }
            )
        }
        .frame(minHeight: 80)
        .accessibilityElement()
        .accessibilityLabel("Niveau de \(nom)")
        .accessibilityValue("\(Int((valeur * 100).rounded())) %")
        .accessibilityAdjustableAction { sens in
            switch sens {
            case .increment: valeur = min(1, valeur + 0.1)
            case .decrement: valeur = max(0, valeur - 0.1)
            @unknown default: break
            }
        }
    }
}
