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
    )] = [], folders: [String] = [], removed: [String] = []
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
    for path in removed {
      let url = try Self.layoutURL(path, in: staging)
      if fileManager.fileExists(atPath: url.path) { try fileManager.removeItem(at: url) }
    }
    for path in folders {
      let url = try Self.layoutURL(path, in: staging)
      guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true else {
        throw CreationError("Un lien occupe l’emplacement du dossier « " + path + " ».")
      }
      try fileManager.createDirectory(at: url, withIntermediateDirectories: true)
    }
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

  static func layoutURL(_ path: String, in root: URL) throws -> URL {
    for component in path.components(separatedBy: "/") { try checkComponent(component) }
    let base = root.resolvingSymlinksInPath().standardizedFileURL
    let url = base.appendingPathComponent(path)
    let parent = url.deletingLastPathComponent().resolvingSymlinksInPath().standardizedFileURL.path
    guard parent == base.path || parent.hasPrefix(base.path + "/") else {
      throw CreationError("Le dossier sort de la structure du montage.")
    }
    return url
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
  var folders: [String] = []
  var removed: [String] = []
  struct Entry: Identifiable {
    let path: String
    let directory: Bool
    let custom: Bool
    var id: String { path }
  }
  func sourceEntries() throws -> [Entry] {
    let fm = FileManager.default
    var paths: [String: (Bool, Bool)] = [:]
    func visit(_ base: URL, prefix: String) throws {
      for item in try fm.contentsOfDirectory(
        at: base, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey],
        options: .skipsHiddenFiles)
      {
        let v = try item.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        let path = prefix + item.lastPathComponent
        if removed.contains(path) { continue }
        let dir = v.isDirectory == true && v.isSymbolicLink != true
        paths[path] = (dir, false)
        if dir { try visit(item, prefix: path + "/") }
      }
    }
    try visit(template.sourceURL, prefix: "")
    func addParents(of path: String) throws {
      var prefix = ""
      for part in path.split(separator: "/") {
        prefix += String(part)
        if paths[prefix]?.0 == false { throw CreationError("Un fichier occupe le dossier « " + prefix + " ».") }
        if paths[prefix] == nil { paths[prefix] = (true, true) }
        prefix += "/"
      }
    }
    for path in folders {
      _ = try TemplateEngineService.layoutURL(path, in: template.sourceURL)
      try addParents(of: path)
    }
    for item in injections {
      try addParents(of: item.relativeFolderPath)
      let path = item.relativeFolderPath.isEmpty ? item.targetFileName : item.relativeFolderPath + "/" + item.targetFileName
      guard paths[path]?.0 != true else { throw CreationError("Un dossier porte déjà le nom « " + path + " ».") }
      paths[path] = (false, true)
    }
    return paths.map { Entry(path: $0.key, directory: $0.value.0, custom: $0.value.1) }
      .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
  }

  func entries(config: ProjectConfiguration, parameters: [ProjectParameter]) throws -> [Entry] {
    try TemplateEngineService.validate(injections)
    var seen = Set<String>()
    return try sourceEntries().map { entry in
      let path = entry.path
      let rendered = try path.split(separator: "/").map {
        try TemplateEngineService.render(String($0), config: config, parameters: parameters)
      }.joined(separator: "/")
      guard seen.insert(rendered).inserted else {
        throw CreationError("Deux éléments produisent le même chemin : \(rendered).")
      }
      return Entry(path: rendered, directory: entry.directory, custom: entry.custom)
    }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
  }
}
