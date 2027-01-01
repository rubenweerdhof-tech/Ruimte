import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var library: Library

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    StorageHero()
                    switch library.state {
                    case .idle: startCard
                    case .scanning: ScanCard()
                    case .denied: deniedCard
                    case .ready: results
                    }
                    DailyTip()
                    NavigationLink { FilesView() } label: {
                        Card {
                            HStack(spacing: 12) {
                                IconTile(icon: "folder.fill", color: .brand)
                                VStack(alignment: .leading) {
                                    Text("Bestanden").font(.headline)
                                    Text("Zoek grote bestanden in een map").font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal)
                .padding(.bottom, 24)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Ruimte")
            .navigationDestination(for: CleanKind.self) { kind in
                switch kind {
                case .duplicates, .similar: GroupsView(category: kind)
                case .videos: VideosView()
                default: GridScreen(category: kind)
                }
            }
            .refreshable {
                if library.state == .ready { await library.scan() }
            }
            .onAppear { library.refreshSpace() }
        }
    }

    private var startCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text("Kijk wat er weg kan").font(.title3.bold())
                Text("De app zoekt dubbele foto's, grote video's en meer. Er gaat niets weg zonder dat jij het bevestigt.")
                    .foregroundStyle(.secondary)
                Button { Task { await library.scan() } } label: {
                    Text("Scan mijn foto's").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
                }
                .buttonStyle(.borderedProminent)
            }
        }
    }

    private var deniedCard: some View {
        Card {
            VStack(alignment: .leading, spacing: 14) {
                Text("Ruimte mag je foto's nog niet zien").font(.title3.bold())
                Text("Kies bij Foto's voor Volledige toegang en kom daarna terug.").foregroundStyle(.secondary)
                Button("Open Instellingen") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                }
                .buttonStyle(.borderedProminent)
                Button("Probeer opnieuw") { Task { await library.scan() } }
            }
        }
    }

    @ViewBuilder private var results: some View {
        if library.limited {
            TipStrip(text: "Je hebt maar een deel van je foto's gedeeld. Zet Foto's op Volledige toegang in Instellingen om alles te scannen.",
                     color: .orange)
        }
        if let best = CleanKind.allCases.max(by: { library.summary($0).bytes < library.summary($1).bytes }),
           library.summary(best).bytes > 0 {
            NavigationLink(value: best) { BestStart(kind: best, bytes: library.summary(best).bytes) }
                .buttonStyle(.plain)
        }
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
            ForEach(CleanKind.allCases) { kind in
                NavigationLink(value: kind) { KindCard(kind: kind, summary: library.summary(kind)) }
                    .buttonStyle(.plain)
            }
        }
        Text("Een foto kan in meer lijsten staan. Trek omlaag om opnieuw te scannen.")
            .font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Groene kaart met hoeveel er nog vrij is.
struct StorageHero: View {
    @EnvironmentObject private var library: Library

    private var used: Double {
        library.totalSpace > 0 ? 1 - Double(library.freeSpace) / Double(library.totalSpace) : 0
    }

    private var advice: String {
        if used > 0.95 { return "Bijna vol. Begin met je grote video's." }
        if used > 0.85 { return "Het wordt krap. Tijd om op te ruimen." }
        return "Je hebt nog genoeg ruimte."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(sizeText(library.freeSpace))
                        .font(.system(size: 42, weight: .bold, design: .rounded))
                        .minimumScaleFactor(0.5).lineLimit(1)
                        .contentTransition(.numericText())
                    Text("vrij van \(sizeText(library.totalSpace))").foregroundStyle(.white.opacity(0.85))
                }
                Spacer(minLength: 12)
                ZStack {
                    Circle().stroke(.white.opacity(0.2), lineWidth: 11)
                    Circle().trim(from: 0, to: used)
                        .stroke(used > 0.95 ? Color.orange : Color.mint, style: StrokeStyle(lineWidth: 11, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(Int((used * 100).rounded()))%").font(.headline).monospacedDigit()
                }
                .frame(width: 84, height: 84)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(Int((used * 100).rounded())) procent vol")
            }
            Text(advice).font(.headline)
            if library.freedBytes > 0 {
                Label("Al \(sizeText(Int64(library.freedBytes))) opgeruimd", systemImage: "checkmark.seal.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.mint)
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [.brand, .brandDeep], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 28))
        .animation(.smooth, value: library.freeSpace)
    }
}

struct ScanCard: View {
    @EnvironmentObject private var library: Library

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Bezig met scannen").font(.title3.bold())
                    Spacer()
                    Text("\(library.done) van \(library.total)").foregroundStyle(.secondary).monospacedDigit()
                }
                ProgressView(value: Double(library.done), total: Double(max(library.total, 1)))
                Text("De eerste keer duurt het langst. Laat de app open staan.").font(.subheadline).foregroundStyle(.secondary)
                TimelineView(.periodic(from: .now, by: 6)) { timeline in
                    TipStrip(text: Tips.daily[Int(timeline.date.timeIntervalSince1970 / 6) % Tips.daily.count])
                }
            }
        }
    }
}

struct BestStart: View {
    let kind: CleanKind
    let bytes: Int64

    var body: some View {
        HStack(spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Begin hier").font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.9))
                Text("\(kind.title), \(sizeText(bytes))").font(.title3.bold())
            }
            Spacer()
            Image(systemName: "arrow.right.circle.fill").font(.largeTitle)
        }
        .foregroundStyle(.white)
        .padding(18)
        .background(kind.color.gradient, in: RoundedRectangle(cornerRadius: 22))
    }
}

struct KindCard: View {
    let kind: CleanKind
    let summary: (count: Int, bytes: Int64)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            IconTile(icon: kind.icon, color: kind.color)
            VStack(alignment: .leading, spacing: 2) {
                Text(kind.title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Text(summary.count == 0 ? "Schoon" : sizeText(summary.bytes))
                    .font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit()
                Text(summary.count == 0 ? "Niets gevonden" : "\(summary.count) stuks")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
