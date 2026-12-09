import Foundation

/// Découpe une longue transcription en morceaux que Claude peut traiter un par un.
public enum Decoupage {
    public static let maxMotsParDefaut = 12_000

    /// Morceaux d'au plus `maxMots` mots, coupés entre deux passages (jamais au milieu d'une phrase).
    /// Un passage seul plus long que la limite forme son propre morceau.
    public static func morceaux(_ segments: [Segment], maxMots: Int = maxMotsParDefaut) -> [[Segment]] {
        var resultat: [[Segment]] = []
        var courant: [Segment] = []
        var mots = 0
        for s in segments {
            if !courant.isEmpty, mots + s.mots > maxMots {
                resultat.append(courant)
                courant = []
                mots = 0
            }
            courant.append(s)
            mots += s.mots
        }
        if !courant.isEmpty { resultat.append(courant) }
        return resultat
    }
}
