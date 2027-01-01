import Foundation

// Rekenlogica zonder iOS-onderdelen, zodat die los te testen is.

// MARK: - Vingerafdruk van een foto

/// 256 bits: per pixel in een 17x16 verkleining of hij lichter is dan zijn rechterbuur.
struct PhotoHash: Codable, Hashable {
    var a: UInt64 = 0, b: UInt64 = 0, c: UInt64 = 0, d: UInt64 = 0

    /// `gray` heeft 17 kolommen en 16 rijen.
    init?(gray: [UInt8]) {
        guard gray.count == 17 * 16 else { return nil }
        var words: [UInt64] = [0, 0, 0, 0]
        for y in 0..<16 {
            for x in 0..<16 {
                let i = y * 17 + x
                if Int(gray[i]) > Int(gray[i + 1]) + 2 {
                    let bit = y * 16 + x
                    words[bit / 64] |= 1 << UInt64(bit % 64)
                }
            }
        }
        a = words[0]; b = words[1]; c = words[2]; d = words[3]
    }

    func distance(_ o: PhotoHash) -> Int {
        (a ^ o.a).nonzeroBitCount + (b ^ o.b).nonzeroBitCount
            + (c ^ o.c).nonzeroBitCount + (d ^ o.d).nonzeroBitCount
    }

    /// Bijna egale foto's (zwart scherm, witte muur) hebben te weinig details om op te vergelijken.
    var isFlat: Bool {
        a.nonzeroBitCount + b.nonzeroBitCount + c.nonzeroBitCount + d.nonzeroBitCount < 16
    }

    var bands: [UInt32] {
        [a, b, c, d].flatMap { [UInt32(truncatingIfNeeded: $0), UInt32(truncatingIfNeeded: $0 >> 32)] }
    }
}

/// Hoe scherp een grijsbeeld is (variantie van de Laplace-filter). Laag = wazig.
func sharpness(gray: [UInt8], width: Int, height: Int) -> Double {
    guard width > 2, height > 2, gray.count >= width * height else { return 0 }
    var sum = 0.0, sumSq = 0.0
    for y in 1..<(height - 1) {
        for x in 1..<(width - 1) {
            let i = y * width + x
            let v = Double(4 * Int(gray[i]) - Int(gray[i - 1]) - Int(gray[i + 1])
                - Int(gray[i - width]) - Int(gray[i + width]))
            sum += v
            sumSq += v * v
        }
    }
    let n = Double((width - 2) * (height - 2))
    let mean = sum / n
    return sumSq / n - mean * mean
}

// MARK: - Dubbele en lijkende foto's groeperen

struct HashedPhoto {
    var hash: PhotoHash
    var date: Date
    var width: Int
    var height: Int
    var bytes: Int64
    var brightness: Double
    var isScreenshot: Bool
    var isFavorite: Bool

    var aspect: Double { Double(width) / Double(max(height, 1)) }
}

struct UnionFind {
    private var parent: [Int]
    init(_ n: Int) { parent = Array(0..<n) }
    mutating func find(_ i: Int) -> Int {
        var r = i
        while parent[r] != r { parent[r] = parent[parent[r]]; r = parent[r] }
        return r
    }
    mutating func union(_ i: Int, _ j: Int) {
        let x = find(i), y = find(j)
        if x != y { parent[max(x, y)] = min(x, y) }
    }
    mutating func groups() -> [[Int]] {
        var out: [Int: [Int]] = [:]
        for i in parent.indices { out[find(i), default: []].append(i) }
        return out.values.filter { $0.count > 1 }.sorted { $0[0] < $1[0] }
    }
}

enum Grouper {
    static let similarWindow: TimeInterval = 60
    static let similarDistance = 56

