import SwiftUI

extension Color {
    static let brand = Color(red: 0.07, green: 0.50, blue: 0.42)
    static let brandDeep = Color(red: 0.03, green: 0.30, blue: 0.27)
    static let mint = Color(red: 0.62, green: 0.93, blue: 0.80)
}

extension CleanKind {
    var color: Color {
        switch self {
        case .duplicates: return Color(red: 0.07, green: 0.50, blue: 0.42)
        case .similar: return Color(red: 0.16, green: 0.45, blue: 0.80)
        case .videos: return Color(red: 0.85, green: 0.30, blue: 0.24)
        case .recordings: return Color(red: 0.72, green: 0.22, blue: 0.45)
        case .screenshots: return Color(red: 0.80, green: 0.48, blue: 0.05)
        case .blurry: return Color(red: 0.36, green: 0.45, blue: 0.55)
        case .live: return Color(red: 0.45, green: 0.34, blue: 0.75)
        }
    }

    var tip: String {
        switch self {
        case .duplicates: return "De eerste foto van elke groep is de beste keus om te houden. De rest staat al voor je klaar."
        case .similar: return "Vijf keer dezelfde selfie? Houd de beste. De scherpste staat vooraan."
        case .videos: return "Eén minuut 4K-video is al snel 170 MB. Verkleinen naar 1080p scheelt vaak meer dan de helft."
        case .recordings: return "Schermopnames maak je meestal voor één keer. Vaak kunnen ze allemaal weg."
        case .screenshots: return "Kies alles en tik daarna de paar aan die je nog nodig hebt. Dat gaat het snelst."
        case .blurry: return "De app schat dit in, dus kijk zelf even na. Soms is een wazige foto juist mooi."
        case .live: return "Een Live Photo bewaart ook een kort filmpje. Maak er een gewone foto van om dat filmpje kwijt te raken."
        }
    }
}

/// Gekleurd vakje met een icoon.
struct IconTile: View {
    let icon: String
    let color: Color
    var size: CGFloat = 40

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(color.gradient, in: RoundedRectangle(cornerRadius: size * 0.3))
            .accessibilityHidden(true)
    }
}

struct Card<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 22))
    }
}

/// Korte tip bovenaan een scherm.
struct TipStrip: View {
    let text: String
    var color: Color = .brand

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lightbulb.fill").foregroundStyle(color).accessibilityHidden(true)
            Text(text).font(.subheadline)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 16))
    }
}

enum Tips {
    static let daily = [
        "Film in 1080p als je geen 4K nodig hebt. Instellingen, Camera, Neem video op. Dat scheelt ongeveer twee derde per minuut.",
        "Verwijderde foto's blijven nog ongeveer 30 dagen staan in Recent verwijderd. Maak dat album leeg voor directe ruimte.",
        "Zet automatisch downloaden uit in WhatsApp, bij Opslag en data. Dan komt niet elke groepsfoto op je telefoon.",
        "Begin met grote video's. Eén video weg levert vaak meer op dan honderd screenshots.",
        "Houd altijd een paar GB vrij. Updates van iOS hebben die ruimte nodig.",
        "Swipe elke dag één maand. Dan is je hele fotobibliotheek zo opgeruimd.",
        "Gedownloade muziek, podcasts en series tellen ook mee. Kijk in Spotify en Netflix bij Downloads.",
        "Een app opruimen is iets anders dan verwijderen. Bij opruimen blijven je gegevens bewaard.",
        "Zet Live uit in de camera als je dat filmpje nooit bekijkt. Nieuwe foto's zijn dan een stuk kleiner.",
        "Grote bijlagen in Berichten vind je bij iPhone-opslag, Berichten.",
    ]

    static func today(offset: Int = 0) -> String {
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0
        return daily[(day + offset) % daily.count]
    }
}

struct DailyTip: View {
    @State private var offset = 0

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Tip van de dag", systemImage: "lightbulb.fill")
                        .font(.headline).foregroundStyle(Color.brand)
                    Spacer()
                    Button("Volgende") { withAnimation(.snappy) { offset += 1 } }.font(.subheadline)
                }
                Text(Tips.today(offset: offset)).id(offset).transition(.opacity)
            }
        }
    }
}

// MARK: - Welkom

