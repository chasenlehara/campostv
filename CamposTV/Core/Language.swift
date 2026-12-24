import Foundation

/// Works out a title's language from the provider's tag, the category name, or the alphabet used.
enum Language {
    private static let table: [(String, String)] = [
        ("en", "EN ENG US USA UK GB CA AU IE NZ"), ("es", "ES ESP SP LAT LATAM LA MX CO CL PE"),
        ("ar", "AR ARA SA AE EG KW IQ LB SY MA DZ TN QA"), ("fa", "IR FA PER"), ("zh", "CN CH ZH HK TW"),
        ("ko", "KR KO"), ("ja", "JP JA"), ("hi", "IN HI TAM TEL"), ("ur", "PK UR"), ("fr", "FR"),
        ("de", "DE GER AT"), ("it", "IT ITA"), ("pt", "PT BR POR"), ("nl", "NL BE"), ("sv", "SE SWE"),
        ("no", "NO NOR"), ("da", "DK"), ("fi", "FI FIN"), ("pl", "PL POL"), ("ru", "RU RUS UA"),
        ("tr", "TR TUR"), ("el", "GR GRE"), ("ro", "RO"), ("sq", "ALB AL"), ("sr", "EXYU EX YU RS HR BA SRB CRO"),
        ("he", "IL HE"), ("tl", "PH"), ("vi", "VN"), ("th", "TH"), ("id", "ID"), ("hu", "HU"), ("cs", "CZ SK"),
        ("bg", "BG"), ("ku", "KU KRD"), ("so", "SO"), ("af", "AF"),
    ]
    private static let byCode: [String: String] = {
        var out: [String: String] = [:]
        for (lang, codes) in table { for c in codes.split(separator: " ") { out[String(c)] = lang } }
        return out
    }()
    private static let words: [(String, RX)] = [
        ("en", "\\benglish\\b"), ("es", "spanish|latino|espa[nñ]ol|castellano|mexic"), ("ar", "arab|\\u0639\\u0631\\u0628"),
        ("fa", "persian|\\biran|farsi"), ("zh", "chinese|\\bchina|mandarin|cantonese"), ("ko", "korea|k-?drama"),
        ("ja", "japan"), ("hi", "hindi|bollywood|\\bindian?\\b|punjabi|tamil|telugu|malayalam"), ("ur", "urdu|pakistan"),
        ("fr", "french|fran[cç]"), ("de", "german|deutsch"), ("it", "italian|italia"), ("pt", "portug|bra[sz]il"),
        ("nl", "dutch|netherland"), ("sv", "swedish|sweden|svensk|nordic"), ("da", "danish|denmark|dansk"),
        ("no", "norweg|norway|norsk"), ("fi", "finnish|finland"), ("pl", "polish|poland|polsk"), ("ru", "russia|ukrain"),
        ("tr", "turk|t[uü]rk"), ("el", "greek|greece"), ("ro", "romania"), ("sq", "albania|shqip"),
        ("sr", "ex-?yu|serbia|croatia|bosnia"), ("he", "hebrew|israel"), ("tl", "filipino|tagalog|philippin"),
        ("vi", "vietnam"), ("th", "\\bthai"), ("id", "indones"), ("ku", "kurd"), ("so", "somali"),
    ].map { ($0.0, RX($0.1, ignoreCase: true)) }
    private static let codeRX = RX("^[\\s|\\[(]*(?:4K[\\s-]+)?([A-Z]{2,5})(?:[\\s-]+[A-Z0-9+]{2,5})?\\s*(?:[|\\])]|:|\\s[-–]\\s|[-–]\\s)")
    private static let latinRX = RX("^([^\\u0370-\\u1fff\\u3040-\\ud7af]*[A-Za-z][^\\u0370-\\u1fff\\u3040-\\ud7af]*?)[\\s\\-–|:(]*[\\u0370-\\u1fff\\u3040-\\ud7af].*$")

