import Foundation

public struct ConfigTraitement: Sendable {
    /// Moteur principal d'abord, secours ensuite.
    public var transcripteurs: [any Transcripteur]
    public var redacteur: any Redacteur
    /// `modele-synthese.md` (la note finale) et `modele-morceau.md` (notes d'une partie d'une longue réunion).
    public var consigne: URL
    public var consigneMorceau: URL
    public var dossierWeb: URL
    public var maxMots: Int
    /// Clients et projets à jour, donnés à Claude pour qu'il propose un rangement.
    public var organisation: @Sendable () -> Organisation
    public var journal: @Sendable (String) -> Void

    public init(transcripteurs: [any Transcripteur], redacteur: any Redacteur, consigne: URL, consigneMorceau: URL,
                dossierWeb: URL, maxMots: Int = Decoupage.maxMotsParDefaut, organisation: @escaping @Sendable () -> Organisation = { .vide },
                journal: @escaping @Sendable (String) -> Void = { _ in }) {
        self.transcripteurs = transcripteurs
        self.redacteur = redacteur
        self.consigne = consigne
        self.consigneMorceau = consigneMorceau
        self.dossierWeb = dossierWeb
        self.maxMots = maxMots
        self.organisation = organisation
        self.journal = journal
    }
}

/// Traite une note : transcription (gardée sur disque dès qu'elle existe), synthèse par Claude ou Codex, page HTML.
/// Chaque résultat intermédiaire est écrit : un nouvel essai reprend là où l'échec a eu lieu.
public enum ChaineTraitement {
    /// Un échec qui ne se réglera pas seul (pas de parole, rédacteur absent ou déconnecté) : pas de nouvel essai automatique.
    public static func estReessayable(_ e: Error) -> Bool {
        switch e {
        case ErreurTranscription.aucuneParole: false
        default: !RedacteurAuChoix.indisponible(e)
        }
    }

    public static func traiter(_ note: DossierNote, config: ConfigTraitement,
                               surEtape: @Sendable (EtapeTraitement) -> Void = { _ in }) async throws -> DossierNote {
        var n = try note.modifier { $0.etat = .transcription }
        surEtape(.transcription)
        let t = try await transcription(n, config: config)

        n = try n.modifier { $0.etat = .synthese }
        surEtape(.synthese)
        let (redige, suggestion) = Rangement.extraire(try await synthese(n, transcription: t, config: config))
        let markdown = NotesPerso.inserer(NotesPerso.lire(n.url), dans: RenduNote.tiretsDuFil(redige))
        try markdown.write(to: n.url.appendingPathComponent(DossierNote.synthese), atomically: true, encoding: .utf8)

        // Fiche relue juste avant d'écrire : un rangement ou un titre posé pendant la synthèse est gardé.
        n = try n.modifier {
            if $0.titreManuel != true { $0.titre = RenduNote.separerTitre(markdown).titre }
            $0.suggestion = $0.projet == nil ? suggestion : nil
        }
        let html = try RenduNote.html(meta: n.meta, markdown: markdown, dossierWeb: config.dossierWeb)
        try html.write(to: n.url.appendingPathComponent(DossierNote.pageHTML), atomically: true, encoding: .utf8)
        return try n.modifier {
            $0.etat = .fait
            $0.erreur = nil
        }
    }

    // MARK: transcription

