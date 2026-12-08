import SwiftUI
import AppKit

/// Renders the app icon:  PhotoFinder --make-icon <out.png>
enum IconMaker {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--make-icon"), args.count > i + 1 else { return }
        let out = URL(fileURLWithPath: args[i + 1])
        MainActor.assumeIsolated {
            let renderer = ImageRenderer(content: AppIconView().frame(width: 1024, height: 1024))
            renderer.scale = 1
            if let cg = renderer.cgImage {
                let rep = NSBitmapImageRep(cgImage: cg)
                try? rep.representation(using: .png, properties: [:])?.write(to: out)
                print("Icon written to \(out.path)")
            }
        }
        exit(0)
    }
}

private struct AppIconView: View {
    var body: some View {
        ZStack {
            // macOS icon grid: 824pt rounded square centered in 1024
            RoundedRectangle(cornerRadius: 185, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 1.0, green: 0.45, blue: 0.55), Theme.rose, Theme.plum],
                                     startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(
                    RoundedRectangle(cornerRadius: 185, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0.35), .clear], startPoint: .top, endPoint: .center))
                )
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.3), radius: 20, y: 12)

            // back photo
            RoundedRectangle(cornerRadius: 44, style: .continuous)
                .fill(.white.opacity(0.55))
                .frame(width: 400, height: 470)
                .rotationEffect(.degrees(-11))
                .offset(x: -60, y: -20)

            // front photo with a face
            ZStack {
                RoundedRectangle(cornerRadius: 44, style: .continuous).fill(.white)
                VStack(spacing: 0) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 30, style: .continuous)
                            .fill(LinearGradient(colors: [Theme.gold.opacity(0.9), Theme.rose.opacity(0.85)], startPoint: .top, endPoint: .bottom))
                        Image(systemName: "person.fill")
                            .font(.system(size: 230))
                            .foregroundStyle(.white)
                            .offset(y: 40)
                    }
                    .frame(width: 340, height: 360)
                    .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
                    Spacer()
                }
                .padding(.top, 30)
            }
            .frame(width: 400, height: 470)
            .rotationEffect(.degrees(6))
            .offset(x: 20, y: -10)
            .shadow(color: .black.opacity(0.25), radius: 18, y: 10)

            // magnifying glass
            ZStack {
                Circle().fill(.white).frame(width: 250, height: 250)
                    .shadow(color: .black.opacity(0.3), radius: 16, y: 8)
                Circle().strokeBorder(Theme.brand, lineWidth: 34).frame(width: 250, height: 250)
                Image(systemName: "heart.fill")
                    .font(.system(size: 90))
                    .foregroundStyle(Theme.brand)
            }
            .overlay(alignment: .bottomTrailing) {
                Capsule().fill(Theme.brand)
                    .frame(width: 60, height: 150)
                    .rotationEffect(.degrees(-45))
                    .offset(x: 50, y: 50)
            }
            .offset(x: 170, y: 170)

            Image(systemName: "sparkle")
                .font(.system(size: 110))
                .foregroundStyle(.white)
                .offset(x: -250, y: -270)
                .shadow(color: Theme.gold, radius: 20)
        }
        .frame(width: 1024, height: 1024)
    }
}
