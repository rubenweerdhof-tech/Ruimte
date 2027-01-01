import SwiftUI
import UserNotifications

enum Reminders {
    static var expiry: Date? {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return provisioningExpiry(data)
    }

    static func ask() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    /// Zet de melding opnieuw, omdat de verloopdatum bij elke keer vernieuwen verandert.
    static func refreshExpiry() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["expiry"])
        guard UserDefaults.standard.bool(forKey: "remindExpiry"), let expiry else { return }
        let seconds = expiry.addingTimeInterval(-86_400).timeIntervalSinceNow
        guard seconds > 60 else { return }
        let content = UNMutableNotificationContent()
        content.title = "Ruimte verloopt morgen"
        content.body = "Vernieuw de app met Sideloadly op je computer."
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: seconds, repeats: false)
        try? await center.add(UNNotificationRequest(identifier: "expiry", content: content, trigger: trigger))
    }

    static func setMonthly(_ on: Bool) async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["monthly"])
        guard on else { return }
        let content = UNMutableNotificationContent()
        content.title = "Tijd om op te ruimen"
        content.body = "Kijk of er weer dubbele foto's of grote video's bij zijn gekomen."
        let trigger = UNCalendarNotificationTrigger(dateMatching: DateComponents(day: 1, hour: 11), repeats: true)
        try? await center.add(UNNotificationRequest(identifier: "monthly", content: content, trigger: trigger))
    }
}

struct MoreView: View {
    @AppStorage("remindExpiry") private var remindExpiry = false
    @AppStorage("remindMonthly") private var remindMonthly = false
    @State private var refused = false

    private let tips: [(name: String, icon: String, text: String)] = [
        ("WhatsApp", "message.fill", "Instellingen in WhatsApp, Opslag en data, Beheer opslag. Daar staan de grootste chats en bestanden."),
        ("TikTok", "music.note", "Profiel, menu rechtsboven, Instellingen en privacy, Ruimte vrijmaken. Wis daar de cache."),
        ("Instagram en Snapchat", "camera.fill", "Instagram heeft geen goede wisknop. Verwijder de app en installeer hem opnieuw. Bij Snapchat staat Cache wissen onder Instellingen."),
        ("Spotify", "headphones", "Instellingen, Opslag, Cache wissen. Je downloads blijven staan."),
        ("Safari", "safari.fill", "Instellingen van je iPhone, Apps, Safari, Wis geschiedenis en websitedata. Je wordt dan wel uitgelogd op websites."),
        ("Berichten", "bubble.left.fill", "iPhone-opslag, Berichten. Daar kun je grote bijlagen bekijken en wissen."),
        ("Ongebruikte apps", "square.grid.2x2.fill", "iPhone-opslag, Ruim ongebruikte apps op. Je iPhone haalt dan zelf apps weg, maar bewaart je gegevens."),
        ("iCloud-foto's", "icloud.fill", "Instellingen, je naam, iCloud, Foto's, Optimaliseer opslag. De grote versies staan dan in iCloud."),
    ]

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(tips, id: \.name) { tip in
                        DisclosureGroup {
                            Text(tip.text).foregroundStyle(.secondary)
                        } label: {
                            HStack(spacing: 12) {
                                IconTile(icon: tip.icon, color: .brand, size: 34)
                                Text(tip.name)
                            }
                        }
                    }
                } header: {
                    Text("Andere apps leegmaken")
                } footer: {
                    Text("Dit kan alleen in de apps zelf. De namen van knoppen kunnen na een update anders zijn.")
                }
                Section {
                    Toggle("Elke maand op dag 1", isOn: $remindMonthly)
                    Toggle("Dag voor de app verloopt", isOn: $remindExpiry)
                    if let expiry = Reminders.expiry {
                        LabeledContent("App werkt tot", value: expiry.formatted(date: .abbreviated, time: .shortened))
                    }
                } header: {
                    Text("Herinneringen")
                } footer: {
                    if refused { Text("Zet meldingen voor Ruimte eerst aan in Instellingen.").foregroundStyle(.red) }
                }
            }
            .navigationTitle("Meer")
            .onChange(of: remindMonthly) { Task { await update() } }
            .onChange(of: remindExpiry) { Task { await update() } }
        }
    }

    private func update() async {
        if remindMonthly || remindExpiry, await !Reminders.ask() {
            refused = true
            remindMonthly = false
            remindExpiry = false
            return
        }
        if remindMonthly || remindExpiry { refused = false }
        await Reminders.setMonthly(remindMonthly)
        await Reminders.refreshExpiry()
    }
}
