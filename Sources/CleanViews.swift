import AVFoundation
import Photos
import SwiftUI

// MARK: - Groepen dubbele of lijkende foto's

struct GroupsView: View {
    let category: CleanKind
    @EnvironmentObject private var library: Library
    @State private var chosen: Set<String> = []
    @State private var preview: MediaItem?
    @State private var busy = false
    @State private var prepared = false

    private var groups: [[MediaItem]] { library.groups(category) }
    private var selected: [MediaItem] { groups.joined().filter { chosen.contains($0.id) } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 24) {
                TipStrip(text: category.tip + " Houd een foto ingedrukt om hem groot te zien.", color: category.color)
                    .padding(.horizontal)
                ForEach(groups, id: \.first!.id) { group in
                    GroupRow(group: group, chosen: $chosen, preview: $preview)
                }
            }
            .padding(.vertical)
        }
        .overlay {
            if groups.isEmpty { ContentUnavailableView("Niets gevonden", systemImage: "checkmark.circle") }
        }
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(chosen.isEmpty ? "Kies extra's" : "Kies niets") {
                    if chosen.isEmpty { chooseExtras() } else { chosen = [] }
                }
                .disabled(groups.isEmpty)
            }
        }
        .safeAreaInset(edge: .bottom) {
            DeleteBar(count: selected.count, bytes: selected.reduce(0) { $0 + $1.bytes }, busy: busy) {
                Task {
                    busy = true
                    if await library.delete(selected) { chosen = [] }
                    busy = false
                }
            }
        }
        .sheet(item: $preview) { PreviewSheet(item: $0) }
        .onAppear {
            // Alleen bij echt dubbele foto's staat de keuze alvast klaar.
            if !prepared, category == .duplicates { chooseExtras() }
            prepared = true
        }
    }

    private func chooseExtras() {
        chosen = Set(groups.flatMap { $0.dropFirst().filter { !$0.asset.isFavorite }.map(\.id) })
    }
}

struct GroupRow: View {
    let group: [MediaItem]
    @Binding var chosen: Set<String>
    @Binding var preview: MediaItem?

    private var allGone: Bool { group.allSatisfy { chosen.contains($0.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(group[0].asset.creationDate?.formatted(date: .abbreviated, time: .omitted) ?? "Zonder datum")
                    .font(.headline)
                Spacer()
                if allGone {
                    Text("Je houdt er geen over").font(.subheadline).foregroundStyle(.red)
                }
            }
            .padding(.horizontal)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(group) { item in
                        cell(item)
                    }
                }
                .padding(.horizontal)
            }
        }
    }

    private func cell(_ item: MediaItem) -> some View {
        let on = chosen.contains(item.id)
        return VStack(spacing: 4) {
            Thumb(asset: item.asset, side: 140)
                .frame(width: 140, height: 140)
                .opacity(on ? 0.55 : 1)
                .overlay(alignment: .topTrailing) { SelectMark(on: on) }
                .clipShape(RoundedRectangle(cornerRadius: 12))
                .onTapGesture { chosen.formSymmetricDifference([item.id]) }
                .onLongPressGesture { preview = item }
                .accessibilityLabel(on ? "Foto, wordt verwijderd" : "Foto, blijft")
                .accessibilityAddTraits(.isButton)
            Text(on ? sizeText(item.bytes) : "Houden")
                .font(.caption)
                .foregroundStyle(on ? Color.red : Color.brand)
        }
    }
}

// MARK: - Raster

struct GridScreen: View {
    let category: CleanKind
    @EnvironmentObject private var library: Library
    @State private var chosen: Set<String> = []
    @State private var preview: MediaItem?
    @State private var busy = false

