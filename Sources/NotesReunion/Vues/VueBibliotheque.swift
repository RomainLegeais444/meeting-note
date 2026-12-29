import AppKit
import NotesCore
import SwiftUI
import UniformTypeIdentifiers
import WebKit

// MARK: modèle

/// Liste des notes, rafraîchie toutes les 2 s tant que la fenêtre est ouverte, et index de recherche plein texte.
@MainActor
final class ModeleBibliotheque: ObservableObject {
    static let shared = ModeleBibliotheque()

    /// Ce que montre la colonne du milieu.
    enum Rubrique: Hashable { case aRanger, recentes, projet(UUID) }
    /// Ce qui est en train d'être renommé sur place.
    enum Cible: Hashable { case client(UUID), projet(UUID), note(String) }

    @Published private(set) var notes: [ElementNote] = []
    @Published private(set) var organisation = Organisation.vide
    @Published var requete = ""
    @Published var selection: String?
    @Published var rubrique: Rubrique? {
        didSet { if rubrique != oldValue { selection = notesAffichees.first?.id } }
    }
    @Published var renommage: Cible?

    private var index: [String: (date: Date, texte: String)] = [:]
    private var minuterie: Timer?

    var notesFiltrees: [ElementNote] {
        let r = requete.trimmingCharacters(in: .whitespaces)
        guard !r.isEmpty else { return notes }
        return notes.filter { Catalogue.correspond(texteNormalise: texte($0), requete: r) }
    }

    var arbre: ArbreBibliotheque { ArbreBibliotheque.construire(notes: notes, organisation: organisation) }

    var enRecherche: Bool { !requete.trimmingCharacters(in: .whitespaces).isEmpty }

    /// Colonne du milieu : les résultats de recherche (toutes rubriques), sinon les notes de la rubrique choisie.
    var notesAffichees: [ElementNote] {
        if enRecherche { return notesFiltrees }
        switch rubrique ?? .recentes {
        case .recentes: return notes
        case .aRanger: return arbre.aRanger
        case .projet(let id): return notes.filter { $0.meta.projet == id }
        }
    }

    var noteChoisie: ElementNote? { notes.first { $0.id == selection } }

    /// « Client › Projet », ou « À ranger » pour une note sans projet connu.
    func chemin(_ e: ElementNote) -> String { organisation.chemin(e.meta.projet) ?? "À ranger" }