    public static func transcription(_ n: DossierNote, config: ConfigTraitement) async throws -> Transcription {
        let fichier = n.url.appendingPathComponent(DossierNote.transcriptionJSON)
        if let d = try? Data(contentsOf: fichier), let t = try? DossierNote.decodeur.decode(Transcription.self, from: d) {
            config.journal("\(n.url.lastPathComponent) : transcription déjà faite, reprise à la synthèse")
            return t
        }
        let fm = FileManager.default
        let micro = n.url.appendingPathComponent(DossierNote.pisteMicro)
        let systeme = n.url.appendingPathComponent(DossierNote.pisteSysteme)
        // Mélange d'un enregistrement (audio.m4a) ou fichier importé (audio.mp3, audio.wav…).
        let mix = ((try? fm.contentsOfDirectory(at: n.url, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.deletingPathExtension().lastPathComponent == "audio" && ImportAudio.estAudio($0) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }.first ?? n.url.appendingPathComponent(DossierNote.audio)
        let debut = Date()
        var segments: [Segment]
        var moteur: String
        if fm.fileExists(atPath: micro.path) {
            // Deux pistes transcrites à part : « Moi » (micro) et « Interlocuteur » (son de l'ordinateur).
            (segments, moteur) = try await transcrireAvecSecours(micro, config: config)
            if fm.fileExists(atPath: systeme.path) {
                let (autres, _) = try await transcrireAvecSecours(systeme, config: config)
                segments = Transcription.fusionner(micro: segments, systeme: autres)
            } else {
                segments = segments.map { var s = $0; s.locuteur = .moi; return s }
            }
        } else if fm.fileExists(atPath: mix.path) {
            (segments, moteur) = try await transcrireAvecSecours(mix, config: config)
        } else {
            throw ErreurTranscription.echec("aucun fichier audio dans la note")
        }
        guard !segments.isEmpty else { throw ErreurTranscription.aucuneParole }
        let t = Transcription(moteur: moteur, segments: segments)
        try DossierNote.encodeur.encode(t).write(to: fichier, options: .atomic)
        try t.texte.write(to: n.url.appendingPathComponent(DossierNote.transcriptionTexte), atomically: true, encoding: .utf8)
        config.journal("\(n.url.lastPathComponent) : transcription faite en \(Int(Date().timeIntervalSince(debut))) s (\(t.mots) mots, \(moteur))")
        return t
    }

    static func transcrireAvecSecours(_ audio: URL, config: ConfigTraitement) async throws -> ([Segment], String) {
        var derniere: Error = ErreurTranscription.moteurIntrouvable("aucun moteur configuré")
        for t in config.transcripteurs {
            do {
                return (try await t.transcrire(audio), t.nom)
            } catch {
                if Task.isCancelled { throw error }
                config.journal("ERREUR \(t.nom) sur \(audio.lastPathComponent) : \(error.localizedDescription)")
                derniere = error
            }
        }
        throw derniere
    }

    // MARK: synthèse

    public static func entete(_ m: MetaNote) -> String {
        var source = switch m.source {
        case .enregistrement: "enregistrement au micro"
        case .appel: "appel"
        case .importe: "fichier importé"
        }
        if m.source == .importe, let nom = m.appli { source += " « \(nom) »"; return entete(source: source, m) }
        if let a = m.appli { source += " (\(a))" }
        return entete(source: source, m)
    }

    static func entete(source: String, _ m: MetaNote, nom: String = NSFullUserName()) -> String {
        """
        Réunion du \(RenduNote.dateLongue(m.debut)), durée \(RenduNote.dureeLisible(m.duree)), source : \(source).
        Locuteurs : « Moi » = la personne qui enregistre\(nom.isEmpty ? "" : " (nom du compte Mac : \(nom))") ; « Interlocuteur » = les voix venues de l'ordinateur (appel, visio). Sans étiquette : locuteur inconnu.
        """
    }

    public static func synthese(_ n: DossierNote, transcription t: Transcription, config: ConfigTraitement) async throws -> String {
        let morceaux = Decoupage.morceaux(t.segments, maxMots: config.maxMots)
        let tete = entete(n.meta)
        // Proposition de rangement demandée seulement pour une note pas encore rangée, et dans l'appel final.
        let rangee = ((try? DossierNote.ouvrir(n.url).meta) ?? n.meta).projet != nil
        let fin = NotesPerso.consigne(NotesPerso.lire(n.url)) + (rangee ? "" : "\n\n" + Rangement.consigne(config.organisation()))
        if morceaux.count <= 1 {
            return try await config.redacteur.rediger(consigne: config.consigne, texte: "\(tete)\n\nTranscription :\n\(t.texte)\(fin)")
        }
        // Réunion trop longue : notes par partie (gardées sur disque pour les nouveaux essais), puis note finale.
        let dossier = n.url.appendingPathComponent("parties", isDirectory: true)
        try FileManager.default.createDirectory(at: dossier, withIntermediateDirectories: true)
        var notes: [String] = []
        for (i, m) in morceaux.enumerated() {
            let f = dossier.appendingPathComponent("partie-\(i + 1).md")
            if let deja = try? String(contentsOf: f, encoding: .utf8), !deja.isEmpty {
                notes.append(deja)
                continue
            }
            let de = Transcription.horodatage(m.first?.debut ?? 0), a = Transcription.horodatage(m.last?.fin ?? 0)
            config.journal("\(n.url.lastPathComponent) : partie \(i + 1)/\(morceaux.count) envoyée au rédacteur")
            let r = try await config.redacteur.rediger(
                consigne: config.consigneMorceau,
                texte: "\(tete)\n\nPartie \(i + 1) sur \(morceaux.count) (de \(de) à \(a)).\n\nTranscription de cette partie :\n\(Transcription.texte(m))")
            try r.write(to: f, atomically: true, encoding: .utf8)
            notes.append(r)
        }
        let parties = notes.enumerated().map { "## Notes de la partie \($0.offset + 1) sur \(notes.count)\n\n\($0.element)" }.joined(separator: "\n\n")
        return try await config.redacteur.rediger(
            consigne: config.consigne,
            texte: "\(tete)\n\nCette réunion était trop longue pour être lue d'un bloc : voici les notes détaillées de ses \(notes.count) parties, dans l'ordre. Rédige la note complète de toute la réunion à partir de ces notes.\n\n\(parties)\(fin)")
    }
}
