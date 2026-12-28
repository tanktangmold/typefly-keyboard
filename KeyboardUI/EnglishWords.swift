import Foundation

/// 英文常用词表（Resources/words_en.txt，tools/make_english_words.swift 生成，再并进 tools/words_extra/en.txt）。
/// iPhone 的系统词典（UITextChecker）补全里没有人名、地名、公司名（California、Michael、Microsoft）和一些新词（selfie），
/// 这份表补上这些词，并让常用的排前面；系统词典照样补全其他词、负责纠错。
final class EnglishWords: @unchecked Sendable {
    static let shared = EnglishWords()
    /// 测试时指定文件
    var fileURL: URL?

    /// 小写 → (名次, 原来的写法)，按小写排好序：查开头、查名次都用二分
    private var keys: [String] = []
    private var ranks: [Int32] = []
    private var forms: [String] = []
    private var loaded = false
    private let lock = NSLock()

    /// 打英文时先在后台读好（3 万词）
    func preload() { DispatchQueue.global(qos: .userInitiated).async { self.ensureLoaded() } }

    private func ensureLoaded() {
        lock.lock(); defer { lock.unlock() }
        guard !loaded else { return }
        loaded = true
        guard let url = fileURL ?? Self.resource(), let text = try? String(contentsOf: url, encoding: .utf8) else { return }
        var rows: [(String, Int32, String)] = []
        var seen = Set<String>()
        for (i, line) in text.split(separator: "\n").enumerated() {
            let w = String(line)
            let k = w.lowercased()
            if seen.insert(k).inserted { rows.append((k, Int32(i), w)) }
        }
        rows.sort { $0.0 < $1.0 }
        keys = rows.map(\.0); ranks = rows.map(\.1); forms = rows.map(\.2)
    }

    /// 词表在键盘扩展的包里；App 的「试用键盘」从内嵌的键盘扩展包里读
    private static func resource() -> URL? {
        if let u = Bundle(for: EnglishWords.self).url(forResource: "words_en", withExtension: "txt") { return u }
        guard let plugins = Bundle.main.builtInPlugInsURL,
              let items = try? FileManager.default.contentsOfDirectory(at: plugins, includingPropertiesForKeys: nil) else { return nil }
        for appex in items where appex.pathExtension == "appex" {
            if let u = Bundle(url: appex)?.url(forResource: "words_en", withExtension: "txt") { return u }
        }
        return nil
    }

    private func lowerBound(_ k: String) -> Int {
        var lo = 0, hi = keys.count
        while lo < hi {
            let mid = (lo + hi) / 2
            if keys[mid] < k { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    /// 名次（越小越常用），不在表里是 nil
    func rank(_ w: String) -> Int? {
        ensureLoaded()
        let k = w.lowercased()
        let i = lowerBound(k)
        return i < keys.count && keys[i] == k ? Int(ranks[i]) : nil
    }

    /// 打的这个词在表里（人名、新词）：不要自动纠正它
    func contains(_ w: String) -> Bool { rank(w) != nil }

    /// 以 prefix 开头的词（原来的写法），常用的在前
    func completions(prefix: String, limit: Int) -> [String] {
        ensureLoaded()
        let p = prefix.lowercased()
        guard !p.isEmpty else { return [] }
        var hits: [(Int32, String)] = []
        var i = lowerBound(p)
        while i < keys.count, keys[i].hasPrefix(p) {
            hits.append((ranks[i], forms[i]))
            i += 1
        }
        return hits.sorted { $0.0 < $1.0 }.prefix(limit).map(\.1)
    }

    /// 候选：词表的补全和系统的补全合在一起，常用的在前；系统有、表里没有的排在后面（按系统的顺序）。
    /// 打的是大写开头，小写的词也换成大写开头；专有名词保留自己的写法（iPhone、Michael）
    func merged(_ word: String, system: [String], limit: Int) -> [String] {
        let capital = word.first?.isUppercase == true
        func matchCase(_ w: String) -> String {
            capital && w == w.lowercased() ? w.prefix(1).uppercased() + w.dropFirst() : w
        }
        let fromList = completions(prefix: word, limit: limit * 2)
        var scored: [(Int, String)] = fromList.map { (rank($0) ?? 0, $0) }
        for (i, w) in system.enumerated() { scored.append((rank(w) ?? 500_000 + i, w)) }
        scored.sort { $0.0 < $1.0 }
        var out: [String] = []
        var seen = Set<String>()
        for (_, w) in scored where w.lowercased() != word.lowercased() && seen.insert(w.lowercased()).inserted {
            out.append(matchCase(w))
            if out.count == limit { break }
        }
        return out
    }
}

// MARK: - 中文、日文里夹着打英文单词（iPhone、Mac 共用；Windows 的 C++ 照这个写）
//
// 12-19 用户：拼音、日文里打 hello 就该跳出 hello；按了大写键打 Hello、ABC 时候选是原样的字母和英文词。
// 规则：
// - 正好是一个英文词（常用词表或自己打过）：排前面；再补以它开头的常用词（打 3 个字母起，而且要有元音：拼音简拼 nh、wsm 全是辅音）
// - 打的是大写开头，词也大写开头；全是大写（ABC）就全大写
// - 字母拼得成拼音 / 假名（men、change、make）：只给正好对上的英文词，排第三，不抢中文日文
// - 拼不成、正好是常用英文词、4 个字母以上（hello、there）：排第一（空格上屏它）；不然排第二
enum MixedEnglish {
    static func words(_ letters: String, count: (String) -> Int, mine: (String) -> [String], limit: Int = 3) -> [String] {
        guard letters.count >= 2, letters.allSatisfy({ $0.isASCII && $0.isLetter }) else { return [] }
        let low = letters.lowercased()
        let allCaps = letters == letters.uppercased()
        let capital = letters.first?.isUppercase == true
        func fit(_ w: String) -> String {
            if allCaps { return w.uppercased() }
            return capital && w == w.lowercased() ? w.prefix(1).uppercased() + w.dropFirst() : w
        }
        let en = EnglishWords.shared
        var out: [String] = []
        if en.contains(low) || count(low) > 0 {
            out.append(en.completions(prefix: low, limit: 1).first { $0.lowercased() == low } ?? low)
        }
        if low.count >= 3, low.contains(where: { "aeiou".contains($0) }) {
            for w in mine(low) + en.completions(prefix: low, limit: 6) where w.count > low.count {
                if !out.contains(where: { $0.lowercased() == w.lowercased() }) { out.append(w) }
            }
        }
        return out.prefix(limit).map(fit)
    }

    /// 要插进候选的英文词和插在第几个。native：这串字母整个拼得成拼音 / 假名
    static func plan(_ raw: String, native: Bool, existing: [String],
                     count: (String) -> Int, mine: (String) -> [String]) -> (words: [String], at: Int) {
        let low = raw.lowercased()
        let en = EnglishWords.shared
        let exact = en.contains(low) || count(low) > 0
        var list = words(raw, count: count, mine: mine)
        if native { list = exact ? Array(list.prefix(1)) : [] }
        list = list.filter { !existing.contains($0) }
        guard !list.isEmpty else { return ([], 0) }
        let common = exact && !native && raw.count >= 4 && (en.rank(low) ?? Int.max) < 8000
        let at = native ? min(2, existing.count) : (common ? 0 : min(1, existing.count))
        return (list, at)
    }
}
