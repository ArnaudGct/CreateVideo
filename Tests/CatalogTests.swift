import Foundation

#if !STANDALONE_CHECKS
  import XCTest
  @testable import App
  typealias ScenarioSuite = XCTestCase
#else
  class ScenarioSuite {}
#endif

private struct CheckFailure: LocalizedError {
  let message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}
private func checkEqual<T: Equatable>(_ a: T, _ b: T, line: UInt = #line) throws {
  guard a == b else { throw CheckFailure("Ligne \(line) : \(a) ≠ \(b)") }
}
private func check(_ value: Bool, line: UInt = #line) throws {
  guard value else { throw CheckFailure("Assertion non satisfaite, ligne \(line).") }
}
private func required<T>(_ value: T?) throws -> T {
  guard let value else { throw CheckFailure("Valeur de test absente.") }
  return value
}

private actor Server: CatalogTransport {
  var rows = CatalogRows()
  var offline = false, loseNext = false
  var writes = 0, reads = 0
  func configure(offline: Bool, loseNext: Bool = false) {
    self.offline = offline
    self.loseNext = loseNext
  }
  func replace(_ data: CatalogRows) { rows = data }
  func read() async throws -> CatalogRows {
    reads += 1
    try await Task.sleep(nanoseconds: 5_000_000)
    if offline { throw URLError(.notConnectedToInternet) }
    return rows
  }
  func wake() async throws {}
  func create(_ kind: CatalogKind, name: String, client: UUID?) async throws -> CatalogItem {
    writes += 1
    let item = CatalogItem(id: UUID(), name: name, client_id: client, is_archived: false)
    rows[kind].append(item)
    if loseNext {
      loseNext = false
      throw URLError(.networkConnectionLost)
    }
    return item
  }
}

