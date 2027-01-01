import CryptoKit
import SwiftUI
import UniformTypeIdentifiers

struct FoundFile: Identifiable, Sendable {
    let url: URL
    let bytes: Int64
    let modified: Date?
    var copyOf: String?
    var id: URL { url }
}

enum FileScan {
    static func run(_ folder: URL) -> [FoundFile] {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isRegularFileKey, .contentModificationDateKey,
                                         .isUbiquitousItemKey, .ubiquitousItemDownloadingStatusKey]
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: Array(keys),
                                                          options: [.skipsHiddenFiles]) else { return [] }
        var files: [FoundFile] = []
        var local: Set<URL> = []
        for case let url as URL in walker {
            guard let v = try? url.resourceValues(forKeys: keys), v.isRegularFile == true else { continue }
            files.append(FoundFile(url: url, bytes: Int64(v.fileSize ?? 0), modified: v.contentModificationDate))
            // Bestanden die alleen in iCloud staan niet openen, anders worden ze eerst gedownload.
            if v.isUbiquitousItem != true || v.ubiquitousItemDownloadingStatus == .current { local.insert(url) }
        }
        files.sort { $0.bytes > $1.bytes }

        var bySize: [Int64: [Int]] = [:]
        for i in files.indices where files[i].bytes > 100_000 && local.contains(files[i].url) {
            bySize[files[i].bytes, default: []].append(i)
        }
        for same in bySize.values where same.count > 1 {
            var first: [SHA256.Digest: Int] = [:]
            for i in same {
                guard let hash = digest(files[i].url) else { continue }
                if let j = first[hash] { files[i].copyOf = files[j].url.lastPathComponent } else { first[hash] = i }
            }
        }
        return Array(files.prefix(300))
    }

    private static func digest(_ url: URL) -> SHA256.Digest? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var sha = SHA256()
        var more = true
        while more {
            let ok: Bool = autoreleasepool {
                do {
                    guard let data = try handle.read(upToCount: 1 << 20), !data.isEmpty else { more = false; return true }
                    sha.update(data: data)
                    return true
                } catch {
                    return false
                }
            }
            if !ok { return nil }
        }
        return sha.finalize()
    }
}

struct FilesView: View {
    @EnvironmentObject private var library: Library
    @State private var picking = false
    @State private var folder: URL?
    @State private var files: [FoundFile] = []
    @State private var busy = false
    @State private var doomed: FoundFile?

    var body: some View {
        List {
            Section {
                Button(folder == nil ? "Kies een map" : "Kies een andere map", systemImage: "folder") { picking = true }
                    .disabled(busy)
                if busy { ProgressView("Map doorzoeken") }
            } footer: {
                Text("Kies bijvoorbeeld Downloads of een andere map op je iPhone. De app ziet alleen de map die jij kiest.")
            }
            if let folder, !busy {
                Section(folder.lastPathComponent) {
                    if files.isEmpty { Text("Geen bestanden gevonden.") }
                    ForEach(files) { file in
                        row(file).swipeActions {
                            Button("Verwijder") { doomed = file }.tint(.red)
                        }
                    }
                }
            }
        }
        .navigationTitle("Grote bestanden")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { open(url) }
        }
        .confirmationDialog("Dit bestand definitief verwijderen?", isPresented: Binding(
            get: { doomed != nil }, set: { if !$0 { doomed = nil } }), titleVisibility: .visible, presenting: doomed) { file in
            Button("Verwijder \(sizeText(file.bytes))", role: .destructive) { remove(file) }
        } message: { file in
            Text("\(file.url.lastPathComponent) komt niet in Recent verwijderd. Je kunt dit niet terugdraaien.")
        }
        .onDisappear { folder?.stopAccessingSecurityScopedResource() }
    }

    private func row(_ file: FoundFile) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(file.url.lastPathComponent).lineLimit(2)
                if let copy = file.copyOf {
                    Text("Zelfde als \(copy)").font(.subheadline).foregroundStyle(.orange)
                } else if let date = file.modified {
                    Text(date.formatted(date: .abbreviated, time: .omitted)).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Text(sizeText(file.bytes)).font(.headline).monospacedDigit()
        }
    }

    private func open(_ url: URL) {
        folder?.stopAccessingSecurityScopedResource()
        guard url.startAccessingSecurityScopedResource() else {
            folder = nil
            library.message = "Deze map mag de app niet openen. Kies een andere map."
            return
        }
        folder = url
        busy = true
        Task {
            files = await Task.detached(priority: .userInitiated) { FileScan.run(url) }.value
            busy = false
        }
    }

    private func remove(_ file: FoundFile) {
        do {
            try FileManager.default.removeItem(at: file.url)
            files.removeAll { $0.id == file.id }
            library.freedBytes += Int(file.bytes)
            library.refreshSpace()
        } catch {
            library.message = "Dit bestand kon niet worden verwijderd."
        }
    }
}
