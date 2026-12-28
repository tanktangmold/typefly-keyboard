import AppKit

/// 开发用：Typefly --terms-selftest：「我的词和术语」解析、挑条目、提示词段落、语音识别后的本地纠正（不连 AI，不用用户真的词）
enum MyTermsSelfTest {
    @MainActor static func run() {
        var ok = 0, total = 0
        func check(_ pass: Bool, _ what: String) {
            total += 1
            if pass { ok += 1 }
            print("\(pass ? "✓" : "✗") \(what)")
        }
        // 解析
        let terms = MyTerms.parse("""
        # 注释不算
        报关 = 通関
        交期＝納期
        Typefly
        山田様
        GPT-6 → GPT-6

        typefly
        \(String(repeating: "长", count: 60))
        """)
        check(terms.count == 5, "解析：5 条（跳过注释、空行、太长的，重复的留后写的）→ \(terms.count)")
        check(terms.first == MyTerm(term: "报关", rendering: "通関"), "「报关 = 通関」拆成词和译法")
        check(terms.contains(MyTerm(term: "交期", rendering: "納期")), "全角＝也认")
        check(terms.contains(MyTerm(term: "typefly", rendering: "")) && !terms.contains(MyTerm(term: "Typefly", rendering: "")),
              "同一个词不分大小写只留一条（后写的）")
        check(MyTerms.clean("a\n\n b = c ") == "a\nb = c", "整理成一行一条")
        check(MyTerms.parse(MyTerms.exportText(terms)) == terms, "导出的文件再读回来一样")

        // 挑条目：原文里用上的排前面
        let list = MyTerms.parse("报关 = 通関\n交期 = 納期\nTypefly\n山田様")
        let picked = MyTerms.pick(for: "明天交期能确定吗？type fly 那边", from: list)
        check(picked.prefix(2).map(\.term) == ["交期", "Typefly"], "用上的（交期、去掉空格的 Typefly）排前面 → \(picked.map(\.term))")
        check(MyTerms.translationBlock(for: "你好", terms: []).isEmpty && MyTerms.polishBlock(for: "你好", terms: []).isEmpty,
              "没有条目：提示词一个字不加")
        let tb = MyTerms.translationBlock(for: "报关要几天", terms: list)
        check(tb.contains("<my_terms>") && tb.contains("报关 = 通関") && tb.contains("never translate"), "翻译提示词带上「词 = 译法」和规则")
        let pb = MyTerms.polishBlock(for: "报关要几天", terms: list)
        check(pb.contains("报关") && !pb.contains("通関"), "润色提示词只带写法，不带译法")
        let many = MyTerms.parse((1...150).map { "词\($0)" }.joined(separator: "\n"))
        check(MyTerms.pick(for: "", from: many).count == MyTerms.promptLimit, "一次最多带 \(MyTerms.promptLimit) 条")

        // 英文条目：只差大小写、空格、连字符的换回用户写法，整词才换
        let latin = MyTerms.parse("Typefly\nChatGPT\niPhone")
        check(MyTerms.fixLatin("我在用 type fly 和 chat gpt", terms: latin).text == "我在用 Typefly 和 ChatGPT", "type fly → Typefly，chat gpt → ChatGPT")
        check(MyTerms.fixLatin("IPHONE 很好", terms: latin).text == "iPhone 很好", "大小写换回用户写法")
        check(MyTerms.fixLatin("typeflyer is a word", terms: latin).changes == 0, "不是整词不换")
        check(MyTerms.fixLatin("Typefly 已经对了", terms: latin).changes == 0, "已经对的不算一处")

        // 中文同音纠错（只用测试词，不读用户的）
        VoiceWords.testWords = ["报关", "期中", "山田"]
        let t1 = VoiceWords.fix("这批货明天去包关", language: "zh")
        check(t1.text == "这批货明天去报关" && t1.changes == 1, "同音错字（包关 → 报关）→ \(t1.text)")
        let t2 = VoiceWords.fix("其中有三个人", language: "zh")
        check(t2.text == "其中有三个人", "同音的常见写法（其中）不改成用户词（期中）→ \(t2.text)")
        let t3 = VoiceWords.fix("我们一起去吃饭吧", language: "zh")
        check(t3.changes == 0, "没有用户词的句子一字不动")
        let t4 = VoiceWords.fix("包关", language: "ja")
        check(t4.changes == 0, "日文识别结果不按拼音改")
        let started = Date()
        for _ in 0..<100 { _ = VoiceWords.fix("这批货明天去包关，山天先生说期中考试以后再说", language: "zh") }
        let ms = Date().timeIntervalSince(started) * 10
        check(ms < 5, "每句不到 5 毫秒 → \(String(format: "%.2f", ms)) ms")
        VoiceWords.testWords = nil

        // 语音回复的提示词
        let vp = Translator.voiceReplyPrompt(target: "Japanese", defaultManner: "MANNER")
        check(vp.contains("in Japanese") && vp.contains("MANNER") && vp.contains("<said>") && vp.contains("never include them as words") && vp.contains("third person"),
              "语音回复提示词：目标语言、默认语气、把「客气一点」当要求不当内容")

        // iPhone：什么时候把输入框当「吩咐」写成回复
        check(Translator.isReplyInstruction("嗯跟他说周五可以，客气一点") && Translator.isReplyInstruction("回她说这周六不行")
              && Translator.isReplyInstruction("tell him Friday works") && Translator.isReplyInstruction("金曜日で大丈夫って伝えて"),
              "吩咐（跟他说、回她、tell him、って伝えて）走语音回复")
        check(!Translator.isReplyInstruction("周五可以") && !Translator.isReplyInstruction("明天下午三点见") && !Translator.isReplyInstruction("Friday works for me"),
              "普通的一句照常翻译")
        if let out = ProcessInfo.processInfo.environment["TF_PROMPT_OUT"] { try? vp.write(toFile: out, atomically: true, encoding: .utf8) }   // 和 Windows 的比对

        // TF_AI=1：真翻译两句（用用户选的 AI 服务，ChatGPT 额度共用，只两次）
        if ProcessInfo.processInfo.environment["TF_AI"] == "1" {
            let st = SettingsStore.shared
            print("AI 服务：\(st.provider.rawValue)，配好了 \(st.aiConfigured)，用系统翻译 \(st.usesAppleTranslation)")
        }
        if ProcessInfo.processInfo.environment["TF_AI"] == "1", SettingsStore.shared.aiConfigured, let ja = TargetLanguage.find("ja") {
            MyTerms.testTerms = MyTerms.parse("报关 = 通関\nTypefly")
            let sem = DispatchSemaphore(value: 0)
            var r1 = "", r2 = ""
            Task.detached {
                r1 = (try? await Translator().translate("这批货明天报关，后天就能发出", to: ja, ignoresTrial: true)) ?? "失败"
                r2 = (try? await Translator().translate("我用 type fly 打日文", to: ja, ignoresTrial: true)) ?? "失败"
                sem.signal()
            }
            while sem.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
            print("AI：\(r1)\nAI：\(r2)")
            check(r1.contains("通関"), "真翻译用了译法「通関」")
            check(r2.contains("Typefly"), "真翻译：语音的「type fly」写成 Typefly、不翻")
            // 说意思，不说句子
            var r3 = "", r4 = ""
            Task.detached {
                r3 = (try? await Translator().voiceReply("嗯跟他说周五可以，客气一点", to: ja,
                                                          conversation: "来週の打ち合わせですが、金曜日の午後でもよろしいでしょうか？")) ?? "失败"
                if let zh = TargetLanguage.find("zh") { r4 = (try? await Translator().backTranslate(r3, to: zh, from: "ja")) ?? "失败" }
                sem.signal()
            }
            while sem.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
            var r5 = ""
            Task.detached {
                r5 = (try? await Translator().voiceReply("回她说这周六不行，我要加班，下周再约", to: ja,
                                                          conversation: "今週の土曜日、ご飯行かない？😊")) ?? "失败"
                sem.signal()
            }
            while sem.wait(timeout: .now()) == .timedOut { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
            print("AI 回复：\(r3)\nAI 回译：\(r4)\nAI 回复 2：\(r5)")
            check(r5.contains("土曜") && !["彼女", "伝え", "言って", "回她"].contains(where: r5.contains), "语音回复 2：朋友口吻，直接对她说")
            check(r3.contains("金曜") && !["丁寧", "跟他", "客气", "彼", "伝え", "言って", "うん"].contains(where: r3.contains),
                  "语音回复：写成日文回复，提到金曜，没把「客气一点」写进去")
            MyTerms.testTerms = nil
        }
        print("\(ok)/\(total) \(ok == total ? "全部通过" : "有失败")")
        exit(ok == total ? 0 : 1)
    }
}
