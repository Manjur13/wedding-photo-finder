import SwiftUI
import AppKit
import UniformTypeIdentifiers

// MARK: - Image loading

final class Thumbnails {
    static let shared = Thumbnails()
    private let cache: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.countLimit = 1500
        return c
    }()

    func image(for url: URL, maxPixel: Int = 520) async -> NSImage? {
        let key = "\(maxPixel)|\(url.path)" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        let img = await Task.detached(priority: maxPixel > 1000 ? .userInitiated : .utility) {
            FaceEngine.loadImage(url, maxPixel: maxPixel).map { NSImage(cgImage: $0, size: .zero) }
        }.value
        if let img { cache.setObject(img, forKey: key) }
        return img
    }

    func cached(_ url: URL, maxPixel: Int = 520) -> NSImage? {
        cache.object(forKey: "\(maxPixel)|\(url.path)" as NSString)
    }
}

// MARK: - Main detail area

struct ResultsView: View {
    @EnvironmentObject var model: AppModel
    @State private var dropTargeted = false

    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor).ignoresSafeArea()

            Group {
                if !model.hasLibrary {
                    WelcomeHero()
                } else if model.people.isEmpty {
                    PickPersonHero()
                } else if model.results.isEmpty && model.maybeResults.isEmpty {
                    NoResultsHero()
                } else {
                    PhotoGallery()
                }
            }
            .transition(.opacity)

            if dropTargeted {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .strokeBorder(Theme.brand, style: StrokeStyle(lineWidth: 3, dash: [10, 6]))
                    .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Theme.rose.opacity(0.06)))
                    .padding(14)
                    .overlay(
                        Label("Drop folders to search them, or a photo to find who's in it", systemImage: "arrow.down.circle.fill")
                            .font(.system(size: 15, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 18).padding(.vertical, 12)
                            .glass(Capsule())
                    )
                    .allowsHitTesting(false)
            }
        }
        .toolbarBackground(.hidden, for: .windowToolbar)
        .animation(.easeInOut(duration: 0.25), value: model.hasLibrary)
        .animation(.easeInOut(duration: 0.25), value: model.people.isEmpty)
        .overlay(alignment: .bottom) {
            if let job = model.exportJob {
                ExportCard(job: job)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            } else if !model.results.isEmpty || !model.maybeResults.isEmpty {
                ActionBar()
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .overlay(alignment: .top) {
            if let toast = model.toast {
                ToastView(toast: toast)
                    .padding(.top, 12)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .id(toast.id)
            }
        }
        .overlay {
            if model.previewURL != nil {
                Lightbox()
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
            }
        }
        .animation(.spring(response: 0.35, dampingFraction: 0.85), value: model.previewURL != nil)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: model.results.isEmpty && model.maybeResults.isEmpty)
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            loadDroppedURLs(providers) { urls in
                let dirs = urls.filter(isDirectory)
                if !dirs.isEmpty { model.addFolders(dirs) }
                if let photo = urls.first(where: { !isDirectory($0) }) { model.loadReference(photo, target: nil) }
            }
        }
    }
}

// MARK: - Hero screens

private struct HeroScreen<Extra: View>: View {
    let icon: String
    let title: String
    let message: String
    var buttonTitle: String? = nil
    var buttonIcon: String? = nil
    var action: (() -> Void)? = nil
    @ViewBuilder var extra: () -> Extra
    @State private var appear = false

    var body: some View {
        ZStack {
            AuroraBackground().ignoresSafeArea()
            VStack(spacing: 18) {
                ZStack {
                    Circle().fill(Theme.brand).frame(width: 96, height: 96)
                        .shadow(color: Theme.rose.opacity(0.45), radius: 24, y: 10)
                    Image(systemName: icon)
                        .font(.system(size: 40, weight: .semibold))
                        .foregroundStyle(.white)
                        .symbolRenderingMode(.hierarchical)
                }
                .scaleEffect(appear ? 1 : 0.85)
                .padding(.bottom, 6)

                Text(title)
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .multilineTextAlignment(.center)
                Text(message)
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 440)
                if let buttonTitle, let action {
                    Button(action: action) {
                        Label(buttonTitle, systemImage: buttonIcon ?? "arrow.right")
                    }
                    .buttonStyle(GradientButtonStyle(large: true))
                    .padding(.top, 6)
                }
                extra()
                    .padding(.top, 10)
            }
            .padding(40)
            .opacity(appear ? 1 : 0)
            .offset(y: appear ? 0 : 12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear { withAnimation(.spring(response: 0.6, dampingFraction: 0.8)) { appear = true } }
    }
}

private struct WelcomeHero: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HeroScreen(icon: "photo.stack.fill",
                   title: "Let's find everyone's photos",
                   message: "Plug in the pendrive and choose the wedding photos folders — pick several at once, or drag them onto this window.",
                   buttonTitle: "Choose Photos Folders", buttonIcon: "externaldrive.fill",
                   action: { model.chooseLibrary() }) {
            HStack(spacing: 12) {
                StepChip(n: 1, icon: "externaldrive.fill", text: "Choose folders")
                StepChip(n: 2, icon: "person.crop.circle", text: "Pick a face")
                StepChip(n: 3, icon: "paperplane.fill", text: "Send on WhatsApp")
            }
            .padding(.top, 14)
        }
    }
}

