import SwiftUI
import AppKit

// MARK: - Album options sheet

struct AlbumSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    // The couple's details are the same for every album, so they're remembered.
    @AppStorage("album.bride") private var bride = ""
    @AppStorage("album.groom") private var groom = ""
    @AppStorage("album.date") private var date = ""
    @AppStorage("album.place") private var place = ""
    @AppStorage("album.style") private var style: AlbumStyle = .blush
    @AppStorage("album.groomFirst") private var groomFirst = true
    @AppStorage("album.bismillah") private var bismillah = true
    @State private var madeFor = ""
    @State private var highQuality = false
    @State private var coverPhoto: URL?

    private var options: AlbumOptions {
        AlbumOptions(style: style, bride: bride, groom: groom, date: date, place: place, madeFor: madeFor,
                     highQuality: highQuality, groomFirst: groomFirst, bismillah: bismillah, enhance: model.enhancePhotos)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top, spacing: 26) {
                VStack(spacing: 10) {
                    CoverPreview(options: options, photo: coverPhoto)
                    Text("Cover preview").font(.system(size: 10.5)).foregroundStyle(.tertiary)
                }
                VStack(alignment: .leading, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Make a wedding album")
                            .font(.system(size: 22, weight: .bold, design: .rounded))
                        Text("\(model.selectedCount) photos · elegant layouts, in the order they were taken")
                            .font(.system(size: 12.5)).foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Style").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        HStack(spacing: 6) {
                            ForEach(AlbumStyle.allCases) { st in
                                StyleChip(style: st, selected: style == st) {
                                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { style = st }
                                }
                            }
                        }
                    }
                    HStack(spacing: 10) {
                        field("Bride's name", text: $bride, prompt: "Bride")
                        Text("&").font(.custom("SnellRoundhand", size: 26)).foregroundStyle(Theme.gold)
                            .padding(.top, 16)
                        field("Groom's name", text: $groom, prompt: "Groom")
                    }
                    HStack(spacing: 10) {
                        field("Wedding date", text: $date, prompt: "12 December 2026")
                        field("Place (optional)", text: $place, prompt: "City or venue")
                    }
                    field("Made for (optional)", text: $madeFor, prompt: "Guest's name, e.g. Ayesha")
                    VStack(alignment: .leading, spacing: 7) {
                        Toggle(isOn: $model.enhancePhotos) {
                            Label("Pro touch-up every photo (light, colour, skin, crop)", systemImage: "wand.and.stars")
                        }
                        Toggle("Groom's name first (“… with …”, like the invitation)", isOn: $groomFirst)
                        if style != .classic {
                            Toggle("Bismillah on the cover", isOn: $bismillah)
                        }
                    }
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12))
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Quality").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                        Picker("", selection: $highQuality) {
                            Text("Standard").tag(false)
                            Text("High").tag(true)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .fixedSize()
                        Text((highQuality ? "Sharper, for printing" : "Smaller file, best for WhatsApp") + " · about \(estimate)")
                            .font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 390)
            }
            .padding(26)

            HStack {
                Text("Bride, groom, date and place are remembered for next time.")
                    .font(.system(size: 11)).foregroundStyle(.tertiary)
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button {
                    let opts = options
                    dismiss()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { model.makeAlbum(opts) }
                } label: {
                    Label("Create Album", systemImage: "book.pages.fill")
                }
                .buttonStyle(GradientButtonStyle())
                .keyboardShortcut(.defaultAction)
            }
            .padding(.horizontal, 26).padding(.vertical, 16)
            .background(.quinary)
        }
        .onAppear {
            if madeFor.isEmpty, let name = model.chosenNames.first { madeFor = name }
        }
        .task {
            let urls = model.selectedURLs
            coverPhoto = await Task.detached { AlbumMaker.coverURL(urls) }.value
        }
    }

    private var estimate: String {
        let perPhoto = highQuality ? 1.1 : 0.45   // MB, measured on the wedding photos
        let mb = Double(model.selectedCount) * perPhoto + 1
        return mb < 1000 ? "\(Int(mb.rounded())) MB" : String(format: "%.1f GB", mb / 1000)
    }

    private func field(_ label: String, text: Binding<String>, prompt: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
            TextField(label, text: text, prompt: Text(prompt))
                .textFieldStyle(.roundedBorder)
        }
    }
}

/// Live preview of the real cover page, drawn by the same code that makes the album.
private struct CoverPreview: View {
    let options: AlbumOptions
    let photo: URL?
    @State private var rendered: NSImage?
    @State private var photoImage: CGImage?
    @State private var photoKey = ""

