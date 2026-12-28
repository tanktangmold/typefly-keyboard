import Foundation

/// 1.0.100 语音识别后按「我的词和术语」+ 学过的词改同音错字（照搬 Windows 0.9.1 的 VoiceWords.cs，那边实测错字 22 → 13、本来对的 355 句一处没改）。
/// 只做一件事：识别出的中文里，和用户的词同音（不看声调）、写法不同的那几个字，换成用户的词；
/// 那几个字本身是常见写法（和用户词同音、词库里次数 ≥ 100）就不换。英文条目只差大小写、空格的换回用户的写法（MyTerms.fixLatin）。
/// 用户词只在这台 Mac 上用，不写日志（只写换了几处）。
enum VoiceWords {
    private struct Word { let text: [Character]; let sounds: [Set<String>] }

    private static let lock = NSLock()
    private static var charSounds: [Character: Set<String>]?
    private static var words: [Word] = []
    private static var common: Set<String> = []
    private static var loadedKey = ""
    /// 自测时用给的词，不读用户的
    static var testWords: [String]?

    static var dictURL: URL? { Bundle.main.url(forResource: "pinyin_dict", withExtension: "txt") }

    /// 开始按住说话时在后台先读好
    static func preload() { DispatchQueue.global(qos: .utility).async { _ = try? ensure() } }

    /// 换好的字和换了几处（0 = 原样）。language：识别用的语言（zh / zh-Hant 才改同音字）
    static func fix(_ text: String, language: String) -> (text: String, changes: Int) {
        var (out, n) = MyTerms.fixLatin(text)
        guard language == "zh" || language == "zh-Hant", out.count >= 2 else { return (out, n) }
        guard (try? ensure()) != nil else { return (out, n) }
        lock.lock(); let list = words, com = common, cs = charSounds ?? [:]; lock.unlock()
        let r = fix(out, list, com, cs)
        out = r.0; n += r.1
        return (out, n)
    }

    private static func fix(_ text: String, _ list: [Word], _ common: Set<String>, _ cs: [Character: Set<String>]) -> (String, Int) {
        guard !list.isEmpty else { return (text, 0) }
        var sb = Array(text)
        var changes = 0
        for w in list {   // 长的词先换
            let n = w.text.count
            var i = 0
            while i + n <= sb.count {
                var differs = false, ok = true
                for j in 0..<n {
                    let c = sb[i + j]
                    if c != w.text[j] { differs = true }
                    guard let s = cs[c], !s.isDisjoint(with: w.sounds[j]) else { ok = false; break }
                }
                if ok && differs && !common.contains(String(sb[i..<i + n])) {
                    for j in 0..<n { sb[i + j] = w.text[j] }
                    changes += 1
                    i += n
                } else { i += 1 }
            }
        }
        return (String(sb), changes)
    }

    /// 用户词：「我的词和术语」里的中文条目在前，再是拼音学过的词（次数多的在前），一共最多 300 个
    static func userWords() -> [String] {
        if let t = testWords { return t }
        var seen = Set<String>()
        var out: [String] = []
        for w in MyTerms.hanTerms() where seen.insert(w).inserted { out.append(w) }
        var counts: [String: Int] = [:]
        for (key, n) in AppGroup.defaults.dictionary(forKey: "learnedWords") as? [String: Int] ?? [:] {
            guard let word = key.split(separator: "\t").first.map(String.init), (2...8).contains(word.count),
                  word.unicodeScalars.allSatisfy(MyTerms.isHan) else { continue }
            counts[word, default: 0] += n
        }
        for (w, _) in counts.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }) where seen.insert(w).inserted {
            out.append(w)
            if out.count >= 300 { break }
        }
        return out
    }

    private static func ensure() throws {
        lock.lock(); defer { lock.unlock() }
        let user = userWords()
        let key = user.joined(separator: ",")
        if charSounds != nil && key == loadedKey { return }
        guard let url = dictURL else { throw CocoaError(.fileNoSuchFile) }
        let started = Date()
        let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n", omittingEmptySubsequences: true)
        if charSounds == nil {
            var cs: [Character: Set<String>] = [:]
            for line in lines {
                let p = line.split(separator: "\t")
                guard p.count >= 3, p[0].count == 1, let c = p[0].first else { continue }
                cs[c, default: []].insert(p[2].trimmingCharacters(in: .whitespaces))
            }
            charSounds = cs
        }
        let cs = charSounds ?? [:]
        var list: [Word] = []
        var keys = Set<String>()
        for u in user {
            let chars = Array(u)
            let sounds = chars.compactMap { cs[$0] }
            guard sounds.count == chars.count else { continue }
            list.append(Word(text: chars, sounds: sounds))
            keys.formUnion(soundKeys(sounds))
        }
        list.sort { $0.text.count > $1.text.count }
        // 和用户词同音、本身也常见的写法（「包管」之于「报关」）：识别出这种写法就不动
        var com = Set<String>()
        if !keys.isEmpty {
            for line in lines {
                let p = line.split(separator: "\t")
                guard p.count >= 3, p[0].count >= 2, let f = Int(p[1]), f >= 100 else { continue }
                if keys.contains(p[2].trimmingCharacters(in: .whitespaces)) { com.insert(String(p[0])) }
            }
        }
        for w in list { com.remove(String(w.text)) }
        words = list
        common = com
        loadedKey = key
        DebugLog.write("语音用词：\(list.count) 个词，\(com.count) 个同音常见写法，\(Int(Date().timeIntervalSince(started) * 1000)) ms")
    }

    /// 每个字的读音组合成「bao guan」这样的串（多音字最多展开 32 种）
    private static func soundKeys(_ sounds: [Set<String>]) -> [String] {
        var acc = [""]
        for s in sounds {
            acc = Array(acc.flatMap { a in s.map { a.isEmpty ? $0 : a + " " + $0 } }.prefix(32))
        }
        return acc
    }
}
