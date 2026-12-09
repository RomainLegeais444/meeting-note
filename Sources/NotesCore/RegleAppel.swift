import Foundation

/// Un processus vu par Core Audio.
public struct ProcessusAudio: Equatable, Sendable {
    public var pid: Int32
    public var identifiant: String
    public var nom: String
    public var micro: Bool

    public init(pid: Int32, identifiant: String, nom: String, micro: Bool) {
        self.pid = pid
        self.identifiant = identifiant
        self.nom = nom
        self.micro = micro
    }
}

public struct AppelDetecte: Equatable, Sendable {
    public var libelle: String
    public var pid: Int32
}

/// Décide si un appel ou une visio est en cours : une appli d'appel connue a ouvert le micro.
/// Siri, la dictée et les autres usages du micro sont ignorés.
public struct RegleAppel: Sendable {
    public var applis: [String: String] = [
        "com.apple.mobilephone": "Téléphone",
        "com.apple.FaceTime": "FaceTime",
        "us.zoom.xos": "Zoom",
        "com.microsoft.teams2": "Teams",
        "com.microsoft.teams": "Teams",
        "net.whatsapp.WhatsApp": "WhatsApp",
        "com.hnc.Discord": "Discord",
        "com.tinyspeck.slackmacgap": "Slack",
    ]
    /// Services système qui portent le son d'un appel relayé de l'iPhone ou de FaceTime.
    public var services: Set<String> = ["avconferenced", "callservicesd"]

    public init() {}

    /// Identifiant exact, ou processus auxiliaire de l'appli (« com.microsoft.teams2.helper »).
    func libelle(_ identifiant: String) -> String? {
        if let l = applis[identifiant] { return l }
        return applis.first { identifiant.hasPrefix($0.key + ".") }?.value
    }

    public func appelEnCours(_ processus: [ProcessusAudio]) -> AppelDetecte? {
        for p in processus where p.micro {
            if let l = libelle(p.identifiant) { return AppelDetecte(libelle: l, pid: p.pid) }
        }
        for p in processus where p.micro && services.contains(p.nom) {
            return AppelDetecte(libelle: "Appel", pid: p.pid)
        }
        return nil
    }
}
