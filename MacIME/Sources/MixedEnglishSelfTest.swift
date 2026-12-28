import AppKit
import InputMethodKit

/// 开发用：Typefly --mixed-english-selftest：中文、日文里夹着打英文单词（用户 12-19，和 iPhone 同一套规则 MixedEnglish）。
/// 用假的输入框按真的按键；不记词，跑完把设置改回去
enum MixedEnglishSelfTest {
    typealias Client = EnglishSelfTest.FakeClient

    @MainActor static func run() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let savedMode = Prefs.inputMode
        let savedLanguages = UserDefaults.standard.object(forKey: "inputLanguages")
        WordMemory.shared.isOn = false
        Prefs.inputLanguages = [InputMode.pinyin, .japanese, .english].map(\.rawValue)
        var ok = 0, total = 0
        func check(_ pass: Bool, _ what: String) {
            total += 1
            if pass { ok += 1 }
            print("\(pass ? "✓" : "✗") \(what)")
        }
        // 设置和正在用的输入法共用：用户这时按 Shift 会改掉现在的语言，每一条都重新设
        var want = InputMode.pinyin
        func wait(_ c: TypeflyInputController, _ keys: String, _ client: Client) -> [String] {
            Prefs.inputMode = want
            EnglishSelfTest.type(keys, c, client)
            // 词库第一次要加载：等候选出来
            for _ in 0..<100 where c.debugCandidates.isEmpty { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
            return c.debugCandidates
        }
        func newController() -> TypeflyInputController { TypeflyInputController(server: nil, delegate: nil, client: nil)! }

        want = .pinyin
        // 预热：拼音词库、英文词表
        // 拼音词库：main.swift 在自测后面才加载，这里自己加载并等它
        var loaded = false
        PinyinEngine.shared.load { loaded = true }
        for _ in 0..<300 where !loaded { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        EnglishWords.shared.preload()
        RunLoop.main.run(until: Date().addingTimeInterval(1))

        let zh: [(String, (([String]) -> Bool), String)] = [
            ("hello", { $0.first == "hello" }, "hello 排第一"),
            ("there", { $0.first == "there" }, "there 排第一"),
            ("men", { $0.firstIndex(of: "men") == 2 && $0.first != "men" }, "men 拼得成拼音：英文排第三"),
            ("nihao", { !$0.prefix(5).contains(where: { $0.allSatisfy(\.isASCII) }) }, "nihao：前五个没有英文"),
            ("wsm", { !$0.prefix(5).contains(where: { $0.allSatisfy(\.isASCII) }) }, "wsm 简拼：没有英文补全"),
            ("beautif", { $0.prefix(3).contains("beautiful") }, "beautif → beautiful"),
            ("Hello", { $0.first == "Hello" }, "⇧H ello → Hello"),
            ("ANI", { $0.first == "ANI" && $0.contains("ANIMAL") }, "⇧ANI → ANI ANIMAL"),
        ]
        for (keys, pass, what) in zh {
            let c = newController(), client = Client()
            let got = wait(c, keys, client)
            check(pass(got), "中文 \(keys)：\(what)  [\(got.prefix(5).joined(separator: " "))]")
        }
        do {
            let c = newController(), client = Client()
            _ = wait(c, "hello ", client)
            check(client.doc == "hello", "中文 hello + 空格：上屏 \(client.doc.debugDescription)")
        }

        want = .japanese
        _ = wait(newController(), "ka", Client())
        let ja: [(String, (([String]) -> Bool), String)] = [
            ("hello", { $0.firstIndex(of: "hello") == 2 }, "へっお 拼得成假名：hello 排第三"),
            ("meeting", { $0.first == "meeting" }, "めえちんg 拼不成：排第一"),
            ("Hello", { $0.first == "Hello" }, "⇧H ello → Hello"),
            ("konnichiha", { !$0.prefix(5).contains(where: { $0.allSatisfy(\.isASCII) }) }, "こんにちは：前五个没有英文"),
        ]
        for (keys, pass, what) in ja {
            let c = newController(), client = Client()
            let got = wait(c, keys, client)
            check(pass(got), "日文 \(keys)：\(what)  [\(got.prefix(5).joined(separator: " "))]")
        }

        print("中日夹英文 \(ok)/\(total)")
        Prefs.inputMode = savedMode
        if let savedLanguages { UserDefaults.standard.set(savedLanguages, forKey: "inputLanguages") }
        exit(ok == total ? 0 : 1)
    }
}
