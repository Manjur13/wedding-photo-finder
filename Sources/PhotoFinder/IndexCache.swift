import Foundation
import CryptoKit

/// Saves the face scan results so the pendrive only has to be scanned once.
/// Stored in ~/Library/Application Support/PhotoFinder/
struct CachedFace: Codable {
    var v: Data
    var x, y, w, h: Double
}

struct CachedPhoto: Codable {
    var m: Double
    var f: [CachedFace]

    init(modified: Double, faces: [DetectedFace]) {
        m = modified
        f = faces.map { face in
            CachedFace(
                v: face.vector.withUnsafeBufferPointer { Data(buffer: $0) },
                x: face.box.minX, y: face.box.minY, w: face.box.width, h: face.box.height
            )
        }
    }

    var faces: [DetectedFace] {
        f.map { c in
            DetectedFace(
                vector: c.v.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) },
                box: CGRect(x: c.x, y: c.y, width: c.w, height: c.h)
            )
        }
    }
}

enum IndexCache {
    static let version = 2   // 2 = FaceNet model

    static func fileURL(for root: URL) -> URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhotoFinder", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let hash = SHA256.hash(data: Data("\(version):\(root.standardizedFileURL.path)".utf8))
            .prefix(8).map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent("index-\(hash).plist")
    }

    static func key(_ url: URL, rootPath: String) -> String {
        let p = url.standardizedFileURL.path
        return p.hasPrefix(rootPath) ? String(p.dropFirst(rootPath.count)) : p
    }

    static func load(root: URL) -> [String: CachedPhoto] {
        guard let data = try? Data(contentsOf: fileURL(for: root)),
              let dict = try? PropertyListDecoder().decode([String: CachedPhoto].self, from: data) else { return [:] }
        return dict
    }

    static func save(_ cache: [String: CachedPhoto], root: URL) {
        let enc = PropertyListEncoder()
        enc.outputFormat = .binary
        guard let data = try? enc.encode(cache) else { return }
        try? data.write(to: fileURL(for: root), options: .atomic)
    }
}