    func demarrer() {
        rafraichir()
        minuterie?.invalidate()
        minuterie = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            Task { @MainActor in ModeleBibliotheque.shared.rafraichir() }
        }
    }

    func arreter() {
        minuterie?.invalidate()
        minuterie = nil
    }

    func rafraichir() {
        let l = Catalogue.lister()
        if l != notes { notes = l }
        let o = Organisation.charger()
        if o != organisation { organisation = o }
        if case .projet(let id) = rubrique, organisation.projet(id) == nil { rubrique = nil }
        if rubrique == nil { rubrique = arbre.aRanger.isEmpty ? .recentes : .aRanger }
        if selection == nil || !notesAffichees.contains(where: { $0.id == selection }) { selection = notesAffichees.first?.id }
    }

    /// Ouvre la rubrique qui contient la note, puis la sélectionne (commande notes-reunion://bibliotheque?note=…).
    func montrer(_ id: String) {
        rafraichir()
        if let e = notes.first(where: { $0.id == id }) {
            requete = ""
            rubrique = organisation.projet(e.meta.projet).map { .projet($0.id) } ?? .aRanger
        }
        selection = id
    }

    // MARK: rangement

    /// Modifie `organisation.json` (relu sur le disque) ; une erreur de nom s'affiche en alerte.
    @discardableResult
    func modifierOrganisation<T>(_ changement: (inout Organisation) throws -> T) -> T? {
        var o = Organisation.charger()
        do {
            let r = try changement(&o)
            try o.enregistrer()
            organisation = o
            return r
        } catch {
            // Hors de la mise à jour en cours de SwiftUI (renommage validé par la perte du focus, par exemple).
            DispatchQueue.main.async { NSAlert(error: error).runModal() }
            return nil
        }
    }

    private func modifierNote(_ id: String, _ changement: (inout MetaNote) -> Void) {
        do {
            try DossierNote.ouvrir(DossierNote.racineParDefaut.appendingPathComponent(id)).modifier(changement)
        } catch {
            journal("ERREUR rangement \(id) : \(error.localizedDescription)")
        }
        rafraichir()
    }

    func ranger(_ id: String, dans projet: UUID?) {
        modifierNote(id) {
            $0.projet = projet
            if projet != nil { $0.suggestion = nil }
        }
        journal("note \(id) rangée dans \(organisation.chemin(projet) ?? "À ranger")")
    }

    func accepterSuggestion(_ id: String) {
        guard let s = notes.first(where: { $0.id == id })?.meta.suggestion,
              let projet = modifierOrganisation({ try $0.appliquer(s) }) else { return }
        ranger(id, dans: projet)
    }

    /// Nouveau titre gardé même si Claude rédige la note à nouveau ; la page est refaite sans Claude.
    func renommerNote(_ id: String, en titre: String) {
        let t = titre.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        let url = DossierNote.racineParDefaut.appendingPathComponent(id)
        guard let n = try? DossierNote.ouvrir(url).modifier({ $0.titre = t; $0.titreManuel = true }) else { return }
        if n.meta.etat == .fait, let md = try? String(contentsOf: url.appendingPathComponent(DossierNote.synthese), encoding: .utf8),
           let web = Bundle.main.resourceURL?.appendingPathComponent("web"),
           let html = try? RenduNote.html(meta: n.meta, markdown: md, dossierWeb: web) {
            try? html.write(to: url.appendingPathComponent(DossierNote.pageHTML), atomically: true, encoding: .utf8)
        }
        rafraichir()
    }

    /// Crée un client au nom libre (« Nouveau client », « Nouveau client 2 »…) et ouvre son renommage.
    func nouveauClient() {
        guard let c = modifierOrganisation({ o in try o.ajouterClient(Self.nomLibre("Nouveau client") { o.clientNomme($0) != nil }) }) else { return }
        renommage = .client(c.id)
    }

    func nouveauProjet(client: UUID?) {
        guard let p = modifierOrganisation({ o in try o.ajouterProjet(Self.nomLibre("Nouveau projet") { o.projetNomme($0, client: client) != nil }, client: client) })
        else { return }
        rubrique = .projet(p.id)
        renommage = .projet(p.id)
    }

    /// Client du projet affiché, pour créer un projet « à côté ».
    var clientCourant: UUID? {
        if case .projet(let id) = rubrique { return organisation.projet(id)?.client }
        return nil
    }

    func nombreDeNotes(projets: [UUID]) -> Int { notes.filter { $0.meta.projet.map(projets.contains) == true }.count }

    static func nomLibre(_ base: String, existe: (String) -> Bool) -> String {
        if !existe(base) { return base }
        var i = 2
        while existe("\(base) \(i)") { i += 1 }
        return "\(base) \(i)"
    }

    private func texte(_ e: ElementNote) -> String {
        let date = (try? e.url.appendingPathComponent("meta.json").resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        if let i = index[e.id], i.date == date { return i.texte }
        let t = Catalogue.normaliser(Catalogue.texteCherchable(e))
        index[e.id] = (date, t)
        return t
    }

    func mettreALaCorbeille(_ e: ElementNote) {
        do {
            try FileManager.default.trashItem(at: e.url, resultingItemURL: nil)
            ServiceTraitement.shared.retirer(e.id)
            journal("note mise à la corbeille : \(e.id)")
        } catch {
            journal("ERREUR corbeille \(e.id) : \(error.localizedDescription)")
            NSAlert(error: error).runModal()
        }
        rafraichir()
    }
}

// MARK: fenêtre

/// La fenêtre principale. Ouverte, l'appli apparaît dans le Dock et ⌘-Tab ; fermée, elle redevient discrète.
@MainActor
final class FenetreBibliotheque: NSObject, NSWindowDelegate {
    static let shared = FenetreBibliotheque()
    private var fenetre: NSWindow?

    func ouvrir(note: String? = nil) {
        BarreDesMenus.shared.fermer()
        if fenetre == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1120, height: 740),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.contentViewController = NSHostingController(rootView: VueBibliotheque()
                .environmentObject(ModeleBibliotheque.shared)
                .environmentObject(ServiceTraitement.shared))
            w.title = "Bibliothèque"
            w.minSize = NSSize(width: 1000, height: 560)
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.setFrameAutosaveName("Bibliotheque")
            if !w.setFrameUsingName("Bibliotheque") || w.frame.width < 1000 { w.setContentSize(NSSize(width: 1240, height: 760)); w.center() }
            fenetre = w
        }
        ModeleBibliotheque.shared.demarrer()
        if let note { ModeleBibliotheque.shared.montrer(note) }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        fenetre?.makeKeyAndOrderFront(nil)
    }

    var window: NSWindow? { fenetre }

    func windowWillClose(_ notification: Notification) {
        ModeleBibliotheque.shared.arreter()
        NSApp.setActivationPolicy(.accessory)
    }
}

