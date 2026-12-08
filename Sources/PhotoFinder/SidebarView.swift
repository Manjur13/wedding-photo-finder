import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct SidebarView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                BrandHeader()
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: "Photos")
                    LibraryCard()
                }
                VStack(alignment: .leading, spacing: 8) {
                    SectionLabel(text: "People", trailing: model.people.count > 1 ? AnyView(
                        Button("Clear") { withAnimation { model.removeAllPeople() } }
                            .buttonStyle(.plain).font(.caption).foregroundStyle(.secondary)
                    ) : nil)
                    ForEach($model.people) { $person in
                        PersonCard(person: $person)
                            .transition(.asymmetric(insertion: .scale(scale: 0.9).combined(with: .opacity), removal: .opacity))
                    }
                    AddPersonTile()
                }
                if model.people.count > 1 {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel(text: "Show photos with")
                        Picker("", selection: $model.mode) {
                            ForEach(MatchMode.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                    }
                    .transition(.opacity)
                }
                if !model.people.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionLabel(text: "Match sensitivity")
                        SensitivityCard()
                    }
                    .transition(.opacity)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 20)
            .animation(.spring(response: 0.4, dampingFraction: 0.85), value: model.people.map(\.id))
        }
        .scrollIndicators(.never)
    }
}

private struct BrandHeader: View {
    var body: some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Theme.brand)
                Image(systemName: "sparkles.rectangle.stack.fill")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
            }
            .frame(width: 36, height: 36)
            .shadow(color: Theme.rose.opacity(0.35), radius: 8, y: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text("Photo Finder")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Text("Find anyone in your wedding photos")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 4)
    }
}

// MARK: - Library

private struct LibraryCard: View {
    @EnvironmentObject var model: AppModel
    @State private var hover = false
    @State private var dropTargeted = false

    var body: some View {
        Group {
            if model.hasLibrary {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("\(model.records.count.formatted) photos · \(model.facesTotal.formatted) faces")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                        Spacer(minLength: 0)
                        Menu {
                            Button("Add Folders…") { model.chooseLibrary() }
                            Button("Rescan All") { model.rescan() }.disabled(model.isIndexing)
                        } label: {
                            Image(systemName: "ellipsis").frame(width: 22, height: 22)
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                    }
                    VStack(spacing: 4) {
                        ForEach(model.folders, id: \.self) { folder in
                            FolderRow(folder: folder)
                                .transition(.opacity.combined(with: .move(edge: .top)))
                        }
                    }
                    Button { model.chooseLibrary() } label: {
                        Label("Add another folder", systemImage: "plus.circle.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(Theme.rose)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8).padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Theme.rose.opacity(hover ? 0.12 : 0)))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hover = $0 }
                    .help("Add more folders or pendrives — ⌘-click to pick several")
                    if model.isIndexing {
                        ScanProgress()
                    }
                }
                .padding(12)
                .softCard()
                .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.folders)
            } else {
                Button { model.chooseLibrary() } label: {
                    HStack(spacing: 11) {
                        Image(systemName: "externaldrive.badge.plus")
                            .font(.system(size: 18))
                            .foregroundStyle(Theme.rose)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Choose pendrive or folders").font(.system(size: 13, weight: .semibold))
                            Text("Pick one or several — ⌘-click").font(.system(size: 11)).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Theme.rose.opacity(hover ? 0.12 : 0.06)))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Theme.rose.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hover = $0 }
            }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Theme.rose, lineWidth: 2)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            loadDroppedURLs(providers) { urls in
                model.addFolders(urls.filter { $0.hasDirectoryPath || isDirectory($0) })
            }
        }
    }
}

private struct FolderRow: View {
    @EnvironmentObject var model: AppModel
    let folder: URL
    @State private var hover = false

    private var isDrive: Bool {
        let parts = folder.pathComponents
        return parts.count == 3 && parts[1] == "Volumes"
    }

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Theme.warm)
                Image(systemName: isDrive ? "externaldrive.fill" : "folder.fill")
                    .foregroundStyle(.white).font(.system(size: 12, weight: .semibold))
            }
            .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 1) {
                Text(folder.lastPathComponent)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1).truncationMode(.middle)
                Group {
                    if model.indexingFolder == folder {
                        Text("Scanning…")
                    } else if model.isIndexing && model.photoCount(in: folder) == 0 {
                        Text("Waiting to scan")
                    } else {
                        Text("\(model.photoCount(in: folder).formatted) photos")
                    }
                }
                .font(.system(size: 10.5)).foregroundStyle(.secondary)
                .contentTransition(.numericText())
            }
            Spacer(minLength: 0)
            if model.indexingFolder == folder && !hover {
                ProgressView().controlSize(.mini)
            }
            if hover {
                Button { withAnimation { model.removeFolder(folder) } } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 14))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Remove this folder from the search")
            }
        }
        .padding(.horizontal, 6).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.primary.opacity(hover ? 0.06 : 0)))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .help(folder.path)
        .contextMenu {
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([folder]) }
            Button("Remove from Search", role: .destructive) { model.removeFolder(folder) }
        }
    }
}

struct ScanProgress: View {
    @EnvironmentObject var model: AppModel
    var compact = false

    private var fraction: Double {
        model.progressTotal == 0 ? 0 : Double(model.progressDone) / Double(model.progressTotal)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.08))
                    Capsule().fill(Theme.brand)
                        .frame(width: max(6, geo.size.width * fraction))
                        .animation(.easeOut(duration: 0.3), value: fraction)
                }
            }
            .frame(height: 6)
            HStack {
                Text(model.progressTotal == 0
                     ? "Looking for photos…"
                     : "Scanning faces · \(model.progressDone.formatted) of \(model.progressTotal.formatted)")
                    .contentTransition(.numericText())
                Spacer()
                if let eta = model.etaSeconds { Text(formatDuration(eta) + " left") }
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            if !compact {
                Text("First time only — after this, searches are instant.")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
            }
        }
    }
}

