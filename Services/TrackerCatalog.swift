import Foundation
import Security

enum CatalogKind: String, Codable { case clients, projects }
struct CatalogItem: Identifiable, Codable, Hashable {
  let id: UUID
  var name: String
  var client_id: UUID?
  var is_archived: Bool?
  var color: String?
  var spent_time: Int?
  var last_worked_at: String?
  var notionPage: UUID?
}
struct CatalogRows: Codable {
  var clients: [CatalogItem] = []
  var projects: [CatalogItem] = []
  subscript(kind: CatalogKind) -> [CatalogItem] {
    get { kind == .clients ? clients : projects }
    set { if kind == .clients { clients = newValue } else { projects = newValue } }
  }
}
protocol CatalogTransport {
  func read() async throws -> CatalogRows
  func wake() async throws
  func create(_ kind: CatalogKind, name: String, client: UUID?) async throws -> CatalogItem
}

struct DemoTransport: CatalogTransport {
  let file: URL
  func read() async throws -> CatalogRows {
    try JSONDecoder().decode(CatalogRows.self, from: Data(contentsOf: file))
  }
  func wake() async throws {}
  func create(_ kind: CatalogKind, name: String, client: UUID?) async throws -> CatalogItem {
    var rows = try await read()
    guard !rows[kind].contains(where: { $0.name == name && $0.client_id == client }) else {
      throw CreationError("Une fiche porte déjà ce nom.")
    }
    let item = CatalogItem(id: UUID(), name: name, client_id: client, is_archived: false)
    rows[kind].append(item)
    try JSONEncoder().encode(rows).write(to: file, options: .atomic)
    return item
  }
}

struct TrackerAccount: Codable, Equatable {
  let address: URL
  let organization: UUID
  var key: String { address.absoluteString + "|" + organization.uuidString }
  init(address: String, organization: String) throws {
    guard let c = URLComponents(string: address.trimmingCharacters(in: .whitespacesAndNewlines)),
      let host = c.host, c.user == nil, c.password == nil, c.query == nil, c.fragment == nil,
      c.scheme == "https"
        || (c.scheme == "http" && ["127.0.0.1", "localhost", "[::1]"].contains(host)),
      let url = c.url,
      let id = UUID(uuidString: organization.trimmingCharacters(in: .whitespacesAndNewlines))
    else { throw CreationError("Indiquez l’adresse HTTPS de Tracker et l’UUID de l’organisation.") }
    self.address = url
    self.organization = id
  }
}
enum CatalogCredential {
  static func query(_ account: TrackerAccount) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: (Bundle.main.bundleIdentifier ?? "CreateVideo") + ".catalogue",
      kSecAttrAccount as String: account.key,
    ]
  }
  static func save(_ token: String, account: TrackerAccount) throws {
    let q = query(account)
    let data = Data(token.utf8)
    var code = SecItemUpdate(q as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    if code == errSecItemNotFound {
      var add = q
      add[kSecValueData as String] = data
      add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
      code = SecItemAdd(add as CFDictionary, nil)
    }
    guard code == errSecSuccess else {
      throw CreationError("Écriture dans le Trousseau impossible (\(code)).")
    }
  }
  static func read(_ account: TrackerAccount) throws -> String {
    var q = query(account)
    q[kSecReturnData as String] = true
    var item: CFTypeRef?
    guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let d = item as? Data,
      let value = String(data: d, encoding: .utf8)
    else { throw CreationError("Jeton Tracker indisponible dans le Trousseau.") }
    return value
  }
}
private final class NoCatalogRedirect: NSObject, URLSessionTaskDelegate {
  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void
  ) { completionHandler(nil) }
}
struct CatalogHTTPError: LocalizedError {
  let status: Int
  let message: String
  var errorDescription: String? { message }
}
struct TrackerTransport: CatalogTransport {
  let account: TrackerAccount
  let credential: () throws -> String
  private static let session: URLSession = {
    let c = URLSessionConfiguration.ephemeral
    c.httpShouldSetCookies = false
    c.timeoutIntervalForRequest = 12
    return URLSession(configuration: c, delegate: NoCatalogRedirect(), delegateQueue: nil)
  }()
  private struct Reply<T: Decodable>: Decodable {
    let data: T
    struct Links: Decodable { let next: String? }
    let links: Links?
  }
  private func request(_ path: String, page: Int? = nil, body: [String: Any]? = nil) async throws
    -> Data
  {
    let base = account.address.appendingPathComponent("api/v1/organizations/")
      .appendingPathComponent(account.organization.uuidString.lowercased()).appendingPathComponent(
        path)
    var c = URLComponents(url: base, resolvingAgainstBaseURL: false)!
    if let page {
      c.queryItems = [
        .init(name: "archived", value: "all"), .init(name: "page", value: String(page)),
      ]
    }
    var req = URLRequest(url: c.url!)
    req.setValue("Bearer " + (try credential()), forHTTPHeaderField: "Authorization")
    req.setValue("application/json", forHTTPHeaderField: "Accept")
    if let body {
      req.httpMethod = "POST"
      req.setValue("application/json", forHTTPHeaderField: "Content-Type")
      req.httpBody = try JSONSerialization.data(withJSONObject: body)
    }
    let (data, response) = try await Self.session.data(for: req)
    let status = (response as? HTTPURLResponse)?.statusCode ?? 0
    guard (200..<300).contains(status) else {
      let msg =
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["message"] as? String
      throw CatalogHTTPError(status: status, message: msg ?? "Tracker a répondu HTTP \(status).")
    }
    return data
  }
  private func list(_ kind: CatalogKind) async throws -> [CatalogItem] {
    var page = 1
    var all: [CatalogItem] = []
    while true {
      let data = try await request(kind.rawValue, page: page)
      let result = try JSONDecoder().decode(Reply<[CatalogItem]>.self, from: data)
      all += result.data
      if result.links?.next == nil { return all }
      page += 1
    }
  }
  func read() async throws -> CatalogRows {
    async let clients = list(.clients)
    async let projects = list(.projects)
    var rows = try await CatalogRows(clients: clients, projects: projects)
    struct Mapping: Decodable { let entity_id, page_id: UUID }
    // This endpoint additionally requires projects:view:all. Basic lists still work without it.
    if let data = try? await request("tracker/catalog/mappings"),
      let maps = try? JSONDecoder().decode(Reply<[Mapping]>.self, from: data)
    {
      let pages = Dictionary(
        maps.data.map { ($0.entity_id, $0.page_id) }, uniquingKeysWith: { first, _ in first })
      for i in rows.clients.indices { rows.clients[i].notionPage = pages[rows.clients[i].id] }
      for i in rows.projects.indices { rows.projects[i].notionPage = pages[rows.projects[i].id] }
    }
    return rows
  }
  func wake() async throws { _ = try await request("tracker/catalog/refresh", body: [:]) }
  func create(_ kind: CatalogKind, name: String, client: UUID?) async throws -> CatalogItem {
    var body: [String: Any] = ["name": name]
    if kind == .projects {
      body["client_id"] = client?.uuidString.lowercased() as Any? ?? NSNull()
      body["color"] = "#3933cf"
      body["is_public"] = true
      body["is_billable"] = true
    }
    return try JSONDecoder().decode(
      Reply<CatalogItem>.self, from: await request(kind.rawValue, body: body)
    ).data
  }
}
