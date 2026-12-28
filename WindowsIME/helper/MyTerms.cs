using System.Text;
using System.Text.RegularExpressions;

namespace Typefly;

/// 0.9.16 我的词和术语（护城河方向 1，12-28）：规则、提示词照抄 Shared/MyTerms.swift（iPhone、Mac 同一份）。
/// 一行一条：只写词 = 原样保留（翻译不翻、语音认错了按它改回来）；「词 = 译法」= 翻译时一律这样译。
/// 只存在这台电脑（注册表 MyTerms）；翻译、润色时只带用得上的几条给 AI；没有条目时提示词一个字不变
internal sealed record MyTerm(string Term, string Rendering)
{
    public string Line => Rendering.Length == 0 ? Term : $"{Term} = {Rendering}";
}

internal static class MyTerms
{
    public const int MaxTerms = 200, MaxLength = 40, PromptLimit = 60;
    private static readonly string[] Seps = { "->", "→", "＝", "=", "\t" };

    public static List<MyTerm> All => TestTerms ?? Parse(ImePrefs.MyTermsText);
    /// 测试用：给了就不读用户存的
    public static List<MyTerm>? TestTerms;

    public static List<MyTerm> Parse(string text)
    {
        var outList = new List<MyTerm>();
        foreach (var raw in text.Replace("\r\n", "\n").Split('\n'))
        {
            var line = raw.Trim(' ', '\u3000');
            if (line.Length == 0 || line.StartsWith('#')) continue;
            string term = line, rendering = "";
            foreach (var sep in Seps)
            {
                int i = line.IndexOf(sep, StringComparison.Ordinal);
                if (i < 0) continue;
                term = line[..i].Trim(' ', '\u3000');
                rendering = line[(i + sep.Length)..].Trim(' ', '\u3000');
                break;
            }
            if (term.Length == 0 || new StringInfoLen(term).Count > MaxLength || new StringInfoLen(rendering).Count > MaxLength) continue;
            outList.RemoveAll(t => string.Equals(t.Term, term, StringComparison.OrdinalIgnoreCase));
            outList.Add(new MyTerm(term, rendering));
            if (outList.Count >= MaxTerms) break;
        }
        return outList;
    }

    public static string Clean(string text) => string.Join("\n", Parse(text).Select(t => t.Line));

    public static string ExportText(List<MyTerm> terms) =>
        "# Typefly · 我的词和术语 / My words and terms\r\n# 词 = 译法；只写词 = 原样保留\r\n" + string.Join("\r\n", terms.Select(t => t.Line)) + "\r\n";

    /// 原文里用上的排前面（不分大小写，英文去掉空格也算）；最多 PromptLimit 条
    public static List<MyTerm> Pick(string text, List<MyTerm> terms)
    {
        if (terms.Count == 0) return terms;
        var hay = text.ToLowerInvariant();
        var squeezed = hay.Replace(" ", "");
        bool Used(MyTerm t)
        {
            var k = t.Term.ToLowerInvariant();
            return hay.Contains(k) || squeezed.Contains(k.Replace(" ", ""));
        }
        var used = terms.Where(Used).ToList();
        return used.Concat(terms.Where(t => !used.Contains(t))).Take(PromptLimit).ToList();
    }

    public static string TranslationBlock(string text, List<MyTerm>? terms = null)
    {
        var list = Pick(text, terms ?? All);
        if (list.Count == 0) return "";
        return "\n"
            + "The user keeps a list of their own names and terms inside <my_terms>, one per line. Follow it:\n"
            + "- \"term = rendering\": whenever the text has that term, write it as the rendering.\n"
            + "- A term alone is a name, brand, product or special word: keep it exactly as written; never translate or respell it.\n"
            + "- The text is often typed fast or dictated by voice, so a word that sounds like a listed term, or is a misspelling "
            + "of it, is that term.\n"
            + "- Use only the terms the text actually mentions; never add one it does not.\n"
            + "<my_terms>\n" + string.Join("\n", list.Select(t => t.Line)) + "\n</my_terms>";
    }

    public static string PolishBlock(string text, List<MyTerm>? terms = null)
    {
        var list = Pick(text, terms ?? All);
        if (list.Count == 0) return "";
        return "\n"
            + "The user's own names and terms (people, brands, products, special words) are listed inside <my_terms>, one per line. "
            + "The text was often dictated by voice, so a word that sounds like one of these, or is a misspelling of it, is that "
            + "term: write it exactly as listed. Never add a term the text does not mention.\n"
            + "<my_terms>\n" + string.Join("\n", list.Select(t => t.Term)) + "\n</my_terms>";
    }

    /// 英文、拉丁字母条目：只差大小写、空格、连字符（type fly → Typefly）就换回用户写法；只换整词
    public static (string Text, int Changes) FixLatin(string text, List<MyTerm>? terms = null)
    {
        var latin = (terms ?? All).Select(t => t.Term).Where(t => t.Any(char.IsLetter) && t.All(c => c < 0x250)).OrderByDescending(t => t.Length);
        int changes = 0;
        foreach (var term in latin)
        {
            var letters = term.Where(c => !char.IsWhiteSpace(c) && c != '-').ToArray();
            if (letters.Length < 2) continue;
            var pattern = @"(?<![\p{L}\p{N}])" + string.Join(@"[ \-]?", letters.Select(c => Regex.Escape(c.ToString()))) + @"(?![\p{L}\p{N}])";
            text = Regex.Replace(text, pattern, m => { if (m.Value == term) return m.Value; changes++; return term; }, RegexOptions.IgnoreCase);
        }
        return (text, changes);
    }

