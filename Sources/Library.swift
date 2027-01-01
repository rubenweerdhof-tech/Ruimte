import Photos
import SwiftUI

enum CleanKind: String, CaseIterable, Identifiable {
    case duplicates, similar, videos, recordings, screenshots, blurry, live
    var id: String { rawValue }

    var title: String {
        switch self {
        case .duplicates: return "Dubbele foto's"
        case .similar: return "Lijken op elkaar"
        case .videos: return "Grote video's"
        case .recordings: return "Schermopnames"
        case .screenshots: return "Screenshots"
        case .blurry: return "Misschien wazig"
        case .live: return "Live Photo's"
        }
    }

    var icon: String {
        switch self {
        case .duplicates: return "square.on.square"
        case .similar: return "square.stack.3d.down.right"
        case .videos: return "video"
        case .recordings: return "record.circle"
        case .screenshots: return "camera.viewfinder"
        case .blurry: return "drop"
        case .live: return "livephoto"
        }
    }
}

struct Freed: Identifiable {
    let id = UUID()
    let bytes: Int64
}

@MainActor
final class Library: ObservableObject {
    enum State: Equatable { case idle, scanning, ready, denied }

    @Published var state: State = .idle
    @Published var limited = false
    @Published var done = 0
    @Published var total = 0
    @Published private(set) var items: [MediaItem] = []
    @Published private(set) var duplicateGroups: [[MediaItem]] = []
    @Published private(set) var similarGroups: [[MediaItem]] = []
    @Published private(set) var lists: [CleanKind: [MediaItem]] = [:]
    @Published var message: String?
    @Published var celebration: Freed?
    @AppStorage("freedBytes") var freedBytes = 0
    @Published var freeSpace: Int64 = 0
    @Published var totalSpace: Int64 = 0

    init() { refreshSpace() }

