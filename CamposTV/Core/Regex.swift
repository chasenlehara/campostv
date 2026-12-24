import Foundation

/// A small wrapper so the title rules below stay readable.
struct RX {
    let re: NSRegularExpression

    init(_ pattern: String, ignoreCase: Bool = false) {
        // Every pattern here is a constant that the tests exercise.
        re = try! NSRegularExpression(pattern: pattern, options: ignoreCase ? [.caseInsensitive] : [])
    }

    func test(_ s: String) -> Bool {
        re.firstMatch(in: s, range: NSRange(location: 0, length: (s as NSString).length)) != nil
    }

    /// The first match: the whole text it covers, its groups ("" when a group took no part), and where it is.
    func first(_ s: String) -> (groups: [String], range: NSRange)? {
        let ns = s as NSString
        guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let groups = (0..<m.numberOfRanges).map { i -> String in
            let r = m.range(at: i)
            return r.location == NSNotFound ? "" : ns.substring(with: r)
        }
        return (groups, m.range)
    }

    /// Replaces every match with what `make` returns.
    func replace(_ s: String, _ make: ([String]) -> String) -> String {
        let ns = s as NSString
        let found = re.matches(in: s, range: NSRange(location: 0, length: ns.length))
        if found.isEmpty { return s }
        var out = "", at = 0
        for m in found {
            out += ns.substring(with: NSRange(location: at, length: m.range.location - at))
            out += make((0..<m.numberOfRanges).map { i in
                let r = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            })
            at = m.range.location + m.range.length
        }
        return out + ns.substring(from: at)
    }

    func replace(_ s: String, with text: String) -> String { replace(s) { _ in text } }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
