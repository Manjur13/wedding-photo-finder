import SwiftUI
import AppKit
import UniformTypeIdentifiers

final class PhotoRecord {
    let url: URL
    let faces: [DetectedFace]
    init(url: URL, faces: [DetectedFace]) {
        self.url = url
        self.faces = faces
    }
}

struct FaceSample: Identifiable {
    let id = UUID()
    let thumb: NSImage
    let vector: [Float]
}

struct Person: Identifiable {
    let id = UUID()
    var name: String
    var samples: [FaceSample]
    let hue: Double
}

enum MatchMode: String, CaseIterable, Identifiable {
    case any = "Any of them"
    case all = "All together"
    var id: String { rawValue }
}

struct MatchResult: Identifiable, Equatable {
    let url: URL
    let score: Float
    /// Where the matched face is, in 0...1 coordinates from the top-left. Used to crop thumbnails around it.
    var focus: CGPoint? = nil
    var id: URL { url }
}

struct PickFace: Identifiable {
    let id = UUID()
    let thumb: NSImage
    let vector: [Float]
}

struct PendingPick: Identifiable {
    let id = UUID()
    let sourceName: String
    let faces: [PickFace]
    let targetPerson: UUID?
}

struct ExportJob: Identifiable, Equatable {
    enum Kind { case album, zip, enhance }
    let id = UUID()
    let kind: Kind
    var done = 0
    let total: Int
    var file: URL?
    var fileSize: Int64?
}

struct Toast: Identifiable, Equatable {
    enum Kind { case success, info, warning }
    let id = UUID()
    let kind: Kind
    let title: String
    let detail: String?
}

@MainActor
final class AppModel: ObservableObject {
    /// Tuned on the real wedding photos: the same person scores ≤ ~0.70, other people ≥ ~0.80.
    static let defaultThreshold = 0.75
    /// Photos this far past the cutoff are shown as "maybe" (side profiles, faces partly hidden).
    static let maybeBand: Float = 0.13

    // Library
    @Published private(set) var folders: [URL] = []
    @Published private(set) var indexingFolder: URL?
    @Published private(set) var records: [PhotoRecord] = []
    @Published private(set) var facesTotal = 0
    @Published private(set) var isIndexing = false
    @Published private(set) var progressDone = 0
    @Published private(set) var progressTotal = 0
    @Published private(set) var etaSeconds: Double?

    // Search
    @Published var people: [Person] = [] { didSet { peopleChanged() } }
    @Published var mode: MatchMode = .any { didSet { refilter() } }
    @Published var threshold: Double = AppModel.defaultThreshold { didSet { refilter() } }
    @Published private(set) var results: [MatchResult] = []
    @Published private(set) var maybeResults: [MatchResult] = []
    @Published private(set) var personCounts: [UUID: Int] = [:]

    // Selection: strong matches start selected, "maybe" ones start unselected.
    @Published private var deselected: Set<URL> = []
    @Published private var extraSelected: Set<URL> = []
    private var strongSet: Set<URL> = []

    // UI state
    @Published var pendingPick: PendingPick?
    @Published var toast: Toast?
    @Published var previewURL: URL?
    @Published private(set) var isAnalyzingReference = false
    @Published var exportJob: ExportJob?
    @Published var showAlbumSheet = false
    /// Photographer-style touch-up for everything shared (and the album). Remembered between launches.
    @Published var enhancePhotos: Bool = UserDefaults.standard.object(forKey: "enhancePhotos") as? Bool ?? true {
        didSet { UserDefaults.standard.set(enhancePhotos, forKey: "enhancePhotos") }
    }
    private var exportCancel: ExportCancel?

    private var scores: [URL: [UUID: Float]] = [:]
    private var sampleSignature: [UUID: [UUID]] = [:]
    private var indexTask: Task<Void, Never>?
    private var scoreTask: Task<Void, Never>?
    private var toastTask: Task<Void, Never>?
    private var personCounter = 0
    private var indexStart: Date?
    private var processedThisRun = 0
    private var queue: [URL] = []

    // MARK: - Selection

