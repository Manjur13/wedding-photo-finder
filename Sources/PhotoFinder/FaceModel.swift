import Foundation
import CoreML
import Vision

/// The face recognition model (FaceNet, InceptionResnetV1 trained on VGGFace2), converted to Core ML.
/// It turns a face picture into 512 numbers; pictures of the same person give nearby numbers,
/// even with different clothes, light or angle. Runs fully on this Mac.
enum FaceModel {
    static let shared: VNCoreMLModel? = load()

    /// Finds Models/FaceNet.mlpackage: inside the .app, or in the project folder when run from a build.
    static func packageURL() -> URL? {
        if let u = Bundle.main.url(forResource: "FaceNet", withExtension: "mlpackage") { return u }
        if let p = ProcessInfo.processInfo.environment["PF_MODEL"] { return URL(fileURLWithPath: p) }
        var dir = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0..<6 {
            let candidate = dir.appendingPathComponent("Models/FaceNet.mlpackage")
            if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            dir = dir.deletingLastPathComponent()
        }
        return nil
    }

    static func load() -> VNCoreMLModel? {
        guard let pkg = packageURL() else {
            NSLog("PhotoFinder: FaceNet model not found")
            return nil
        }
        let fm = FileManager.default
        let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhotoFinder", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let compiled = dir.appendingPathComponent("FaceNet.mlmodelc")
        let stamp = dir.appendingPathComponent("FaceNet.stamp")

        // Compile once; recompile only if the model package changes.
        let manifest = pkg.appendingPathComponent("Manifest.json")
        let pkgDate = (try? fm.attributesOfItem(atPath: manifest.path)[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0
        let wanted = "\(pkg.path)|\(pkgDate)"
        let have = try? String(contentsOf: stamp, encoding: .utf8)
        if have != wanted || !fm.fileExists(atPath: compiled.path) {
            do {
                let tmp = try MLModel.compileModel(at: pkg)
                try? fm.removeItem(at: compiled)
                try fm.moveItem(at: tmp, to: compiled)
                try wanted.write(to: stamp, atomically: true, encoding: .utf8)
            } catch {
                NSLog("PhotoFinder: could not compile FaceNet model: \(error)")
                return nil
            }
        }
        do {
            let cfg = MLModelConfiguration()
            cfg.computeUnits = .all
            return try VNCoreMLModel(for: MLModel(contentsOf: compiled, configuration: cfg))
        } catch {
            NSLog("PhotoFinder: could not load FaceNet model: \(error)")
            return nil
        }
    }

    /// 512 numbers describing the face, scaled to length 1.
    static func embedding(of img: CGImage) -> [Float]? {
        guard let model = shared else { return nil }
        let req = VNCoreMLRequest(model: model)
        req.imageCropAndScaleOption = .scaleFill
        let handler = VNImageRequestHandler(cgImage: img, options: [:])
        do { try handler.perform([req]) } catch { return nil }
        guard let obs = req.results?.first as? VNCoreMLFeatureValueObservation,
              let arr = obs.featureValue.multiArrayValue else { return nil }
        let v = (0..<arr.count).map { arr[$0].floatValue }
        let norm = sqrt(v.reduce(0) { $0 + $1 * $1 })
        guard norm > 0 else { return nil }
        return v.map { $0 / norm }
    }
}
