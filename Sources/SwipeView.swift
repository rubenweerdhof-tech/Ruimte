import SwiftUI

struct Month: Identifiable, Hashable {
    let start: Date
    let ids: [String]
    var id: Date { start }
    var title: String { start.formatted(.dateTime.month(.wide).year()) }
}

/// Onthoudt welke foto's je al hebt bekeken en wilt houden.
enum Kept {
    private static let key = "keptIDs"
    static func load() -> Set<String> { Set(UserDefaults.standard.stringArray(forKey: key) ?? []) }
    static func save(_ ids: Set<String>) { UserDefaults.standard.set(Array(ids), forKey: key) }
}

struct SwipeHome: View {
    @EnvironmentObject private var library: Library
    @State private var kept: Set<String> = []
    @State private var months: [Month] = []

    var body: some View {
        NavigationStack {
            List(months) { month in
                let left = month.ids.filter { !kept.contains($0) }.count
                NavigationLink(value: month) {
                    HStack {
                        Text(month.title)
                        Spacer()
                        if left == 0 {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.brand)
                                .accessibilityLabel("Klaar")
                        } else {
                            Text("\(left)").foregroundStyle(.secondary).monospacedDigit()
                        }
                    }
                }
            }
            .overlay {
                if library.state != .ready {
                    ContentUnavailableView {
                        Label("Eerst scannen", systemImage: "hand.draw")
                    } description: {
                        Text("Daarna ga je per maand door je foto's. Links is weg, rechts is houden.")
                    } actions: {
                        if library.state == .scanning {
                            ProgressView()
                        } else {
                            Button("Scan mijn foto's") { Task { await library.scan() } }
                                .buttonStyle(.borderedProminent)
                        }
                    }
                }
            }
            .navigationTitle("Swipen")
            .navigationDestination(for: Month.self) { SwipeDeck(month: $0) }
            .onAppear { refresh() }
            .onChange(of: library.items.count) { refresh() }
        }
    }

    private func refresh() {
        kept = Kept.load()
        let cal = Calendar.current
        let groups = Dictionary(grouping: library.items) { item in
            cal.dateInterval(of: .month, for: item.asset.creationDate ?? .distantPast)?.start ?? .distantPast
        }
        months = groups.map { Month(start: $0.key, ids: $0.value.map(\.id)) }.sorted { $0.start > $1.start }
    }
}

struct SwipeDeck: View {
    let month: Month
    @EnvironmentObject private var library: Library
    @State private var queue: [MediaItem] = []
    @State private var index = 0
    @State private var trash: [MediaItem] = []
    @State private var drag: CGSize = .zero
    @State private var preview: MediaItem?
    @State private var busy = false

    private var current: MediaItem? { index < queue.count ? queue[index] : nil }
    private var trashBytes: Int64 { trash.reduce(0) { $0 + $1.bytes } }

    var body: some View {
        VStack(spacing: 16) {
            if let item = current {
                card(item)
                buttons(item)
            } else {
                ContentUnavailableView("Deze maand is klaar", systemImage: "checkmark.circle",
                                       description: Text(trash.isEmpty ? "Er is niets om weg te gooien."
                                                         : "Gooi hieronder weg wat je hebt gekozen."))
            }
        }
        .padding(.top)
        .navigationTitle(current == nil ? month.title : "\(index + 1) van \(queue.count)")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .safeAreaInset(edge: .bottom) {
            DeleteBar(count: trash.count, bytes: trashBytes, busy: busy) {
                Task {
                    busy = true
                    let doomed = trash
                    if await library.delete(doomed) {
                        let gone = Set(doomed.map(\.id))
                        index -= queue.prefix(index).filter { gone.contains($0.id) }.count
                        queue.removeAll { gone.contains($0.id) }
                        trash = []
                    }
                    busy = false
                }
            }
        }
        .sheet(item: $preview) { PreviewSheet(item: $0) }
        .onAppear {
            guard queue.isEmpty else { return }
            let kept = Kept.load(), wanted = Set(month.ids)
            queue = library.items.filter { wanted.contains($0.id) && !kept.contains($0.id) }
        }
    }

    private func card(_ item: MediaItem) -> some View {
        FullImage(asset: item.asset)
            .id(item.id)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(.secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .overlay(alignment: .topLeading) { stamp("Houden", Color.brand, drag.width / 100) }
            .overlay(alignment: .topTrailing) { stamp("Weg", .red, -drag.width / 100) }
            .overlay(alignment: .bottomLeading) {
                HStack {
                    if item.asset.mediaType == .video {
                        Image(systemName: "video.fill")
                        Text(durationText(item.asset.duration))
                    }
                    Text(sizeText(item.bytes))
                }
                .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background(.black.opacity(0.55), in: Capsule())
                .padding(12)
            }
            .padding(.horizontal)
            .offset(x: drag.width, y: drag.height / 4)
            .rotationEffect(.degrees(Double(drag.width) / 22))
            .onTapGesture { preview = item }
            .gesture(
                DragGesture()
                    .onChanged { drag = $0.translation }
                    .onEnded { value in
                        if value.translation.width < -100 {
                            decide(item, keep: false)
                        } else if value.translation.width > 100 {
                            decide(item, keep: true)
                        } else {
                            withAnimation(.spring) { drag = .zero }
                        }
                    })
    }

    private func stamp(_ text: String, _ color: Color, _ strength: Double) -> some View {
        Text(text).font(.title2.bold()).foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(color, in: Capsule())
            .padding(16)
            .opacity(min(1, max(0, strength)))
    }

    private func buttons(_ item: MediaItem) -> some View {
        HStack(spacing: 36) {
            round("trash", .red, "Weg") { decide(item, keep: false) }
            round("arrow.uturn.backward", .gray, "Terug") { undo() }
                .disabled(index == 0)
            round("checkmark", .brand, "Houden") { decide(item, keep: true) }
        }
        .padding(.bottom, 8)
    }

    private func round(_ icon: String, _ color: Color, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title2.bold()).foregroundStyle(.white)
                .frame(width: 60, height: 60).background(color, in: Circle())
        }
        .accessibilityLabel(label)
        .disabled(busy)
    }

    private func decide(_ item: MediaItem, keep: Bool) {
        guard current?.id == item.id, !busy else { return }
        if keep {
            var kept = Kept.load()
            kept.insert(item.id)
            Kept.save(kept)
        } else {
            trash.append(item)
        }
        drag = .zero
        index += 1
    }

    private func undo() {
        guard index > 0 else { return }
        index -= 1
        let id = queue[index].id
        trash.removeAll { $0.id == id }
        var kept = Kept.load()
        kept.remove(id)
        Kept.save(kept)
    }
}