// MARK: vues

struct VueBibliotheque: View {
    @EnvironmentObject private var modele: ModeleBibliotheque

    var body: some View {
        NavigationSplitView {
            BarreLaterale()
                .navigationSplitViewColumnWidth(min: 200, ideal: 230, max: 300)
        } content: {
            ColonneNotes()
                .navigationSplitViewColumnWidth(min: 260, ideal: 300, max: 400)
        } detail: {
            if let e = modele.noteChoisie {
                // Une seule page web pour toutes les notes : changer de note recharge l'adresse. Une page neuve par note,
                // créée pendant que la liste du milieu change, n'était jamais attachée à la fenêtre (page vide).
                DetailNote(note: e)
            } else {
                ContentUnavailableView("Choisis une note", systemImage: "doc.text")
            }
        }
    }
}

/// Une ligne de la liste. Le client et le projet n'y figurent jamais (choix de Romain, 29/12/2026).
struct LigneNote: View {
    let note: ElementNote
    @EnvironmentObject private var modele: ModeleBibliotheque

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if modele.renommage == .note(note.id) {
                ChampRenommage(nom: note.titreAffiche) { modele.renommerNote(note.id, en: $0) }
            } else {
                Text(note.titreAffiche).font(.body.weight(.medium)).lineLimit(2)
            }
            HStack(spacing: 6) {
                Text(note.meta.debut.formatted(.dateTime.day().month(.abbreviated).year().hour().minute()))
                Text("·")
                Text(RenduNote.dureeLisible(note.meta.duree))
                if note.meta.source == .appel { Image(systemName: "phone.fill") }
                if note.meta.source == .importe { Image(systemName: "square.and.arrow.down") }
                Spacer()
                PastilleEtat(etat: note.meta.etat)
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        .padding(.vertical, 3)
    }
}

struct PastilleEtat: View {
    let etat: EtatNote

    var body: some View {
        switch etat {
        case .fait: EmptyView()
        case .echec: Label("Échec", systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red).labelStyle(.titleAndIcon)
        case .enregistrement: Label("En cours", systemImage: "record.circle").foregroundStyle(.red)
        default: Label("En traitement", systemImage: "hourglass").foregroundStyle(.orange)
        }
    }
}

struct DetailNote: View {
    let note: ElementNote
    @EnvironmentObject private var traitement: ServiceTraitement
    @EnvironmentObject private var modele: ModeleBibliotheque
    @StateObject private var web = PageNote()
    @State private var confirmerCorbeille = false

    private var pagePrete: Bool { FileManager.default.fileExists(atPath: note.page.path) }
    private var occupee: Bool { note.meta.etat == .enregistrement || traitement.noteEnCours == note.id }
    private var synthesePresente: Bool { FileManager.default.fileExists(atPath: note.url.appendingPathComponent(DossierNote.synthese).path) }

