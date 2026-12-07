import Foundation

/// Finder paths for the originals used during generation. The legacy layout remains readable.
struct ClientSources {
  let library: URL
  private let fm = FileManager.default
  private var clientsRoot: URL { library.appendingPathComponent("Clients", isDirectory: true) }

  static func component(_ name: String) -> String {
    let clean = name.components(separatedBy: CharacterSet(charactersIn: "/:").union(.controlCharacters))
      .joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
    return clean.isEmpty || clean.hasPrefix(".") ? "Sans nom" : String(clean.prefix(100))
  }

  func folder(_ client: Client) -> URL {
    clientsRoot.appendingPathComponent(Self.component(client.sourceFolder ?? client.name), isDirectory: true)
  }

  func prepareFolder(_ client: inout Client) throws {
    if client.sourceFolder != nil { return }
    let base = Self.component(client.name)
    var candidate = base
    var index = 1
    while true {
      let dir = clientsRoot.appendingPathComponent(candidate, isDirectory: true)
      let marker = dir.appendingPathComponent(".createvideo-client")
      if !fm.fileExists(atPath: dir.path) {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        try Data(client.id.uuidString.utf8).write(to: marker, options: .atomic)
      }
      if (try? String(contentsOf: marker, encoding: .utf8)) == client.id.uuidString {
        client.sourceFolder = candidate
        return
      }
      index += 1
      candidate = base + " (" + String(index) + ")"
    }
  }

  func relativePath(for file: ClientCustomFile, client: Client, modelName: String? = nil) -> String {
    let model = Self.component(modelName ?? client.syncedTemplateName ?? "Fichiers personnalisés")
    let dirs = file.relativeFolderPath.split(separator: "/").map { Self.component(String($0)) }
    return ([model] + dirs + [Self.component(file.originalFileName)]).joined(separator: "/")
  }

  func source(_ file: ClientCustomFile, for client: Client) -> URL {
    if let relative = file.sourcePath, client.sourceFolder != nil, !relative.hasPrefix("/"),
       !relative.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) {
      return folder(client).appendingPathComponent(relative)
    }
    return library.appendingPathComponent(".clients_data/files").appendingPathComponent(client.id.uuidString)
      .appendingPathComponent((file.storedFileName as NSString).lastPathComponent)
  }

  func structure(_ client: Client) -> URL {
    if client.sourceFolder != nil { return folder(client).appendingPathComponent("Structure personnalisée") }
    return library.appendingPathComponent(".clients_data/structures").appendingPathComponent(client.id.uuidString)
  }

  func store(_ url: URL, file: inout ClientCustomFile, client: Client, reserved: Set<String>, model: String? = nil) throws {
    let relative = relativePath(for: file, client: client, modelName: model)
    let name = relative as NSString
    var chosen = relative
    var index = 1
    while reserved.contains(chosen.folding(options: [.caseInsensitive], locale: nil))
            || fm.fileExists(atPath: folder(client).appendingPathComponent(chosen).path) {
      index += 1
      chosen = name.deletingPathExtension + " (" + String(index) + ")" + (name.pathExtension.isEmpty ? "" : "." + name.pathExtension)
    }
    let destination = folder(client).appendingPathComponent(chosen)
    try copyAtomically(url, to: destination)
    file.sourcePath = chosen
  }

  func refreshModelLink(_ client: Client) {
    guard client.sourceFolder != nil else { return }
    let link = folder(client).appendingPathComponent("Modèle de base")
    let old = try? fm.destinationOfSymbolicLink(atPath: link.path)
    let name: String?
    if case .named(let model) = client.baseModel { name = model } else { name = nil }
    let hasModel = name.map { Self.component($0) == $0 && fm.fileExists(atPath: library.appendingPathComponent($0).path) } ?? false
    let path = hasModel ? name.map { "../../" + $0 } : nil
    guard path != old else { return }
    if let old, old.hasPrefix("../../") { try? fm.removeItem(at: link) }
    if let path { try? fm.createSymbolicLink(atPath: link.path, withDestinationPath: path) }
  }

  private func copyAtomically(_ url: URL, to destination: URL) throws {
    let parent = destination.deletingLastPathComponent()
    try fm.createDirectory(at: parent, withIntermediateDirectories: true)
    let stage = parent.appendingPathComponent(".copie-" + UUID().uuidString)
    defer { try? fm.removeItem(at: stage) }
    try fm.copyItem(at: url, to: stage)
    try fm.moveItem(at: stage, to: destination)
  }

  func migrate() throws {
    let json = library.appendingPathComponent(".clients_data/clients.json")
    guard fm.fileExists(atPath: json.path) else { return }
    var clients = try JSONDecoder().decode([Client].self, from: Data(contentsOf: json))
    for index in clients.indices where clients[index].sourceFolder == nil {
      var client = clients[index]
      let oldStructure = structure(client)
      try prepareFolder(&client)
      let dest = folder(client)
      // Publish the folder's complete layout and its JSON together across retries.
      let journal = dest.appendingPathComponent(".migration-createvideo.json")
      if fm.fileExists(atPath: journal.path) {
        let saved = try JSONDecoder().decode(Client.self, from: Data(contentsOf: journal))
        guard saved.id == client.id else { throw CocoaError(.fileReadCorruptFile) }
        client = saved
      } else {
        for i in client.customFiles.indices {
          var file = client.customFiles[i]
          let original = source(file, for: client)
          guard fm.fileExists(atPath: original.path) else { continue }
          let used = Set(client.customFiles.compactMap(\.sourcePath).map { $0.folding(options: [.caseInsensitive], locale: nil) })
          let wanted = relativePath(for: file, client: client)
          let target = dest.appendingPathComponent(wanted)
          if !used.contains(wanted.folding(options: [.caseInsensitive], locale: nil)), fm.contentsEqual(atPath: original.path, andPath: target.path) {
            file.sourcePath = wanted
          } else {
            try store(original, file: &file, client: client, reserved: used)
          }
          client.customFiles[i] = file
        }
        let target = structure(client)
        if fm.fileExists(atPath: oldStructure.path), !fm.fileExists(atPath: target.path) {
          try copyAtomically(oldStructure, to: target)
        }
        try JSONEncoder().encode(client).write(to: journal, options: .atomic)
      }
      refreshModelLink(client)
      clients[index] = client
      try JSONEncoder().encode(clients).write(to: json, options: .atomic)
      try? fm.removeItem(at: journal)
    }
  }
}