    func isSelected(_ url: URL) -> Bool {
        strongSet.contains(url) ? !deselected.contains(url) : extraSelected.contains(url)
    }

    var selectedURLs: [URL] {
        results.map(\.url).filter { !deselected.contains($0) } + maybeResults.map(\.url).filter { extraSelected.contains($0) }
    }

    var selectedCount: Int { selectedURLs.count }

    func toggle(_ url: URL) {
        if strongSet.contains(url) {
            if deselected.contains(url) { deselected.remove(url) } else { deselected.insert(url) }
        } else {
            if extraSelected.contains(url) { extraSelected.remove(url) } else { extraSelected.insert(url) }
        }
    }

    func selectAll() {
        deselected = []
        extraSelected = Set(maybeResults.map(\.url))
    }

    func selectMatchesOnly() {
        deselected = []
        extraSelected = []
    }

    func selectNone() {
        deselected = strongSet
        extraSelected = []
    }

    func selectAllMaybe() {
        extraSelected.formUnion(maybeResults.map(\.url))
    }

    var allVisible: [URL] { results.map(\.url) + maybeResults.map(\.url) }

    // MARK: - Library (one or more folders)

    var hasLibrary: Bool { !folders.isEmpty }

    /// Choose one or more folders to add (⌘-click to pick several at once).
    func chooseLibrary() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        panel.prompt = folders.isEmpty ? "Use These Folders" : "Add Folders"
        panel.message = folders.isEmpty
            ? "Choose the pendrive or folders with the wedding photos (⌘-click to pick several)"
            : "Add more folders to search (⌘-click to pick several)"
        if panel.runModal() == .OK { addFolders(panel.urls) }
    }

    func setLibrary(_ url: URL) { addFolders([url]) }

    func addFolders(_ urls: [URL]) {
        var added = 0
        for raw in urls {
            let url = raw.standardizedFileURL
            if let parent = folders.first(where: { Self.folder($0, contains: url) }) {
                showToast(.info, "Already included",
                          parent == url ? "“\(url.lastPathComponent)” is already in the list"
                                        : "“\(url.lastPathComponent)” is inside “\(parent.lastPathComponent)”")
                continue
            }
            // A new folder that holds folders already added replaces them (their scanned photos are kept).
            let inner = folders.filter { Self.folder(url, contains: $0) }
            folders.removeAll { inner.contains($0) }
            queue.removeAll { inner.contains($0) }
            folders.append(url)
            queue.append(url)
            added += 1
        }
        if added > 0 { startQueueIfNeeded() }
    }

    func removeFolder(_ url: URL) {
        folders.removeAll { $0 == url }
        queue.removeAll { $0 == url }
        if indexingFolder == url {
            indexTask?.cancel()
            indexTask = nil
            indexingFolder = nil
            isIndexing = false
        }
        let prefix = url.path + "/"
        let gone = Set(records.lazy.map(\.url).filter { $0.standardizedFileURL.path.hasPrefix(prefix) })
        records.removeAll { gone.contains($0.url) }
        facesTotal = records.reduce(0) { $0 + $1.faces.count }
        for u in gone { scores[u] = nil }
        deselected.subtract(gone)
        extraSelected.subtract(gone)
        if let p = previewURL, gone.contains(p) { previewURL = nil }
        refilter()
        if !queue.isEmpty { startQueueIfNeeded() }
        showToast(.info, "Removed “\(url.lastPathComponent)”", "\(gone.count) photos taken out of the search")
    }

    func photoCount(in folder: URL) -> Int {
        let prefix = folder.path + "/"
        return records.reduce(0) { $0 + ($1.url.standardizedFileURL.path.hasPrefix(prefix) ? 1 : 0) }
    }

    /// Scans every folder again (new or changed photos only, thanks to the cache).
    func rescan() {
        indexTask?.cancel()
        indexTask = nil
        isIndexing = false
        indexingFolder = nil
        records = []
        facesTotal = 0
        scores = [:]
        results = []
        maybeResults = []
        strongSet = []
        deselected = []
        extraSelected = []
        personCounts = [:]
        queue = folders
        startQueueIfNeeded()
    }

    private static func folder(_ a: URL, contains b: URL) -> Bool {
        b.path == a.path || b.path.hasPrefix(a.path.hasSuffix("/") ? a.path : a.path + "/")
    }

    private func startQueueIfNeeded() {
        guard !isIndexing, !queue.isEmpty else { return }
        isIndexing = true
        progressDone = 0
        progressTotal = 0
        etaSeconds = nil
        indexStart = Date()
        processedThisRun = 0
        indexTask = Task { [weak self] in
            while let self, !Task.isCancelled, !self.queue.isEmpty {
                let root = self.queue.removeFirst()
                self.indexingFolder = root
                await self.runIndex(root)
            }
            guard let self, !Task.isCancelled else { return }
            self.isIndexing = false
            self.indexingFolder = nil
            self.etaSeconds = nil
            if self.processedThisRun > 0 {
                self.showToast(.success, "Scan complete",
                               "\(self.records.count.formatted) photos · \(self.facesTotal.formatted) faces found")
            }
        }
    }

    private func runIndex(_ root: URL) async {
        let files = await Task.detached(priority: .userInitiated) { FaceEngine.listImages(in: root) }.value
        var cache = await Task.detached(priority: .userInitiated) { IndexCache.load(root: root) }.value
        guard !Task.isCancelled else { return }

        // Skip photos already scanned from another folder in the list.
        let known = Set(records.map { $0.url.standardizedFileURL.path })
        let fresh = files.filter { !known.contains($0.url.standardizedFileURL.path) }
        progressTotal += fresh.count
        let rootPath = root.standardizedFileURL.path
        var todo: [ImageFile] = []
        var ready: [PhotoRecord] = []
        for f in fresh {
            if let c = cache[IndexCache.key(f.url, rootPath: rootPath)], c.m == f.modified {
                ready.append(PhotoRecord(url: f.url, faces: c.faces))
            } else {
                todo.append(f)
            }
        }
        add(ready)
        progressDone += ready.count

        let workers = max(2, min(6, ProcessInfo.processInfo.activeProcessorCount / 2))
        await withTaskGroup(of: (ImageFile, [DetectedFace]).self) { group in
            var next = 0
            while next < min(workers, todo.count) {
                let f = todo[next]; next += 1
                group.addTask { (f, FaceEngine.analyzeFile(f.url)) }
            }
            var batch: [PhotoRecord] = []
            var unsaved = 0
            while let result = await group.next() {
                if Task.isCancelled { group.cancelAll(); return }
                let (file, faces) = result
                batch.append(PhotoRecord(url: file.url, faces: faces))
                cache[IndexCache.key(file.url, rootPath: rootPath)] = CachedPhoto(modified: file.modified, faces: faces)
                progressDone += 1
                processedThisRun += 1
                updateETA()
                unsaved += 1
                if batch.count >= 12 { add(batch); batch = [] }
                if unsaved >= 300 {
                    let snapshot = cache
                    unsaved = 0
                    Task.detached(priority: .background) { IndexCache.save(snapshot, root: root) }
                }
                if next < todo.count {
                    let f = todo[next]; next += 1
                    group.addTask { (f, FaceEngine.analyzeFile(f.url)) }
                }
            }
            add(batch)
        }
        guard !Task.isCancelled else { return }
        if !todo.isEmpty {
            let finalCache = cache
            await Task.detached(priority: .utility) { IndexCache.save(finalCache, root: root) }.value
        }
    }

    private func updateETA() {
        guard let start = indexStart, processedThisRun >= 6 else { return }
        let rate = Double(processedThisRun) / Date().timeIntervalSince(start)
        guard rate > 0 else { return }
        etaSeconds = Double(progressTotal - progressDone) / rate
    }

    private func add(_ new: [PhotoRecord]) {
        guard !new.isEmpty, !Task.isCancelled else { return }
        records.append(contentsOf: new)
        facesTotal += new.reduce(0) { $0 + $1.faces.count }
        let prints = personPrints()
        guard !prints.isEmpty else { return }
        for r in new { scores[r.url] = FaceEngine.score(r.faces, prints) }
        refilter()
    }

    // MARK: - People

    func addPersonFromPhoto(target: UUID? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = false
        panel.message = target == nil
            ? "Choose a photo of the person (or group) you want to find"
            : "Choose another photo of this person — more photos give better results"
        if let lib = folders.first { panel.directoryURL = lib }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        loadReference(url, target: target)
    }

    func loadReference(_ url: URL, target: UUID?) {
        analyzeReference(name: url.lastPathComponent, target: target) { FaceEngine.analyzeReference(url) }
    }

    func loadReference(image: CGImage, name: String, target: UUID?) {
        analyzeReference(name: name, target: target) { FaceEngine.analyzeReference(image: image, allowWholeImage: true) }
    }

    private func analyzeReference(name: String, target: UUID?, _ work: @escaping @Sendable () -> [ReferenceFace]) {
        previewURL = nil
        isAnalyzingReference = true
        Task {
            let faces = await Task.detached(priority: .userInitiated) { work() }.value
            isAnalyzingReference = false
            guard !faces.isEmpty else {
                showToast(.warning, "No face found", "Try a picture where the face is clear and facing the camera.")
                return
            }
            let picks = faces.map { PickFace(thumb: NSImage(cgImage: $0.thumb, size: .zero), vector: $0.vector) }
            if picks.count == 1 {
                apply(picks, target: target)
            } else {
                pendingPick = PendingPick(sourceName: name, faces: picks, targetPerson: target)
            }
        }
    }

    // MARK: - Paste a face (⌘V)

    /// ⌘V: uses an image on the clipboard (⌘⌃⇧4 screenshot, copied photo), a copied image file,
    /// or — if the clipboard has neither — the newest screenshot saved in the last few minutes (⌘⇧4).
    func pasteFace() {
        let pb = NSPasteboard.general
        let imageTypes: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "webp"]
        if let urls = pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let url = urls.first(where: { imageTypes.contains($0.pathExtension.lowercased()) }) {
            loadReference(url, target: nil)
            return
        }
        if let image = NSImage(pasteboard: pb), let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            loadReference(image: cg, name: "the pasted picture", target: nil)
            return
        }
        if let shot = Self.recentScreenshot(), let cg = FaceEngine.loadImage(shot, maxPixel: FaceEngine.analysisMaxPixel) {
            loadReference(image: cg, name: shot.lastPathComponent, target: nil)
            return
        }
        showToast(.info, "Nothing to paste",
                  "Take a screenshot of the face with ⌘⌃⇧4 (copies it), then press ⌘V here.")
    }

    /// Newest screenshot file from the last 3 minutes, in the folder macOS saves screenshots to.
    static func recentScreenshot() -> URL? {
        let fm = FileManager.default
        var dir = fm.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        if let custom = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location") {
            dir = URL(fileURLWithPath: (custom as NSString).expandingTildeInPath)
        }
        let keys: [URLResourceKey] = [.creationDateKey]
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else { return nil }
        let cutoff = Date().addingTimeInterval(-180)
        return files
            .filter { ["png", "jpg", "jpeg", "heic"].contains($0.pathExtension.lowercased()) }
            .compactMap { url -> (URL, Date)? in
                guard let d = (try? url.resourceValues(forKeys: Set(keys)))?.creationDate, d > cutoff else { return nil }
                return (url, d)
            }
            .max { $0.1 < $1.1 }?.0
    }

    func apply(_ chosen: [PickFace], target: UUID?) {
        guard !chosen.isEmpty else { return }
        var updated = people
        if let target, let i = updated.firstIndex(where: { $0.id == target }) {
            updated[i].samples += chosen.map { FaceSample(thumb: $0.thumb, vector: $0.vector) }
            showToast(.success, "Added another photo of \(updated[i].name)", "Results updated")
        } else {
            for c in chosen {
                personCounter += 1
                let hue = (0.94 + Double(personCounter - 1) * 0.19).truncatingRemainder(dividingBy: 1)
                updated.append(Person(name: "Person \(personCounter)",
                                      samples: [FaceSample(thumb: c.thumb, vector: c.vector)],
                                      hue: hue))
            }
        }
        people = updated
    }

    func removePerson(_ id: UUID) {
        people.removeAll { $0.id == id }
    }

    func removeAllPeople() {
        people = []
    }

    private func personPrints() -> [PersonPrints] {
        people.map { PersonPrints(id: $0.id, vectors: $0.samples.map(\.vector)) }
    }

    private func peopleChanged() {
        let sig = Dictionary(uniqueKeysWithValues: people.map { ($0.id, $0.samples.map(\.id)) })
        guard sig != sampleSignature else { return }   // only a name changed
        sampleSignature = sig
        deselected = []
        extraSelected = []
        rescoreAll()
    }

    private func rescoreAll() {
        scoreTask?.cancel()
        let prints = personPrints()
        guard !prints.isEmpty else {
            scores = [:]
            refilter()
            return
        }
        refilter()
        let snapshot = records
        scoreTask = Task { [weak self] in
            let computed = await Task.detached(priority: .userInitiated) { () -> [URL: [UUID: Float]] in
                var out: [URL: [UUID: Float]] = [:]
                for r in snapshot { out[r.url] = FaceEngine.score(r.faces, prints) }
                return out
            }.value
            guard let self, !Task.isCancelled else { return }
            self.scores.merge(computed) { _, new in new }
            self.refilter()
        }
    }

    private func refilter() {
        let ids = people.map(\.id)
        guard !ids.isEmpty else {
            results = []; maybeResults = []; strongSet = []; personCounts = [:]
            return
        }
        let t = Float(threshold)
        let maybeLimit = t + Self.maybeBand
        let allVectors = people.flatMap { $0.samples.map(\.vector) }
        var strong: [MatchResult] = []
        var maybe: [MatchResult] = []
        var counts: [UUID: Int] = [:]
        for r in records {
            guard let s = scores[r.url] else { continue }
            let vals = ids.compactMap { s[$0] }
            guard vals.count == ids.count else { continue }
            for id in ids where (s[id] ?? .infinity) <= t { counts[id, default: 0] += 1 }

            let key: Float?
            switch mode {
            case .any: key = vals.min()
            case .all: key = r.faces.count >= ids.count ? vals.max() : nil
            }
            guard let k = key, k <= maybeLimit else { continue }
            let result = MatchResult(url: r.url, score: k, focus: Self.focus(of: r, vectors: allVectors))
            if k <= t { strong.append(result) } else { maybe.append(result) }
        }
        strong.sort { $0.score < $1.score }
        maybe.sort { $0.score < $1.score }
        if strong != results { results = strong }
        if maybe != maybeResults { maybeResults = maybe }
        strongSet = Set(strong.map(\.url))
        personCounts = counts
    }

    /// Center of the face that best matches any of the people being searched for.
    private static func focus(of record: PhotoRecord, vectors: [[Float]]) -> CGPoint? {
        var best: (Float, CGRect)?
        for f in record.faces {
            for v in vectors {
                let d = FaceEngine.distance(f.vector, v)
                if best == nil || d < best!.0 { best = (d, f.box) }
            }
        }
        guard let box = best?.1 else { return nil }
        return CGPoint(x: box.midX, y: 1 - box.midY)   // Vision is bottom-left; flip to top-left
    }

    // MARK: - Preview

    func showPreview(_ url: URL) { previewURL = url }

    func stepPreview(_ delta: Int) {
        let all = allVisible
        guard let cur = previewURL, let i = all.firstIndex(of: cur) else { return }
        let j = i + delta
        if all.indices.contains(j) { previewURL = all[j] }
    }

    // MARK: - Toasts

    func showToast(_ kind: Toast.Kind, _ title: String, _ detail: String? = nil) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.4, dampingFraction: 0.8)) {
            toast = Toast(kind: kind, title: title, detail: detail)
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.3)) { self?.toast = nil }
        }
    }

    // MARK: - Sharing

    static let whatsAppIDs = ["net.whatsapp.WhatsApp", "desktop.WhatsApp", "WhatsApp"]
    var whatsAppURL: URL? {
        Self.whatsAppIDs.lazy.compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }.first
    }

    func sendOnWhatsApp() {
        prepared(selectedURLs) { [weak self] urls in
            guard let self else { return }
            self.copyToClipboard(urls)
            let n = "\(urls.count) photo\(urls.count == 1 ? "" : "s")"
            if let app = self.whatsAppURL {
                NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
                self.showToast(.success, "\(n) copied — WhatsApp is opening", "Open the chat, press ⌘V, then Send.")
            } else {
                self.showToast(.info, "\(n) copied", "WhatsApp isn't installed. Paste (⌘V) into WhatsApp Web or any chat.")
            }
        }
    }

    /// Share sheet (AirDrop, Messages, Mail…) with the touched-up photos when touch-up is on.
    func shareSelected() {
        prepared(selectedURLs) { urls in
            guard let view = NSApp.keyWindow?.contentView else { return }
            let picker = NSSharingServicePicker(items: urls)
            picker.show(relativeTo: CGRect(x: view.bounds.midX + 120, y: 30, width: 1, height: 1), of: view, preferredEdge: .maxY)
        }
    }

    /// Runs `action` with the photos to share: the originals, or touched-up copies (made with a progress card).
    func prepared(_ urls: [URL], then action: @escaping @MainActor ([URL]) -> Void) {
        guard !urls.isEmpty, exportJob == nil else { return }
        guard enhancePhotos else { action(urls); return }
        let cancel = ExportCancel()
        exportCancel = cancel
        let job = ExportJob(kind: .enhance, total: urls.count)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { exportJob = job }
        let jobID = job.id
        Task {
            let out = await Task.detached(priority: .userInitiated) { () -> [URL] in
                var result = urls
                var done = 0
                await withTaskGroup(of: (Int, URL?).self) { group in
                    var next = 0
                    func add() {
                        guard next < urls.count else { return }
                        let i = next; next += 1
                        group.addTask { cancel.isCancelled ? (i, nil) : (i, PhotoEnhancer.enhancedFile(for: urls[i])) }
                    }
                    for _ in 0..<3 { add() }
                    while let (i, u) = await group.next() {
                        if let u { result[i] = u }
                        done += 1
                        let d = done
                        await MainActor.run { [weak self] in
                            if self?.exportJob?.id == jobID { self?.exportJob?.done = d }
                        }
                        add()
                    }
                }
                return result
            }.value
            guard exportJob?.id == jobID, !cancel.isCancelled else { return }
            withAnimation { exportJob = nil }
            action(out)
        }
    }

    func copyToClipboard(_ urls: [URL]) {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(urls as [NSURL])
    }

    func copySelected() {
        prepared(selectedURLs) { [weak self] urls in
            self?.copyToClipboard(urls)
            self?.showToast(.success, "\(urls.count) photo\(urls.count == 1 ? "" : "s") copied", "Paste anywhere with ⌘V")
        }
    }

    func exportSelected() {
        let urls = selectedURLs
        guard !urls.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.prompt = "Copy Here"
        panel.message = "Choose where to copy the \(urls.count) selected photos"
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        prepared(urls) { [weak self] urls in self?.copyFiles(urls, to: dest) }
    }

    private func copyFiles(_ urls: [URL], to dest: URL) {
        showToast(.info, "Copying \(urls.count) photos…")
        Task {
            let copied = await Task.detached(priority: .userInitiated) { () -> Int in
                let fm = FileManager.default
                var n = 0
                for src in urls {
                    var target = dest.appendingPathComponent(src.lastPathComponent)
                    var i = 2
                    while fm.fileExists(atPath: target.path) {
                        let base = src.deletingPathExtension().lastPathComponent
                        target = dest.appendingPathComponent("\(base) (\(i)).\(src.pathExtension)")
                        i += 1
                    }
                    if (try? fm.copyItem(at: src, to: target)) != nil { n += 1 }
                }
                return n
            }.value
            NSWorkspace.shared.activateFileViewerSelecting([dest])
            showToast(copied == urls.count ? .success : .warning,
                      "Saved \(copied) of \(urls.count) photos",
                      "In “\(dest.lastPathComponent)”")
        }
    }

    // MARK: - Album & ZIP

    /// Names the user actually typed (not the "Person 1" placeholders).
    var chosenNames: [String] {
        people.map { $0.name.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("Person ") }
    }

    var exportBaseName: String {
        let names = chosenNames
        if names.isEmpty { return "Wedding Photos" }
        return "\(ListFormatter.localizedString(byJoining: names)) - Wedding Photos"
    }

    var coverFace: NSImage? { people.first?.samples.first?.thumb }

    func makeZip() {
        let urls = selectedURLs
        guard !urls.isEmpty, exportJob == nil else { return }
        let base = Self.safeFileName(exportBaseName)
        guard let dest = askSaveLocation(name: "\(base).zip", type: .zip, message: "Save the \(urls.count) photos as one ZIP file") else { return }
        prepared(urls) { [weak self] files in
            self?.runExport(.zip, count: files.count, dest: dest) { cancel, progress in
                try AlbumMaker.makeZip(files, to: dest, folderName: base, cancel: cancel, progress: progress)
            }
        }
    }

    func makeAlbum(_ options: AlbumOptions) {
        let urls = selectedURLs
        guard !urls.isEmpty, exportJob == nil else { return }
        let couple = options.coupleNames.isEmpty ? "Wedding Album" : "\(options.coupleNames) - Wedding Album"
        let who = options.madeFor.trimmingCharacters(in: .whitespaces)
        let name = who.isEmpty ? couple : "\(couple) - for \(who)"
        guard let dest = askSaveLocation(name: "\(Self.safeFileName(name)).pdf", type: .pdf,
                                         message: "Save the wedding album (\(urls.count) photos) as a PDF") else { return }
        let face = coverFace?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        runExport(.album, count: urls.count, dest: dest) { cancel, progress in
            try AlbumMaker.makePDF(urls, to: dest, options: options, coverFace: face, cancel: cancel, progress: progress)
        }
    }

    func cancelExport() {
        exportCancel?.cancel()
        withAnimation { exportJob = nil }
    }

    func closeExport() { withAnimation { exportJob = nil } }

    func sendExportOnWhatsApp() {
        guard let file = exportJob?.file else { return }
        copyToClipboard([file])
        if let app = whatsAppURL {
            NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration())
            showToast(.success, "\(file.lastPathComponent) copied — WhatsApp is opening", "Open the chat, press ⌘V, then Send.")
        } else {
            showToast(.info, "\(file.lastPathComponent) copied", "Paste (⌘V) into WhatsApp Web or any chat.")
        }
    }

    private func runExport(_ kind: ExportJob.Kind, count: Int, dest: URL,
                           _ work: @escaping @Sendable (ExportCancel, @escaping @Sendable (Int) -> Void) throws -> Void) {
        let cancel = ExportCancel()
        exportCancel = cancel
        let job = ExportJob(kind: kind, total: count)
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { exportJob = job }
        let jobID = job.id
        Task {
            let progress: @Sendable (Int) -> Void = { n in
                Task { @MainActor [weak self] in
                    guard let self, self.exportJob?.id == jobID, self.exportJob?.file == nil else { return }
                    self.exportJob?.done = n
                }
            }
            let result = await Task.detached(priority: .userInitiated) { () -> Error? in
                do { try work(cancel, progress); return nil } catch { return error }
            }.value
            guard exportJob?.id == jobID else { return }   // cancelled / closed
            if let error = result {
                withAnimation { exportJob = nil }
                if case ExportError.cancelled = error { return }
                showToast(.warning, "Couldn't make the \(kind == .album ? "album" : "ZIP")", error.localizedDescription)
                return
            }
            let size = (try? dest.resourceValues(forKeys: [.fileSizeKey]))?.fileSize.map(Int64.init)
            withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) {
                exportJob?.done = count
                exportJob?.file = dest
                exportJob?.fileSize = size
            }
        }
    }

    private func askSaveLocation(name: String, type: UTType, message: String) -> URL? {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [type]
        panel.canCreateDirectories = true
        panel.message = message
        panel.directoryURL = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
        return panel.runModal() == .OK ? panel.url : nil
    }

    private static func safeFileName(_ s: String) -> String {
        let cleaned = s.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespaces)
        return cleaned.isEmpty ? "Wedding Photos" : cleaned
    }
}
