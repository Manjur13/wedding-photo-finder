import SwiftUI
import AppKit

enum PasteShortcut { static var installed = false }

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        startSnapshotsIfRequested()
    }

    /// Testing aid: PF_SNAPSHOT_DIR=<dir> saves a picture of the app's own window every few seconds.
    private func startSnapshotsIfRequested() {
        guard let dir = ProcessInfo.processInfo.environment["PF_SNAPSHOT_DIR"] else { return }
        var n = 0
        Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard let main = NSApp.windows.first(where: { $0.isVisible && $0.frame.height > 300 && !$0.isSheet }),
                      let rep = AppDelegate.capture(main.attachedSheet ?? main) else { return }
                n += 1
                try? rep.representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: dir).appendingPathComponent(String(format: "snap-%03d.png", n)))
            }
        }
    }

    /// Real on-screen capture of our own window (an app may always capture its own windows).
    /// CGWindowListCreateImage is hidden from newer SDKs, so it's looked up at runtime.
    static func capture(_ window: NSWindow) -> NSBitmapImageRep? {
        typealias Fn = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?
        guard let h = dlopen("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics", RTLD_LAZY),
              let sym = dlsym(h, "CGWindowListCreateImage") else { return nil }
        let fn = unsafeBitCast(sym, to: Fn.self)
        // .optionIncludingWindow = 1 << 3, .boundsIgnoreFraming = 1 << 0, .bestResolution = 1 << 3
        guard let img = fn(.null, 1 << 3, UInt32(window.windowNumber), (1 << 0) | (1 << 3))?.takeRetainedValue() else { return nil }
        return NSBitmapImageRep(cgImage: img)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

@main
struct PhotoFinderApp: App {
    /// ⌘V anywhere in the window pastes a face — except while typing in a text field (e.g. a person's name).
    private func installPasteShortcut() {
        guard !PasteShortcut.installed else { return }
        PasteShortcut.installed = true
        let model = self.model
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            guard mods == .command, event.charactersIgnoringModifiers?.lowercased() == "v" else { return event }
            if event.window?.firstResponder is NSText { return event }     // editing text: normal paste
            if event.window?.attachedSheet != nil || event.window?.isSheet == true { return event }
            model.pasteFace()
            return nil
        }
    }

    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @StateObject private var model = AppModel()

    init() {
        TuneMode.runIfRequested()
        IconMaker.runIfRequested()
        ExportTest.runIfRequested()
        EnhanceTest.runIfRequested()
    }

    var body: some Scene {
        WindowGroup("Photo Finder") {
            NavigationSplitView {
                SidebarView()
                    .navigationSplitViewColumnWidth(min: 280, ideal: 310, max: 380)
            } detail: {
                ResultsView()
            }
            .environmentObject(model)
            .tint(Theme.rose)
            .sheet(item: $model.pendingPick) { pick in
                FacePickerSheet(pick: pick).environmentObject(model)
            }
            .sheet(isPresented: $model.showAlbumSheet) {
                AlbumSheet().environmentObject(model)
            }
            .frame(minWidth: 1000, minHeight: 660)
            .onAppear { installPasteShortcut() }
            .task {
                // Demo/testing: PF_DEMO_FOLDER=<folder> PF_DEMO_PHOTO=<photo> opens straight into results.
                let env = ProcessInfo.processInfo.environment
                if let folders = env["PF_DEMO_FOLDER"] { model.addFolders(folders.split(separator: ":").map { URL(fileURLWithPath: String($0)) }) }
                if let photo = env["PF_DEMO_PHOTO"] { model.loadReference(URL(fileURLWithPath: photo), target: nil) }
                if env["PF_DEMO_ALBUM"] != nil {
                    try? await Task.sleep(for: .seconds(10))
                    model.showAlbumSheet = true
                }
                if env["PF_DEMO_LIGHTBOX"] != nil {
                    try? await Task.sleep(for: .seconds(3))
                    while model.isIndexing { try? await Task.sleep(for: .seconds(1)) }
                    try? await Task.sleep(for: .seconds(6))
                    if let first = model.results.dropFirst(3).first { model.showPreview(first.url) }
                }
            }
        }
        .windowToolbarStyle(.unified(showsTitle: false))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Add Photos Folders…") { model.chooseLibrary() }
                    .keyboardShortcut("o")
                Button("Find a Person from a Photo…") { model.addPersonFromPhoto() }
                    .keyboardShortcut("n")
                Button("Paste a Face (⌘V)") { model.pasteFace() }
            }
            CommandMenu("Selection") {
                Button("Select All") { model.selectAll() }.keyboardShortcut("a", modifiers: [.command, .shift])
                Button("Select None") { model.selectNone() }.keyboardShortcut("d")
                Divider()
                Button("Send on WhatsApp") { model.sendOnWhatsApp() }.keyboardShortcut("w", modifiers: [.command, .shift])
                Button("Copy Selected Photos") { model.copySelected() }.keyboardShortcut("c", modifiers: [.command, .shift])
                Button("Save Selected to Folder…") { model.exportSelected() }.keyboardShortcut("s")
                Divider()
                Button("Make PDF Album…") { model.showAlbumSheet = true }.keyboardShortcut("p", modifiers: [.command, .shift])
                Button("Save as ZIP…") { model.makeZip() }.keyboardShortcut("z", modifiers: [.command, .shift])
            }
        }
    }
}