struct Welcome: View {
    let start: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 28) {
            Spacer()
            StackMark().frame(width: 120, height: 120)
            VStack(alignment: .leading, spacing: 8) {
                Text("Maak ruimte op je iPhone").font(.system(.largeTitle, design: .rounded, weight: .bold))
                Text("Ruimte zoekt wat weg kan. Jij kiest wat weg gaat.").font(.title3).foregroundStyle(.white.opacity(0.85))
            }
            VStack(alignment: .leading, spacing: 18) {
                point("square.on.square", "Vindt dubbele en bijna dezelfde foto's")
                point("video", "Laat grote video's zien en maakt ze kleiner")
                point("square.grid.2x2", "Zoekt apps die je al lang niet gebruikt")
                point("lock", "Alles blijft op je telefoon")
            }
            Spacer()
            Button(action: start) {
                Text("Beginnen").font(.headline).foregroundStyle(Color.brandDeep)
                    .frame(maxWidth: .infinity).padding(.vertical, 16)
                    .background(Color.mint, in: RoundedRectangle(cornerRadius: 18))
            }
        }
        .foregroundStyle(.white)
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(LinearGradient(colors: [.brand, .brandDeep], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
    }

    private func point(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            Image(systemName: icon).font(.title3).foregroundStyle(Color.mint).frame(width: 30).accessibilityHidden(true)
            Text(text)
        }
    }
}

/// Het stapeltje uit het app-icoon, dat bij het openen uit elkaar schuift.
struct StackMark: View {
    @State private var open = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let s = geo.size.width * 0.66, step = geo.size.width * 0.17
            ZStack(alignment: .topLeading) {
                tile(Color.white.opacity(0.2), s)
                tile(Color.mint.opacity(0.6), s).offset(x: open ? step : 0, y: open ? step : 0)
                tile(Color.white, s)
                    .overlay {
                        Image(systemName: "checkmark").font(.system(size: s * 0.45, weight: .heavy)).foregroundStyle(Color.brand)
                    }
                    .offset(x: open ? step * 2 : 0, y: open ? step * 2 : 0)
            }
        }
        .accessibilityHidden(true)
        .onAppear {
            if reduceMotion { open = true } else { withAnimation(.bouncy(duration: 0.8).delay(0.2)) { open = true } }
        }
    }

    private func tile(_ color: Color, _ s: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: s * 0.22).fill(color).frame(width: s, height: s)
    }
}

// MARK: - Opgeruimd!

struct Celebration: View {
    let bytes: Int64
    let total: Int64
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [.brand, .brandDeep], startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            if !reduceMotion { Confetti().ignoresSafeArea().allowsHitTesting(false) }
            VStack(spacing: 14) {
                Spacer()
                Text("Opgeruimd").font(.title2)
                Text(sizeText(bytes))
                    .font(.system(size: 60, weight: .bold, design: .rounded))
                    .minimumScaleFactor(0.5).lineLimit(1)
                    .scaleEffect(shown ? 1 : 0.6)
                if total > bytes { Text("Samen al \(sizeText(total)) met Ruimte").foregroundStyle(.white.opacity(0.85)) }
                Spacer()
                VStack(alignment: .leading, spacing: 8) {
                    Text("Nog één stap").font(.headline)
                    Text("Open Foto's, ga naar Recent verwijderd en maak dat album leeg. Dan komt de ruimte meteen vrij.")
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white.opacity(0.14), in: RoundedRectangle(cornerRadius: 18))
                Button { dismiss() } label: {
                    Text("Verder opruimen").font(.headline).foregroundStyle(Color.brandDeep)
                        .frame(maxWidth: .infinity).padding(.vertical, 16)
                        .background(Color.mint, in: RoundedRectangle(cornerRadius: 18))
                }
            }
            .foregroundStyle(.white)
            .padding(24)
        }
        .onAppear { withAnimation(.bouncy(duration: 0.6)) { shown = true } }
        .sensoryFeedback(.success, trigger: shown)
    }
}

struct Confetti: View {
    private struct Bit { let x, delay, speed, size, spin: Double; let color: Color }
    private let start = Date()
    private let bits: [Bit] = (0..<70).map { n in
        Bit(x: .random(in: 0...1), delay: .random(in: 0...0.8), speed: .random(in: 0.35...0.7), size: .random(in: 7...15),
            spin: .random(in: -4...4), color: [Color.mint, .white, .yellow, .orange][n % 4])
    }

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let t = timeline.date.timeIntervalSince(start)
                for bit in bits {
                    let y = (t - bit.delay) * bit.speed
                    guard y > 0, y < 1.1 else { continue }
                    var c = context
                    c.translateBy(x: bit.x * size.width + sin(t * 2 + bit.spin) * 14, y: y * size.height)
                    c.rotate(by: .radians(t * bit.spin))
                    let box = CGRect(x: -bit.size / 2, y: -bit.size / 2, width: bit.size, height: bit.size)
                    c.fill(Path(roundedRect: box, cornerRadius: bit.size * 0.25), with: .color(bit.color))
                }
            }
        }
    }
}
