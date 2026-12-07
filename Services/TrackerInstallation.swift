import Foundation
import SQLite3
import Security

/// The installed Tracker owns this database and its keychain item. Open the cache read-only.
struct TrackerInstallation {
  let account: TrackerAccount
  let rows: CatalogRows
  let keychainAccount: String

  static func current() -> Self? {
    guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
    let file = support.appendingPathComponent("Atelier Temps/atelier.sqlite")
    var db: OpaquePointer?
    guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
      sqlite3_close(db)
      return nil
    }
    defer { sqlite3_close(db) }
    func data(_ key: String) -> Data? {
      var statement: OpaquePointer?
      guard sqlite3_prepare_v2(db, "SELECT value FROM cache WHERE key = ?", -1, &statement, nil) == SQLITE_OK else { return nil }
      defer { sqlite3_finalize(statement) }
      return key.withCString { string in
        guard sqlite3_bind_text(statement, 1, string, -1, nil) == SQLITE_OK, sqlite3_step(statement) == SQLITE_ROW,
              let bytes = sqlite3_column_blob(statement, 0) else { return nil }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0)))
      }
    }
    struct Identity: Decodable { let address, org, member: String }
    guard let bytes = data("account"), let login = try? JSONDecoder().decode(Identity.self, from: bytes),
          let account = try? TrackerAccount(address: login.address, organization: login.org) else { return nil }
    let rows = data("catalog." + login.member).flatMap { try? JSONDecoder().decode(CatalogRows.self, from: $0) }
    return Self(account: account, rows: rows ?? CatalogRows(), keychainAccount: login.address)
  }

  func credential() throws -> String {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "fr.arnaudgct.atelier-temps",
      kSecAttrAccount as String: keychainAccount, kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
          let bytes = item as? Data, let value = String(data: bytes, encoding: .utf8), !value.isEmpty else {
      throw CreationError("Le Trousseau ne donne pas accès au compte Tracker. Vous pouvez aussi le connecter dans Réglages → Catalogue.")
    }
    return value
  }
}
