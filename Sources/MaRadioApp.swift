import SwiftUI

extension Color {
    static let radio = Color(red: 0.784, green: 0.157, blue: 0.118)
    static let aiguille = Color(red: 1, green: 0.882, blue: 0.302)
}

@main
struct MaRadioApp: App {
    @StateObject private var lecteur = Lecteur()
    @StateObject private var favoris = Favoris()

    var body: some Scene {
        WindowGroup {
            Accueil()
                .environmentObject(lecteur)
                .environmentObject(favoris)
                .tint(.radio)
        }
    }
}

struct Accueil: View {
    @EnvironmentObject var lecteur: Lecteur
    @EnvironmentObject var favoris: Favoris
    @State private var onglet = 0

    var body: some View {
        VStack(spacing: 0) {
            Tableau()
            TabView(selection: $onglet) {
                VueFavoris()
                    .tabItem { Label("Favoris", systemImage: "heart.fill") }
                    .tag(0)
                VueDecouvrir()
                    .tabItem { Label("Découvrir", systemImage: "magnifyingglass") }
                    .tag(1)
                VueMixage()
                    .tabItem { Label("Mixage", systemImage: "slider.vertical.3") }
                    .tag(3)
                VueAjouter(onglet: $onglet)
                    .tabItem { Label("Ajouter", systemImage: "plus") }
                    .tag(2)
            }
        }
        .ignoresSafeArea(.keyboard)
        .onAppear {
            lecteur.remplaceFile([], par: favoris.liste)
            if favoris.liste.isEmpty { onglet = 1 }
        }
    }
}

// MARK: Tableau de bord

struct Tableau: View {
    @EnvironmentObject var lecteur: Lecteur
    @EnvironmentObject var favoris: Favoris

    private var enFavori: Bool {
        lecteur.station.map { favoris.contient($0) } ?? false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(lecteur.station?.nom ?? "Ma Radio")
                        .font(.system(.largeTitle, design: .rounded).bold())
                        .lineLimit(2)
                        .minimumScaleFactor(0.7)
                    Text(lecteur.etat)
                }
                Spacer()
                Button {
                    if let s = lecteur.station { bascule(s) }
                } label: {
                    Image(systemName: enFavori ? "heart.fill" : "heart")
                        .font(.title2)
                        .frame(width: 44, height: 44)
                }
                .disabled(lecteur.station == nil)
                .accessibilityLabel(enFavori ? "Retirer des favoris" : "Ajouter aux favoris")
            }
            Cadran()
            HStack {
                Menu {
                    ForEach([15, 30, 60, 90], id: \.self) { m in
                        Button("\(m) minutes") { lecteur.regleVeille(minutes: m) }
                    }
                    Button("Désactivé") { lecteur.regleVeille(minutes: 0) }
                } label: {
                    Group {
                        if let fin = lecteur.finVeille {
                            Text(fin, style: .time).font(.subheadline.bold())
                        } else {
                            Image(systemName: "moon.fill").font(.title3)
                        }
                    }
                    .frame(width: 56, height: 44)
                }
                .accessibilityLabel("Arrêt automatique")
                Spacer()
                bouton("backward.end.fill", "Station précédente") { lecteur.saute(-1) }
                Spacer()
                Button {
                    lecteur.bascule()
                } label: {
                    Image(systemName: lecteur.actif ? "pause.fill" : "play.fill")
                        .font(.title)
                        .foregroundColor(.radio)
                        .frame(width: 68, height: 68)
                        .background(Circle().fill(Color.white))
                }
                .disabled(lecteur.station == nil)
                .accessibilityLabel(lecteur.actif ? "Pause" : "Écouter")
                Spacer()
                bouton("forward.end.fill", "Station suivante") { lecteur.saute(1) }
                Spacer()
                SortieAudio()
                    .frame(width: 56, height: 44)
            }
            HStack(spacing: 10) {
                Image(systemName: "speaker.fill").accessibilityHidden(true)
                Slider(value: $lecteur.volume, in: 0...1)
                    .tint(.white)
                    .accessibilityLabel("Volume")
                Image(systemName: "speaker.wave.3.fill").accessibilityHidden(true)
            }
        }
        .foregroundColor(.white)
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
        .background(Color.radio.ignoresSafeArea(edges: .top))
    }

    private func bascule(_ s: Station) {
        let avant = favoris.liste
        favoris.bascule(s)
        lecteur.remplaceFile(avant, par: favoris.liste)
    }

    private func bouton(_ icone: String, _ nom: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icone).font(.title2).frame(width: 44, height: 44)
        }
        .disabled(lecteur.file.count < 2)
        .accessibilityLabel(nom)
    }
}

/// Le cadran : glissez l'aiguille pour changer de station.
struct Cadran: View {
    @EnvironmentObject var lecteur: Lecteur
    @State private var glisse: CGFloat?

    private var position: CGFloat {
        let n = lecteur.file.count
        guard n > 1, let i = lecteur.file.firstIndex(where: { $0.id == lecteur.station?.id }) else { return 0 }
        return CGFloat(i) / CGFloat(n - 1)
    }

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .topLeading) {
                Canvas { ctx, t in
                    for i in 0...50 {
                        let x = 1 + (t.width - 2) * CGFloat(i) / 50
                        let grand = i % 5 == 0
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: 0))
                        p.addLine(to: CGPoint(x: x, y: grand ? 26 : 14))
                        ctx.stroke(p, with: .color(.white.opacity(grand ? 1 : 0.7)), lineWidth: grand ? 2 : 1)
                    }
                    var base = Path()
                    base.move(to: CGPoint(x: 0, y: t.height - 1))
                    base.addLine(to: CGPoint(x: t.width, y: t.height - 1))
                    ctx.stroke(base, with: .color(.white), lineWidth: 2)
                }
                Rectangle()
                    .fill(Color.aiguille)
                    .frame(width: 4)
                    .offset(x: (glisse ?? position) * (g.size.width - 4))
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { v in
                        if lecteur.file.count > 1 {
                            glisse = min(1, max(0, v.location.x / g.size.width))
                        }
                    }
                    .onEnded { _ in
                        if let p = glisse, lecteur.file.count > 1 {
                            let i = Int((p * CGFloat(lecteur.file.count - 1)).rounded())
                            lecteur.joue(lecteur.file[i])
                        }
                        glisse = nil
                    }
            )
        }
        .frame(height: 50)
        .animation(.easeOut(duration: 0.25), value: position)
        .accessibilityHidden(true)
    }
}
