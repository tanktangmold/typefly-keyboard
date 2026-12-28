import Foundation

// MARK: - 我的词和术语（护城河方向 1 的第一块，12-28）
//
// 一行一条，用户自己加：
//   Typefly / 山田様 / 报关      → 原样写：翻译时不翻、不改写法；语音识别错了按它改回来
//   报关 = 通関 / 交期 = 納期     → 翻译时一律这样译
// 只存在本机（iPhone、Mac：App Group「myTerms」；Windows：注册表 MyTerms，WindowsIME/helper/MyTerms.cs 照抄这里的规则）。
// 翻译、润色时只把用得上的几条放进提示词发给用户选的 AI 服务；没有条目时提示词一个字不变。

struct MyTerm: Equatable {
    /// 用户的写法（原文里的词）
    let term: String
    /// 译法；空 = 原样保留
    let rendering: String

    var line: String { rendering.isEmpty ? term : "\(term) = \(rendering)" }
}

enum MyTerms {
    static let key = "myTerms"
    static let maxTerms = 200
    static let maxLength = 40
    /// 一次提示词里最多带几条（用上了的排前面）
    static let promptLimit = 60

    /// 存的原文（一行一条）
    static var text: String {
        get { AppGroup.defaults.string(forKey: key) ?? "" }
        set { AppGroup.defaults.set(clean(newValue), forKey: key) }
    }

    static var all: [MyTerm] { testTerms ?? parse(text) }
    /// 自测用：给了就不读用户存的
    static var testTerms: [MyTerm]?

    /// 「词 = 译法」：认 = ＝ → -> 和 Tab；去掉空行、重复（同一个词留最后写的那条）、太长的
    static func parse(_ text: String) -> [MyTerm] {
        var out: [MyTerm] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            var term = line, rendering = ""
            for sep in ["->", "→", "＝", "=", "\t"] {
                if let r = line.range(of: sep) {
                    term = String(line[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
                    rendering = String(line[r.upperBound...]).trimmingCharacters(in: .whitespaces)
                    break
                }
            }
            guard !term.isEmpty, term.count <= maxLength, rendering.count <= maxLength else { continue }
            out.removeAll { $0.term.lowercased() == term.lowercased() }
            out.append(MyTerm(term: term, rendering: rendering))
            if out.count >= maxTerms { break }
        }
        return out
    }

    /// 存之前整理成「一行一条」的标准写法
    static func clean(_ text: String) -> String {
        parse(text).map(\.line).joined(separator: "\n")
    }

    /// 导出的文件内容：开头两行说明（# 开头，再导入时跳过）
    static func exportText(_ terms: [MyTerm] = all) -> String {
        "# Typefly · 我的词和术语 / My words and terms\n# 词 = 译法；只写词 = 原样保留\n" + terms.map(\.line).joined(separator: "\n") + "\n"
    }

    // MARK: 提示词

    /// 原文里用上的排前面（不分大小写，英文去掉空格也算）；最多 promptLimit 条
    static func pick(for text: String, from terms: [MyTerm]) -> [MyTerm] {
        guard !terms.isEmpty else { return [] }
        let hay = text.lowercased()
        let squeezed = hay.replacingOccurrences(of: " ", with: "")
        let used = terms.filter { t in
            let k = t.term.lowercased()
            return hay.contains(k) || squeezed.contains(k.replacingOccurrences(of: " ", with: ""))
        }
        let rest = terms.filter { !used.contains($0) }
        return Array((used + rest).prefix(promptLimit))
    }

    /// 翻译（还有客服回复、语音回复）提示词里加的一段；没有条目时是空串
    static func translationBlock(for text: String, terms: [MyTerm] = all) -> String {
        let list = pick(for: text, from: terms)
        guard !list.isEmpty else { return "" }
        return """

        The user keeps a list of their own names and terms inside <my_terms>, one per line. Follow it:
        - "term = rendering": whenever the text has that term, write it as the rendering.
        - A term alone is a name, brand, product or special word: keep it exactly as written; never translate or respell it.
        - The text is often typed fast or dictated by voice, so a word that sounds like a listed term, or is a misspelling \
        of it, is that term.
        - Use only the terms the text actually mentions; never add one it does not.
        <my_terms>
        \(list.map(\.line).joined(separator: "\n"))
        </my_terms>
        """
    }

    /// 润色（说完整理、⌃` 润色）提示词里加的一段：同一种语言，只看写法，不用译法
    static func polishBlock(for text: String, terms: [MyTerm] = all) -> String {
        let list = pick(for: text, from: terms)
        guard !list.isEmpty else { return "" }
        return """

        The user's own names and terms (people, brands, products, special words) are listed inside <my_terms>, one per line. \
        The text was often dictated by voice, so a word that sounds like one of these, or is a misspelling of it, is that \
        term: write it exactly as listed. Never add a term the text does not mention.
        <my_terms>
        \(list.map(\.term).joined(separator: "\n"))
        </my_terms>
        """
    }

    // MARK: 语音识别后本地纠正（不花 AI）

    /// 英文、拉丁字母的条目：识别出的写法和用户的写法只差大小写或空格（type fly → Typefly，typefly → Typefly）就换回用户的写法。
    /// 只换整词（前后不是字母、数字）。中文同音字由各端的 VoiceWords 做（要读音表）
    static func fixLatin(_ text: String, terms: [MyTerm] = all) -> (text: String, changes: Int) {
        let latin = terms.map(\.term).filter { t in
            t.unicodeScalars.contains { CharacterSet.letters.contains($0) && $0.value < 0x250 }
                && t.unicodeScalars.allSatisfy { $0.value < 0x250 }
        }
        guard !latin.isEmpty else { return (text, 0) }
        var out = text
        var changes = 0
        for term in latin.sorted(by: { $0.count > $1.count }) {
            // 字母之间允许有空格或连字符：「type fly」「Type-Fly」都算
            let letters = term.filter { !$0.isWhitespace && $0 != "-" }
            guard letters.count >= 2 else { continue }
            let pattern = "(?<![\\p{L}\\p{N}])" + letters.map { NSRegularExpression.escapedPattern(for: String($0)) }
                .joined(separator: "[ \\-]?") + "(?![\\p{L}\\p{N}])"
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let ns = out as NSString
            var pieces: [(NSRange, String)] = []
            for m in re.matches(in: out, range: NSRange(location: 0, length: ns.length)) where ns.substring(with: m.range) != term {
                pieces.append((m.range, term))
            }
            for (r, t) in pieces.reversed() { out = (out as NSString).replacingCharacters(in: r, with: t) }
            changes += pieces.count
        }
        return (out, changes)
    }

    /// 中文条目（2～10 个汉字）：给同音纠错用
    static func hanTerms(_ terms: [MyTerm] = all) -> [String] {
        terms.map(\.term).filter { t in (2...10).contains(t.count) && t.unicodeScalars.allSatisfy(isHan) }
    }

    static func isHan(_ s: Unicode.Scalar) -> Bool {
        (0x4E00...0x9FFF).contains(s.value) || (0x3400...0x4DBF).contains(s.value)
    }
}
