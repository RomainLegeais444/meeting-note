import AppKit
import NotesCore
import SwiftUI

/// Panneau qui s'ouvre depuis l'icône de la barre des menus.
struct MenuEnregistreur: View {
    @EnvironmentObject private var controleur: ControleurEnregistrement
    @EnvironmentObject private var traitement: ServiceTraitement
    @EnvironmentObject private var reglages: Reglages

    private var enCours: Bool { controleur.etat == .enregistrement || controleur.etat == .pause }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Meeting Note").font(.headline)
                Spacer()
                Text(libelleEtat).font(.subheadline).foregroundStyle(couleurEtat)
            }

            if enCours {
                TimelineView(.periodic(from: .now, by: 0.5)) { ctx in
                    Text(Self.format(controleur.duree(ctx.date)))
                        .font(.system(size: 30, weight: .medium, design: .monospaced))
                        .foregroundStyle(controleur.etat == .pause ? .orange : .primary)
                }
                ProgressView(value: Double(min(1, controleur.niveau * 2)))
                    .tint(controleur.etat == .pause ? .orange : .red)
                Text(controleur.sonOrdinateurActif ? "Micro et son de l'ordinateur" : "Micro seul")
                    .font(.caption).foregroundStyle(.secondary)

                VStack(alignment: .leading, spacing: 4) {
                    Text(NotesPerso.titre).font(.subheadline)
                    TextEditor(text: $controleur.notes)
                        .font(.body)
                        .scrollContentBackground(.hidden)
                        .padding(4)
                        .frame(height: 96)
                        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
                        .accessibilityLabel(NotesPerso.titre)
                        .help("Une idée par ligne. Reprises dans le rapport.")
                }
            }

            if case let .erreur(message) = controleur.etat {
                Text(message).font(.callout).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button {
                    controleur.basculerEnregistrement()
                } label: {
                    Label(enCours ? "Terminer" : "Enregistrer", systemImage: enCours ? "stop.fill" : "record.circle")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(enCours ? .gray : .red)
                .disabled(controleur.etat == .finalisation)
                .help(reglages.raccourciEnregistrement.description)

                Button {
                    controleur.basculerPause()
                } label: {
                    Label(controleur.etat == .pause ? "Reprendre" : "Pause", systemImage: controleur.etat == .pause ? "play.fill" : "pause.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .disabled(!enCours)
                .help(reglages.raccourciPause.description)
            }
            .controlSize(.large)

            Text("\(reglages.raccourciEnregistrement.description) démarre ou termine · \(reglages.raccourciPause.description) pause ou reprise")
                .font(.caption).foregroundStyle(.secondary)

            Toggle("Capter aussi le son de l'ordinateur", isOn: $reglages.sonOrdinateur)
                .disabled(enCours)

            if traitement.noteEnCours != nil || traitement.enAttente > 0 {
                HStack(spacing: 8) {
                    if traitement.noteEnCours != nil { ProgressView().controlSize(.small) }
                    Text(libelleTraitement).font(.callout).foregroundStyle(.secondary)
                }
            }

            Divider()

            Button {
                FenetreBibliotheque.shared.ouvrir(note: traitement.derniereNoteFaite?.lastPathComponent)
            } label: {
                Label("Bibliothèque", systemImage: "books.vertical").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            Button("Importer un audio…") {
                BarreDesMenus.shared.fermer()
                Importeur.shared.choisirFichiers()
            }
            .buttonStyle(.link)
            HStack {
                Button("Réglages…") { FenetreReglages.shared.ouvrir() }
                Spacer()
                Button("Quitter") { NSApp.terminate(nil) }
            }
            .buttonStyle(.link)
        }
        .padding(16)
        .frame(width: 320)
    }

    private var libelleEtat: String {
        switch controleur.etat {
        case .repos: "Prêt"
        case .enregistrement: "● Enregistrement"
        case .pause: "En pause"
        case .finalisation: "Finalisation…"
        case .erreur: "Erreur"
        }
    }

    private var libelleTraitement: String {
        let n = traitement.enAttente
        let attente = n == 1 ? "1 note en attente" : "\(n) notes en attente"
        let etape: String? = switch traitement.etapeEnCours {
        case .transcription: "Transcription en cours…"
        case .synthese: "Rédaction de la note…"
        default: nil
        }
        guard let etape else { return attente }
        return n > 0 ? "\(etape) (\(attente))" : etape
    }

    private var couleurEtat: Color {
        switch controleur.etat {
        case .enregistrement: .red
        case .pause: .orange
        case .erreur: .yellow
        default: .secondary
        }
    }

    static func format(_ t: TimeInterval) -> String {
        let s = Int(t)
        return String(format: "%02d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
    }
}