    /// Extra country tags, uppercase only so real titles are safe.
    static let tag: RX = {
        let skip: Set<String> = ["EX", "HE", "SO", "ID", "AL", "HI", "NO", "IN", "IT", "PER"]
        let codes = byCode.keys.filter { !skip.contains($0) }.sorted { ($0.count, $0) > ($1.count, $1) }
        return RX("^[\\s|\\[(]*(?:" + codes.joined(separator: "|") + ")\\s*(?:[|\\])]+\\s*[-:|]?|\\s[-–]\\s)\\s*")
    }()

    static let names: [(String, String)] = [
        ("en", "English"), ("es", "Spanish"), ("ar", "Arabic"), ("fa", "Persian"), ("zh", "Chinese"), ("ko", "Korean"),
        ("ja", "Japanese"), ("hi", "Hindi"), ("ur", "Urdu"), ("fr", "French"), ("de", "German"), ("it", "Italian"),
        ("pt", "Portuguese"), ("nl", "Dutch"), ("sv", "Swedish"), ("no", "Norwegian"), ("da", "Danish"), ("fi", "Finnish"),
        ("pl", "Polish"), ("ru", "Russian"), ("tr", "Turkish"), ("el", "Greek"), ("ro", "Romanian"), ("sq", "Albanian"),
        ("sr", "Balkan"), ("he", "Hebrew"), ("tl", "Filipino"), ("vi", "Vietnamese"), ("th", "Thai"), ("id", "Indonesian"),
        ("hu", "Hungarian"), ("cs", "Czech"), ("bg", "Bulgarian"), ("ku", "Kurdish"), ("so", "Somali"), ("af", "Afghan"),
    ]
    static func name(_ code: String) -> String { names.first { $0.0 == code }?.1 ?? "" }

    private static func code(_ s: String) -> String { codeRX.first(s).flatMap { byCode[$0.groups[1]] } ?? "" }
    private static func word(_ s: String) -> String { words.first { $0.1.test(s) }?.0 ?? "" }

    private static func script(_ s: String) -> String {
        if s.utf8.count == s.unicodeScalars.count { return "" } // plain English letters: nothing to look for
        var greek = 0, hit: [String: Bool] = [:]
        for u in s.unicodeScalars {
            switch u.value {
            case 0x3040...0x30ff: hit["ja"] = true
            case 0xac00...0xd7af: hit["ko"] = true
            case 0x4e00...0x9fff: hit["zh"] = true
            case 0x0600...0x06ff: hit["ar"] = true
            case 0x0400...0x04ff: hit["ru"] = true
            case 0x0590...0x05ff: hit["he"] = true
            case 0x0900...0x0dff: hit["hi"] = true
            case 0x0e00...0x0e7f: hit["th"] = true
            default: break
            }
            greek = (0x0370...0x03ff).contains(u.value) ? greek + 1 : 0
            if greek >= 3 { hit["el"] = true }
        }
        return ["ja", "ko", "zh", "ar", "ru", "he", "hi", "th", "el"].first { hit[$0] == true } ?? ""
    }

    static func detect(_ raw: String, category: String) -> String {
        for l in [code(raw), script(raw), code(category)] where !l.isEmpty { return l }
        return word(category)
    }

    /// "The Umbrella Academy آکادمی" -> "The Umbrella Academy". Titles only in another alphabet stay as they are.
    static func latin(_ t: String) -> String {
        if t.utf8.count == t.unicodeScalars.count { return t }
        guard let m = latinRX.first(t) else { return t }
        let letters = m.groups[1].unicodeScalars.filter { (65...90).contains($0.value) || (97...122).contains($0.value) }.count
        return letters >= 3 ? m.groups[1].trimmed : t
    }

    /// 0 = a language you picked, 1 = unknown, 2 = another language. Nothing is hidden, only ordered.
    static func rank(_ lang: String, preferred: String) -> Int {
        if preferred == "any" { return 0 }
        if preferred.split(separator: ",").contains(Substring(lang.isEmpty ? "en" : lang)) { return 0 }
        return lang.isEmpty ? 1 : 2
    }
}
