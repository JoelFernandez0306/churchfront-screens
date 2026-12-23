import Foundation

/// Gathers the media a library uses into its own Media folder: every
/// image, video and sound a presentation or the show points to outside that
/// folder is copied in, every reference is moved to the copy, and each file is
/// added to the media bin. Afterwards the library no longer depends on where
/// the files came from (ProPresenter's workspace, a Downloads folder). The
/// originals are only read, never moved or deleted.
@MainActor
enum MediaCollect {
    struct Report { var copied: [String] = []; var missing: [String] = []; var addedToBin = 0; var presentations = 0 }

    static func run(addToBin: Bool = true) -> Report {
        let store = Store.shared
        let copier = MediaCopier(into: store.mediaDir)
        var r = Report()

        /// Every MediaRef anywhere in a value, found in its JSON: an object with
        /// a path and a kind. Colours ("#...") and live inputs are left alone.
        func rewrite<T: Codable>(_ value: T) -> T? {
            let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            guard let data = try? enc.encode(value), let obj = try? JSONSerialization.jsonObject(with: data) else { return nil }
            var changed = false
            func walk(_ o: Any) -> Any {
                if var d = o as? [String: Any] {
                    if let p = d["path"] as? String, let k = d["kind"] as? String, ["image", "video", "audio"].contains(k),
                       let np = copier.copy(p) {
                        d["path"] = np; changed = true
                    }
                    for (k, v) in d where k != "path" { d[k] = walk(v) }
                    return d
                }
                if let a = o as? [Any] { return a.map(walk) }
                return o
            }
            let out = walk(obj)
            guard changed, let back = try? JSONSerialization.data(withJSONObject: out) else { return nil }
            return try? dec.decode(T.self, from: back)
        }

        for p in store.presentations {
            if let q = rewrite(p) { store.update(q); r.presentations += 1 }
        }
        if let s = rewrite(store.show) { store.editShow { $0 = s } }

        r.copied = copier.copied
        r.missing = copier.missing + copier.failed
        if addToBin {
            for path in Set(copier.moved.values).sorted() where !store.show.media.contains(where: { $0.path == path }) {
                if let m = MediaRef.from(url: URL(fileURLWithPath: path)) {
                    store.editShow { $0.media.append(m) }
                    r.addedToBin += 1
                }
            }
        }
        return r
    }
}

/// Copies media files into a library's Media folder, each once, and says where each went. Used from one task
/// at a time, on any thread, so a large library can be copied without holding up the app.
final class MediaCopier: @unchecked Sendable {
    private let dir: URL
    private let fm = FileManager.default
    private(set) var moved: [String: String] = [:]     // old path -> new path
    private(set) var copied: [String] = []             // names of the files copied in
    private(set) var missing: [String] = []            // not on this Mac
    private(set) var failed: [String] = []             // there, but the copy did not work (a full disk)

    /// Room always left on the disk, so an import never fills it.
    private let spare: Int64 = 2_000_000_000

    init(into folder: URL) {
        dir = folder.standardizedFileURL
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    /// The path of the copy, or nil when the file is already in the library or can't be copied.
    func copy(_ old: String) -> String? {
        if let done = moved[old] { return done }
        let src = URL(fileURLWithPath: old).standardizedFileURL
        guard !src.path.hasPrefix(dir.path + "/") else { return nil }      // already in the library
        guard fm.fileExists(atPath: src.path) else {
            if !missing.contains(old) { missing.append(old) }
            return nil
        }
        // Same name already here: the same file is reused, a different one gets a number.
        var dest = dir.appendingPathComponent(src.lastPathComponent)
        var n = 2
        while fm.fileExists(atPath: dest.path), !same(dest, src) {
            dest = dir.appendingPathComponent("\(src.deletingPathExtension().lastPathComponent) \(n).\(src.pathExtension)")
            n += 1
        }
        if !fm.fileExists(atPath: dest.path) {
            guard hasRoom(for: src) else { fail(old); return nil }
            do { try fm.copyItem(at: src, to: dest) } catch {
                try? fm.removeItem(at: dest)                               // a half-written copy
                fail(old)
                return nil
            }
            copied.append(dest.lastPathComponent)
        }
        moved[old] = dest.path
        return dest.path
    }

    private func fail(_ path: String) { if !failed.contains(path) { failed.append(path) } }

    /// A copy keeps its original's size and date, so those settle it without reading a long video through.
    private func same(_ a: URL, _ b: URL) -> Bool {
        guard let x = try? fm.attributesOfItem(atPath: a.path), let y = try? fm.attributesOfItem(atPath: b.path),
              let sx = x[.size] as? Int64, let sy = y[.size] as? Int64, sx == sy else { return false }
        if let dx = x[.modificationDate] as? Date, let dy = y[.modificationDate] as? Date,
           sx > 50_000_000, abs(dx.timeIntervalSince(dy)) < 1 { return true }
        return fm.contentsEqual(atPath: a.path, andPath: b.path)
    }

    private func hasRoom(for src: URL) -> Bool {
        guard let size = (try? fm.attributesOfItem(atPath: src.path))?[.size] as? Int64,
              let free = (try? fm.attributesOfFileSystem(forPath: dir.path))?[.systemFreeSize] as? Int64 else { return true }
        return size + spare < free
    }
}
