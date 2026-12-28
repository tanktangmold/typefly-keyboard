import Foundation
import NaturalLanguage
import Translation

/// iPhone 自带翻译（Apple 的 Translation 框架）：免费，在手机上翻译，文字不发给任何服务商。
/// 键盘里弹不出下载语言包的窗口，所以要 iOS 26 的 `TranslationSession(installedSource:target:)`，
/// 语言包在 App 的「AI 服务 › iPhone 自带」里下载。iOS 26.4 起用 Apple 智能的模型，译文更通顺。
enum AppleTranslation {
    static var isAvailable: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    enum PackStatus: Equatable { case installed, needsDownload, unsupported }

    /// 我们的语言代码 → Translation 框架的语言
    static func language(_ code: String) -> Locale.Language {
        Locale.Language(identifier: code == "zh" ? "zh-Hans" : code)
    }

    /// 两种语言之间能不能翻译、语言包下好了没有
    static func status(from source: String, to target: String) async -> PackStatus {
        guard #available(iOS 26.0, *) else { return .unsupported }
        switch await availability().status(from: language(source), to: language(target)) {
        case .installed: return .installed
        case .supported: return .needsDownload
        default: return .unsupported
        }
    }

    /// source 为空时自动认语言，认不出就当成用户的母语
    static func translate(_ text: String, from source: String?, to target: String) async throws -> String {
        guard #available(iOS 26.0, *) else { throw TranslateError.notConfigured }
        let src = source ?? detect(text) ?? TargetLanguage.native
        // 已经是目标语言：不用翻译
        if src == target { return text }
        let pair = pairLabel(src, target)
        switch await status(from: src, to: target) {
        case .installed: break
        case .needsDownload: throw TranslateError.languagePackMissing(pair)
        case .unsupported: throw TranslateError.appleUnsupported(pair)
        }
        let response = try await session(language(src), language(target)).translate(text)
        let result = response.targetText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { throw TranslateError.badResponse }
        return result
    }

    /// 如「中文 ⇄ 日文」
    static func pairLabel(_ a: String, _ b: String) -> String {
        let name = { (c: String) in TargetLanguage.find(c)?.label ?? c }
        return "\(name(a)) ⇄ \(name(b))"
    }

    @available(iOS 26.0, *)
    private static func availability() -> LanguageAvailability {
        if #available(iOS 26.4, *) { return LanguageAvailability(preferredStrategy: .highFidelity) }
        return LanguageAvailability()
    }

    @available(iOS 26.0, *)
    private static func session(_ source: Locale.Language, _ target: Locale.Language) -> TranslationSession {
        if #available(iOS 26.4, *) {
            return TranslationSession(installedSource: source, target: target, preferredStrategy: .highFidelity)
        }
        return TranslationSession(installedSource: source, target: target)
    }

    // MARK: - 认语言

    private static let codes: [NLLanguage: String] = [
        .english: "en", .japanese: "ja", .korean: "ko", .simplifiedChinese: "zh", .traditionalChinese: "zh-Hant",
        .french: "fr", .german: "de", .spanish: "es", .russian: "ru", .thai: "th", .vietnamese: "vi",
        // 2026-12-13 起：iPhone 自带翻译支持的其他语言也认（TargetLanguage.appleCodes）
        .arabic: "ar", .danish: "da", .finnish: "fi", .hebrew: "he", .hindi: "hi", .indonesian: "id", .italian: "it",
        .malay: "ms", .norwegian: "nb", .dutch: "nl", .polish: "pl", .portuguese: "pt", .swedish: "sv", .turkish: "tr",
        .ukrainian: "uk",
    ]

    /// 只在 App 支持的语言里选；母语稍微优先（短句容易认错）。认不出返回 nil
    static func detect(_ text: String) -> String? {
        let guess = scriptGuess(text)
        if guess == "ja" || guess == "ko" { return guess }
        let r = NLLanguageRecognizer()
        if guess == "zh" {
            // 中文里夹几个假名、英文单词：还是中文，只分简繁
            r.languageConstraints = [.simplifiedChinese, .traditionalChinese]
            r.processString(text)
            return r.dominantLanguage == .traditionalChinese ? "zh-Hant" : "zh"
        }
        r.languageConstraints = Array(codes.keys)
        let native = TargetLanguage.native
        r.languageHints = Dictionary(uniqueKeysWithValues: codes.map { ($0.key, $0.value == native ? 0.3 : 0.07) })
        r.processString(text)
        guard let lang = r.dominantLanguage else { return nil }
        return codes[lang]
    }

    /// 按文字的多少认中日韩（用户 12-28：「中文里夹几个日文词，按译成日文却说已经是日文」）。
    /// 看占多少，不看有没有：假名够多才是日文；汉字为主（夹几个假名、英文单词）是中文；
    /// 拉丁字母为主、或认不出：返回 nil，交给系统的语言识别。三端同一条规则（Windows ImeCore.cpp detectLanguage）
    static func scriptGuess(_ text: String) -> String? {
        var hira = 0, kata = 0, han = 0, hangul = 0, latin = 0
        for u in text.unicodeScalars {
            switch u.value {
            case 0x3041...0x309F: hira += 1
            case 0x30A0...0x30FF, 0x31F0...0x31FF, 0xFF66...0xFF9F: kata += 1
            case 0x4E00...0x9FFF, 0x3400...0x4DBF, 0xF900...0xFAFF: han += 1
            case 0xAC00...0xD7AF, 0x1100...0x11FF, 0x3130...0x318F: hangul += 1
            case 0x41...0x5A, 0x61...0x7A, 0xC0...0x24F: latin += 1
            default: break
            }
        }
        // 一个汉字差不多是一个词，一个英文词四五个字母：字母除以 4 再比
        let kana = hira + kata
        let cjk = kana + han + hangul
        guard cjk > 0, cjk * 4 >= latin else { return nil }
        if hangul >= 2, hangul * 2 >= han + kana { return "ko" }
        // 日文句子几乎都有平假名（の、は、です）；只有片假名的多半是中文里夹的外来词（カラーバリエーション）
        if hira >= 1, kana * 2 >= han { return "ja" }
        if hira == 0, kata >= 1, han * 3 <= kata { return "ja" }
        if han >= 1 { return "zh" }
        return nil
    }
}
