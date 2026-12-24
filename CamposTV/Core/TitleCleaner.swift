import Foundation

/// Turns messy provider names ("EN | The Movie (2024) [4K]") into clean titles.
enum TitleCleaner {
    struct Clean: Equatable { var title: String; var year: Int; var quality: String; var tag: String }

    private static let codes = "EN|ENG|US|USA|UK|GB|CA|AU|IE|NZ|ES|ESP|SP|LAT|LATAM|LA|MX|AR|CO|CL|PE|BR|PT|FR|DE|IT|NL|BE|SE|NO|DK|FI|PL|RO|GR|TR|IN|PK|PH|ALB|EXYU|RU|IL|MULTI|SUB|VIP|NF|D\\+|DSNP|AMZ|AMZN|A\\+|ATV\\+|HBO|MAX|HULU|P\\+|PCOK|PEACOCK|4K|UHD|HD|FHD|SD|HEVC|TOP|NEW"
    private static let qual = "\\b(4K|UHD|2160p|FHD|1080p|HD|720p|SD|480p|HEVC|H\\.?265|HDR(?:10)?|RAW|60\\s?FPS|50\\s?FPS|x26[45]|WEB-?DL|BluRay|MULTI(?:-?SUBS?)?)\\b"
    private static let pipe = RX("^[\\s|\\[(]*(?:\(codes))(?:[ /-](?:\(codes)))?\\s*(?:[|\\])]+|\\s[-–]\\s|[-–]\\s|✦|★|▎)\\s*[-:|]?\\s*", ignoreCase: true)
    private static let colonLive = RX("^(?:\(codes))\\s*:\\s*", ignoreCase: true)
    private static let colonVOD = RX("^(?:EN|ENG|ES|ESP|LAT|FR|DE|PT|BR|NL|PL|TR|AR|MULTI|4K|NF|AMZ|D\\+|A\\+|P\\+)\\s*:\\s*")
    private static let qualRX = RX(qual, ignoreCase: true)
    private static let qualEnd = RX("[\\s|:-]*" + qual + "\\s*$", ignoreCase: true)
    private static let sup = RX("[\\u02b0-\\u02ff\\u1d2c-\\u1d6a\\u1d78\\u1d9b-\\u1dbf\\u2070-\\u209f\\ua71b-\\ua71f\\u00b2\\u00b3\\u00b9]+")
    private static let spaces = RX("\\s+")
    private static let notTag = RX("[^A-Za-z0-9+ /]")
    private static let yearParen = RX("\\s*[(\\[]((?:19|20)\\d{2})[)\\]]")
    private static let yearEnd = RX("[\\s(\\[-]+((?:19|20)\\d{2})[)\\]]?(?=\\s*(?:$|[\\[(|]|4K|UHD|HD|FHD|SD|MULTI))", ignoreCase: true)
    private static let bracket = RX("[\\[(]([^\\])]*)[\\])]")
    private static let callSign = RX("^[KW][A-Z]{2,3}(?:-?(?:TV|DT|HD|LD))?$")
    private static let shortCode = RX("^[A-Z]{2,5}(?:[-/ ][A-Z]{2,5})?$")
    private static let tail = RX("[\\s/|•▎]+$")
    private static let dashEnd = RX("\\s*[-–:]\\s*$")
    private static let q4k = RX("\\b(4K|UHD|2160p)\\b", ignoreCase: true)
    private static let qhd = RX("\\b(FHD|1080p|HD|720p)\\b", ignoreCase: true)

    /// Small raised letters (ᴴᴰ) become ordinary ones.
    static func plain(_ s: String) -> String { ascii(s) ? s : sup.replace(s) { $0[0].decomposedStringWithCompatibilityMapping } }
    private static func ascii(_ s: String) -> Bool { s.utf8.count == s.unicodeScalars.count }

    static func quality(_ s: String) -> String {
        let p = plain(s)
        return q4k.test(p) ? "4K" : qhd.test(p) ? "HD" : ""
    }

