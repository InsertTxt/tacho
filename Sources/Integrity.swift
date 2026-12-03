import CryptoKit
import Foundation

/// Integritäts- und Besitzprüfung des Root-Helfers. Der erwartete SHA-256 wird beim
/// Bauen von build.sh erzeugt (build/Generated/HelperHash.swift); ohne die passende
/// Konstante kompiliert die App nicht.
enum HelperIntegrity {
    static let helperPath = "/Library/PrivilegedHelperTools/local.tacho.helper"
    /// Ort des Helfers unter dem früheren Namen „Stromblick“; wird beim Installieren entfernt.
    static let legacyHelperPath = "/Library/PrivilegedHelperTools/local.stromblick.helper"

    /// SHA-256 der Datei als Hex (Kleinbuchstaben); nil, wenn nicht lesbar.
    static func sha256(of path: String) -> String? {
        guard let data = FileManager.default.contents(atPath: path) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Liegt überhaupt eine Datei am Installationsort (ob gültig oder nicht)?
    static func isPresent() -> Bool {
        FileManager.default.fileExists(atPath: helperPath)
    }

    /// Der Helfer zählt nur, wenn er Root und der Admin-Gruppe gehört, das setuid-Bit
    /// trägt, die Admin-Gruppe nicht schreiben darf, für alle anderen Nutzer keinerlei
    /// Rechte gibt und er bytegleich zum gebauten Helfer ist.
    static func isInstalled() -> Bool {
        let attributes = try? FileManager.default.attributesOfItem(atPath: helperPath)
        let owner = (attributes?[.ownerAccountID] as? NSNumber)?.intValue
        let group = attributes?[.groupOwnerAccountName] as? String
        let mode = (attributes?[.posixPermissions] as? NSNumber)?.intValue ?? 0

        guard owner == 0,
              group == "admin",
              mode & 0o4000 != 0,
              mode & 0o027 == 0,
              sha256(of: helperPath) == HelperHash.sha256
        else { return false }
        return true
    }
}
