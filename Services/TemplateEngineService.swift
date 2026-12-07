import Foundation

struct CreationError: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

typealias Injection = (sourceFileURL: URL, relativeFolderPath: String, targetFileName: String)

public enum TemplateEngineServiceError: Error { case destinationExists, copyFailed, renameFailed }

public class TemplateEngineService {
  private let fileManager = FileManager.default
  public init() {}

  // Used by both the recursive rename and the Finder preview.
  static func render(
    _ original: String, config: ProjectConfiguration, parameters: [ProjectParameter]
  ) throws -> String {
    var result = original.replacingOccurrences(
      of: "[template]", with: config.finalProjectName(using: parameters))
    for p in parameters {
      let value = config.dynamicValues[p.id] ?? ""
      result = result.replacingOccurrences(of: "[\(p.name)]", with: value.isEmpty ? p.name : value)
    }
    try checkComponent(result)
    return result
  }

  private static func checkComponent(_ value: String) throws {
    guard !value.isEmpty, value != ".", value != "..", !value.contains("/") else {
      throw CreationError(
        "Nom de fichier invalide « \(value) ». Vérifiez les paramètres de nommage.")
    }
  }

  static func validate(_ injections: [Injection]) throws {
    for item in injections {
      try checkComponent(item.targetFileName)
      for part in item.relativeFolderPath.split(separator: "/", omittingEmptySubsequences: false)
      where !item.relativeFolderPath.isEmpty {
        try checkComponent(String(part))
      }
      guard FileManager.default.isReadableFile(atPath: item.sourceFileURL.path) else {
        throw CreationError("Fichier client introuvable ou illisible : \(item.targetFileName).")
      }
    }
  }

  public func generateProject(
    from template: Template, config: ProjectConfiguration, parameters: [ProjectParameter],
    customFilesToInject: [(
      sourceFileURL: URL, relativeFolderPath: String, targetFileName: String
    )] = []
  ) async throws -> URL {
    let finalName = config.finalProjectName(using: parameters)
    try Self.checkComponent(finalName)
    guard let parent = config.destinationURL,
      (try? parent.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
      fileManager.isWritableFile(atPath: parent.path)
    else { throw CreationError("La destination est indisponible ou en lecture seule.") }
    guard (try? template.sourceURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
    else {
      throw CreationError("Le modèle « \(template.name) » est introuvable.")
    }
    let sourcePath = template.sourceURL.resolvingSymlinksInPath().standardizedFileURL.path
    let parentPath = parent.resolvingSymlinksInPath().standardizedFileURL.path
    guard parentPath != sourcePath, !parentPath.hasPrefix(sourcePath + "/") else {
      throw CreationError("Choisissez une destination extérieure au modèle.")
    }
    let destination = parent.appendingPathComponent(finalName)
    guard !fileManager.fileExists(atPath: destination.path) else {
      throw TemplateEngineServiceError.destinationExists
    }
    try Self.validate(customFilesToInject)
    let staging = parent.appendingPathComponent(".createvideo-" + UUID().uuidString)
    defer { try? fileManager.removeItem(at: staging) }
    try fileManager.copyItem(at: template.sourceURL.resolvingSymlinksInPath(), to: staging)
    for item in customFilesToInject {
      let dir = staging.appendingPathComponent(item.relativeFolderPath)
      guard
        dir.resolvingSymlinksInPath().standardizedFileURL.path
          == staging.resolvingSymlinksInPath().path
          || dir.resolvingSymlinksInPath().standardizedFileURL.path.hasPrefix(
            staging.resolvingSymlinksInPath().path + "/")
      else { throw CreationError("Le dossier personnalisé sort du modèle.") }
      try fileManager.createDirectory(at: dir, withIntermediateDirectories: true)
      let file = dir.appendingPathComponent(item.targetFileName)
      if fileManager.fileExists(atPath: file.path) { try fileManager.removeItem(at: file) }
      try fileManager.copyItem(at: item.sourceFileURL, to: file)
    }
    try processDirectory(at: staging, config: config, parameters: parameters)
    do { try fileManager.moveItem(at: staging, to: destination) } catch
      where fileManager.fileExists(atPath: destination.path)
    { throw TemplateEngineServiceError.destinationExists }
    return destination
  }

  private func processDirectory(
    at url: URL, config: ProjectConfiguration, parameters: [ProjectParameter]
  ) throws {
    let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
    for item in try fileManager.contentsOfDirectory(
      at: url, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)
    {
      let values = try item.resourceValues(forKeys: keys)
      if values.isDirectory == true && values.isSymbolicLink != true {
        try processDirectory(at: item, config: config, parameters: parameters)
      }
      let name = try Self.render(item.lastPathComponent, config: config, parameters: parameters)
      if name != item.lastPathComponent {
        try fileManager.moveItem(at: item, to: url.appendingPathComponent(name))
      }
    }
  }
}

struct FolderPlan {
  let template: Template
  let injections: [Injection]
  struct Entry: Identifiable {
    let path: String
    let directory: Bool
    let custom: Bool
    var id: String { path }
  }
  func entries(config: ProjectConfiguration, parameters: [ProjectParameter]) throws -> [Entry] {
    let fm = FileManager.default
    var paths: [String: (Bool, Bool)] = [:]
    func visit(_ base: URL, prefix: String) throws {
      for item in try fm.contentsOfDirectory(
        at: base, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
        options: .skipsHiddenFiles)
      {
        let v = try item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        let path = prefix + item.lastPathComponent
        let dir = v.isDirectory == true && v.isSymbolicLink != true
        paths[path] = (dir, false)
        if dir { try visit(item, prefix: path + "/") }
      }
    }
    try visit(template.sourceURL, prefix: "")
    try TemplateEngineService.validate(injections)
    for item in injections {
      var prefix = ""
      for part in item.relativeFolderPath.split(separator: "/") {
        prefix += String(part)
        paths[prefix] = (true, false)
        prefix += "/"
      }
      paths[prefix + item.targetFileName] = (false, true)
    }
    var seen = Set<String>()
    return try paths.map { path, spec in
      let rendered = try path.split(separator: "/").map {
        try TemplateEngineService.render(String($0), config: config, parameters: parameters)
      }.joined(separator: "/")
      guard seen.insert(rendered).inserted else {
        throw CreationError("Deux éléments produisent le même chemin : \(rendered).")
      }
      return Entry(path: rendered, directory: spec.0, custom: spec.1)
    }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
  }
}
