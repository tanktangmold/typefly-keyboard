// 和 Swift 版跑同一份输入（tests/inputs.txt），输出同样的格式
#include "../engine/PinyinEngine.h"
#include <cstdio>
#include <fstream>
#include <string>
using namespace typefly;
int main(int argc, char** argv) {
    if (argc < 4) { std::fprintf(stderr, "usage: engine_test dict bigram inputs\n"); return 2; }
    PinyinEngine e;
    if (!e.load(argv[1], argv[2])) { std::fprintf(stderr, "load failed\n"); return 1; }
    std::ifstream in(argv[3]);
    std::string line, previous;
    std::vector<std::string> followers;
    Suggestion last;
    while (std::getline(in, line)) {
        if (line.empty() || line[0] == '#') continue;
        if (line[0] == '>') {
            size_t i = std::stoul(line.substr(1));
            if (i < last.candidates.size()) { e.learn(last.candidates[i]); std::printf("learn %s\n", last.candidates[i].word.c_str()); }
            continue;
        }
        if (line[0] == '@') { previous = line.substr(2); continue; }
        if (line[0] == '+') {   // + 词1,词2：打完上一个词后自己常接着打的词
            followers.clear();
            std::string rest = line.substr(2);
            for (size_t p = 0; p <= rest.size();) {
                size_t c = rest.find(',', p);
                if (c == std::string::npos) c = rest.size();
                if (c > p) followers.push_back(rest.substr(p, c - p));
                p = c + 1;
            }
            continue;
        }
        Suggestion s = e.suggest(line, 80, previous, followers);
        previous.clear();
        followers.clear();
        last = s;
        std::printf("== %s | %s\n", line.c_str(), s.display.c_str());
        for (size_t i = 0; i < s.candidates.size() && i < 12; i++) {
            const auto& c = s.candidates[i];
            std::printf("  %s c=%d k=%llu n=%d%s%s\n", c.word.c_str(), c.consumed, (unsigned long long)c.key, c.count,
                        c.consumesAll ? " all" : "", c.isCorrection ? " fix" : "");
        }
    }
}
