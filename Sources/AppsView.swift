import Photos
import PhotosUI
import SwiftUI

struct AppsView: View {
    enum Order: String, CaseIterable { case size = "Grootste", unused = "Lang niet gebruikt" }

    @State private var apps: [AppUsage] = []
    @State private var picks: [PhotosPickerItem] = []
    @State private var order = Order.size
    @State private var reading = false
    @State private var progress = 0.0
    @State private var problem: String?

    private var shown: [AppUsage] {
        let left = apps.filter { !$0.removed }
        switch order {
        case .size: return left.sorted { $0.bytes > $1.bytes }
        case .unused: return left.filter { $0.isForgotten() }.sorted { $0.bytes > $1.bytes }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if apps.isEmpty { steps } else { results }
                Section {
                    Button("Open iPhone-opslag", systemImage: "gear") { openStorage() }
                    PhotosPicker(selection: $picks, maxSelectionCount: 20, matching: .any(of: [.images, .videos]),
                                 photoLibrary: .shared()) {
                        Label(apps.isEmpty ? "Kies je schermopname" : "Lees een nieuwe opname", systemImage: "film")
                    }
                    .disabled(reading)
                    if reading {
                        ProgressView(value: progress) { Text("Bezig met lezen") }
                    }
                } footer: {
                    Text("Komt de knop niet op de goede plek uit? Ga dan naar Instellingen, Algemeen, iPhone-opslag.")
                }
            }
            .navigationTitle("Apps")
            .onAppear(perform: load)
            .onChange(of: picks) { if !picks.isEmpty { Task { await read() } } }
            .alert("Lezen is niet gelukt", isPresented: Binding(
                get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("Oké") {}
            } message: {
                Text(problem ?? "")
            }
        }
    }

    private var steps: some View {
        Section {
            step("record.circle", "Zet een schermopname aan in het bedieningspaneel.")
            step("gear", "Open iPhone-opslag en wacht tot de lijst met apps er staat.")
            step("hand.draw", "Scrol rustig helemaal naar beneden en stop de opname.")
            step("film", "Kies de opname hieronder. Screenshots werken ook.")
        } header: {
            Text("Zo vind je grote en vergeten apps")
        } footer: {
            Text("Apple laat apps niet zien welke andere apps je hebt. Daarom leest Ruimte het uit jouw opname. Die blijft op je telefoon.")
        }
    }

    private func step(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            IconTile(icon: icon, color: .brand, size: 36)
            Text(text)
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder private var results: some View {
        Section {
            Picker("Volgorde", selection: $order) {
                ForEach(Order.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets())
        }
        Section {
            if shown.isEmpty { Text("Geen apps die je langer dan 3 maanden niet hebt gebruikt.") }
            ForEach(shown) { app in
                AppRow(app: app).swipeActions {
                    Button("Is weg") { markRemoved(app) }.tint(.brand)
                }
            }
        } header: {
            Text("\(shown.count) apps, samen \(sizeText(shown.reduce(0) { $0 + $1.bytes }))")
        } footer: {
            Text("Verwijderen doe je zelf: tik in iPhone-opslag op de app. Met Ruim app op blijven je gegevens bewaard, met Verwijder app niet. Veeg hier daarna naar links om hem af te vinken.")
        }
    }

    private func openStorage() {
        guard let exact = URL(string: "App-prefs:General&path=STORAGE_MGMT"),
              let plain = URL(string: "App-prefs:") else { return }
        UIApplication.shared.open(exact) { ok in
            if !ok { UIApplication.shared.open(plain) }
        }
    }

    private func read() async {
        reading = true
        progress = 0
        defer { reading = false; picks = [] }
        let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        guard status == .authorized || status == .limited else {
            problem = "Geef Ruimte eerst toegang tot je foto's in Instellingen."
            return
        }
        let ids = picks.compactMap(\.itemIdentifier)
        var assets: [PHAsset] = []
        PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil).enumerateObjects { a, _, _ in assets.append(a) }
        guard !assets.isEmpty else {
            problem = "Ruimte mag deze opname niet zien. Zet Foto's op Volledige toegang in Instellingen."
            return
        }
        let found = await PhotoOps.readApps(from: assets) { p in
            Task { @MainActor in progress = p }
        }
        if found.isEmpty {
            problem = "Er zijn geen apps gevonden. Staat de lijst van iPhone-opslag duidelijk in beeld? Scrol iets rustiger en probeer het nog eens."
        } else {
            apps = found
            save()
        }
    }

    private func markRemoved(_ app: AppUsage) {
        guard let i = apps.firstIndex(where: { $0.id == app.id }) else { return }
        apps[i].removed = true
        save()
    }

    private func save() { UserDefaults.standard.set(try? JSONEncoder().encode(apps), forKey: "apps") }

    private func load() {
        guard apps.isEmpty, let data = UserDefaults.standard.data(forKey: "apps"),
              let saved = try? JSONDecoder().decode([AppUsage].self, from: data) else { return }
        apps = saved
    }
}

struct AppRow: View {
    let app: AppUsage

    private var usage: String {
        switch app.lastUsed {
        case .never: return "Nooit gebruikt"
        case .unknown: return "Laatste gebruik onbekend"
        case .date:
            let days = app.daysUnused() ?? 0
            if days == 0 { return "Vandaag gebruikt" }
            if days == 1 { return "Gisteren gebruikt" }
            if days < 60 { return "\(days) dagen niet gebruikt" }
            return "\(days / 30) maanden niet gebruikt"
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Text(app.name.prefix(1).uppercased())
                .font(.system(.headline, design: .rounded)).foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background((app.isForgotten() ? Color.orange : Color.brand).gradient, in: RoundedRectangle(cornerRadius: 12))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(app.name)
                Text(usage).font(.subheadline).foregroundStyle(app.isForgotten() ? Color.orange : Color.secondary)
            }
            Spacer()
            Text(sizeText(app.bytes)).font(.headline).monospacedDigit()
        }
    }
}
