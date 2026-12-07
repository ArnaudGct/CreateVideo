import Foundation

@main struct Replay {
  static func main() async throws {
    let fm = FileManager.default
    let library = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
    let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    let meta = library.appendingPathComponent(".clients_data")
    let profiles = try JSONDecoder().decode(
      [Client].self, from: Data(contentsOf: meta.appendingPathComponent("clients.json")))
    let sources = try fm.contentsOfDirectory(
      at: library, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles
    )
    .filter {
      (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        && !$0.lastPathComponent.localizedCaseInsensitiveContains("clients")
    }
    .sorted { $0.lastPathComponent < $1.lastPathComponent }
    guard
      let standard = sources.first(where: {
        $0.lastPathComponent.localizedCaseInsensitiveContains("montage")
      }) ?? sources.first
    else { throw CocoaError(.fileNoSuchFile) }
    let fields = [
      ProjectParameter(name: "Client"), ProjectParameter(name: "Nom du Projet"),
      ProjectParameter(name: "Version"),
    ]
    let values = Dictionary(
      uniqueKeysWithValues: zip(fields.map(\.id), ["Atelier témoin", "Portrait", "V02"]))
    typealias File = (sourceFileURL: URL, relativeFolderPath: String, targetFileName: String)
    var cases: [(URL, [File])] = sources.map { ($0, []) }
    for client in profiles {
      let folder: URL
      var custom: [File] = []
      switch client.structureMode {
      case .standard: folder = standard
      case .fullyCustom:
        #if ORGANIZED_SOURCES
        folder = ClientSources(library: library).structure(client)
        #else
        folder = meta.appendingPathComponent("structures").appendingPathComponent(
          client.id.uuidString)
        #endif
      case .templateSync:
        folder =
          sources.first(where: {
            $0.lastPathComponent.localizedCaseInsensitiveCompare(
              client.syncedTemplateName ?? "Montage Vidéo") == .orderedSame
          }) ?? standard
        #if ORGANIZED_SOURCES
        custom = client.customFiles.map {
          (ClientSources(library: library).source($0, for: client), $0.relativeFolderPath, $0.targetFileName)
        }
        #else
        custom = client.customFiles.map {
          (
            meta.appendingPathComponent("files").appendingPathComponent(client.id.uuidString)
              .appendingPathComponent($0.storedFileName), $0.relativeFolderPath, $0.targetFileName
          )
        }
        #endif
      }
      cases.append((folder, custom))
      if client.structureMode != .standard { cases.append((standard, [])) }
    }
    for (i, entry) in cases.enumerated() {
      let parent = output.appendingPathComponent(String(i))
      try fm.createDirectory(at: parent, withIntermediateDirectories: true)
      let config = ProjectConfiguration(
        destinationURL: parent, dynamicValues: values, separator: " - ")
      _ = try await TemplateEngineService().generateProject(
        from: Template(name: "Source", sourceURL: entry.0), config: config, parameters: fields,
        customFilesToInject: entry.1)
    }
    print(
      "\(cases.count) générations · \(sources.count) modèles · \(profiles.count) profils · \(profiles.reduce(0){ $0 + $1.customFiles.count }) fichiers personnalisés configurés"
    )
  }
}