private struct StepChip: View {
    let n: Int
    let icon: String
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Text("\(n)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Theme.brand))
            Image(systemName: icon).foregroundStyle(Theme.rose)
            Text(text).font(.system(size: 12, weight: .medium))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .glass(Capsule())
    }
}

private struct PickPersonHero: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        HeroScreen(icon: "person.crop.circle.badge.questionmark",
                   title: "Who are we looking for?",
                   message: "Choose any photo of the person who asked. The app finds every photo they're in — even in big group shots.",
                   buttonTitle: model.isAnalyzingReference ? "Finding faces…" : "Choose a Photo of Them",
                   buttonIcon: "photo.badge.plus",
                   action: { model.addPersonFromPhoto() }) {
            VStack(spacing: 14) {
                Text("Or screenshot just their face (⌘⇧4) and press ⌘V here · Pick a group photo to find several people at once")
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                if model.isIndexing {
                    ScanProgress(compact: true)
                        .frame(width: 340)
                        .padding(14)
                        .glass(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
    }
}

private struct NoResultsHero: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        if model.isIndexing {
            HeroScreen(icon: "sparkle.magnifyingglass",
                       title: "Searching…",
                       message: "Matching photos will appear here while the folder is being scanned.") {
                ScanProgress(compact: true)
                    .frame(width: 340)
                    .padding(14)
                    .glass(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        } else {
            HeroScreen(icon: "eye.slash",
                       title: "No photos found",
                       message: "Try moving Match sensitivity toward Loose, or add another photo of the person from a different angle.",
                       buttonTitle: "Make It Looser", buttonIcon: "slider.horizontal.3",
                       action: { withAnimation { model.threshold = min(1.05, model.threshold + 0.08) } }) {
                EmptyView()
            }
        }
    }
}

// MARK: - Gallery

private struct PhotoGallery: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("tileSize") private var tileSize: Double = 200
    @State private var showMaybe = true

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                GalleryHeader(tileSize: $tileSize)

                if !model.results.isEmpty {
                    grid(model.results)
                }

                if !model.maybeResults.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            Button {
                                withAnimation(.spring(response: 0.35)) { showMaybe.toggle() }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 11, weight: .bold))
                                        .rotationEffect(.degrees(showMaybe ? 90 : 0))
                                    Text("Maybe")
                                        .font(.system(size: 18, weight: .bold, design: .rounded))
                                    Text("\(model.maybeResults.count)")
                                        .font(.system(size: 12, weight: .bold))
                                        .padding(.horizontal, 7).padding(.vertical, 2)
                                        .background(Capsule().fill(.quaternary))
                                }
                            }
                            .buttonStyle(.plain)
                            Text("Side profiles or partly hidden faces — tap the ones that are them")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button("Select All Maybe") { model.selectAllMaybe() }
                                .buttonStyle(.plain)
                                .font(.system(size: 12, weight: .medium))
                                .foregroundStyle(Theme.rose)
                        }
                        .padding(.top, 8)
                        if showMaybe { grid(model.maybeResults) }
                    }
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
            .padding(.bottom, 110)   // room for the floating action bar
        }
        .background(alignment: .top) {
            AuroraBackground(intensity: 0.45)
                .frame(height: 320)
                .clipped()
                .ignoresSafeArea()
        }
    }

    private func grid(_ items: [MatchResult]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: tileSize, maximum: tileSize * 1.6), spacing: 12)], spacing: 12) {
            ForEach(items) { r in
                PhotoTile(url: r.url, focus: r.focus)
            }
        }
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: items.map(\.url))
    }
}

private struct GalleryHeader: View {
    @EnvironmentObject var model: AppModel
    @Binding var tileSize: Double

