import AVFoundation
import Photos
import UIKit
import Vision

/// Gegevens per foto die we bewaren, zodat een tweede scan snel gaat.
struct PhotoInfo: Codable {
    var hash: PhotoHash?
    var sharpness: Double
    var brightness: Double
    var bytes: Int64
    var fileName: String
    var modified: Double
}

struct MediaItem: Identifiable {
    let asset: PHAsset
    let info: PhotoInfo
    var id: String { asset.localIdentifier }
    var bytes: Int64 { info.bytes }
    var isScreenRecording: Bool {
        asset.mediaType == .video
            && (info.fileName.hasPrefix("RPReplay") || info.fileName.hasPrefix("ScreenRecording"))
    }
}

enum OpsError: LocalizedError {
    case noVideo, exportFailed, notSmaller, noPhoto

    var errorDescription: String? {
        switch self {
        case .noVideo: return "Deze video kon niet worden geladen. Staat hij in iCloud? Controleer dan je internet."
        case .exportFailed: return "Het verkleinen is mislukt. Je originele video is niet veranderd."
        case .notSmaller: return "Deze video wordt niet kleiner met deze instelling. Je origineel is niet veranderd."
        case .noPhoto: return "Deze foto kon niet worden geladen. Je origineel is niet veranderd."
        }
    }
}

/// Al het werk met de fotobibliotheek, buiten de hoofdthread.
enum PhotoOps {
    // MARK: Scannen