    static func clean(_ raw: String, live: Bool = false) -> Clean {
        var s = spaces.replace(ascii(raw) ? raw : sup.replace(raw, with: " "), with: " ").trimmed
        let q = quality(raw)
        let tag = notTag.replace(pipe.first(s)?.groups[0] ?? "", with: "").trimmed.uppercased()
        for _ in 0..<3 {
            var n = pipe.replace(s, with: "")
            n = Language.tag.replace(n, with: "")
            n = (live ? colonLive : colonVOD).replace(n, with: "")
            if n == s || n.trimmed.isEmpty { break }
            s = n.trimmed
        }
        var y = 0
        if !live, let m = yearParen.first(s) ?? yearEnd.first(s), m.range.location > 0 {
            y = Int(m.groups[1]) ?? 0
            let ns = s as NSString
            s = ns.substring(to: m.range.location) + " " + ns.substring(from: m.range.location + m.range.length)
        }
        s = bracket.replace(s) { g in
            let b = g[1].trimmed
            if live, callSign.test(b) { return g[0] }
            return qualRX.test(g[1]) || shortCode.test(b) || b.isEmpty ? " " : g[0]
        }
        for _ in 0..<3 { let whole = s.trimmed; s = qualEnd.replace(s) { $0[0].trimmed == whole ? $0[0] : "" } }
        s = spaces.replace(dashEnd.replace(tail.replace(s, with: ""), with: ""), with: " ").trimmed
        let rawName = raw.trimmed
        return Clean(title: !s.isEmpty ? s : rawName.isEmpty ? "Untitled" : rawName, year: y, quality: q, tag: tag)
    }

    /// The letters and digits only, for matching titles that are written differently.
    static func key(_ t: String) -> String {
        var out = String.UnicodeScalarView()
        for u in t.replacingOccurrences(of: "&", with: "and").lowercased().decomposedStringWithCanonicalMapping.unicodeScalars {
            switch u.value {
            case 48...57, 97...122: out.append(u)
            case 0x2000...0x206f, 0x3000...0x303f: continue
            case 0x0400...0xffff: out.append(u)
            default: continue
            }
        }
        return String(out)
    }

    // MARK: Category names

    private static let keep: Set<String> = Set("US USA UK UFC NBA NFL MLB NHL MLS WWE PPV HBO ESPN 4K UHD HD FHD TV VOD NCAA BBC AMC FX TNT CBS NBC ABC FOX DC II III".split(separator: " ").map(String.init))
    private static let shapes = RX("[\\u2600-\\u27bf\\u25a0-\\u25ff]")
    private static let slashEnd = RX("[\\s/|]+$")
    private static let edge = RX("^[\\s|:\\-–#*✦★]+|[\\s|:\\-–#*✦★]+$")
    private static let word = RX("[^\\s/&-]+")
    private static let notTagWord = RX("[^A-Za-z0-9+ ]")

    /// "EN | NETFLIX MOVIES" -> "Netflix Movies". The language code stays only when two categories would look the same.
    static func label(_ cats: [Category]) -> [Category] {
        let made = cats.map { c -> (Category, String, String) in
            let code = notTagWord.replace(pipe.first(c.name)?.groups[0] ?? "", with: "").trimmed.uppercased()
            var l = slashEnd.replace(shapes.replace(sup.replace(c.name, with: " "), with: " "), with: "")
            l = edge.replace(pipe.replace(l, with: ""), with: "").trimmed
            if l.isEmpty { l = c.name }
            if l == l.uppercased() { l = word.replace(l) { keep.contains($0[0]) ? $0[0] : $0[0].prefix(1) + $0[0].dropFirst().lowercased() } }
            return (c, l, code)
        }
        var count: [String: Int] = [:]
        for m in made { count[m.0.kind.rawValue + m.1, default: 0] += 1 }
        return made.map { c, l, code in
            var c = c
            c.label = l
            if count[c.kind.rawValue + l, default: 0] > 1 {
                let q = quality(c.name)
                if !q.isEmpty, !l.contains(q) { c.label += " " + q }
                if !code.isEmpty { c.label += " (\(code))" }
            }
            return c
        }
    }
}