    private var title: String {
        let names = model.people.map(\.name)
        switch names.count {
        case 1: return "\(names[0])’s photos"
        case 2: return "\(names[0]) & \(names[1])"
        case 3: return "\(names[0]), \(names[1]) & \(names[2])"
        default: return "\(names.count) people"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 16) {
                HStack(spacing: -12) {
                    ForEach(model.people.prefix(5)) { p in
                        Avatar(image: p.samples.first?.thumb, size: 52, hue: p.hue, ring: 3)
                    }
                }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .lineLimit(1)
                    HStack(spacing: 6) {
                        Text("\(model.results.count) matches")
                            .contentTransition(.numericText())
                        if !model.maybeResults.isEmpty {
                            Text("·")
                            Text("\(model.maybeResults.count) maybe")
                        }
                        if model.people.count > 1 {
                            Text("·")
                            Text(model.mode == .any ? "any of them" : "all together")
                        }
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                }
                Spacer()
                HStack(spacing: 8) {
                    Image(systemName: "square.grid.3x3.fill").font(.system(size: 10))
                    Slider(value: $tileSize, in: 130...360).frame(width: 110).controlSize(.small)
                    Image(systemName: "square.fill").font(.system(size: 14))
                }
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .glass(Capsule())
            }
            if model.isIndexing {
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text("Still scanning — more photos will appear as it goes")
                    Spacer()
                    if let eta = model.etaSeconds { Text(formatDuration(eta) + " left") }
                }
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 14).padding(.vertical, 9)
                .glass(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
        .padding(.top, 10)
    }
}

private struct PhotoTile: View {
    let url: URL
    let focus: CGPoint?
    @EnvironmentObject var model: AppModel
    @State private var image: NSImage?
    @State private var hover = false

    var body: some View {
        let selected = model.isSelected(url)
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                ZStack {
                    Rectangle().fill(.quaternary)
                    if let image {
                        FocusedImage(image: image, focus: focus)
                            .transition(.opacity)
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(selected ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Color.clear), lineWidth: 3.5)
            }
            .overlay(alignment: .topTrailing) {
                SelectBadge(selected: selected, visible: selected || hover)
                    .padding(9)
                    .onTapGesture { withAnimation(.spring(response: 0.25)) { model.toggle(url) } }
            }
            .overlay(alignment: .bottomLeading) {
                if hover {
                    Button { model.showPreview(url) } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white)
                            .frame(width: 28, height: 28)
                            .background(Circle().fill(.black.opacity(0.45)))
                    }
                    .buttonStyle(.plain)
                    .padding(9)
                    .help("View large")
                    .transition(.opacity)
                }
            }
            .saturation(selected ? 1 : 0.55)
            .opacity(selected ? 1 : 0.78)
            .scaleEffect(hover ? 1.025 : 1)
            .shadow(color: .black.opacity(hover ? 0.25 : 0.08), radius: hover ? 14 : 4, y: hover ? 8 : 2)
            .animation(.spring(response: 0.3, dampingFraction: 0.75), value: hover)
            .animation(.easeOut(duration: 0.15), value: selected)
            .contentShape(RoundedRectangle(cornerRadius: 14))
            .onHover { hover = $0 }
            .onTapGesture(count: 2) { model.showPreview(url) }
            .onTapGesture { withAnimation(.spring(response: 0.25)) { model.toggle(url) } }
            .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
            .contextMenu {
                Button("View Large") { model.showPreview(url) }
                Button("Open in Preview") { NSWorkspace.shared.open(url) }
                Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                Button("Copy Photo") { model.copyToClipboard([url]); model.showToast(.success, "Photo copied") }
                Divider()
                Button("Find People in This Photo…") { model.loadReference(url, target: nil) }
            }
            .help(url.lastPathComponent)
            .task(id: url) {
                if let hit = Thumbnails.shared.cached(url) { image = hit; return }
                let img = await Thumbnails.shared.image(for: url)
                withAnimation(.easeOut(duration: 0.25)) { image = img }
            }
    }
}

/// Fills a square, keeping the matched face in view instead of blindly cropping the center.
private struct FocusedImage: View {
    let image: NSImage
    let focus: CGPoint?

    var body: some View {
        GeometryReader { geo in
            let side = geo.size
            let iw = max(image.size.width, 1), ih = max(image.size.height, 1)
            let scale = max(side.width / iw, side.height / ih)
            let w = iw * scale, h = ih * scale
            let fx = (focus?.x ?? 0.5) * w
            let fy = (focus?.y ?? 0.35) * h
            let ox = min(0, max(side.width - w, side.width / 2 - fx))
            let oy = min(0, max(side.height - h, side.height * 0.45 - fy))
            Image(nsImage: image)
                .resizable()
                .frame(width: w, height: h)
                .offset(x: ox, y: oy)
        }
        .clipped()
    }
}