    static func sameImage(_ x: HashedPhoto, _ y: HashedPhoto) -> Bool {
        guard abs(x.aspect - y.aspect) < 0.02, abs(x.brightness - y.brightness) < 6 else { return false }
        if x.hash.isFlat || y.hash.isFlat {
            return x.hash == y.hash && x.bytes == y.bytes && x.width == y.width
        }
        // Screenshots van bijvoorbeeld chats lijken snel op elkaar, dus daar strenger.
        if x.isScreenshot || y.isScreenshot {
            return x.hash.distance(y.hash) <= 1 && x.width == y.width && x.bytes == y.bytes
        }
        return x.hash.distance(y.hash) <= 6
    }

    /// Dezelfde foto, waar die ook in de bibliotheek staat.
    static func duplicates(_ p: [HashedPhoto]) -> [[Int]] {
        var uf = UnionFind(p.count)
        var exact: [PhotoHash: Int] = [:]
        var buckets: [UInt64: [Int]] = [:]
        for i in p.indices {
            let h = p[i].hash
            if let j = exact[h] {
                if sameImage(p[i], p[j]) { uf.union(i, j) }
            } else {
                exact[h] = i
            }
            for (n, band) in h.bands.enumerated() where band != 0 {
                let key = UInt64(n) << 32 | UInt64(band)
                let others = buckets[key, default: []]
                for j in others.suffix(150) where sameImage(p[i], p[j]) { uf.union(i, j) }
                buckets[key, default: []].append(i)
            }
        }
        return uf.groups()
    }

    /// Foto's die vlak na elkaar zijn gemaakt en op elkaar lijken.
    static func similar(_ p: [HashedPhoto]) -> [[Int]] {
        var uf = UnionFind(p.count)
        let order = p.indices.filter { !p[$0].isScreenshot }.sorted { p[$0].date < p[$1].date }
        for (n, i) in order.enumerated() {
            for j in order[(n + 1)...].prefix(6) {
                if p[j].date.timeIntervalSince(p[i].date) > similarWindow { break }
                if abs(p[i].aspect - p[j].aspect) < 0.02, p[i].hash.distance(p[j].hash) <= similarDistance {
                    uf.union(i, j)
                }
            }
        }
        return uf.groups()
    }
}

// MARK: - De lijst "iPhone-opslag" lezen

/// Een stukje herkende tekst. Coördinaten van 0 tot 1, met y = 0 bovenaan.
struct TextLine {
    var text: String
    var x: Double
    var y: Double
}

enum LastUsed: Codable, Equatable {
    case date(Date), never, unknown
}

struct AppUsage: Codable, Identifiable, Equatable {
    var name: String
    var bytes: Int64
    var lastUsed: LastUsed
    var removed = false
    var id: String { name.lowercased() }

    func daysUnused(now: Date = Date()) -> Int? {
        if case .date(let d) = lastUsed {
            return max(0, Calendar.current.dateComponents([.day], from: d, to: now).day ?? 0)
        }
        return nil
    }

    func isForgotten(now: Date = Date()) -> Bool {
        if lastUsed == .never { return true }
        return (daysUnused(now: now) ?? 0) >= 90
    }
}