    func refreshSpace() {
        let home = URL(fileURLWithPath: NSHomeDirectory())
        let v = try? home.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey])
        freeSpace = v?.volumeAvailableCapacityForImportantUsage ?? 0
        totalSpace = Int64(v?.volumeTotalCapacity ?? 0)
    }

    func scan() async {
        guard state != .scanning else { return }
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else { state = .denied; return }
        limited = status == .limited
        state = .scanning
        done = 0
        total = 0
        let found = await Self.load { n, all in
            Task { @MainActor [weak self] in
                self?.done = n
                self?.total = all
            }
        }
        items = found
        await regroup()
        refreshSpace()
        state = .ready
    }

    private nonisolated static func load(_ progress: @escaping @Sendable (Int, Int) -> Void) async -> [MediaItem] {
        await withCheckedContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async {
                done.resume(returning: PhotoOps.scan(progress: progress))
            }
        }
    }

    private func regroup() async {
        let all = items
        let result = await Task.detached(priority: .userInitiated) { Self.group(all) }.value
        duplicateGroups = result.duplicates
        similarGroups = result.similar
        lists = result.lists
    }

    private nonisolated static func group(_ all: [MediaItem])
        -> (duplicates: [[MediaItem]], similar: [[MediaItem]], lists: [CleanKind: [MediaItem]]) {
        var photos: [MediaItem] = []
        var hashed: [HashedPhoto] = []
        for m in all {
            guard m.asset.mediaType == .image, let hash = m.info.hash else { continue }
            photos.append(m)
            hashed.append(HashedPhoto(
                hash: hash, date: m.asset.creationDate ?? .distantPast,
                width: m.asset.pixelWidth, height: m.asset.pixelHeight, bytes: m.bytes, brightness: m.info.brightness,
                isScreenshot: m.asset.mediaSubtypes.contains(.photoScreenshot), isFavorite: m.asset.isFavorite))
        }
        let duplicates = Grouper.duplicates(hashed).map { $0.map { photos[$0] }.sorted(by: better) }

        // Van elke dubbele foto doet alleen de beste nog mee bij "lijken op elkaar".
        let extra = Set(duplicates.flatMap { $0.dropFirst().map(\.id) })
        let rest = photos.indices.filter { !extra.contains(photos[$0].id) }
        let similar = Grouper.similar(rest.map { hashed[$0] }).map { $0.map { photos[rest[$0]] }.sorted(by: better) }

        let bySize: (MediaItem, MediaItem) -> Bool = { $0.bytes > $1.bytes }
        let videos = all.filter { $0.asset.mediaType == .video }
        let images = all.filter { $0.asset.mediaType == .image }
        let lists: [CleanKind: [MediaItem]] = [
            .videos: videos.filter { !$0.isScreenRecording }.sorted(by: bySize),
            .recordings: videos.filter(\.isScreenRecording).sorted(by: bySize),
            .screenshots: images.filter { $0.asset.mediaSubtypes.contains(.photoScreenshot) },
            .live: images.filter { $0.asset.mediaSubtypes.contains(.photoLive) }.sorted(by: bySize),
            .blurry: images.filter {
                $0.info.hash != nil && $0.info.sharpness < 35 && $0.info.brightness > 30
                    && !$0.asset.isFavorite && !$0.asset.mediaSubtypes.contains(.photoScreenshot)
            }.sorted { $0.info.sharpness < $1.info.sharpness },
        ]
        return (duplicates, similar, lists)
    }

    /// Welke foto je het liefst houdt: favoriet, dan meeste pixels, dan scherpste, dan grootste.
    private nonisolated static func better(_ x: MediaItem, _ y: MediaItem) -> Bool {
        if x.asset.isFavorite != y.asset.isFavorite { return x.asset.isFavorite }
        let px = x.asset.pixelWidth * x.asset.pixelHeight, py = y.asset.pixelWidth * y.asset.pixelHeight
        if px != py { return px > py }
        if abs(x.info.sharpness - y.info.sharpness) > 5 { return x.info.sharpness > y.info.sharpness }
        return x.bytes > y.bytes
    }

    func groups(_ c: CleanKind) -> [[MediaItem]] { c == .duplicates ? duplicateGroups : similarGroups }

    /// Wat je hier ongeveer kunt winnen. Bij groepen blijft de beste staan.
    func summary(_ c: CleanKind) -> (count: Int, bytes: Int64) {
        let m: [MediaItem]
        switch c {
        case .duplicates, .similar: m = groups(c).flatMap { $0.dropFirst() }
        default: m = lists[c] ?? []
        }
        return (m.count, m.reduce(0) { $0 + $1.bytes })
    }

    @discardableResult
    func delete(_ doomed: [MediaItem]) async -> Bool {
        guard !doomed.isEmpty else { return false }
        do {
            try await PhotoOps.delete(doomed.map(\.asset))
        } catch {
            if !PhotoOps.wasCancelled(error) { message = "Verwijderen is niet gelukt. Er is niets weggegooid." }
            return false
        }
        let size = doomed.reduce(0) { $0 + $1.bytes }
        freedBytes += Int(size)
        remove(Set(doomed.map(\.id)))
        refreshSpace()
        celebration = Freed(bytes: size)
        return true
    }

    private func remove(_ ids: Set<String>) {
        let keep: (MediaItem) -> Bool = { !ids.contains($0.id) }
        items = items.filter(keep)
        duplicateGroups = duplicateGroups.map { $0.filter(keep) }.filter { $0.count > 1 }
        similarGroups = similarGroups.map { $0.filter(keep) }.filter { $0.count > 1 }
        lists = lists.mapValues { $0.filter(keep) }
    }

    /// Maakt van Live Photo's gewone foto's en vraagt daarna of de originelen weg mogen.
    func makeStill(_ live: [MediaItem]) async {
        var ok: [MediaItem] = []
        for item in live {
            do {
                try await PhotoOps.saveStill(of: item.asset)
                ok.append(item)
            } catch {
                continue
            }
        }
        let deleted = await delete(ok)
        if !deleted, !ok.isEmpty {
            message = "De gewone foto's zijn bewaard, maar de Live Photo's staan er ook nog."
        } else if ok.count < live.count {
            celebration = nil
            message = "\(live.count - ok.count) van de \(live.count) foto's kon niet worden omgezet. Die zijn niet veranderd."
        }
    }
}
