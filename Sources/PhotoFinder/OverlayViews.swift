import SwiftUI
import AppKit

// MARK: - Lightbox (large photo viewer)

struct Lightbox: View {
    @EnvironmentObject var model: AppModel
    @State private var image: NSImage?
    @FocusState private var focused: Bool

    var body: some View {
        let all = model.allVisible
        let url = model.previewURL
        let index = url.flatMap { all.firstIndex(of: $0) }

        ZStack {
            Rectangle().fill(.black.opacity(0.9)).ignoresSafeArea()
                .onTapGesture { close() }

            if let image {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: .black.opacity(0.6), radius: 30)
                    .padding(.horizontal, 80)
                    .padding(.top, 70)
                    .padding(.bottom, 40)
                    .id(url)
                    .transition(.opacity)
            } else {
                ProgressView().controlSize(.large).tint(.white)
            }

            HStack {
                navButton("chevron.left", enabled: (index ?? 0) > 0) { model.stepPreview(-1) }
                Spacer()
                navButton("chevron.right", enabled: (index ?? all.count) < all.count - 1) { model.stepPreview(1) }
            }
            .padding(.horizontal, 20)
        }
        .overlay(alignment: .top) {
            if let url {
                let selected = model.isSelected(url)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(url.lastPathComponent).font(.system(size: 13, weight: .semibold))
                        if let index { Text("\(index + 1) of \(all.count)").font(.system(size: 11)).opacity(0.7) }
                    }
                    Spacer()
                    Button { withAnimation(.spring(response: 0.25)) { model.toggle(url) } } label: {
                        Label(selected ? "Selected" : "Select", systemImage: selected ? "checkmark.circle.fill" : "circle")
                    }
                    .buttonStyle(GradientButtonStyle(gradient: selected ? Theme.brand : LinearGradient(colors: [.white.opacity(0.18)], startPoint: .top, endPoint: .bottom),
                                                     glow: selected ? Theme.rose : .clear))
                    .help("Space")
                    Button { withAnimation(.easeInOut(duration: 0.25)) { model.enhancePhotos.toggle() } } label: {
                        Label(model.enhancePhotos ? "Touch-up on" : "Touch-up off", systemImage: "wand.and.stars")
                    }
                    .buttonStyle(GradientButtonStyle(gradient: model.enhancePhotos ? Theme.brand : LinearGradient(colors: [.white.opacity(0.18)], startPoint: .top, endPoint: .bottom),
                                                     glow: model.enhancePhotos ? Theme.plum : .clear))
                    .help("Shows how the photo will look when shared (press E to compare)")
                    Button { model.loadReference(url, target: nil) } label: { Image(systemName: "person.crop.rectangle.stack") }
                        .buttonStyle(CircleIconButtonStyle())
                        .help("Find people in this photo")
                    Button { NSWorkspace.shared.open(url) } label: { Image(systemName: "arrow.up.forward.app") }
                        .buttonStyle(CircleIconButtonStyle())
                        .help("Open in Preview")
                    Button { close() } label: { Image(systemName: "xmark") }
                        .buttonStyle(CircleIconButtonStyle())
                        .help("Close (Esc)")
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.top, 16)
            }
        }
        .environment(\.colorScheme, .dark)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.leftArrow) { model.stepPreview(-1); return .handled }
        .onKeyPress(.rightArrow) { model.stepPreview(1); return .handled }
        .onKeyPress(.escape) { close(); return .handled }
        .onKeyPress(.space) { if let url { model.toggle(url) }; return .handled }
        .onKeyPress("e") { withAnimation(.easeInOut(duration: 0.25)) { model.enhancePhotos.toggle() }; return .handled }
        .task(id: "\(url?.path ?? "")|\(model.enhancePhotos)") {
            guard let url else { return }
            if image == nil { image = Thumbnails.shared.cached(url) }   // instant low-res first
            let enhance = model.enhancePhotos
            let big: NSImage?
            if enhance {
                big = await Task.detached(priority: .userInitiated) { () -> NSImage? in
                    guard let cg = FaceEngine.loadImage(url, maxPixel: 2400) else { return nil }
                    return NSImage(cgImage: PhotoEnhancer.enhance(cg), size: .zero)
                }.value
            } else {
                big = await Thumbnails.shared.image(for: url, maxPixel: 2400)
            }
            if let big, model.previewURL == url, model.enhancePhotos == enhance {
                withAnimation(.easeOut(duration: 0.2)) { image = big }
            }
        }
    }

    private func close() { model.previewURL = nil }

    private func navButton(_ icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .glass(Circle(), interactive: true)
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0)
        .disabled(!enabled)
    }
}