enum StorageListParser {
    private static func match(_ pattern: String, _ s: String) -> [String]? {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in
            Range(m.range(at: i), in: s).map { String(s[$0]) } ?? ""
        }
    }

    static func bytes(_ s: String) -> Int64? {
        let t = s.trimmingCharacters(in: .whitespaces)
        guard let m = match(#"^(\d+(?:[.,]\d+)?)\s*([KMGT])[B8]\s*[>›]?$"#, t),
              let n = Double(m[1].replacingOccurrences(of: ",", with: ".")) else { return nil }
        let factor: [String: Double] = ["K": 1e3, "M": 1e6, "G": 1e9, "T": 1e12]
        return Int64(n * (factor[m[2].uppercased()] ?? 1))
    }

    private static let months = ["jan": 1, "feb": 2, "mrt": 3, "maa": 3, "mar": 3, "apr": 4, "mei": 5, "may": 5,
                                 "jun": 6, "jul": 7, "aug": 8, "sep": 9, "okt": 10, "oct": 10, "nov": 11,
                                 "dec": 12]

    /// Geeft nil als de regel niet over het laatste gebruik gaat.
    static func lastUsed(_ s: String, now: Date = Date()) -> LastUsed? {
        let t = s.lowercased()
        if t.contains("nooit gebruikt") || t.contains("never used") { return .never }
        guard t.contains("gebruikt") || t.contains("last used") else { return nil }
        let cal = Calendar.current
        if t.contains("vandaag") || t.contains("today") { return .date(now) }
        if t.contains("eergisteren") { return .date(cal.date(byAdding: .day, value: -2, to: now) ?? now) }
        if t.contains("gisteren") || t.contains("yesterday") {
            return .date(cal.date(byAdding: .day, value: -1, to: now) ?? now)
        }
        var day = 0, month = 0, year = 0
        if let m = match(#"(\d{1,2})\s*[-/.]\s*(\d{1,2})\s*[-/.]\s*(\d{4}|\d{2})"#, t) {
            day = Int(m[1]) ?? 0; month = Int(m[2]) ?? 0; year = Int(m[3]) ?? 0
            if month > 12 { swap(&day, &month) }
        } else if let m = match(#"(\d{1,2})\s+([a-z]{3})[a-z]*\.?\s+(\d{4})"#, t) {
            day = Int(m[1]) ?? 0; month = months[m[2]] ?? 0; year = Int(m[3]) ?? 0
        } else if let m = match(#"([a-z]{3})[a-z]*\.?\s+(\d{1,2}),?\s+(\d{4})"#, t) {
            day = Int(m[2]) ?? 0; month = months[m[1]] ?? 0; year = Int(m[3]) ?? 0
        }
        if year > 0, year < 100 { year += 2000 }
        guard (1...31).contains(day), (1...12).contains(month), year > 2006,
              let d = cal.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) else {
            return .unknown
        }
        return .date(min(d, now))
    }

    private static let system: Set<String> = ["ios", "systeemgegevens", "system data", "iphone", "systeem"]

    /// Leest één schermbeeld. De grootte staat rechts, naam en laatste gebruik links op dezelfde rij.
    static func parse(_ lines: [TextLine], now: Date = Date()) -> [AppUsage] {
        var out: [AppUsage] = []
        for size in lines where size.x > 0.55 {
            guard let b = bytes(size.text) else { continue }
            let row = lines
                .filter { $0.x > 0.12 && $0.x < 0.55 && abs($0.y - size.y) < 0.022 && bytes($0.text) == nil }
                .sorted { $0.y < $1.y }
            var used = LastUsed.unknown
            var name: String?
            for line in row {
                if let u = lastUsed(line.text, now: now) { used = u } else if name == nil { name = line.text }
            }
            guard let n = name?.trimmingCharacters(in: .whitespaces), n.count > 1,
                  !system.contains(n.lowercased()) else { continue }
            out.append(AppUsage(name: n, bytes: b, lastUsed: used))
        }
        return out
    }

    /// Voegt meerdere beelden samen. Een app die vaker in beeld was, telt één keer.
    static func merge(_ frames: [[AppUsage]]) -> [AppUsage] {
        var best: [String: AppUsage] = [:]
        var order: [String] = []
        for app in frames.joined() {
            if let old = best[app.id] {
                if old.lastUsed == .unknown, app.lastUsed != .unknown { best[app.id] = app }
            } else {
                best[app.id] = app
                order.append(app.id)
            }
        }
        return order.compactMap { best[$0] }.sorted { $0.bytes > $1.bytes }
    }
}

// MARK: - Overig

func sizeText(_ bytes: Int64) -> String {
    let f = ByteCountFormatter()
    f.countStyle = .file
    f.allowsNonnumericFormatting = false
    return f.string(fromByteCount: bytes)
}

/// Haalt de verloopdatum uit het profiel dat bij het installeren in de app wordt gezet.
func provisioningExpiry(_ data: Data) -> Date? {
    guard let start = data.range(of: Data("<?xml".utf8)),
          let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
          let plist = try? PropertyListSerialization.propertyList(
            from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil) as? [String: Any]
    else { return nil }
    return plist["ExpirationDate"] as? Date
}
