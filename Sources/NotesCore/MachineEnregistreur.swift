import Foundation

/// États visibles de l'enregistreur (icône de la barre des menus).
public enum EtatEnregistreur: Equatable, Sendable {
    case repos
    case enregistrement
    case pause
    case finalisation
    case erreur(String)
}

/// Ce que l'appli doit faire après un appui sur un raccourci.
public enum Commande: Equatable, Sendable {
    case demarrer, suspendre, reprendre, terminer
}

/// Machine à états des raccourcis ⌥⌘R (démarrer ou terminer) et ⌥⌘P (pause ou reprise).
/// Toute transition impossible rend `[]` : un double appui ne crée jamais un second fichier.
public struct MachineEnregistreur: Sendable {
    public private(set) var etat: EtatEnregistreur = .repos

    public init() {}

    public mutating func basculerEnregistrement() -> [Commande] {
        switch etat {
        case .repos, .erreur:
            etat = .enregistrement
            return [.demarrer]
        case .enregistrement, .pause:
            etat = .finalisation
            return [.terminer]
        case .finalisation:
            return []
        }
    }

    public mutating func basculerPause() -> [Commande] {
        switch etat {
        case .enregistrement:
            etat = .pause
            return [.suspendre]
        case .pause:
            etat = .enregistrement
            return [.reprendre]
        case .repos, .finalisation, .erreur:
            return []
        }
    }

    public mutating func finalisationTerminee() {
        if etat == .finalisation { etat = .repos }
    }

    public mutating func echec(_ message: String) {
        etat = .erreur(message)
    }
}

/// Durée enregistrée, pauses exclues.
public struct Chrono: Sendable {
    private var cumul: TimeInterval = 0
    private var debutSegment: Date?

    public init() {}

    public mutating func demarrer(_ t: Date) {
        cumul = 0
        debutSegment = t
    }

    public mutating func suspendre(_ t: Date) {
        if let d = debutSegment {
            cumul += t.timeIntervalSince(d)
            debutSegment = nil
        }
    }

    public mutating func reprendre(_ t: Date) {
        if debutSegment == nil { debutSegment = t }
    }

    public func duree(_ t: Date) -> TimeInterval {
        cumul + (debutSegment.map { t.timeIntervalSince($0) } ?? 0)
    }
}
