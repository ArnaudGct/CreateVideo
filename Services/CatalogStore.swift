import CryptoKit
import Foundation

struct CatalogIntent: Identifiable, Codable {
  enum Phase: String, Codable { case queued, sent, conflict }
  let id: UUID
  let kind: CatalogKind
  let name: String
  var client: UUID?
  var phase: Phase = .queued
  var issue: String?
}
struct FolderReceipt: Identifiable, Codable {
  var id = UUID()
  let project: UUID
  let url: URL
  let date: Date
  var existing: Bool? = nil
}
struct ClientWorkspace: Codable, Identifiable {
  var id = UUID()
  let client: UUID
  let url: URL
}
struct CatalogCache: Codable {
  var sharedFolders: [ClientWorkspace]? = nil
  var rows = CatalogRows()
  var intents: [CatalogIntent] = []
  var aliases: [UUID: UUID] = [:]
  var profiles: [UUID: UUID] = [:]
  var folders: [FolderReceipt] = []
  var refreshed: Date?
}

@MainActor
final class CatalogStore: ObservableObject {
  @Published private(set) var cache = CatalogCache()
  @Published private(set) var busy = false
  @Published var issue: String?
  @Published private(set) var account: TrackerAccount?
  @Published private(set) var demo = false
  private var file: URL
  private var transport: CatalogTransport?
  private var flight: Task<Void, Never>?
  var scope: String { file.path }
  private var wakeRequested = false
  private var damaged = false
  static var accountKey: String { "createvideo.tracker.account." + Workspace.library.path }
  private static func file(_ scope: String) -> URL {
    let hash = SHA256.hash(data: Data(scope.utf8)).map { String(format: "%02x", $0) }.joined()
    return Workspace.library.appendingPathComponent(".clients_data/catalogues/\(hash).json")
  }
  convenience init() {
    let configured = UserDefaults.standard.data(forKey: Self.accountKey).flatMap {
      try? JSONDecoder().decode(TrackerAccount.self, from: $0)
    }
    let installed = configured == nil && !Workspace.development && Workspace.sandbox == nil ? TrackerInstallation.current() : nil
    let account = configured ?? installed?.account
    let demoURL = Workspace.support.appendingPathComponent("catalogue-demo.json")
    let demo = account == nil && Workspace.development
    let api: CatalogTransport? = account.map { a in
      TrackerTransport(account: a, credential: {
        if let installed { return try installed.credential() }
        return try CatalogCredential.read(a)
      })
    }
    self.init(
      file: Self.file(account?.key ?? (demo ? "demo" : "local")),
      transport: api ?? (demo ? DemoTransport(file: demoURL) : nil))
    self.account = account
    self.demo = demo
    if let installed, cache.refreshed == nil, cache.rows.clients.isEmpty, cache.rows.projects.isEmpty {
      do { try change { $0.rows = installed.rows } } catch { issue = error.localizedDescription }
    }
  }
  init(file: URL, transport: CatalogTransport?) {
    self.file = file
    self.transport = transport
    reload()
  }
  func reload() {
    damaged = false
    do {
      if FileManager.default.fileExists(atPath: file.path) {
        cache = try JSONDecoder().decode(CatalogCache.self, from: Data(contentsOf: file))
      } else {
        cache = CatalogCache()
      }
    } catch {
      damaged = true
      issue = "Cache illisible. Restaurez la sauvegarde avant de synchroniser."
    }
  }
  func connect(_ account: TrackerAccount, token: String) async throws {
    guard !busy else { throw CreationError("Une actualisation est en cours.") }
    guard !token.isEmpty else { throw CreationError("Saisissez le jeton Tracker.") }
    let candidate = TrackerTransport(account: account, credential: { token })
    let rows = try await candidate.read()
    guard !busy else { throw CreationError("Réessayez après l’actualisation.") }
    try CatalogCredential.save(token, account: account)
    self.file = Self.file(account.key)
    self.account = account
    demo = false
    transport = TrackerTransport(
      account: account, credential: { try CatalogCredential.read(account) })
    UserDefaults.standard.set(try JSONEncoder().encode(account), forKey: Self.accountKey)
    reload()
    try change {
      $0.rows = rows
      $0.refreshed = Date()
    }
    issue = nil
  }
  var connected: Bool { transport != nil }
  func canonical(_ id: UUID) -> UUID { cache.aliases[id] ?? id }
  func items(_ kind: CatalogKind) -> [CatalogItem] {
    let pending = cache.intents.filter { $0.kind == kind }.map {
      CatalogItem(id: $0.id, name: $0.name, client_id: $0.client.map(canonical), is_archived: false)
    }
    let rows = (cache.rows[kind] + pending).compactMap { row -> CatalogItem? in
      if kind == .clients && canonical(row.id) != row.id { return nil }
      var item = row
      item.client_id = row.client_id.map(canonical)
      return item
    }
    return rows.sorted {
      $0.name.localizedStandardCompare($1.name) == .orderedAscending
    }
  }
  func item(_ kind: CatalogKind, _ id: UUID?) -> CatalogItem? {
    guard let id else { return nil }
    return items(kind).first { $0.id == canonical(id) }
  }
  func state(_ id: UUID) -> String? {
    cache.intents.first { $0.id == id }.map {
      $0.phase == .conflict ? "À rapprocher" : "En attente"
    }
  }
  var status: String {
    if busy { return "Actualisation…" }
    if cache.intents.contains(where: { $0.phase == .conflict }) { return "Création à vérifier" }
    if !cache.intents.isEmpty { return "\(cache.intents.count) en attente" }
    if issue != nil { return "Cache local · à vérifier" }
    if demo { return "Catalogue démo" }
    return cache.refreshed == nil ? "Données locales" : "Catalogue en cache"
  }
  private func change(_ update: (inout CatalogCache) -> Void) throws {
    guard !damaged else { throw CreationError("Le cache doit être restauré.") }
    var next = cache
    update(&next)
    try FileManager.default.createDirectory(
      at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    try JSONEncoder().encode(next).write(to: file, options: .atomic)
    cache = next
  }
  func enqueue(_ kind: CatalogKind, name: String, client: UUID?) throws -> UUID {
    let value = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard connected, !value.isEmpty, value.count <= 255 else {
      throw CreationError("Connectez Tracker et indiquez un nom de 1 à 255 caractères.")
    }
    let parent = client.map(canonical)
    let same = items(kind).filter {
      $0.name.localizedCaseInsensitiveCompare(value) == .orderedSame && $0.client_id == parent
    }
    if same.count == 1 { return same[0].id }
    guard same.isEmpty else {
      throw CreationError(
        "Plusieurs fiches correspondent. Sélectionnez la fiche voulue dans le catalogue.")
    }
    let intent = CatalogIntent(id: UUID(), kind: kind, name: value, client: parent)
    try change { $0.intents.append(intent) }
    Task { await refresh() }
    return intent.id
  }
  func refresh(manual: Bool = false) async {
    wakeRequested = wakeRequested || manual
    if let flight {
      await flight.value
      return
    }
    guard let api = transport, !damaged else { return }
    busy = true
    let work = Task { @MainActor in
      defer {
        busy = false
        flight = nil
      }
      do {
        if wakeRequested {
          wakeRequested = false
          try await api.wake()
        }
        let rows = try await api.read()
        try change {
          $0.rows = rows
          $0.refreshed = Date()
        }
        issue = nil
        var processed = Set<UUID>()
        while let next = cache.intents.first(where: { intent in
          !processed.contains(intent.id) && intent.phase != .conflict
            && !cache.intents.contains(where: { $0.id == intent.client })
        }) {
          processed.insert(next.id)
          try await deliver(next, api: api)
        }
        if wakeRequested {
          wakeRequested = false
          try await api.wake()
        }
      } catch { issue = error.localizedDescription }
    }
    flight = work
    await work.value
  }
  private func deliver(_ intent: CatalogIntent, api: CatalogTransport) async throws {
    let parent = intent.client.map(canonical)
    let matches = cache.rows[intent.kind].filter {
      $0.name == intent.name && $0.client_id == parent
    }
    if matches.count == 1 {
      try resolve(intent, with: matches[0])
      return
    }
    if intent.phase == .sent || !matches.isEmpty {
      try flag(
        intent,
        "La réponse manque ou plusieurs fiches correspondent. Vérifiez le catalogue avant de choisir."
      )
      return
    }
    // Persist before the POST. A crash or timeout can never trigger a second blind POST.
    try change {
      if let i = $0.intents.firstIndex(where: { $0.id == intent.id }) {
        $0.intents[i].phase = .sent
      }
    }
    do {
      let item = try await api.create(intent.kind, name: intent.name, client: parent)
      try resolve(intent, with: item)
    } catch let error as CatalogHTTPError where (400..<500).contains(error.status) {
      try flag(intent, error.localizedDescription)
    }
  }
  private func flag(_ intent: CatalogIntent, _ text: String) throws {
    try change { state in
      if let i = state.intents.firstIndex(where: { $0.id == intent.id }) {
        state.intents[i].phase = .conflict
        state.intents[i].issue = text
      }
    }
  }
  func retryAfterVerification(_ intent: CatalogIntent) throws {
    guard intent.phase == .conflict else { return }
    try change { state in
      if let i = state.intents.firstIndex(where: { $0.id == intent.id }) {
        state.intents[i].phase = .queued
        state.intents[i].issue = nil
      }
    }
    Task { await refresh() }
  }
  func resolve(_ intent: CatalogIntent, with item: CatalogItem) throws {
    guard intent.kind == .clients || item.client_id == intent.client.map(canonical) else {
      throw CreationError("Cette fiche appartient à un autre client.")
    }
    try change { state in
      state.rows[intent.kind].removeAll { $0.id == item.id }
      state.rows[intent.kind].append(item)
      state.intents.removeAll { $0.id == intent.id }
      state.aliases[intent.id] = item.id
      if let profile = state.profiles.removeValue(forKey: intent.id) {
        state.profiles[item.id] = profile
      }
      for i in state.intents.indices where state.intents[i].client == intent.id {
        state.intents[i].client = item.id
      }
    }
  }
  func history(_ project: UUID) -> [FolderReceipt] {
    cache.folders.filter { canonical($0.project) == canonical(project) }.reversed()
  }
  func record(_ url: URL, project: UUID) throws {
    try change {
      $0.folders.append(FolderReceipt(project: canonical(project), url: url, date: Date()))
    }
  }
  func workspaces(_ client: UUID?) -> [ClientWorkspace] {
    guard let client else { return [] }
    return (cache.sharedFolders ?? []).filter { canonical($0.client) == canonical(client) }
  }
  func attachWorkspace(_ url: URL, client: UUID) throws {
    let path = url.standardizedFileURL
    guard !workspaces(client).contains(where: { $0.url.standardizedFileURL == path }) else { return }
    guard try path.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true else { throw CreationError("Sélectionnez un dossier.") }
    try change { $0.sharedFolders = ($0.sharedFolders ?? []) + [ClientWorkspace(client: canonical(client), url: path)] }
  }

  func attachFolder(_ url: URL, project: UUID) throws {
    let path = url.standardizedFileURL
    guard !history(project).contains(where: { $0.url.standardizedFileURL == path }) else { return }
    let properties = try path.resourceValues(forKeys: [.isDirectoryKey, .creationDateKey])
    guard properties.isDirectory == true else { throw CreationError("Sélectionnez un dossier.") }
    try change {
      $0.folders.append(FolderReceipt(project: canonical(project), url: path,
                                    date: properties.creationDate ?? Date(), existing: true))
    }
  }

  func bind(_ remote: UUID, local: UUID) throws {
    guard !cache.profiles.contains(where: { $0.key != canonical(remote) && $0.value == local })
    else { throw CreationError("Cette personnalisation appartient déjà à une autre fiche.") }
    try change { $0.profiles[canonical(remote)] = local }
  }
  func reconcile(_ locals: [Client]) throws {
    var links = cache.profiles
    let remote = items(.clients)
    for item in remote where links[item.id] == nil {
      let matches = locals.filter {
        $0.name.localizedCaseInsensitiveCompare(item.name) == .orderedSame
      }
      if matches.count == 1, !links.values.contains(matches[0].id),
        remote.filter({ $0.name.localizedCaseInsensitiveCompare(item.name) == .orderedSame }).count
          == 1
      {
        links[item.id] = matches[0].id
      }
    }
    if links != cache.profiles { try change { $0.profiles = links } }
  }
}