    /// Enregistre la synthèse en Markdown (fichier tel quel) ou en texte brut, à l'endroit choisi.
    private func exporterSynthese(texte: Bool) {
        guard let fenetre = NSApp.keyWindow ?? NSApp.mainWindow,
              let md = try? String(contentsOf: note.url.appendingPathComponent(DossierNote.synthese), encoding: .utf8) else { return }
        let panneau = NSSavePanel()
        panneau.allowedContentTypes = [texte ? .plainText : (UTType(filenameExtension: "md") ?? .plainText)]
        let propre = note.titreAffiche.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: " -")
        panneau.nameFieldStringValue = propre + (texte ? ".txt" : ".md")
        panneau.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        panneau.beginSheetModal(for: fenetre) { reponse in
            guard reponse == .OK, let url = panneau.url else { return }
            do {
                try (texte ? RenduNote.texte(markdown: md) : md).write(to: url, atomically: true, encoding: .utf8)
                NSWorkspace.shared.activateFileViewerSelecting([url])
            } catch {
                NSSound.beep()
            }
        }
    }

    var body: some View {
        Group {
            if pagePrete {
                VueWeb(page: web, url: note.page, version: note.meta)
            } else {
                EtatSansPage(note: note)
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if let s = note.meta.suggestion, modele.organisation.projet(note.meta.projet) == nil {
                BandeauSuggestion(note: note, suggestion: s)
            }
        }
        .navigationTitle(note.titreAffiche)
        .navigationSubtitle(modele.chemin(note))
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Menu {
                    MenuProjets { modele.ranger(note.id, dans: $0) }
                } label: { Label(modele.chemin(note), systemImage: "folder") }
                    .help("Ranger la note dans un projet")
            }
            ToolbarItemGroup {
                if pagePrete {
                    Button { web.presenter() } label: { Label("Présenter", systemImage: "play.rectangle") }
                        .help("Présenter en slides : ← →, Échap pour sortir")
                    Menu {
                        Button("Note (PDF A4)") { web.exporterPDF(titre: note.titreAffiche, slides: false) }
                        Button("Slides (PDF paysage)") { web.exporterPDF(titre: note.titreAffiche, slides: true) }
                    } label: { Label("Exporter en PDF", systemImage: "arrow.down.doc") }
                        .help("Exporter en PDF")
                }
                if synthesePresente {
                    Menu {
                        Button("Markdown (.md)") { exporterSynthese(texte: false) }
                        Button("Texte (.txt)") { exporterSynthese(texte: true) }
                    } label: { Label("Exporter en texte", systemImage: "doc.plaintext") }
                        .help("Exporter la synthèse en Markdown ou en texte brut")
                }
                Button { traitement.relancerNote(note.id) } label: { Label("Rédiger à nouveau", systemImage: "arrow.clockwise") }
                    .disabled(occupee)
                    .help("Refaire la synthèse (la transcription n'est pas refaite)")
                Button { NSWorkspace.shared.activateFileViewerSelecting([note.url]) } label: { Label("Afficher dans le Finder", systemImage: "folder") }
                Button(role: .destructive) { confirmerCorbeille = true } label: { Label("Mettre à la corbeille", systemImage: "trash") }
                    .disabled(occupee)
            }
        }
        .confirmationDialog("Mettre « \(note.titreAffiche) » à la corbeille ?", isPresented: $confirmerCorbeille) {
            Button("Mettre à la corbeille", role: .destructive) { ModeleBibliotheque.shared.mettreALaCorbeille(note) }
        } message: {
            Text("L'audio et la note vont dans la corbeille du Mac : tu peux encore les récupérer.")
        }
    }
}

struct EtatSansPage: View {
    let note: ElementNote
    @EnvironmentObject private var traitement: ServiceTraitement

    var body: some View {
        VStack(spacing: 14) {
            switch note.meta.etat {
            case .echec:
                Image(systemName: "exclamationmark.triangle").font(.system(size: 40)).foregroundStyle(.red)
                Text("Note non rédigée").font(.title2.weight(.semibold))
                Text(note.meta.erreur ?? "Raison inconnue.").multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 460)
                Button("Relancer") { traitement.relancerNote(note.id) }.buttonStyle(.borderedProminent).controlSize(.large)
            case .enregistrement:
                Image(systemName: "record.circle").font(.system(size: 40)).foregroundStyle(.red)
                Text("Enregistrement en cours").font(.title2.weight(.semibold))
            default:
                ProgressView().controlSize(.large)
                Text(libelle).font(.title2.weight(.semibold))
                if let e = note.meta.erreur { Text(e).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 460) }
                Text("Durée : \(RenduNote.dureeLisible(note.meta.duree)). Compte environ 1 min de traitement pour 4 min d'audio.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var libelle: String {
        guard traitement.noteEnCours == note.id else { return "En attente de traitement" }
        return traitement.etapeEnCours == .synthese ? "Rédaction par Claude…" : "Transcription en cours…"
    }
}

// MARK: page web

/// La page de la note (WKWebView), avec la présentation et l'export PDF.
@MainActor
final class PageNote: NSObject, ObservableObject, WKScriptMessageHandler {
    /// La page affichée dans la bibliothèque (commande notes-reunion://exporter).
    static weak var courante: PageNote?
    let vue: WKWebView

    override init() {
        let config = WKWebViewConfiguration()
        let controleur = WKUserContentController()
        config.userContentController = controleur
        // Dans l'appli, « Présenter » est dans la barre d'outils : le bouton de la page est masqué.
        controleur.addUserScript(WKUserScript(source: "var s=document.createElement('style');s.textContent='#presenter{display:none}';document.head.appendChild(s);",
                                              injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        vue = WKWebView(frame: .zero, configuration: config)
        super.init()
        controleur.add(RelaisMessages(self), name: "presentation")
        vue.setValue(false, forKey: "drawsBackground")
    }

    func presenter() {
        guard let w = vue.window else { return }
        vue.evaluateJavaScript("presenter()")
        if !w.styleMask.contains(.fullScreen) { w.toggleFullScreen(nil) }
        w.makeFirstResponder(vue)
    }

    /// La page signale la fin de la présentation (Échap) : on sort du plein écran.
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        if let w = vue.window, w.styleMask.contains(.fullScreen) { w.toggleFullScreen(nil) }
    }

    func exporterPDF(titre: String, slides: Bool) {
        guard let fenetre = vue.window else { return }
        let panneau = NSSavePanel()
        panneau.allowedContentTypes = [.pdf]
        let propre = titre.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: " -")
        panneau.nameFieldStringValue = propre + (slides ? " (slides)" : "") + ".pdf"
        panneau.directoryURL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        panneau.beginSheetModal(for: fenetre) { reponse in
            guard reponse == .OK, let url = panneau.url else { return }
            Task { @MainActor in await self.imprimer(vers: url, slides: slides, fenetre: fenetre) }
        }
    }