// MARK: - People

private struct PersonCard: View {
    @Binding var person: Person
    @EnvironmentObject var model: AppModel
    @State private var hover = false

    var body: some View {
        HStack(spacing: 12) {
            Avatar(image: person.samples.first?.thumb, size: 50, hue: person.hue)
            VStack(alignment: .leading, spacing: 4) {
                TextField("Name", text: $person.name)
                    .textFieldStyle(.plain)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                HStack(spacing: 6) {
                    let n = model.personCounts[person.id] ?? 0
                    Text("\(n) photo\(n == 1 ? "" : "s")")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7).padding(.vertical, 2)
                        .background(Capsule().fill(Theme.personColor(person.hue)))
                        .contentTransition(.numericText())
                        .animation(.default, value: n)
                    if person.samples.count > 1 {
                        HStack(spacing: -5) {
                            ForEach(person.samples.prefix(4).dropFirst()) { s in
                                Image(nsImage: s.thumb).resizable().scaledToFill()
                                    .frame(width: 16, height: 16).clipShape(Circle())
                                    .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1))
                            }
                        }
                        .help("\(person.samples.count) sample photos")
                    }
                }
            }
            Spacer(minLength: 0)
            Menu {
                Button("Add Another Photo of \(person.name)…") { model.addPersonFromPhoto(target: person.id) }
                Divider()
                Button("Remove", role: .destructive) { withAnimation { model.removePerson(person.id) } }
            } label: {
                Image(systemName: "ellipsis.circle.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(.secondary)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .opacity(hover ? 1 : 0.35)
        }
        .padding(10)
        .softCard(cornerRadius: 16)
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
            .strokeBorder(Theme.personColor(person.hue), lineWidth: hover ? 1.5 : 0))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
    }
}

private struct AddPersonTile: View {
    @EnvironmentObject var model: AppModel
    @State private var hover = false
    @State private var targeted = false

    var body: some View {
        Button { model.addPersonFromPhoto() } label: {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(Theme.brand.opacity(hover || targeted ? 1 : 0.85))
                    if model.isAnalyzingReference {
                        ProgressView().controlSize(.small).tint(.white)
                    } else {
                        Image(systemName: "plus").font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                    }
                }
                .frame(width: 50, height: 50)
                .shadow(color: Theme.rose.opacity(0.35), radius: hover ? 10 : 5, y: 3)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.isAnalyzingReference ? "Finding faces…" : (model.people.isEmpty ? "Add someone to find" : "Add another person"))
                        .font(.system(size: 13, weight: .semibold))
                    Text("Click, drop a photo, or paste a face (⌘V)")
                        .font(.system(size: 11)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.rose.opacity(targeted ? 0.15 : (hover ? 0.07 : 0.0))))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.rose.opacity(targeted ? 0.9 : 0.35), style: StrokeStyle(lineWidth: 1.2, dash: [5, 4])))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(model.isAnalyzingReference)
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .onDrop(of: [.fileURL], isTargeted: $targeted) { providers in
            loadDroppedURL(providers) { url in model.loadReference(url, target: nil) }
        }
    }
}

private struct SensitivityCard: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Slider(value: $model.threshold, in: 0.45...1.05)
                .tint(Theme.rose)
            HStack {
                Label("Strict", systemImage: "scope")
                Spacer()
                if abs(model.threshold - AppModel.defaultThreshold) > 0.005 {
                    Button("Reset") { withAnimation { model.threshold = AppModel.defaultThreshold } }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.rose)
                }
                Spacer()
                Label("Loose", systemImage: "circle.dashed")
                    .labelStyle(TrailingIconLabelStyle())
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(.secondary)
            Text("Seeing other people? Move toward Strict. Missing photos? Move toward Loose, or add another photo of the person.")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .softCard()
    }
}

struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 4) { configuration.title; configuration.icon }
    }
}

/// Reads every file URL out of a drag-and-drop and hands them to `handler` together, on the main actor.
@discardableResult
func loadDroppedURLs(_ providers: [NSItemProvider], _ handler: @escaping @MainActor ([URL]) -> Void) -> Bool {
    let ps = providers.filter { $0.canLoadObject(ofClass: URL.self) }
    guard !ps.isEmpty else { return false }
    let group = DispatchGroup()
    let lock = NSLock()
    var urls: [URL] = []
    for p in ps {
        group.enter()
        _ = p.loadObject(ofClass: URL.self) { url, _ in
            if let url { lock.lock(); urls.append(url); lock.unlock() }
            group.leave()
        }
    }
    group.notify(queue: .main) { MainActor.assumeIsolated { handler(urls) } }
    return true
}

func isDirectory(_ url: URL) -> Bool {
    var isDir: ObjCBool = false
    return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
}

/// Reads the first file URL out of a drag-and-drop and hands it to `handler` on the main actor.
@discardableResult
func loadDroppedURL(_ providers: [NSItemProvider], _ handler: @escaping @MainActor (URL) -> Void) -> Bool {
    guard let p = providers.first(where: { $0.canLoadObject(ofClass: URL.self) }) else { return false }
    _ = p.loadObject(ofClass: URL.self) { url, _ in
        guard let url else { return }
        Task { @MainActor in handler(url) }
    }
    return true
}
