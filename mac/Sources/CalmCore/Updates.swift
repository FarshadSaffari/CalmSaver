import Foundation

public enum Updates {
    private struct Release: Decodable {
        struct Asset: Decodable { let name: String }
        let tag_name: String
        let draft: Bool
        let assets: [Asset]
    }

    public static func parse(_ version: String) -> [Int]? {
        let parts = version.drop { $0 == "v" }.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return parts.count == 3 && !parts.contains(nil) ? parts.compactMap { $0 } : nil
    }

    /// The highest published version above `current` that has a Mac download, pre-releases included.
    public static func newer(in json: Data, than current: String) throws -> String? {
        let releases = try JSONDecoder().decode([Release].self, from: json)
        let versions = releases
            .filter { !$0.draft && $0.assets.contains { $0.name.lowercased().contains("mac") } }
            .compactMap { parse($0.tag_name) }
        guard let best = versions.max(by: { $0.lexicographicallyPrecedes($1) }),
              (parse(current) ?? [0, 0, 0]).lexicographicallyPrecedes(best) else { return nil }
        return best.map(String.init).joined(separator: ".")
    }
}