    /// 中文条目（2～10 个汉字）：给 VoiceWords 同音纠错用
    public static List<string> HanTerms(List<MyTerm>? terms = null) =>
        (terms ?? All).Select(t => t.Term).Where(t => t.Length is >= 2 and <= 10 && t.All(IsHan)).ToList();

    public static bool IsHan(char c) => c is >= '一' and <= '鿿' or >= '㐀' and <= '䶿';

    private readonly struct StringInfoLen
    {
        public readonly int Count;
        public StringInfoLen(string s) => Count = new System.Globalization.StringInfo(s).LengthInTextElements;
    }

#if BUBBLE_TEST
    /// --voice-reply-probe <out>：用这台电脑设置好的 AI 真跑 3 次（语音回复 2 句 + 带术语翻译 1 句）。ChatGPT 凭证快过期就不跑
    public static void Probe(string outFile)
    {
        var log = new StringBuilder();
        try
        {
            var s = AppSettings.Shared;
            log.AppendLine($"provider={s.Provider} ready={Translator.Ready}");
            if (!Translator.Ready) return;
            if (s.Provider == Provider.ChatGPT && ChatGPTAuth.Load() is { } t && t.ExpiresAt - DateTimeOffset.UtcNow < TimeSpan.FromMinutes(3)) { log.AppendLine("skipped: token about to expire"); return; }
            var ja = Language.Find("ja")!;
            TestTerms = Parse("报关 = 通関\nTypefly");
            string Run(Func<Task<string>> f) { try { return f().GetAwaiter().GetResult(); } catch (Exception e) { return "ERROR " + e.GetType().Name + " " + e.Message; } }
            log.AppendLine("reply1: " + Run(() => Translator.VoiceReplyAsync("嗯跟他说周五可以，客气一点", ja, "来週の打ち合わせですが、金曜日の午後でもよろしいでしょうか？")));
            log.AppendLine("reply2: " + Run(() => Translator.VoiceReplyAsync("回她说这周六不行，我要加班，下周再约", ja, "今週の土曜日、ご飯行かない？😊")));
            log.AppendLine("translate: " + Run(() => Translator.TranslateAsync("这批货明天报关，我用 type fly 跟客户聊", ja)));
        }
        finally { TestTerms = null; File.WriteAllText(outFile, log.ToString()); }
    }

    /// --terms-test <out>：和 Mac 的 --terms-selftest 同几项（不连 AI，不用用户真的词）
    public static void Test(string outFile)
    {
        var log = new StringBuilder();
        int ok = 0, total = 0;
        void Check(bool pass, string what) { total++; if (pass) ok++; log.AppendLine($"{(pass ? "OK" : "FAIL")} {what}"); }
        var terms = Parse("# 注释\n报关 = 通関\n交期＝納期\nTypefly\n山田様\nGPT-6 → GPT-6\n\ntypefly\n" + new string('长', 60));
        Check(terms.Count == 5, $"parse 5 -> {terms.Count}");
        Check(terms[0] == new MyTerm("报关", "通関"), "term = rendering");
        Check(terms.Contains(new MyTerm("交期", "納期")), "full-width =");
        Check(terms.Contains(new MyTerm("typefly", "")) && !terms.Contains(new MyTerm("Typefly", "")), "case-insensitive duplicate keeps last");
        Check(Clean("a\n\n b = c ") == "a\nb = c", "clean");
        Check(Parse(ExportText(terms)).SequenceEqual(terms), "export round trip");
        var list = Parse("报关 = 通関\n交期 = 納期\nTypefly\n山田様");
        var picked = Pick("明天交期能确定吗？type fly 那边", list);
        Check(picked[0].Term == "交期" && picked[1].Term == "Typefly", "used terms first");
        Check(TranslationBlock("你好", new()).Length == 0 && PolishBlock("你好", new()).Length == 0, "no terms -> prompt unchanged");
        var tb = TranslationBlock("报关要几天", list);
        Check(tb.Contains("<my_terms>") && tb.Contains("报关 = 通関"), "translation block");
        var pb = PolishBlock("报关要几天", list);
        Check(pb.Contains("报关") && !pb.Contains("通関"), "polish block has no renderings");
        // 提示词和 Swift 一字不差（Mac 自测打印的同一段）
        Check(tb.Contains("never translate or respell it") && pb.Contains("write it exactly as listed"), "same wording as Swift");
        var latin = Parse("Typefly\nChatGPT\niPhone");
        Check(FixLatin("我在用 type fly 和 chat gpt", latin).Text == "我在用 Typefly 和 ChatGPT", "type fly -> Typefly");
        Check(FixLatin("IPHONE 很好", latin).Text == "iPhone 很好", "case");
        Check(FixLatin("typeflyer is a word", latin).Changes == 0, "whole words only");
        Check(FixLatin("Typefly 已经对了", latin).Changes == 0, "already right");
        VoiceWords.TestWords = new[] { "报关", "期中", "山田" };
        var t1 = VoiceWords.Fix("这批货明天去包关", "hans");
        Check(t1.Text == "这批货明天去报关", $"homophone -> {t1.Text}");
        Check(VoiceWords.Fix("其中有三个人", "hans").Text == "其中有三个人", "common homophone kept");
        Check(VoiceWords.Fix("我们一起去吃饭吧", "hans").Changes == 0, "untouched");
        var vp = Translator.VoiceReplyPrompt("Japanese", "MANNER");
        Check(vp.Contains("in Japanese") && vp.Contains("MANNER") && vp.Contains("<said>") && vp.Contains("third person") && !vp.Contains("\\("),
              "voice reply prompt (same as Swift)");
        File.WriteAllText(outFile + ".voice-prompt.txt", vp);
        log.AppendLine($"{ok}/{total}");
        File.WriteAllText(outFile, log.ToString());
    }
#endif
}