    static func fetchAll() -> [PHAsset] {
        let options = PHFetchOptions()
        options.includeAssetSourceTypes = [.typeUserLibrary]
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let result = PHAsset.fetchAssets(with: options)
        var out: [PHAsset] = []
        out.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            if asset.mediaType == .image || asset.mediaType == .video { out.append(asset) }
        }
        return out
    }

    private static var cacheURL: URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("scan-v1.json")
    }

    /// Blokkeert, dus alleen vanaf een achtergrondthread aanroepen.
    static func scan(progress: @escaping @Sendable (Int, Int) -> Void) -> [MediaItem] {
        let assets = fetchAll()
        var cache: [String: PhotoInfo] = [:]
        if let data = try? Data(contentsOf: cacheURL),
           let old = try? JSONDecoder().decode([String: PhotoInfo].self, from: data) {
            cache = old
        }
        var infos = [PhotoInfo?](repeating: nil, count: assets.count)
        let chunk = 48
        var start = 0
        while start < assets.count {
            let end = min(start + chunk, assets.count)
            let lock = NSLock()
            var part: [Int: PhotoInfo] = [:]
            DispatchQueue.concurrentPerform(iterations: end - start) { n in
                let asset = assets[start + n]
                let stamp = asset.modificationDate?.timeIntervalSince1970 ?? 0
                let info: PhotoInfo
                if let known = cache[asset.localIdentifier], known.modified == stamp,
                   known.hash != nil || asset.mediaType == .video {
                    info = known
                } else {
                    info = autoreleasepool { analyse(asset, stamp: stamp) }
                }
                lock.lock()
                part[start + n] = info
                lock.unlock()
            }
            for (i, info) in part { infos[i] = info }
            start = end
            progress(end, assets.count)
        }
        var items: [MediaItem] = []
        var fresh: [String: PhotoInfo] = [:]
        for (i, asset) in assets.enumerated() {
            guard let info = infos[i] else { continue }
            items.append(MediaItem(asset: asset, info: info))
            fresh[asset.localIdentifier] = info
        }
        if let data = try? JSONEncoder().encode(fresh) { try? data.write(to: cacheURL, options: .atomic) }
        return items
    }

    private static func analyse(_ asset: PHAsset, stamp: Double) -> PhotoInfo {
        let resources = PHAssetResource.assetResources(for: asset)
        var bytes: Int64 = 0
        for r in resources {
            // "fileSize" staat niet in de documentatie van Apple. Werkt het niet, dan is de grootte 0.
            if r.responds(to: NSSelectorFromString("fileSize")),
               let n = r.value(forKey: "fileSize") as? NSNumber {
                bytes += n.int64Value
            }
        }
        let main = resources.first { $0.type == .photo || $0.type == .video } ?? resources.first
        var info = PhotoInfo(hash: nil, sharpness: 0, brightness: 0, bytes: bytes,
                             fileName: main?.originalFilename ?? "", modified: stamp)
        guard asset.mediaType == .image else { return info }

        let options = PHImageRequestOptions()
        options.isSynchronous = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = false
        var image: CGImage?
        PHImageManager.default().requestImage(for: asset, targetSize: CGSize(width: 256, height: 256),
                                              contentMode: .aspectFit, options: options) { result, _ in
            image = result?.cgImage
        }
        guard let cg = image else { return info }
        if let small = gray(cg, 17, 16) {
            info.hash = PhotoHash(gray: small)
            info.brightness = Double(small.reduce(0) { $0 + Int($1) }) / Double(small.count)
        }
        let scale = 256.0 / Double(max(cg.width, cg.height))
        let w = max(3, Int(Double(cg.width) * scale)), h = max(3, Int(Double(cg.height) * scale))
        if let medium = gray(cg, w, h) { info.sharpness = sharpness(gray: medium, width: w, height: h) }
        return info
    }

    private static func gray(_ image: CGImage, _ w: Int, _ h: Int) -> [UInt8]? {
        var px = [UInt8](repeating: 0, count: w * h)
        let ok = px.withUnsafeMutableBytes { buf -> Bool in
            guard let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                      space: CGColorSpaceCreateDeviceGray(),
                                      bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            ctx.interpolationQuality = .medium
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
            return true
        }
        return ok ? px : nil
    }

    // MARK: Verwijderen

    /// iOS vraagt zelf nog om bevestiging. Gooit een fout als je dan annuleert.
    static func delete(_ assets: [PHAsset]) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetChangeRequest.deleteAssets(assets as NSArray)
        }
    }

    static func wasCancelled(_ error: Error) -> Bool {
        (error as? PHPhotosError)?.code == .userCancelled
    }

    // MARK: Video's

    static func loadVideo(_ asset: PHAsset) async -> AVAsset? {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        return await withCheckedContinuation { done in
            PHImageManager.default().requestAVAsset(forVideo: asset, options: options) { video, _, _ in
                done.resume(returning: video)
            }
        }
    }

    /// Maakt een kleinere kopie in een tijdelijke map.
    static func compress(_ asset: PHAsset, preset: String) async throws -> (url: URL, bytes: Int64) {
        guard let video = await loadVideo(asset) else { throw OpsError.noVideo }
        guard let export = AVAssetExportSession(asset: video, presetName: preset) else { throw OpsError.exportFailed }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        export.outputURL = url
        export.outputFileType = .mp4
        export.shouldOptimizeForNetworkUse = true
        await export.export()
        guard export.status == .completed else {
            try? FileManager.default.removeItem(at: url)
            throw OpsError.exportFailed
        }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        return (url, Int64(size))
    }

    /// Bewaart de kleine versie met de datum en plaats van het origineel.
    static func saveVideo(_ url: URL, like original: PHAsset) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .video, fileURL: url, options: nil)
            request.creationDate = original.creationDate
            request.location = original.location
            request.isFavorite = original.isFavorite
        }
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: Live Photo's

    /// Bewaart alleen de foto van een Live Photo als nieuwe, gewone foto.
    static func saveStill(of asset: PHAsset) async throws {
        let resources = PHAssetResource.assetResources(for: asset)
        guard let still = resources.first(where: { $0.type == .fullSizePhoto })
            ?? resources.first(where: { $0.type == .photo }) else { throw OpsError.noPhoto }
        let ext = (still.originalFilename as NSString).pathExtension
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + "." + (ext.isEmpty ? "heic" : ext))
        let options = PHAssetResourceRequestOptions()
        options.isNetworkAccessAllowed = true
        try await PHAssetResourceManager.default().writeData(for: still, toFile: url, options: options)
        defer { try? FileManager.default.removeItem(at: url) }
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, fileURL: url, options: nil)
            request.creationDate = asset.creationDate
            request.location = asset.location
            request.isFavorite = asset.isFavorite
        }
    }

    // MARK: Appslijst lezen

    static func readApps(from assets: [PHAsset], progress: @escaping @Sendable (Double) -> Void) async -> [AppUsage] {
        var frames: [[AppUsage]] = []
        for (n, asset) in assets.enumerated() {
            let base = Double(n) / Double(assets.count), share = 1 / Double(assets.count)
            if asset.mediaType == .video {
                guard let video = await loadVideo(asset) else { continue }
                let generator = AVAssetImageGenerator(asset: video)
                generator.appliesPreferredTrackTransform = true
                generator.requestedTimeToleranceBefore = .zero
                generator.requestedTimeToleranceAfter = CMTime(seconds: 0.1, preferredTimescale: 600)
                let length = min(asset.duration, 120)
                var t = 0.0
                while t < length {
                    if let shot = try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)) {
                        frames.append(readFrame(shot.image))
                    }
                    t += 0.4
                    progress(base + share * min(1, t / max(length, 0.1)))
                }
            } else if let image = await loadFullImage(asset) {
                frames.append(readFrame(image))
                progress(base + share)
            }
        }
        return StorageListParser.merge(frames)
    }

    private static func loadFullImage(_ asset: PHAsset) async -> CGImage? {
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        return await withCheckedContinuation { done in
            PHImageManager.default().requestImageDataAndOrientation(for: asset, options: options) { data, _, _, _ in
                done.resume(returning: data.flatMap { UIImage(data: $0)?.cgImage })
            }
        }
    }

    private static func readFrame(_ image: CGImage) -> [AppUsage] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        let supported = (try? request.supportedRecognitionLanguages()) ?? []
        let wanted = ["nl-NL", "en-US"].filter { supported.contains($0) }
        if !wanted.isEmpty { request.recognitionLanguages = wanted }
        try? VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        let lines = (request.results ?? []).compactMap { seen -> TextLine? in
            guard let text = seen.topCandidates(1).first?.string else { return nil }
            return TextLine(text: text, x: Double(seen.boundingBox.minX), y: 1 - Double(seen.boundingBox.midY))
        }
        return StorageListParser.parse(lines)
    }
}