private struct SelectBadge: View {
    let selected: Bool
    let visible: Bool

    var body: some View {
        ZStack {
            Circle()
                .fill(selected ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Color.black.opacity(0.25)))
            Circle().strokeBorder(.white, lineWidth: 2)
            if selected {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .heavy))
                    .foregroundStyle(.white)
                    .transition(.scale.combined(with: .opacity))
            }
        }
        .frame(width: 24, height: 24)
        .shadow(color: .black.opacity(0.3), radius: 3, y: 1)
        .opacity(visible ? 1 : 0)
        .scaleEffect(selected ? 1 : 0.9)
    }
}

// MARK: - Floating action bar

private struct ActionBar: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let n = model.selectedCount
        HStack(spacing: 10) {
            HStack(spacing: 5) {
                Text("\(n)")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(Theme.brand)
                    .contentTransition(.numericText())
                Text("selected").font(.system(size: 13)).foregroundStyle(.secondary)
            }
            .padding(.leading, 10)
            .animation(.default, value: n)

            Menu {
                Button("Select All (including Maybe)") { model.selectAll() }
                Button("Select Matches Only") { model.selectMatchesOnly() }
                Button("Select None") { model.selectNone() }
            } label: {
                Image(systemName: "checklist")
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .frame(width: 34, height: 34)
            .background(Circle().fill(.primary.opacity(0.07)))
            .help("Change selection")

            Button { withAnimation(.spring(response: 0.3)) { model.enhancePhotos.toggle() } } label: {
                Image(systemName: model.enhancePhotos ? "wand.and.stars" : "wand.and.stars.inverse")
                    .foregroundStyle(model.enhancePhotos ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(.secondary))
            }
            .buttonStyle(CircleIconButtonStyle())
            .help(model.enhancePhotos ? "Touch-up is ON: shared photos get pro light, colour, skin and crop fixes. Click to send originals."
                                      : "Touch-up is OFF: originals are shared. Click to turn on pro touch-up.")

            Divider().frame(height: 24)

            Button { model.sendOnWhatsApp() } label: {
                Label("WhatsApp", systemImage: "paperplane.fill")
            }
            .buttonStyle(GradientButtonStyle(gradient: Theme.whatsappGradient, glow: Theme.whatsapp))
            .fixedSize()
            .help("Copies the photos and opens WhatsApp — then press ⌘V in the chat")
            .disabled(n == 0)

            Button { model.showAlbumSheet = true } label: {
                Label("Album", systemImage: "book.pages.fill")
            }
            .buttonStyle(GradientButtonStyle())
            .fixedSize()
            .help("Make a PDF wedding album of the selected photos")
            .disabled(n == 0)

            Button { model.makeZip() } label: { Image(systemName: "doc.zipper") }
                .buttonStyle(CircleIconButtonStyle())
                .help("Put the selected photos in one ZIP file")
                .disabled(n == 0)

            Button { model.shareSelected() } label: { Image(systemName: "square.and.arrow.up") }
                .buttonStyle(CircleIconButtonStyle())
                .help("Share — AirDrop, Messages, Mail…")
                .disabled(n == 0)

            Button { model.copySelected() } label: { Image(systemName: "doc.on.doc") }
                .buttonStyle(CircleIconButtonStyle())
                .help("Copy photos (paste anywhere with ⌘V)")
                .disabled(n == 0)

            Button { model.exportSelected() } label: { Image(systemName: "folder.badge.plus") }
                .buttonStyle(CircleIconButtonStyle())
                .help("Save a copy to a folder")
                .disabled(n == 0)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 7)
        .glass(Capsule())
    }
}

// MARK: - Toast

private struct ToastView: View {
    let toast: Toast
    @EnvironmentObject var model: AppModel

    private var icon: (String, Color) {
        switch toast.kind {
        case .success: return ("checkmark.circle.fill", Theme.whatsapp)
        case .info: return ("info.circle.fill", .blue)
        case .warning: return ("exclamationmark.triangle.fill", .orange)
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon.0)
                .font(.system(size: 22))
                .foregroundStyle(icon.1)
                .symbolRenderingMode(.hierarchical)
            VStack(alignment: .leading, spacing: 2) {
                Text(toast.title).font(.system(size: 13, weight: .semibold))
                if let d = toast.detail {
                    Text(d).font(.system(size: 12)).foregroundStyle(.secondary)
                }
            }
            Button { withAnimation { model.toast = nil } } label: {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
            .padding(.leading, 6)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .glass(Capsule())
    }
}