@MainActor
final class CatalogTests: ScenarioSuite {
  func testDistributionAndOrganizedFiles() async throws {
    let base = "https://github.com/Test/CreateVideo/releases/download/v1.3.0/CreateVideo-v1.3.0.dmg"
    let bytes = Data("""
    {"tag_name":"v1.3.0","draft":false,"prerelease":false,"assets":[{"name":"CreateVideo-v1.3.0.dmg","state":"uploaded","browser_download_url":"\(base)"}]}
    """.utf8)
    let publicFeed = ReleaseFeed(repository: "Test/CreateVideo") { _ in (bytes, 200) }
    try checkEqual(try await publicFeed.latest()?.download.absoluteString, base)
    let privateFeed = ReleaseFeed(repository: "Test/CreateVideo") { url in
      url.host == "api.github.com" ? (Data(), 404) : (Data(#"{"version":"1.3.0"}"#.utf8), 200)
    }
    try checkEqual(try await privateFeed.latest()?.download.absoluteString,
                   "https://tracker.arnaudgct.fr/downloads/createvideo?minimum_version=1.3.0")
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    var client = Client(name: "Atelier test", structureMode: .templateSync, syncedTemplateName: "Modèle")
    let sources = ClientSources(library: root)
    let file = ClientCustomFile(originalFileName: "Capture.png", relativeFolderPath: "Médias", targetFileName: "Logo.png", storedFileName: "ancienne-source")
    client.customFiles = [file]
    let old = sources.source(file, for: client)
    try fm.createDirectory(at: old.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data([1]).write(to: old)
    let json = root.appendingPathComponent(".clients_data/clients.json")
    try JSONEncoder().encode([client]).write(to: json)
    try sources.migrate()
    let migrated = try required(JSONDecoder().decode([Client].self, from: Data(contentsOf: json)).first)
    let result = sources.source(migrated.customFiles[0], for: migrated)
    try checkEqual(result.path, root.appendingPathComponent("Clients/Atelier test/Modèle/Médias/Capture.png").path)
    try checkEqual(try Data(contentsOf: result), Data([1]))
    try Data([2]).write(to: result)
    try sources.migrate()
    try checkEqual(try Data(contentsOf: result), Data([2]))
  }

  func testUpdatePromptRechecksVisibilityAndDefersOnlyOfferedVersion() async throws {
    let domain = "CreateVideo.Tests." + UUID().uuidString
    let defaults = try required(UserDefaults(suiteName: domain))
    defer { defaults.removePersistentDomain(forName: domain) }
    let repository = "Test/CreateVideo"
    let direct = "https://github.com/" + repository + "/releases/download/v1.5.0/CreateVideo-v1.5.0.dmg"
    let publicRelease = Data("""
    {"tag_name":"v1.5.0","draft":false,"prerelease":false,"assets":[{"name":"CreateVideo-v1.5.0.dmg","state":"uploaded","browser_download_url":"\(direct)"}]}
    """.utf8)
    var githubStatus = 200
    var mirror = "1.5.0"
    var requestedHosts: [String] = []
    let feed = ReleaseFeed(repository: repository) { url in
      requestedHosts.append(url.host ?? "")
      if url.host == "api.github.com" { return (publicRelease, githubStatus) }
      try checkEqual(url.path, "/createvideo-macos.json")
      return (try JSONEncoder().encode(["version": mirror]), 200)
    }
    func manager() -> UpdateManager { UpdateManager(feed: feed, installed: "1.4.0", defaults: defaults) }
    let first = manager()
    let offered = try required(PublishedVersion("1.5.0"))
    await first.check()
    try checkEqual(first.notice, .available(offered))
    try checkEqual(requestedHosts, ["api.github.com"])
    var opened: URL?
    await first.downloadLatest(offered: offered) { opened = $0; return true }
    try checkEqual(opened?.absoluteString, direct)

    first.remindLater(offered)
    let next = manager()
    await next.check()
    try checkEqual(next.notice, nil)
    await next.check(manual: true)
    try checkEqual(next.notice, .available(offered))
    githubStatus = 404
    await next.downloadLatest(offered: offered) { opened = $0; return true }
    try checkEqual(opened?.absoluteString, "https://tracker.arnaudgct.fr/downloads/createvideo?minimum_version=1.5.0")
    try checkEqual(Array(requestedHosts.suffix(2)), ["api.github.com", "tracker.arnaudgct.fr"])

    mirror = "1.6.0"
    let privateLaunch = manager()
    await privateLaunch.check()
    let newer = try required(PublishedVersion("1.6.0"))
    try checkEqual(privateLaunch.notice, .available(newer))
    mirror = "1.5.0"
    opened = nil
    await privateLaunch.downloadLatest(offered: newer) { opened = $0; return true }
    try checkEqual(opened, nil)
    try checkEqual(privateLaunch.notice, .downloadFailed)

    githubStatus = 403
    mirror = "1.4.0"
    let current = manager()
    await current.check(manual: true)
    try checkEqual(current.notice, .current)
  }

  func testOfflineNestedQueueLostReplyAndRelaunch() async throws {
    let api = Server()
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let file = root.appendingPathComponent("cache.json")
    let first = CatalogStore(file: file, transport: api)
    await api.configure(offline: true)
    let client = try first.enqueue(.clients, name: "Client fictif", client: nil)
    let project = try first.enqueue(.projects, name: "Projet fictif", client: client)
    await first.refresh()
    let next = CatalogStore(file: file, transport: api)
    try checkEqual(next.item(.projects, project)?.client_id, client)
    try checkEqual(next.cache.intents.count, 2)
    await api.configure(offline: false, loseNext: true)
    await next.refresh()
    try checkEqual(next.cache.intents.first?.phase, .sent)
    let resumed = CatalogStore(file: file, transport: api)
    await resumed.refresh()
    let target = await api.rows
    let sent = await api.writes
    try checkEqual(sent, 2)
    try checkEqual(target.projects.first?.client_id, target.clients.first?.id)
    try checkEqual(resumed.item(.projects, project)?.id, target.projects.first?.id)
    try check(resumed.cache.intents.isEmpty)
    let replay = try resumed.enqueue(.projects, name: "Projet fictif", client: client)
    try checkEqual(replay, resumed.canonical(project))
  }

  func testUncertainResultDoesNotPostAgain() async throws {
    let api = Server()
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let store = CatalogStore(file: file, transport: api)
    await api.configure(offline: false, loseNext: true)
    let id = try store.enqueue(.clients, name: "Nom initial", client: nil)
    await store.refresh()
    var remote = await api.rows
    remote.clients[0].name = "Renommé pendant la coupure"
    await api.replace(remote)
    await store.refresh()
    try checkEqual(store.cache.intents.first?.phase, .conflict)
    await store.refresh()
    let writes = await api.writes
    try checkEqual(writes, 1)
    try store.resolve(required(store.cache.intents.first), with: remote.clients[0])
    try checkEqual(store.item(.clients, id)?.name, "Renommé pendant la coupure")
  }

  func testRenameAndArchivePreserveFolderAndLocalIdentity() async throws {
    let api = Server()
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let local = Client(name: "Avant", notes: "Notes conservées", structureMode: .fullyCustom)
    let client = CatalogItem(id: UUID(), name: local.name)
    var project = CatalogItem(id: UUID(), name: "Film", client_id: client.id)
    let store = CatalogStore(file: root.appendingPathComponent("cache"), transport: api)
    await api.replace(CatalogRows(clients: [client], projects: [project]))
    async let a: Void = store.refresh()
    async let b: Void = store.refresh()
    _ = await (a, b)
    let reads = await api.reads
    try checkEqual(reads, 1)
    try store.reconcile([local])
    let folder = root.appendingPathComponent("Avant - Film")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try store.record(folder, project: project.id)
    var changed = client
    changed.name = "Après"
    project.name = "Archive"
    project.is_archived = true
    await api.replace(CatalogRows(clients: [changed], projects: [project]))
    await store.refresh()
    try store.reconcile([local])
    try checkEqual(store.cache.profiles[client.id], local.id)
    try checkEqual(store.history(project.id).first?.url, folder)
    try check(FileManager.default.fileExists(atPath: folder.path))
    try checkEqual(store.item(.projects, project.id)?.is_archived, true)
  }

  func testHomonymsRequireExplicitAssociation() async throws {
    let api = Server()
    let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let remote = CatalogItem(id: UUID(), name: "Studio")
    await api.replace(CatalogRows(clients: [remote]))
    let store = CatalogStore(file: file, transport: api)
    await store.refresh()
    let a = Client(name: "Studio")
    let b = Client(name: "Studio")
    try store.reconcile([a, b])
    try check(store.cache.profiles[remote.id] == nil)
    try store.bind(remote.id, local: b.id)
    try checkEqual(store.cache.profiles[remote.id], b.id)
  }

  func testLegacyDataAndReversibleBackup() throws {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    let library = root.appendingPathComponent("legacy")
    let backup = root.appendingPathComponent("backup")
    try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
    let id = UUID()
    let bytes = Data(
      "[{\"name\":\"Studio\",\"useCustomStructure\":true,\"notes\":\"Habillage\",\"id\":\"\(id)\"}]"
        .utf8)
    try bytes.write(to: library.appendingPathComponent("clients.json"))
    let oldStructure = library.appendingPathComponent("ClientsStructures/Studio")
    try FileManager.default.createDirectory(at: oldStructure, withIntermediateDirectories: true)
    try Data("identité".utf8).write(to: oldStructure.appendingPathComponent("logo.txt"))
    try Workspace.preserveLibrary(library, backup: backup)
    try Workspace.migrateLegacyLibrary(library)
    try Workspace.migrateLegacyLibrary(library)
    try checkEqual(
      try Data(contentsOf: library.appendingPathComponent(".clients_data/clients.json")), bytes)
    let logo = ".clients_data/structures/" + id.uuidString + "/logo.txt"
    try checkEqual(
      try Data(contentsOf: library.appendingPathComponent(logo)), Data("identité".utf8))
    let saved = try Data(contentsOf: backup.appendingPathComponent("clients.json"))
    try checkEqual(saved, bytes)
    let profile = try required(JSONDecoder().decode([Client].self, from: saved).first)
    try checkEqual(profile.id, id)
    try checkEqual(profile.notes, "Habillage")
    try checkEqual(profile.structureMode, .fullyCustom)
  }

  func testEditedClientTreeMatchesGeneratedFiles() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let base = root.appendingPathComponent("Modèle")
    try fm.createDirectory(at: base.appendingPathComponent("Exports/Archives"), withIntermediateDirectories: true)
    let original = base.appendingPathComponent("[template].txt")
    try Data([0]).write(to: original)
    let son = root.appendingPathComponent("Son")
    try Data([1]).write(to: son)
    let template = Template(name: "Modèle", sourceURL: base)
    let plan = FolderPlan(template: template, injections: [(son, "Rushs/Audio", "A.wav"), (son, "Rushs/Audio", "B.wav"), (son, "", "[template].txt")],
                          folders: ["Rushs/Audio", "Vide"], removed: ["Exports"])
    let field = ProjectParameter(name: "Client")
    let config = ProjectConfiguration(destinationURL: root, dynamicValues: [field.id: "Client test"])
    let expected = ["Client test.txt", "Rushs", "Rushs/Audio", "Rushs/Audio/A.wav", "Rushs/Audio/B.wav", "Vide"]
    try checkEqual(try plan.entries(config: config, parameters: [field]).map(\.path).sorted(), expected)
    let result = try await TemplateEngineService().generateProject(from: template, config: config, parameters: [field],
        customFilesToInject: plan.injections, folders: plan.folders, removed: plan.removed)
    try checkEqual(try fm.subpathsOfDirectory(atPath: result.path).sorted(), expected)
    try checkEqual(try Data(contentsOf: result.appendingPathComponent("Client test.txt")), Data([1]))
    try checkEqual(try Data(contentsOf: original), Data([0]))
    try check(fm.fileExists(atPath: base.appendingPathComponent("Exports/Archives").path))
    var legacy = Client(name: "Standard", structureMode: .standard, syncedTemplateName: "Ancien inactif")
    try checkEqual(legacy.baseModel, .applicationDefault)
    legacy.layout.folders = ["Vide"]
    legacy.layout.base = .named("Format vertical")
    let restored = try JSONDecoder().decode(Client.self, from: JSONEncoder().encode(legacy))
    try checkEqual(restored.baseModel, .named("Format vertical"))
    try checkEqual(restored.layout.folders, ["Vide"])
  }

  func testFailureAndCollisionLeaveDestinationIntact() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? fm.removeItem(at: root) }
    let source = root.appendingPathComponent("source")
    let destination = root.appendingPathComponent("output")
    try fm.createDirectory(at: source, withIntermediateDirectories: true)
    try fm.createDirectory(at: destination, withIntermediateDirectories: true)
    let p = ProjectParameter(name: "Client")
    let config = ProjectConfiguration(destinationURL: destination, dynamicValues: [p.id: "Studio"])
    let template = Template(name: "Test", sourceURL: source)
    let engine = TemplateEngineService()
    let bytes = Data("montage".utf8)
    try bytes.write(to: source.appendingPathComponent("[template].txt"))
    do {
      _ = try await engine.generateProject(
        from: template, config: config, parameters: [p],
        customFilesToInject: [(source.appendingPathComponent("absent"), "", "Logo.png")])
      throw CheckFailure("Un fichier requis manque")
    } catch { try check(error.localizedDescription.contains("Logo.png")) }
    try checkEqual(try fm.contentsOfDirectory(atPath: destination.path), [])
    let result = try await engine.generateProject(from: template, config: config, parameters: [p])
    do {
      _ = try await engine.generateProject(from: template, config: config, parameters: [p])
      throw CheckFailure("Collision attendue")
    } catch TemplateEngineServiceError.destinationExists {}
    try checkEqual(try Data(contentsOf: result.appendingPathComponent("Studio.txt")), bytes)
  }
}
