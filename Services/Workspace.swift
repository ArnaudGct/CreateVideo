import Foundation

enum Workspace {
  static let development = Bundle.main.bundleIdentifier == "fr.arnaudgct.createvideo.development"
  static var sandbox: URL? {
    if let arg = UserDefaults.standard.string(forKey: "CreateVideoWorkspace") {
      return URL(fileURLWithPath: arg, isDirectory: true)
    }
    if development {
      return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("CreateVideo Développement")
    }
    return nil
  }
  static var library: URL {
    sandbox?.appendingPathComponent("Modeles")
      ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("ProjectBuilderTemplates")
  }
  static var support: URL {
    sandbox
      ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
      .appendingPathComponent("CreateVideo")
  }
  static func installDemoIfNeeded() throws -> Bool {
    guard development, let root = sandbox, !FileManager.default.fileExists(atPath: root.path),
      let seed = Bundle.main.url(forResource: "Demonstration", withExtension: nil)
    else { return false }
    try FileManager.default.createDirectory(
      at: root.deletingLastPathComponent(), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: seed, to: root)
    return true
  }
  static func migrateLegacyLibrary(_ root: URL) throws {
    let fm = FileManager.default
    let oldJSON = root.appendingPathComponent("clients.json")
    let structures = root.appendingPathComponent("ClientsStructures")
    guard fm.fileExists(atPath: oldJSON.path) || fm.fileExists(atPath: structures.path) else {
      return
    }
    let meta = root.appendingPathComponent(".clients_data")
    try fm.createDirectory(at: meta, withIntermediateDirectories: true)
    let json = meta.appendingPathComponent("clients.json")
    if fm.fileExists(atPath: oldJSON.path), !fm.fileExists(atPath: json.path) {
      try fm.copyItem(at: oldJSON, to: json)
    }
    guard fm.fileExists(atPath: structures.path), fm.fileExists(atPath: json.path) else { return }
    let clients = try JSONDecoder().decode([Client].self, from: Data(contentsOf: json))
    let destination = meta.appendingPathComponent("structures")
    for client in clients where client.structureMode == .fullyCustom {
      let target = destination.appendingPathComponent(client.id.uuidString)
      guard !fm.fileExists(atPath: target.path) else { continue }
      for key in [client.id.uuidString, client.name]
      where !key.isEmpty && !key.contains("/") && key != "." && key != ".." {
        let source = structures.appendingPathComponent(key)
        if fm.fileExists(atPath: source.path) {
          try fm.createDirectory(at: destination, withIntermediateDirectories: true)
          let stage = destination.appendingPathComponent(".migration-" + UUID().uuidString)
          defer { try? fm.removeItem(at: stage) }
          try fm.copyItem(at: source, to: stage)
          try fm.moveItem(at: stage, to: target)
          break
        }
      }
    }
  }

  /// Keep a byte-for-byte copy, outside the library, before moving any legacy metadata.
  static func preserveLibrary(_ library: URL, backup: URL) throws {
    let fm = FileManager.default
    guard fm.fileExists(atPath: library.path), !fm.fileExists(atPath: backup.path) else { return }
    try fm.createDirectory(
      at: backup.deletingLastPathComponent(), withIntermediateDirectories: true)
    let staging = backup.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: staging) }
    try fm.copyItem(at: library, to: staging)
    try fm.moveItem(at: staging, to: backup)
  }
}
