import Foundation

struct GithubRelease: Decodable {
    struct Asset: Decodable {
        let name, state, browser_download_url: String
    }
    let tagName: String
    let body: String?
    let draft, prerelease: Bool
    let assets: [Asset]
    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case body, draft, prerelease, assets
    }
}
