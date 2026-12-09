import NotesCore
import SwiftUI

private typealias Rubrique = ModeleBibliotheque.Rubrique
private typealias Cible = ModeleBibliotheque.Cible

// MARK: barre latérale

/// À ranger, Récentes, puis les clients et leurs projets, puis Interne. Les notes se déposent sur un projet.
struct BarreLaterale: View {
    @EnvironmentObject private var modele: ModeleBibliotheque
    /// Identifiants des clients repliés, séparés par des virgules.
    @AppStorage("bibliotheque.replies") private var replies = ""
    @State private var suppression: Cible?

    var body: some View {
        let arbre = modele.arbre
        List(selection: $modele.rubrique) {
            Label("À ranger", systemImage: "tray")
                .badge(arbre.aRanger.count)
                .tag(Rubrique.aRanger)
                .dropDestination(for: String.self) { ids, _ in deposer(ids, dans: nil) }
            Label("Récentes", systemImage: "clock")
                .tag(Rubrique.recentes)

            if !arbre.clients.isEmpty {
                Section("Clients") {
                    ForEach(arbre.clients, id: \.client.id) { b in
                        DisclosureGroup(isExpanded: deplie(b.client.id)) {
                            ForEach(b.projets, id: \.projet.id) { ligneProjet($0) }
                        } label: {
                            ligneClient(b.client)
                        }
                    }
                }
            }
            if !arbre.interne.isEmpty {
                Section(Organisation.nomInterne) {
                    ForEach(arbre.interne, id: \.projet.id) { ligneProjet($0) }
                }
            }
        }
        .searchable(text: $modele.requete, placement: .sidebar, prompt: "Chercher dans les notes")
        .safeAreaInset(edge: .bottom) {
            HStack {
                Menu {
                    Button("Nouveau client") { modele.nouveauClient() }
                    Button("Nouveau projet") { modele.nouveauProjet(client: modele.clientCourant) }
                } label: {
                    Label("Nouveau", systemImage: "plus")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help("Créer un client ou un projet")
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .confirmationDialog(titreSuppression, isPresented: Binding(get: { suppression != nil }, set: { if !$0 { suppression = nil } })) {
            Button("Supprimer", role: .destructive) { supprimer() }
        } message: {
            Text(messageSuppression)
        }
    }

    // MARK: lignes

    private func ligneClient(_ c: Client) -> some View {
        Group {
            if modele.renommage == .client(c.id) {
                ChampRenommage(nom: c.nom) { nom in modele.modifierOrganisation { try $0.renommerClient(c.id, en: nom) } }
            } else {
                Label(c.nom, systemImage: "person.crop.circle")
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture(count: 2).onEnded { modele.renommage = .client(c.id) })
        .contextMenu {
            Button("Nouveau projet") { modele.nouveauProjet(client: c.id) }
            Button("Renommer") { modele.renommage = .client(c.id) }
            Divider()
            Button("Supprimer le client…", role: .destructive) { suppression = .client(c.id) }
        }
    }

    private func ligneProjet(_ b: ArbreBibliotheque.BrancheProjet) -> some View {
        Group {
            if modele.renommage == .projet(b.projet.id) {
                ChampRenommage(nom: b.projet.nom) { nom in modele.modifierOrganisation { try $0.renommerProjet(b.projet.id, en: nom) } }
            } else {
                Label(b.projet.nom, systemImage: "folder")
            }
        }
        .badge(b.notes.count)
        .tag(Rubrique.projet(b.projet.id))
        .simultaneousGesture(TapGesture(count: 2).onEnded { modele.renommage = .projet(b.projet.id) })
        .dropDestination(for: String.self) { ids, _ in deposer(ids, dans: b.projet.id) }
        .contextMenu {
            Button("Renommer") { modele.renommage = .projet(b.projet.id) }
            Divider()
            Button("Supprimer le projet…", role: .destructive) { suppression = .projet(b.projet.id) }
        }
    }

    // MARK: actions

    private func deposer(_ ids: [String], dans projet: UUID?) -> Bool {
        for id in ids where modele.notes.contains(where: { $0.id == id }) { modele.ranger(id, dans: projet) }
        return !ids.isEmpty
    }

    private func deplie(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { !replies.split(separator: ",").contains(Substring(id.uuidString)) },
            set: { ouvert in
                var l = replies.split(separator: ",").map(String.init).filter { $0 != id.uuidString }
                if !ouvert { l.append(id.uuidString) }
                replies = l.joined(separator: ",")
            })
    }

    private var projetsSupprimes: [UUID] {
        switch suppression {
        case .client(let id): modele.organisation.projets.filter { $0.client == id }.map(\.id)
        case .projet(let id): [id]
        default: []
        }
    }

    private var titreSuppression: String {
        switch suppression {
        case .client(let id): "Supprimer le client « \(modele.organisation.client(id)?.nom ?? "") » et ses projets ?"
        case .projet(let id): "Supprimer le projet « \(modele.organisation.projet(id)?.nom ?? "") » ?"
        default: ""
        }
    }

    private var messageSuppression: String {
        let n = modele.nombreDeNotes(projets: projetsSupprimes)
        let notes = n == 0 ? "Aucune note n'y est rangée." : n == 1 ? "Sa note retournera dans « À ranger »." : "Ses \(n) notes retourneront dans « À ranger »."
        return notes + " Aucune note n'est supprimée."
    }

    private func supprimer() {
        switch suppression {
        case .client(let id): modele.modifierOrganisation { $0.supprimerClient(id) }
        case .projet(let id): modele.modifierOrganisation { $0.supprimerProjet(id) }
        default: break
        }
        suppression = nil
        modele.rafraichir()
    }
}

// MARK: colonne des notes

struct ColonneNotes: View {
    @EnvironmentObject private var modele: ModeleBibliotheque

    var body: some View {
        let liste = modele.notesAffichees
        // Identité de ligne liée au titre et à l'état : quand une note en traitement reçoit son titre, la liste
        // remesure la ligne (sinon elle restait coupée à une ligne de haut).
        // Pendant un renommage, la ligne garde son identité : sinon le passage d'état (transcription, synthèse, fait)
        // la recréait en pleine saisie et le texte tapé était perdu.
        let lignes = liste.map { LigneListe(note: $0, cle: modele.renommage == .note($0.id) ? $0.id : $0.cleLigne) }
        List(lignes, selection: $modele.selection) { ligne in
            let e = ligne.note
            LigneNote(note: e, chemin: modele.enRecherche ? modele.chemin(e) : nil)
                .tag(e.id)
                .draggable(e.id)
                .simultaneousGesture(TapGesture(count: 2).onEnded { modele.renommage = .note(e.id) })
                .contextMenu {
                    if let s = e.meta.suggestion, modele.organisation.projet(e.meta.projet) == nil {
                        Button("Ranger dans \(s.client) › \(s.projet)") { modele.accepterSuggestion(e.id) }
                        Divider()
                    }
                    Menu("Déplacer vers") { MenuProjets { modele.ranger(e.id, dans: $0) } }
                    Button("Renommer") { modele.renommage = .note(e.id) }
                }
        }
        .overlay {
            if liste.isEmpty { vide }
        }
        .toolbar {
            ToolbarItem {
                Button { Importeur.shared.choisirFichiers() } label: { Label("Importer un audio", systemImage: "square.and.arrow.down") }
                    .help("Importer un audio (mémo vocal, enregistrement d'appel…)")
            }
        }
    }

    @ViewBuilder private var vide: some View {
        if modele.enRecherche {
            ContentUnavailableView("Aucun résultat", systemImage: "magnifyingglass", description: Text("Essaie d'autres mots."))
        } else if modele.notes.isEmpty {
            ContentUnavailableView("Aucune note", systemImage: "waveform", description: Text("⌥⌘R pour enregistrer, ou importe un audio."))
        } else if modele.rubrique == .aRanger {
            ContentUnavailableView("Tout est rangé", systemImage: "checkmark.circle")
        } else {
            ContentUnavailableView("Aucune note dans ce projet", systemImage: "folder", description: Text("Glisse une note ici depuis « À ranger »."))
        }
    }
}

// MARK: éléments communs

/// Menu « Déplacer vers » : À ranger, puis un sous-menu par client, puis Interne.
struct MenuProjets: View {
    let choisir: (UUID?) -> Void
    @EnvironmentObject private var modele: ModeleBibliotheque

    var body: some View {
        let arbre = modele.arbre
        Button("À ranger") { choisir(nil) }
        Divider()
        ForEach(arbre.clients, id: \.client.id) { b in
            Menu(b.client.nom) {
                ForEach(b.projets, id: \.projet.id) { p in Button(p.projet.nom) { choisir(p.projet.id) } }
                Divider()
                Button("Nouveau projet…") { modele.nouveauProjet(client: b.client.id) }
            }
        }
        if !arbre.interne.isEmpty {
            Menu(Organisation.nomInterne) {
                ForEach(arbre.interne, id: \.projet.id) { p in Button(p.projet.nom) { choisir(p.projet.id) } }
            }
        }
    }
}

/// Champ de renommage sur place : Entrée ou clic ailleurs valide, Échap annule.
struct ChampRenommage: View {
    let nom: String
    let valider: (String) -> Void
    @EnvironmentObject private var modele: ModeleBibliotheque
    @State private var texte = ""
    @State private var fini = false
    @FocusState private var actif: Bool

    var body: some View {
        TextField("Nom", text: $texte)
            .textFieldStyle(.roundedBorder)
            .focused($actif)
            .onAppear {
                texte = nom
                actif = true
            }
            .onSubmit { terminer(garder: true) }
            .onExitCommand { terminer(garder: false) }
            .onChange(of: actif) { _, a in if !a { terminer(garder: true) } }
    }

    private func terminer(garder: Bool) {
        guard !fini else { return }
        fini = true
        modele.renommage = nil
        let t = texte.trimmingCharacters(in: .whitespacesAndNewlines)
        if garder, !t.isEmpty, t != nom { valider(t) }
    }
}

/// Au-dessus d'une note pas encore rangée : la proposition de Claude, à valider d'un clic.
struct BandeauSuggestion: View {
    let note: ElementNote
    let suggestion: SuggestionRangement
    @EnvironmentObject private var modele: ModeleBibliotheque

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "tray.and.arrow.down").foregroundStyle(.tint)
            Text("Ranger dans **\(suggestion.client) › \(suggestion.projet)** ?").lineLimit(1)
            Spacer()
            Menu("Choisir…") { MenuProjets { modele.ranger(note.id, dans: $0) } }
                .fixedSize()
            Button("Ranger") { modele.accepterSuggestion(note.id) }
                .buttonStyle(.borderedProminent)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 9)
        .background(.bar)
        .overlay(alignment: .bottom) { Divider() }
    }
}

private struct LigneListe: Identifiable {
    let note: ElementNote
    let cle: String
    var id: String { cle }
}

private extension ElementNote {
    var cleLigne: String { "\(id)|\(titreAffiche)|\(meta.etat.rawValue)" }
}