    private var key: String {
        "\(options.style.rawValue)|\(options.bride)|\(options.groom)|\(options.date)|\(options.place)|\(options.groomFirst)|\(options.bismillah)|\(options.enhance)|\(photo?.path ?? "")"
    }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.06))
            if let rendered {
                Image(nsImage: rendered).resizable().interpolation(.high)
            } else {
                ProgressView().controlSize(.small)
            }
        }
        .frame(width: 300, height: 300 * 595 / 842)
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .shadow(color: .black.opacity(0.2), radius: 14, y: 7)
        .task(id: key) {
            try? await Task.sleep(for: .milliseconds(120))          // let typing settle
            guard !Task.isCancelled else { return }
            let pk = "\(photo?.path ?? "")|\(options.enhance)"
            if pk != photoKey, let photo {
                let enhance = options.enhance
                photoImage = await Task.detached { AlbumMaker.coverImage(photo, enhance: enhance) }.value
                photoKey = pk
            }
            let opts = options, img = photoImage
            let image = await Task.detached { AlbumMaker.renderCover(options: opts, photo: img) }.value
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.2)) { rendered = image }
        }
    }
}

private struct StyleChip: View {
    let style: AlbumStyle
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 4)
                        .fill(style == .royal ? Color(red: 0.38, green: 0.06, blue: 0.12)
                              : style == .blush ? Color(red: 0.88, green: 0.78, blue: 0.77) : Color(red: 0.98, green: 0.96, blue: 0.94))
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(style == .blush ? Color(red: 0.47, green: 0.10, blue: 0.16) : Color(red: 0.86, green: 0.69, blue: 0.42), lineWidth: 1)
                }
                .frame(width: 16, height: 16)
                Text(style.rawValue).font(.system(size: 12, weight: .semibold)).lineLimit(1)
            }
            .fixedSize()
            .padding(.horizontal, 9).padding(.vertical, 7)
            .background(Capsule().fill(selected ? Theme.rose.opacity(0.14) : Color.primary.opacity(0.05)))
            .overlay(Capsule().strokeBorder(selected ? Theme.rose : .clear, lineWidth: 1.2))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Progress / ready card

struct ExportCard: View {
    let job: ExportJob
    @EnvironmentObject var model: AppModel

    private var isAlbum: Bool { job.kind == .album }
    private var isEnhance: Bool { job.kind == .enhance }
    private var fraction: Double { job.total == 0 ? 0 : Double(job.done) / Double(job.total) }

    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 11, style: .continuous).fill(isAlbum || isEnhance ? Theme.brand : Theme.warm)
                Image(systemName: job.file != nil ? "checkmark" : (isEnhance ? "wand.and.stars" : isAlbum ? "book.pages.fill" : "doc.zipper"))
                    .font(.system(size: 17, weight: .bold)).foregroundStyle(.white)
                    .contentTransition(.symbolEffect(.replace))
            }
            .frame(width: 40, height: 40)

            if let file = job.file {
                VStack(alignment: .leading, spacing: 2) {
                    Text(isAlbum ? "Album ready" : "ZIP ready").font(.system(size: 13, weight: .semibold))
                    Text(file.lastPathComponent + (job.fileSize.map { " · " + ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) } ?? ""))
                        .font(.system(size: 11.5)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
                .frame(maxWidth: 230, alignment: .leading)

                Button { model.sendExportOnWhatsApp() } label: {
                    Label("WhatsApp", systemImage: "paperplane.fill")
                }
                .buttonStyle(GradientButtonStyle(gradient: Theme.whatsappGradient, glow: Theme.whatsapp))
                .fixedSize()
                .help("Copies the file and opens WhatsApp — then press ⌘V in the chat")

                ShareLink(item: file) { Image(systemName: "square.and.arrow.up") }
                    .buttonStyle(CircleIconButtonStyle())
                    .help("Share — AirDrop, Messages, Mail…")
                Button { NSWorkspace.shared.open(file) } label: { Image(systemName: "eye") }
                    .buttonStyle(CircleIconButtonStyle())
                    .help(isAlbum ? "Open the album" : "Open the ZIP")
                Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: { Image(systemName: "folder") }
                    .buttonStyle(CircleIconButtonStyle())
                    .help("Show in Finder")
                Button { model.closeExport() } label: { Image(systemName: "xmark") }
                    .buttonStyle(CircleIconButtonStyle(size: 28))
                    .help("Done")
            } else {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(isEnhance ? "Touching up photos…" : isAlbum ? "Making the album…" : "Making the ZIP…").font(.system(size: 13, weight: .semibold))
                        Spacer()
                        Text("\(job.done) of \(job.total)").font(.system(size: 11.5)).foregroundStyle(.secondary)
                            .contentTransition(.numericText())
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(.primary.opacity(0.08))
                            Capsule().fill(Theme.brand).frame(width: max(6, geo.size.width * fraction))
                                .animation(.easeOut(duration: 0.3), value: fraction)
                        }
                    }
                    .frame(height: 6)
                }
                .frame(width: 300)
                Button("Cancel") { model.cancelExport() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 4)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .glass(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

