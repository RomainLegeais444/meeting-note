import Foundation

/// Raccourci clavier global (code de touche et modificateurs au format Carbon).
public struct Raccourci: Codable, Equatable, Sendable, CustomStringConvertible {
    public static let commande: UInt32 = 0x0100
    public static let majuscule: UInt32 = 0x0200
    public static let option: UInt32 = 0x0800
    public static let controle: UInt32 = 0x1000

    public static let enregistrementParDefaut = Raccourci(codeTouche: 15, modificateurs: option | commande) // ⌥⌘R
    public static let pauseParDefaut = Raccourci(codeTouche: 35, modificateurs: option | commande)          // ⌥⌘P

    public var codeTouche: UInt32
    public var modificateurs: UInt32

    public init(codeTouche: UInt32, modificateurs: UInt32) {
        self.codeTouche = codeTouche
        self.modificateurs = modificateurs
    }

    /// Un raccourci global doit contenir ⌘, ⌥ ou ⌃ (sinon il volerait une frappe ordinaire).
    public var estValide: Bool {
        modificateurs & (Self.commande | Self.option | Self.controle) != 0
    }

    public var description: String {
        var s = ""
        if modificateurs & Self.controle != 0 { s += "⌃" }
        if modificateurs & Self.option != 0 { s += "⌥" }
        if modificateurs & Self.majuscule != 0 { s += "⇧" }
        if modificateurs & Self.commande != 0 { s += "⌘" }
        return s + (Self.noms[codeTouche] ?? "touche \(codeTouche)")
    }

    static let noms: [UInt32: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 12: "Q",
        13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6", 23: "5",
        24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[", 34: "I",
        35: "P", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/", 45: "N", 46: "M",
        47: ".", 49: "Espace", 50: "`", 122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6",
        98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12",
    ]
}
