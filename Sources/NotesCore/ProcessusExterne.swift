import Foundation

public struct ResultatProcessus: Sendable {
    public let code: Int32
    public let sortie: Data
    public let erreur: Data
    public let delaiDepasse: Bool

    public var texteErreur: String { String(decoding: erreur, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// Lance un programme (whisper-cli, claude) avec une entrée standard, un délai maximal et l'annulation.
/// Les sorties sont lues au fil de l'eau (pas de blocage sur un tube plein).
public enum ProcessusExterne {
    public static func lancer(
        _ executable: URL,
        arguments: [String],
        entree: Data? = nil,
        repertoire: URL? = nil,
        environnement: [String: String]? = nil,
        delai: TimeInterval
    ) async throws -> ResultatProcessus {
        // Écrire dans un tube que le programme a fermé ne doit pas tuer l'appli.
        signal(SIGPIPE, SIG_IGN)
        let p = Process()
        p.executableURL = executable
        p.arguments = arguments
        if let repertoire { p.currentDirectoryURL = repertoire }
        if let environnement { p.environment = environnement }
        let sortie = Pipe(), erreur = Pipe(), tubeEntree = Pipe()
        p.standardOutput = sortie
        p.standardError = erreur
        p.standardInput = entree == nil ? FileHandle.nullDevice : tubeEntree
        let etat = Etat(p)

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (c: CheckedContinuation<ResultatProcessus, Error>) in
                let groupe = DispatchGroup()
                for (tube, estSortie) in [(sortie, true), (erreur, false)] {
                    groupe.enter()
                    tube.fileHandleForReading.readabilityHandler = { h in
                        let d = h.availableData
                        if d.isEmpty {
                            h.readabilityHandler = nil
                            groupe.leave()
                        } else {
                            etat.ajouter(d, sortie: estSortie)
                        }
                    }
                }
                p.terminationHandler = { proc in
                    DispatchQueue.global().async {
                        // Un petit-enfant peut garder le tube ouvert : on n'attend pas plus de 3 s la fin des sorties.
                        _ = groupe.wait(timeout: .now() + 3)
                        sortie.fileHandleForReading.readabilityHandler = nil
                        erreur.fileHandleForReading.readabilityHandler = nil
                        c.resume(returning: etat.resultat(code: proc.terminationStatus))
                    }
                }
                do {
                    try p.run()
                } catch {
                    sortie.fileHandleForReading.readabilityHandler = nil
                    erreur.fileHandleForReading.readabilityHandler = nil
                    c.resume(throwing: error)
                    return
                }
                if let entree {
                    DispatchQueue.global().async {
                        try? tubeEntree.fileHandleForWriting.write(contentsOf: entree)
                        try? tubeEntree.fileHandleForWriting.close()
                    }
                }
                DispatchQueue.global().asyncAfter(deadline: .now() + delai) { etat.arreter(delaiDepasse: true) }
            }
        } onCancel: {
            etat.arreter(delaiDepasse: false)
        }
    }

    private final class Etat: @unchecked Sendable {
        private let verrou = NSLock()
        private let processus: Process
        private var sortie = Data(), erreur = Data()
        private var depasse = false

        init(_ p: Process) { processus = p }

        func ajouter(_ d: Data, sortie estSortie: Bool) {
            verrou.lock(); defer { verrou.unlock() }
            if estSortie { sortie.append(d) } else { erreur.append(d) }
        }

        func resultat(code: Int32) -> ResultatProcessus {
            verrou.lock(); defer { verrou.unlock() }
            return ResultatProcessus(code: code, sortie: sortie, erreur: erreur, delaiDepasse: depasse)
        }

        /// SIGTERM, puis SIGKILL 3 s plus tard s'il résiste.
        func arreter(delaiDepasse: Bool) {
            verrou.lock()
            guard processus.isRunning else { verrou.unlock(); return }
            if delaiDepasse { depasse = true }
            let pid = processus.processIdentifier
            verrou.unlock()
            kill(pid, SIGTERM)
            DispatchQueue.global().asyncAfter(deadline: .now() + 3) { [processus] in
                if processus.isRunning { kill(pid, SIGKILL) }
            }
        }
    }
}