    /// Export sans panneau (Raccourcis, tests) : la note doit être affichée dans la bibliothèque.
    func exporterSansPanneau(vers url: URL, slides: Bool) async {
        guard let fenetre = vue.window else { journal("ERREUR export : bibliothèque fermée"); return }
        await imprimer(vers: url, slides: slides, fenetre: fenetre, montrer: false)
    }

    private func imprimer(vers url: URL, slides: Bool, fenetre: NSWindow, montrer: Bool = true) async {
        // Le PDF est toujours en thème clair : on redessine la page (schémas, graphiques) en clair le temps de l'export.
        let apparence = vue.appearance
        vue.appearance = NSAppearance(named: .aqua)
        // Marqueur remis à faux : seul le nouveau chargement, une fois les schémas dessinés, le repasse à vrai.
        _ = try? await vue.evaluateJavaScript("window.notePrete = false")
        vue.reload()
        for _ in 0..<100 {
            try? await Task.sleep(for: .milliseconds(100))
            if (try? await vue.evaluateJavaScript("window.notePrete === true")) as? Bool == true { break }
        }
        defer {
            vue.appearance = apparence
            vue.reload()
        }
        if slides { _ = try? await vue.evaluateJavaScript("document.body.classList.add('slides','impression')") }
        let info = (NSPrintInfo.shared.copy() as! NSPrintInfo)
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        info.paperSize = slides ? NSSize(width: 842, height: 595) : NSSize(width: 595, height: 842)
        info.orientation = slides ? .landscape : .portrait
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = false
        for m in [\NSPrintInfo.topMargin, \.bottomMargin, \.leftMargin, \.rightMargin] { info[keyPath: m] = slides ? 18 : 36 }
        let op = vue.printOperation(with: info)
        op.showsPrintPanel = false
        op.showsProgressPanel = true
        op.view?.frame = vue.bounds
        await withCheckedContinuation { (c: CheckedContinuation<Void, Never>) in
            let fin = FinImpression { c.resume() }
            op.runModal(for: fenetre, delegate: fin, didRun: #selector(FinImpression.fini(_:succes:contexte:)), contextInfo: nil)
        }
        if slides { _ = try? await vue.evaluateJavaScript("document.body.classList.remove('slides','impression')") }
        journal("PDF exporté : \(url.lastPathComponent)")
        if montrer { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }
}

/// Le contrôleur de contenu retient son destinataire : ce relais faible évite de garder la page en vie.
private final class RelaisMessages: NSObject, WKScriptMessageHandler {
    weak var cible: PageNote?
    init(_ c: PageNote) { cible = c }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated { cible?.userContentController(c, didReceive: message) }
    }
}

/// Reçoit la fin d'une impression lancée par `runModal` (API Objective-C à sélecteur).
private final class FinImpression: NSObject {
    private var suite: (() -> Void)?
    private var moiMeme: FinImpression?

    init(_ suite: @escaping () -> Void) {
        self.suite = suite
        super.init()
        moiMeme = self // gardé en vie jusqu'à la fin de l'impression
    }

    @objc func fini(_ op: NSPrintOperation, succes: Bool, contexte: UnsafeMutableRawPointer?) {
        suite?()
        suite = nil
        moiMeme = nil
    }
}

struct VueWeb: NSViewRepresentable {
    @ObservedObject var page: PageNote
    let url: URL
    /// Change quand la note est rédigée à nouveau : la page est rechargée.
    let version: MetaNote

    func makeNSView(context: Context) -> WKWebView {
        page.vue.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        PageNote.courante = page
        context.coordinator.charge = (url, version)
        return page.vue
    }

    func updateNSView(_ v: WKWebView, context: Context) {
        guard context.coordinator.charge?.url != url || context.coordinator.charge?.version != version else { return }
        context.coordinator.charge = (url, version)
        v.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
    }

    func makeCoordinator() -> Coordinateur { Coordinateur() }
    final class Coordinateur { var charge: (url: URL, version: MetaNote)? }
}