// MARK: - Face picker

struct FacePickerSheet: View {
    let pick: PendingPick
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var chosen: Set<UUID> = []

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                ZStack {
                    Circle().fill(Theme.brand).frame(width: 54, height: 54)
                        .shadow(color: Theme.rose.opacity(0.4), radius: 12, y: 5)
                    Image(systemName: "person.2.crop.square.stack.fill")
                        .font(.system(size: 22, weight: .semibold)).foregroundStyle(.white)
                }
                .padding(.bottom, 6)
                Text(pick.targetPerson == nil ? "Who are we looking for?" : "Which face is this person?")
                    .font(.system(size: 22, weight: .bold, design: .rounded))
                Text("\(pick.faces.count) faces found in \(pick.sourceName) — tap to choose")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
            }
            .padding(.top, 26)
            .padding(.bottom, 18)

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 16)], spacing: 18) {
                    ForEach(Array(pick.faces.enumerated()), id: \.element.id) { i, f in
                        FaceChoice(face: f, number: i + 1, on: chosen.contains(f.id)) {
                            withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
                                if chosen.contains(f.id) { chosen.remove(f.id) } else { chosen.insert(f.id) }
                            }
                        }
                    }
                }
                .padding(.horizontal, 26)
                .padding(.vertical, 6)
            }
            .frame(minHeight: 150, maxHeight: 420)

            HStack {
                if pick.targetPerson == nil && pick.faces.count > 1 {
                    Button(chosen.count == pick.faces.count ? "Select None" : "Select Everyone") {
                        withAnimation { chosen = chosen.count == pick.faces.count ? [] : Set(pick.faces.map(\.id)) }
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.rose)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .padding(.trailing, 8)
                Button {
                    model.apply(pick.faces.filter { chosen.contains($0.id) }, target: pick.targetPerson)
                    dismiss()
                } label: {
                    Label(confirmTitle, systemImage: "sparkle.magnifyingglass")
                }
                .buttonStyle(GradientButtonStyle())
                .keyboardShortcut(.defaultAction)
                .disabled(chosen.isEmpty)
            }
            .padding(20)
            .background(.bar)
        }
        .frame(width: 620)
        .background(AuroraBackground(intensity: 0.5))
        .tint(Theme.rose)
    }

    private var confirmTitle: String {
        if pick.targetPerson != nil { return "Add Photo" }
        return chosen.count <= 1 ? "Find This Person" : "Find These \(chosen.count) People"
    }
}

private struct FaceChoice: View {
    let face: PickFace
    let number: Int
    let on: Bool
    let toggle: () -> Void
    @State private var hover = false

    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .bottomTrailing) {
                Image(nsImage: face.thumb)
                    .resizable().scaledToFill()
                    .frame(width: 96, height: 96)
                    .clipShape(Circle())
                    .padding(4)
                    .overlay(Circle().strokeBorder(on ? AnyShapeStyle(Theme.brand) : AnyShapeStyle(Color.primary.opacity(0.1)), lineWidth: on ? 4 : 1))
                if on {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 26))
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, Theme.rose)
                        .background(Circle().fill(.white).padding(3))
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .scaleEffect(on ? 1.04 : (hover ? 1.03 : 1))
            .shadow(color: on ? Theme.rose.opacity(0.35) : .black.opacity(0.1), radius: on ? 12 : 4, y: 3)
            Text("Face \(number)")
                .font(.system(size: 11, weight: on ? .semibold : .regular))
                .foregroundStyle(on ? Theme.rose : .secondary)
        }
        .contentShape(Rectangle())
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .onTapGesture(perform: toggle)
    }
}
