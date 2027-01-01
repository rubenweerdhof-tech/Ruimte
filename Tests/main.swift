import Foundation

var failed = 0
func check(_ ok: Bool, _ name: String) {
    print(ok ? "ok   " : "FOUT ", name)
    if !ok { failed += 1 }
}

var seed: UInt64 = 42
func rnd() -> UInt64 {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return seed >> 33
}
func image() -> [UInt8] { (0..<272).map { _ in UInt8(rnd() % 256) } }
func noisy(_ g: [UInt8], _ amount: Int) -> [UInt8] {
    g.map { UInt8(max(0, min(255, Int($0) + Int(rnd() % UInt64(2 * amount + 1)) - amount))) }
}
let t0 = Date(timeIntervalSince1970: 1_790_000_000)
func photo(_ g: [UInt8], _ s: Double, shot: Bool = false, bytes: Int64 = 100) -> HashedPhoto {
    HashedPhoto(hash: PhotoHash(gray: g)!, date: t0.addingTimeInterval(s), width: 4032, height: 3024, bytes: bytes,
                brightness: 120, isScreenshot: shot, isFavorite: false)
}

let a = image(), b = image()
var lib = [photo(a, 0), photo(b, 9000), photo(noisy(a, 1), 500_000, bytes: 70), photo(image(), 9010)]
check(Grouper.duplicates(lib) == [[0, 2]], "zelfde foto op ander moment is dubbel, andere niet")
check(Grouper.similar(lib).isEmpty, "verschillende foto's vlak na elkaar lijken niet")
let burst = [photo(a, 0), photo(noisy(a, 18), 2), photo(noisy(a, 18), 4), photo(noisy(a, 18), 900)]
check(Grouper.similar(burst) == [[0, 1, 2]], "reeks binnen een minuut is één groep")
let black = [UInt8](repeating: 3, count: 272)
check(Grouper.duplicates([photo(black, 0, bytes: 5), photo(black, 9, bytes: 6)]).isEmpty, "twee zwarte foto's zijn niet dubbel")
check(Grouper.duplicates([photo(a, 0, shot: true, bytes: 5), photo(a, 9, shot: true, bytes: 6)]).isEmpty, "screenshots met andere grootte zijn niet dubbel")

lib = (0..<20_000).map { photo(image(), Double($0) * 100) }
let start = Date()
check(Grouper.duplicates(lib).isEmpty && Grouper.similar(lib).isEmpty, "20.000 foto's zonder valse treffers")
print("      duur:", String(format: "%.2f s", Date().timeIntervalSince(start)))

var checker = [UInt8](), ramp = [UInt8]()
for y in 0..<64 { for x in 0..<64 { checker.append((x / 4 + y / 4) % 2 == 0 ? 30 : 220); ramp.append(UInt8(x * 3)) } }
check(sharpness(gray: checker, width: 64, height: 64) > 500, "scherp beeld scoort hoog")
check(sharpness(gray: ramp, width: 64, height: 64) < 5, "vloeiend beeld scoort laag")

typealias P = StorageListParser
var c = DateComponents(); c.year = 2027; c.month = 1; c.day = 1; c.hour = 12
let now = Calendar.current.date(from: c)!
check(P.bytes("1,25 GB") == 1_250_000_000 && P.bytes("340,2 MB") == 340_200_000, "groottes lezen")
check(P.bytes("45 GB van 128 GB gebruikt") == nil && P.bytes("2048") == nil, "andere tekst is geen grootte")
check(P.lastUsed("Laatst gebruikt: vandaag", now: now) == .date(now), "vandaag")
check(P.lastUsed("Nooit gebruikt", now: now) == .never, "nooit gebruikt")
check(P.lastUsed("Spotify", now: now) == nil, "naam is geen datum")
for s in ["Laatst gebruikt: 03-06-2026", "Laatst gebruikt: 3-6-26", "Laatst gebruikt: 3 jun 2026", "Last Used: Jun 3, 2026"] {
    let app = AppUsage(name: "x", bytes: 1, lastUsed: P.lastUsed(s, now: now)!)
    check(app.daysUnused(now: now) == 212 && app.isForgotten(now: now), s)
}
let frame1 = [TextLine(text: "iPhone-opslag", x: 0.4, y: 0.06), TextLine(text: "98,4 GB van 128 GB gebruikt", x: 0.6, y: 0.15),
    TextLine(text: "TikTok", x: 0.2, y: 0.40), TextLine(text: "Laatst gebruikt: gisteren", x: 0.2, y: 0.418), TextLine(text: "6,2 GB", x: 0.8, y: 0.409),
    TextLine(text: "N", x: 0.07, y: 0.48), TextLine(text: "Netflix", x: 0.2, y: 0.471), TextLine(text: "Laatst gebruikt: 01-05-2026", x: 0.2, y: 0.489), TextLine(text: "2,1 GB", x: 0.8, y: 0.48),
    TextLine(text: "iOS", x: 0.2, y: 0.9), TextLine(text: "11 GB", x: 0.8, y: 0.9)]
let frame2 = [TextLine(text: "Netflix", x: 0.2, y: 0.2), TextLine(text: "2,1 GB", x: 0.8, y: 0.205),
    TextLine(text: "Oude Game", x: 0.2, y: 0.271), TextLine(text: "Nooit gebruikt", x: 0.2, y: 0.289), TextLine(text: "3 GB", x: 0.8, y: 0.28)]
let apps = P.merge([P.parse(frame1, now: now), P.parse(frame2, now: now)])
check(apps.map(\.name) == ["TikTok", "Oude Game", "Netflix"], "apps uit twee beelden, op grootte: \(apps.map(\.name))")
check(apps.map { $0.isForgotten(now: now) } == [false, true, true], "vergeten apps herkend")

let plist = "rommel<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>ExpirationDate</key><date>2027-01-08T10:00:00Z</date></dict></plist>handtekening"
check(provisioningExpiry(Data(plist.utf8)) != nil, "verloopdatum uit profiel")
print(failed == 0 ? "Alles goed" : "\(failed) fout")
exit(failed == 0 ? 0 : 1)