    private var items: [MediaItem] { library.lists[category] ?? [] }
    private var selected: [MediaItem] { items.filter { chosen.contains($0.id) } }
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 3)

    var body: some View {
        ScrollView {
            TipStrip(text: category.tip + " Houd een foto ingedrukt om hem groot te zien.", color: category.color).padding()
            LazyVGrid(columns: columns, spacing: 2) {
                ForEach(items) { item in
                    cell(item)
                }
            }
        }
        .overlay {
            if items.isEmpty { ContentUnavailableView("Niets gevonden", systemImage: "checkmark.circle") }
        }
        .navigationTitle(category.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(chosen.isEmpty ? "Kies alles" : "Kies niets") {
                    chosen = chosen.isEmpty ? Set(items.map(\.id)) : []
                }
                .disabled(items.isEmpty)
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 0) {
                if category == .live, !selected.isEmpty {
                    Button { run { await library.makeStill($0) } } label: {
                        Text("Maak er gewone foto's van").font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(busy)
                    .padding([.horizontal, .top])
                    .background(.bar)
                }
                DeleteBar(count: selected.count, bytes: selected.reduce(0) { $0 + $1.bytes }, busy: busy) {
                    run { await library.delete($0) }
                }
            }
        }
        .sheet(item: $preview) { PreviewSheet(item: $0) }
    }

    private func run(_ work: @escaping ([MediaItem]) async -> Void) {
        let picked = selected
        Task {
            busy = true
            await work(picked)
            chosen.formIntersection(Set(items.map(\.id)))
            busy = false
        }
    }

    private func cell(_ item: MediaItem) -> some View {
        let on = chosen.contains(item.id)
        return Thumb(asset: item.asset)
            .aspectRatio(1, contentMode: .fit)
            .opacity(on ? 0.55 : 1)
            .overlay(alignment: .topTrailing) { SelectMark(on: on) }
            .overlay(alignment: .bottomLeading) {
                Text(sizeText(item.bytes))
                    .font(.caption2.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(.black.opacity(0.55), in: Capsule())
                    .padding(4)
            }
            .onTapGesture { chosen.formSymmetricDifference([item.id]) }
            .onLongPressGesture { preview = item }
            .accessibilityLabel(on ? "Gekozen om te verwijderen" : "Blijft")
            .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Video's

struct VideosView: View {
    @EnvironmentObject private var library: Library
    private var items: [MediaItem] { library.lists[.videos] ?? [] }

    var body: some View {
        List {
            TipStrip(text: CleanKind.videos.tip, color: CleanKind.videos.color)
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
            ForEach(items) { item in
                row(item)
            }
        }
        .overlay {
            if items.isEmpty { ContentUnavailableView("Geen video's", systemImage: "video") }
        }
        .navigationTitle("Grote video's")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ item: MediaItem) -> some View {
        let largest = Double(max(items.first?.bytes ?? 1, 1))
        return NavigationLink { VideoDetail(item: item) } label: {
            HStack(spacing: 12) {
                Thumb(asset: item.asset, side: 80)
                    .frame(width: 80, height: 80)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                VStack(alignment: .leading, spacing: 4) {
                    Text(sizeText(item.bytes)).font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit()
                    HStack {
                        Text(durationText(item.asset.duration))
                        Text(item.asset.creationDate?.formatted(date: .abbreviated, time: .omitted) ?? "")
                    }
                    .font(.subheadline).foregroundStyle(.secondary)
                    ProgressView(value: min(1, Double(item.bytes) / largest)).tint(CleanKind.videos.color)
                        .accessibilityHidden(true)
                }
            }
        }
        .swipeActions {
            Button("Verwijder", role: .destructive) { Task { await library.delete([item]) } }
        }
    }
}

struct VideoDetail: View {
    let item: MediaItem
    @EnvironmentObject private var library: Library
    @Environment(\.dismiss) private var dismiss
    @State private var preset = AVAssetExportPresetHEVC1920x1080
    @State private var busy = false
    @State private var small: (url: URL, bytes: Int64)?
    @State private var showPreview = false

    var body: some View {
        List {
            Section {
                Button { showPreview = true } label: {
                    Thumb(asset: item.asset, side: 320)
                        .frame(height: 260)
                        .overlay {
                            Image(systemName: "play.circle.fill").font(.system(size: 54))
                                .foregroundStyle(.white).shadow(radius: 4)
                        }
                }
                .buttonStyle(.plain)
                .listRowInsets(EdgeInsets())
                .accessibilityLabel("Speel video af")
                LabeledContent("Grootte", value: sizeText(item.bytes))
                LabeledContent("Lengte", value: durationText(item.asset.duration))
            }
            if let small {
                Section("Resultaat") {
                    LabeledContent("Nieuwe grootte", value: sizeText(small.bytes))
                    LabeledContent("Je wint", value: sizeText(item.bytes - small.bytes))
                    Button("Bewaar klein en verwijder origineel") { Task { await finish(small) } }
                        .disabled(busy)
                    Button("Annuleer", role: .cancel) { discard() }
                        .disabled(busy)
                }
            } else {
                Section {
                    Picker("Kwaliteit", selection: $preset) {
                        Text("Goed (1080p)").tag(AVAssetExportPresetHEVC1920x1080)
                        Text("Klein (720p)").tag(AVAssetExportPreset1280x720)
                        Text("Heel klein").tag(AVAssetExportPresetMediumQuality)
                    }
                    Button { Task { await shrink() } } label: {
                        HStack {
                            Text(busy ? "Bezig, laat de app open" : "Verklein video")
                            Spacer()
                            if busy { ProgressView() }
                        }
                    }
                    .disabled(busy)
                } header: {
                    Text("Verkleinen")
                } footer: {
                    Text("Je ziet eerst hoeveel het scheelt. Je origineel blijft staan tot jij kiest.")
                }
            }
            Section {
                Button("Verwijder video", role: .destructive) {
                    Task { if await library.delete([item]) { dismiss() } }
                }
                .disabled(busy)
            }
        }
        .navigationTitle("Video")
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(busy)
        .sheet(isPresented: $showPreview) { PreviewSheet(item: item) }
        .onDisappear { if !showPreview, !busy { discard() } }
    }

    private func shrink() async {
        busy = true
        defer { busy = false }
        do {
            let result = try await PhotoOps.compress(item.asset, preset: preset)
            if item.bytes > 0, result.bytes >= item.bytes {
                try? FileManager.default.removeItem(at: result.url)
                throw OpsError.notSmaller
            }
            small = result
        } catch {
            library.message = error.localizedDescription
        }
    }

    private func finish(_ result: (url: URL, bytes: Int64)) async {
        busy = true
        defer { busy = false }
        do {
            try await PhotoOps.saveVideo(result.url, like: item.asset)
        } catch {
            library.message = "Bewaren is niet gelukt. Je origineel is niet veranderd."
            return
        }
        small = nil
        if await library.delete([item]) {
            library.freedBytes = max(0, library.freedBytes - Int(result.bytes))
            dismiss()
        } else {
            library.message = "De kleine versie is bewaard. Het origineel staat er ook nog."
        }
    }

    private func discard() {
        if let small { try? FileManager.default.removeItem(at: small.url) }
        small = nil
    }
}
