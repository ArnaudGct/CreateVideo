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
            return MacRelease(version: version, download: url)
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
        return MacRelease(version: version, download: download.url!)
    }
}

enum UpdateNotice: Identifiable, Equatable {
    case available(PublishedVersion), current, noRelease, unavailable, downloadFailed

    var id: String {
        switch self {
        case .available(let version): return version.text
        case .current: return "current"
        case .noRelease: return "noRelease"
        case .unavailable: return "unavailable"
        case .downloadFailed: return "downloadFailed"
        }
    }
}

@MainActor
final class UpdateManager: ObservableObject {
    @Published var notice: UpdateNotice?
    let installed: String
    private let feed: ReleaseFeed
    private let defaults: UserDefaults
    @Published private(set) var checking = false
    private var requestedManually = false
    private var nextCheck = Date.distantPast

    init(feed: ReleaseFeed, installed: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
         defaults: UserDefaults = .standard) {
        self.feed = feed
        self.installed = installed
        self.defaults = defaults
    }

    private func isNewer(_ remote: PublishedVersion) throws -> Bool {
        let components = installed.components(separatedBy: "-")
        guard let local = PublishedVersion(components[0]) else { throw URLError(.cannotParseResponse) }
        return remote > local || (remote == local && components.count > 1)
    }

    func check(manual: Bool = false) async {
        if checking {
            if manual { requestedManually = true }
            return
        }
        guard notice == nil, manual || Date() >= nextCheck else { return }
        requestedManually = manual
        checking = true
        defer { checking = false }
        do {
            let release = try await feed.latest()
            nextCheck = Date().addingTimeInterval(6 * 3600)
            guard let release else {
                if requestedManually { notice = .noRelease }
                return
            }
            if try isNewer(release.version) {
                let until = defaults.object(forKey: "deferMacUpdateUntil") as? Date ?? .distantPast
                if requestedManually || defaults.string(forKey: "deferMacUpdateVersion") != release.version.text || Date() >= until {
                    notice = .available(release.version)
                }
            } else if requestedManually { notice = .current }
        } catch {
            nextCheck = Date().addingTimeInterval(10 * 60)
            if requestedManually { notice = .unavailable }
        }
    }

    func downloadLatest(offered: PublishedVersion, open: (URL) -> Bool) async {
        guard !checking else { return }
        checking = true
        defer { checking = false }
        do {
            guard let release = try await feed.latest() else { notice = .noRelease; return }
            guard try isNewer(release.version) else { notice = .current; return }
            guard release.version >= offered, open(release.download) else { notice = .downloadFailed; return }
            remindLater(release.version)
        } catch { notice = .unavailable }
    }

    func remindLater(_ version: PublishedVersion) {
        defaults.set(version.text, forKey: "deferMacUpdateVersion")
        defaults.set(Date().addingTimeInterval(86400), forKey: "deferMacUpdateUntil")
    }
}
