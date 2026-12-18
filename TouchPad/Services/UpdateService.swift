import Foundation
import AppKit

struct GitHubReleaseInfo: Equatable {
    let version: String
    let tagName: String
    let releaseNotes: String
    let htmlURL: URL
    let downloadURL: URL?
}

enum UpdateCheckState: Equatable {
    case idle
    case checking
    case upToDate(currentVersion: String)
    case updateAvailable(GitHubReleaseInfo)
    case notConfigured
    case failed(String)
}

@MainActor
final class UpdateService: ObservableObject {
    @Published var state: UpdateCheckState = .idle

    var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    var githubRepoSlug: String {
        (Bundle.main.infoDictionary?["TouchPadGitHubRepo"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    }

    var isRepoConfigured: Bool {
        let slug = githubRepoSlug
        return !slug.isEmpty && slug.contains("/") && !slug.contains("YOUR_GITHUB_USERNAME")
    }

    func checkForUpdates() async {
        guard isRepoConfigured else {
            state = .notConfigured
            return
        }

        state = .checking
        guard let url = URL(string: "https://api.github.com/repos/\(githubRepoSlug)/releases/latest") else {
            state = .failed("Invalid repository URL.")
            return
        }

        var request = URLRequest(url: url)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 12

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, http.statusCode == 404 {
                state = .upToDate(currentVersion: currentVersion)
                return
            }
            let decoded = try JSONDecoder().decode(GitHubReleasePayload.self, from: data)
            let remoteVersion = decoded.tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            let htmlURL = URL(string: decoded.htmlURL) ?? URL(string: "https://github.com/\(githubRepoSlug)/releases")!
            let zipAsset = decoded.assets.first { $0.name.hasSuffix(".dmg") } ?? decoded.assets.first { $0.name.hasSuffix(".zip") }
            let downloadURL = zipAsset.flatMap { URL(string: $0.browserDownloadURL) }

            if Self.isVersion(remoteVersion, newerThan: currentVersion) {
                state = .updateAvailable(GitHubReleaseInfo(
                    version: remoteVersion,
                    tagName: decoded.tagName,
                    releaseNotes: decoded.body ?? "",
                    htmlURL: htmlURL,
                    downloadURL: downloadURL
                ))
            } else {
                state = .upToDate(currentVersion: currentVersion)
            }
        } catch {
            state = .failed("Could not reach GitHub Releases.")
        }
    }

    func openDownload(_ release: GitHubReleaseInfo) {
        NSWorkspace.shared.open(release.downloadURL ?? release.htmlURL)
    }

    nonisolated static func isVersion(_ remote: String, newerThan local: String) -> Bool {
        let rParts = remote.split(separator: ".").compactMap { Int($0) }
        let lParts = local.split(separator: ".").compactMap { Int($0) }
        let count = max(rParts.count, lParts.count)
        for i in 0..<count {
            let r = i < rParts.count ? rParts[i] : 0
            let l = i < lParts.count ? lParts[i] : 0
            if r != l { return r > l }
        }
        return false
    }
}

private struct GitHubReleasePayload: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: String

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }

    let tagName: String
    let htmlURL: String
    let body: String?
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case body
        case assets
    }
}
