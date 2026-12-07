import AppKit
import SwiftUI

struct PublishedVersion: Comparable {
    let parts: [Int]
    let text: String
    init?(_ tag: String) {
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let fields = version.split(separator: ".", omittingEmptySubsequences: false)
        let numbers = fields.compactMap { Int($0) }
        guard numbers.count == 3, fields.count == 3, numbers.allSatisfy({ $0 >= 0 }),
              numbers.map(String.init).joined(separator: ".") == version else { return nil }
        parts = numbers
        text = version
    }
    static func < (lhs: Self, rhs: Self) -> Bool { lhs.parts.lexicographicallyPrecedes(rhs.parts) }
}

struct MacRelease {
    let version: PublishedVersion
    let notes: String
    let download: URL
}

struct ReleaseFeed {
    let repository: String
    var read: (URL) async throws -> (Data, Int) = { url in
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 12)
        request.httpShouldHandleCookies = false
        request.setValue("CreateVideo-macOS", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    func latest() async throws -> MacRelease? {
        let endpoint = URL(string: "https://api.github.com/repos/" + repository + "/releases/latest")!
        if let (bytes, status) = try? await read(endpoint), status == 200,
           let item = try? JSONDecoder().decode(GithubRelease.self, from: bytes), !item.draft, !item.prerelease,
           let version = PublishedVersion(item.tagName),
           let asset = item.assets.first(where: { $0.name == "CreateVideo-v" + version.text + ".dmg" && $0.state == "uploaded" }),
           let url = URL(string: asset.browser_download_url), url.scheme == "https", url.host == "github.com",
           url.user == nil, url.password == nil, url.path == "/" + repository + "/releases/download/" + item.tagName + "/" + asset.name {
            return MacRelease(version: version, notes: item.body ?? "", download: url)
        }
        var endpointComponents = URLComponents(string: "https://tracker.arnaudgct.fr/createvideo-macos.json")!
        endpointComponents.queryItems = [URLQueryItem(name: "check", value: UUID().uuidString)]
        let (bytes, status) = try await read(endpointComponents.url!)
        guard status == 200 else { throw URLError(.badServerResponse) }
        let manifest = try JSONDecoder().decode([String: String?].self, from: bytes)
        guard let field = manifest["version"] else { throw URLError(.cannotParseResponse) }
        guard let text = field else { return nil }
        guard let version = PublishedVersion(text) else { throw URLError(.cannotParseResponse) }
        var download = URLComponents(string: "https://tracker.arnaudgct.fr/downloads/createvideo")!
        download.queryItems = [URLQueryItem(name: "minimum_version", value: version.text)]
        return MacRelease(version: version, notes: "", download: download.url!)
    }
}

@MainActor
final class UpdateManager: ObservableObject {
    @Published var latestVersion = ""
    @Published var releaseNotes = ""
    @Published var showUpdateSheet = false
    @Published private(set) var checking = false
    private var requestedManually = false
    private let feed: ReleaseFeed
    private let installed: String

    init(repoName: String) {
        feed = ReleaseFeed(repository: repoName)
        installed = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private func available() async throws -> MacRelease? {
        let components = installed.components(separatedBy: "-")
        guard let local = PublishedVersion(components[0]) else { throw URLError(.cannotParseResponse) }
        guard let release = try await feed.latest(),
              release.version > local || (release.version == local && components.count > 1) else { return nil }
        return release
    }

    func checkForUpdates(isManualCheck: Bool = false) {
        requestedManually = requestedManually || isManualCheck
        guard !checking else { return }
        checking = true
        Task {
            defer { checking = false; requestedManually = false }
            do {
                if let release = try await available() {
                    latestVersion = release.version.text
                    releaseNotes = release.notes
                    showUpdateSheet = true
                } else if requestedManually { message("CreateVideo est à jour (version " + installed + ").") }
            } catch {
                if requestedManually { message("La vérification auprès de GitHub et de Tracker est indisponible. Réessayez après avoir vérifié votre connexion.") }
            }
        }
    }

    func openUpdatePage() {
        guard !checking else { return }
        checking = true
        Task {
            defer { checking = false }
            do {
                guard let release = try await available() else {
                    showUpdateSheet = false
                    message("Aucune version plus récente n’est disponible.")
                    return
                }
                guard NSWorkspace.shared.open(release.download) else { throw URLError(.cannotOpenFile) }
                showUpdateSheet = false
            } catch { message("Le téléchargement n’a pas pu être ouvert. Réessayez dans quelques instants.") }
        }
    }

    private func message(_ text: String) {
        let alert = NSAlert()
        alert.messageText = "Mise à jour de CreateVideo"
        alert.informativeText = text
        alert.addButton(withTitle: "OK")
        if let window = NSApp.keyWindow { alert.beginSheetModal(for: window) }
        else { alert.runModal() }
    }
}
