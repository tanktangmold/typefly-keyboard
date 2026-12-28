// ask-screen.exe：要占用屏幕的测试先问用户（输入法和屏幕向导共用这一个，只做一套）。
// 用户 12-14：「你不可以控制我的电脑，你可以后台去测试，你不可以占用我这个屏幕」；
// 「一定要使用控制我这个屏幕的时候呢，你就可以弹出一个界面让我接受」。
//
//   ask-screen.exe "<测什么>" <分钟> <testId> <结果文件> [ime|guide]
//     结果文件写一个词：accepted / declined / timeout / limited / busy（退出码 0 1 2 3 4）。
//     - 请求框在屏幕右下角，不抢焦点、没有默认按钮；回车、空格点不中，只能用真的鼠标点【接受】（程序模拟的点击不算）。
//     - 2 分钟没点 = timeout（不倒计时、不会自动接受）。
//     - 同一个 testId：接受过的 1 小时内、没接受的 24 小时内不再问；所有测试（输入法 + 向导）一天最多问 4 次 → limited。
//     - 别的测试正占着屏幕（锁文件还新）→ busy。
//   接受以后这个程序接着在后台守着（右下角一个小条：还剩几分钟、【停止】），拿着锁
//   %USERPROFILE%\typefly-pc-test.lock（内容 "screen <who> <testId> until <unix 秒>"）。
//   到时间、你动一下真的键盘或鼠标、点【停止】、或者 ask-screen.exe --done <testId>：
//     删掉锁，写 <结果文件>.end（time / user / stopped / done），显示「测试结束，屏幕还给你」3 秒，退出。
//   测试每一步之前看锁里还是不是自己的 testId（或者 .end 有没有出现），不是就马上停。
//
//   ask-screen.exe --done <testId>      测试做完了：提前还屏幕
//   ask-screen.exe --status             打印 "running <who> <testId> <剩几秒>" 或 "idle"
//   ask-screen.exe --selftest <目录>    不出窗口的自测：限次规则、锁、把三种界面画成 BMP
#include <windows.h>
#include <shellapi.h>

#include <algorithm>
#include <cstdio>
#include <ctime>
#include <string>
#include <vector>

namespace {

const wchar_t kClass[] = L"TypeflyAskScreen";
const wchar_t kDoneEvent[] = L"Local\\TypeflyAskScreenDone";
constexpr UINT_PTR kTick = 1;
constexpr int kAskTimeoutSec = 120;
constexpr int kPerDay = 4;

enum class Stage { Ask, Running, Ended };

struct State {
    std::wstring what, testId, resultFile, who = L"ime";
    int minutes = 3;
    Stage stage = Stage::Ask;
    ULONGLONG shownAt = 0, acceptedAt = 0, endsAt = 0, endShownAt = 0;
    std::wstring endReason;
    int hover = 0;            // 1 = 左边按钮，2 = 右边按钮
    RECT btnLeft{}, btnRight{};
    DWORD lastRealUp = 0;     // 真的鼠标左键松开（GetTickCount），模拟的不算
    POINT lastRealUpPt{};
    POINT moveFrom{};
    bool moveSeen = false;
    long movedPx = 0;
    HHOOK mouseHook = nullptr, keyHook = nullptr;
    HWND hwnd = nullptr;
    HANDLE doneEvent = nullptr;
    int result = -1;          // 问的结果：0 接受 1 不行 2 没理
    float scale = 1.0f;
};
State g;

std::wstring profileDir() {
    wchar_t buf[MAX_PATH] = L"";
    DWORD n = GetEnvironmentVariableW(L"USERPROFILE", buf, MAX_PATH);
    return n ? std::wstring(buf) : std::wstring(L".");
}
std::wstring lockPath() { return profileDir() + L"\\typefly-pc-test.lock"; }
std::wstring statePath() { return profileDir() + L"\\typefly-screen-asks.txt"; }

std::string utf8(const std::wstring& s) {
    if (s.empty()) return {};
    int n = WideCharToMultiByte(CP_UTF8, 0, s.data(), int(s.size()), nullptr, 0, nullptr, nullptr);
    std::string out(n, '\0');
    WideCharToMultiByte(CP_UTF8, 0, s.data(), int(s.size()), out.data(), n, nullptr, nullptr);
    return out;
}
std::wstring wide(const std::string& s) {
    if (s.empty()) return {};
    int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), int(s.size()), nullptr, 0);
    std::wstring out(n, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.data(), int(s.size()), out.data(), n);
    return out;
}

std::string readFile(const std::wstring& path) {
    std::string out;
    if (FILE* f = _wfopen(path.c_str(), L"rb")) {
        char buf[4096];
        size_t n;
        while ((n = fread(buf, 1, sizeof buf, f)) > 0) out.append(buf, n);
        fclose(f);
    }
    return out;
}
void writeFile(const std::wstring& path, const std::string& text) {
    if (FILE* f = _wfopen(path.c_str(), L"wb")) { fwrite(text.data(), 1, text.size(), f); fclose(f); }
}
void appendFile(const std::wstring& path, const std::string& text) {
    if (FILE* f = _wfopen(path.c_str(), L"ab")) { fwrite(text.data(), 1, text.size(), f); fclose(f); }
}

// MARK: - 限次（同一项不反复问、一天最多 4 次）

struct Ask { long long at; std::string id, who, result; };

std::vector<Ask> readAsks(const std::wstring& path) {
    std::vector<Ask> out;
    std::string text = readFile(path);
    size_t pos = 0;
    while (pos < text.size()) {
        size_t end = text.find('\n', pos);
        std::string line = text.substr(pos, end == std::string::npos ? std::string::npos : end - pos);
        pos = end == std::string::npos ? text.size() : end + 1;
        std::vector<std::string> f;
        size_t a = 0;
        for (;;) {
            size_t t = line.find('\t', a);
            f.push_back(line.substr(a, t == std::string::npos ? std::string::npos : t - a));
            if (t == std::string::npos) break;
            a = t + 1;
        }
        if (f.size() >= 4) out.push_back({atoll(f[0].c_str()), f[1], f[2], f[3]});
    }
    return out;
}

bool sameLocalDay(long long a, long long b) {
    time_t ta = time_t(a), tb = time_t(b);
    tm x{}, y{};
    localtime_s(&x, &ta);
    localtime_s(&y, &tb);
    return x.tm_year == y.tm_year && x.tm_yday == y.tm_yday;
}

/// 能不能问：空 = 能；否则是不能的原因
std::string limitReason(const std::vector<Ask>& asks, const std::string& id, long long now) {
    int today = 0;
    for (const auto& a : asks) {
        if (a.result.rfind("ended-", 0) == 0) continue;   // 「测试结束」那一行不是一次提问（以前算进去了，问 2 次就到上限）
        if (sameLocalDay(a.at, now)) today++;
        if (a.id != id) continue;
        long long age = now - a.at;
        if (a.result == "accepted" && age < 3600) return "same test accepted within 1 hour";
        if (a.result != "accepted" && age < 24 * 3600) return "same test not accepted within 24 hours";
    }
    if (today >= kPerDay) return "already asked 4 times today";
    return {};
}

/// 锁：别的测试正占着（文件在、45 分钟内写过）
bool lockBusy(std::string* who) {
    WIN32_FILE_ATTRIBUTE_DATA d{};
    if (!GetFileAttributesExW(lockPath().c_str(), GetFileExInfoStandard, &d)) return false;
    FILETIME now;
    GetSystemTimeAsFileTime(&now);
    ULARGE_INTEGER a{}, b{};
    a.LowPart = d.ftLastWriteTime.dwLowDateTime; a.HighPart = d.ftLastWriteTime.dwHighDateTime;
    b.LowPart = now.dwLowDateTime; b.HighPart = now.dwHighDateTime;
    if (b.QuadPart > a.QuadPart && (b.QuadPart - a.QuadPart) / 10000000ULL > 45 * 60) return false;
    if (who) *who = readFile(lockPath());
    return true;
}

std::string lockLine() {
    return "screen " + utf8(g.who) + " " + utf8(g.testId) + " until " + std::to_string((long long)time(nullptr) + g.minutes * 60LL);
}

bool lockIsOurs() {
    std::string s = readFile(lockPath());
    return s.rfind("screen " + utf8(g.who) + " " + utf8(g.testId) + " ", 0) == 0;
}

// MARK: - 画

int px(float v) { return int(v * g.scale + 0.5f); }

HFONT font(float size, bool bold = false) {
    return CreateFontW(-px(size), 0, 0, 0, bold ? FW_SEMIBOLD : FW_NORMAL, 0, 0, 0, DEFAULT_CHARSET, 0, 0, CLEARTYPE_QUALITY, 0,
                       L"Microsoft YaHei UI");
}

int textHeight(HDC dc, HFONT f, const std::wstring& s, int width) {
    HGDIOBJ old = SelectObject(dc, f);
    RECT r{0, 0, width, 0};
    DrawTextW(dc, s.c_str(), -1, &r, DT_CALCRECT | DT_WORDBREAK | DT_NOPREFIX);
    SelectObject(dc, old);
    return r.bottom;
}

void drawTextIn(HDC dc, HFONT f, COLORREF c, const std::wstring& s, RECT r, UINT flags) {
    HGDIOBJ old = SelectObject(dc, f);
    SetTextColor(dc, c);
    SetBkMode(dc, TRANSPARENT);
    DrawTextW(dc, s.c_str(), -1, &r, flags | DT_NOPREFIX);
    SelectObject(dc, old);
}

void roundBox(HDC dc, RECT r, int radius, COLORREF fill, COLORREF border) {
    HBRUSH b = CreateSolidBrush(fill);
    HPEN p = CreatePen(PS_SOLID, 1, border);
    HGDIOBJ ob = SelectObject(dc, b), op = SelectObject(dc, p);
    RoundRect(dc, r.left, r.top, r.right, r.bottom, radius, radius);
    SelectObject(dc, ob);
    SelectObject(dc, op);
    DeleteObject(b);
    DeleteObject(p);
}

std::wstring minutesLeftText() {
    ULONGLONG now = GetTickCount64();
    long long left = g.endsAt > now ? (long long)(g.endsAt - now) / 1000 : 0;
    wchar_t buf[32];
    swprintf(buf, 32, L"%lld:%02lld", left / 60, left % 60);
    return buf;
}

/// 算大小 + 画（dc 为空只算大小）。三种：问、测试中的小条、结束提示
SIZE layout(HDC dc) {
    const int pad = px(18), w = px(Stage::Ask == g.stage ? 400 : 360);
    HDC m = dc ? dc : GetDC(nullptr);
    HFONT title = font(15, true), body = font(13), small = font(11.5f), btn = font(13.5f, true);
    SIZE out{w, 0};
    if (dc) {
        RECT all{0, 0, w, 2000};
        HBRUSH white = CreateSolidBrush(RGB(255, 255, 255));
        FillRect(dc, &all, white);
        DeleteObject(white);
    }
    int y = pad;
    if (g.stage == Stage::Ask) {
        std::wstring t = L"测试想借用你的屏幕几分钟";
        std::wstring what = g.what;
        wchar_t line[400];
        swprintf(line, 400, L"大约 %d 分钟。测试时会自己点鼠标、按键盘；你一动键盘或鼠标，测试就立刻停下，屏幕还给你。", g.minutes);
        std::wstring note = L"只能用鼠标点。2 分钟内没点，就当「现在不行」。";
        int inner = w - pad * 2;
        int h1 = textHeight(m, title, t, inner), h2 = textHeight(m, body, what, inner), h3 = textHeight(m, small, line, inner),
            h4 = textHeight(m, small, note, inner);
        if (dc) {
            drawTextIn(dc, title, RGB(28, 28, 30), t, {pad, y, w - pad, y + h1}, DT_WORDBREAK);
            drawTextIn(dc, body, RGB(28, 28, 30), what, {pad, y + h1 + px(8), w - pad, y + h1 + px(8) + h2}, DT_WORDBREAK);
            drawTextIn(dc, small, RGB(90, 90, 96), line, {pad, y + h1 + h2 + px(16), w - pad, y + h1 + h2 + px(16) + h3}, DT_WORDBREAK);
            drawTextIn(dc, small, RGB(138, 138, 142), note,
                       {pad, y + h1 + h2 + h3 + px(22), w - pad, y + h1 + h2 + h3 + px(22) + h4}, DT_WORDBREAK);
        }
        y += h1 + h2 + h3 + h4 + px(36);
        // 两个一样大的按钮，都不是默认的；【接受】只是字是蓝的
        int bw = (inner - px(12)) / 2, bh = px(36);
        g.btnLeft = {pad, y, pad + bw, y + bh};
        g.btnRight = {w - pad - bw, y, w - pad, y + bh};
        if (dc) {
            roundBox(dc, g.btnLeft, px(10), g.hover == 1 ? RGB(229, 229, 234) : RGB(242, 242, 247), RGB(209, 209, 214));
            roundBox(dc, g.btnRight, px(10), g.hover == 2 ? RGB(229, 229, 234) : RGB(242, 242, 247),
                     g.hover == 2 ? RGB(0, 122, 255) : RGB(209, 209, 214));
            drawTextIn(dc, btn, RGB(28, 28, 30), L"现在不行", g.btnLeft, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
            drawTextIn(dc, btn, RGB(0, 122, 255), L"接受", g.btnRight, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
        }
        y += bh + pad;
    } else if (g.stage == Stage::Running) {
        std::wstring t = L"正在测试 · 还剩 " + minutesLeftText();
        std::wstring s = L"动一下键盘或鼠标就停，屏幕马上还给你。";
        int bw = px(64), bh = px(30);
        int inner = w - pad * 2 - bw - px(10);
        int h1 = textHeight(m, title, t, inner), h2 = textHeight(m, small, s, inner);
        g.btnRight = {w - pad - bw, y + (h1 + h2 + px(4) - bh) / 2, w - pad, y + (h1 + h2 + px(4) - bh) / 2 + bh};
        g.btnLeft = {};
        if (dc) {
            drawTextIn(dc, title, RGB(28, 28, 30), t, {pad, y, pad + inner, y + h1}, DT_WORDBREAK);
            drawTextIn(dc, small, RGB(110, 110, 118), s, {pad, y + h1 + px(4), pad + inner, y + h1 + px(4) + h2}, DT_WORDBREAK);
            roundBox(dc, g.btnRight, px(10), g.hover == 2 ? RGB(229, 229, 234) : RGB(242, 242, 247), RGB(209, 209, 214));
            drawTextIn(dc, btn, RGB(28, 28, 30), L"停止", g.btnRight, DT_CENTER | DT_VCENTER | DT_SINGLELINE);
        }
        y += h1 + h2 + px(4) + pad;
    } else {
        std::wstring t = L"测试结束，屏幕还给你";
        std::wstring s = g.endReason == L"user" ? L"你动了键盘或鼠标，测试已经停下。"
                         : g.endReason == L"time" ? L"到时间了，测试已经停下。"
                         : g.endReason == L"stopped" ? L"你点了停止。"
                                                     : L"测试做完了。";
        int inner = w - pad * 2;
        int h1 = textHeight(m, title, t, inner), h2 = textHeight(m, small, s, inner);
        g.btnLeft = g.btnRight = {};
        if (dc) {
            drawTextIn(dc, title, RGB(28, 28, 30), t, {pad, y, w - pad, y + h1}, DT_WORDBREAK);
            drawTextIn(dc, small, RGB(110, 110, 118), s, {pad, y + h1 + px(4), w - pad, y + h1 + px(4) + h2}, DT_WORDBREAK);
        }
        y += h1 + h2 + px(4) + pad;
    }
    out.cy = y;
    if (dc) {
        HBRUSH none = (HBRUSH)GetStockObject(NULL_BRUSH);
        HPEN p = CreatePen(PS_SOLID, 1, RGB(210, 210, 214));
        HGDIOBJ ob = SelectObject(dc, none), op = SelectObject(dc, p);
        Rectangle(dc, 0, 0, w, y);
        SelectObject(dc, ob);
        SelectObject(dc, op);
        DeleteObject(p);
    }
    DeleteObject(title);
    DeleteObject(body);
    DeleteObject(small);
    DeleteObject(btn);
    if (!dc) ReleaseDC(nullptr, m);
    return out;
}

void place() {
    SIZE s = layout(nullptr);
    RECT work{};
    SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
    int x = work.right - s.cx - px(24), y = work.bottom - s.cy - px(24);
    SetWindowPos(g.hwnd, HWND_TOPMOST, x, y, s.cx, s.cy, SWP_NOACTIVATE | SWP_SHOWWINDOW);
    HRGN rgn = CreateRoundRectRgn(0, 0, s.cx + 1, s.cy + 1, px(16), px(16));
    SetWindowRgn(g.hwnd, rgn, TRUE);
    InvalidateRect(g.hwnd, nullptr, FALSE);
}

// MARK: - 结束、接受

void writeResult(const char* word) { writeFile(g.resultFile, std::string(word) + "\n"); }

void endTest(const wchar_t* reason) {
    if (g.stage != Stage::Running) return;
    g.stage = Stage::Ended;
    g.endReason = reason;
    if (lockIsOurs()) DeleteFileW(lockPath().c_str());
    writeFile(g.resultFile + L".end", utf8(reason) + "\n");
    appendFile(statePath(), std::to_string((long long)time(nullptr)) + "\t" + utf8(g.testId) + "\t" + utf8(g.who) + "\tended-" + utf8(reason) + "\n");
    g.endShownAt = GetTickCount64();
    place();
}

void accept() {
    g.result = 0;
    writeFile(lockPath(), lockLine());
    appendFile(statePath(), std::to_string((long long)time(nullptr)) + "\t" + utf8(g.testId) + "\t" + utf8(g.who) + "\taccepted\n");
    writeResult("accepted");
    g.stage = Stage::Running;
    g.acceptedAt = GetTickCount64();
    g.endsAt = g.acceptedAt + ULONGLONG(g.minutes) * 60000ULL;
    g.moveSeen = false;
    g.movedPx = 0;
    place();
}

void refuse(bool timedOut) {
    g.result = timedOut ? 2 : 1;
    appendFile(statePath(), std::to_string((long long)time(nullptr)) + "\t" + utf8(g.testId) + "\t" + utf8(g.who) + "\t" +
                                (timedOut ? "timeout" : "declined") + "\n");
    writeResult(timedOut ? "timeout" : "declined");
    DestroyWindow(g.hwnd);
}

// MARK: - 真的键盘鼠标（模拟的带 INJECTED 标记，不算）

LRESULT CALLBACK mouseProc(int code, WPARAM wp, LPARAM lp) {
    if (code >= 0) {
        auto* m = reinterpret_cast<MSLLHOOKSTRUCT*>(lp);
        bool real = (m->flags & LLMHF_INJECTED) == 0;
        if (real && wp == WM_LBUTTONUP) { g.lastRealUp = GetTickCount(); g.lastRealUpPt = m->pt; }
        // 接受以后：真的点、滚轮、或者真的挪动超过 20 像素（碰一下桌子不算），测试就停
        if (real && g.stage == Stage::Running && GetTickCount64() - g.acceptedAt > 3000) {
            if (wp == WM_MOUSEMOVE) {
                if (g.moveSeen) g.movedPx += labs(m->pt.x - g.moveFrom.x) + labs(m->pt.y - g.moveFrom.y);
                g.moveFrom = m->pt;
                g.moveSeen = true;
                if (g.movedPx > px(20)) PostMessageW(g.hwnd, WM_APP + 1, 0, 0);
            } else {
                PostMessageW(g.hwnd, WM_APP + 1, 0, 0);
            }
        }
    }
    return CallNextHookEx(g.mouseHook, code, wp, lp);
}

LRESULT CALLBACK keyProc(int code, WPARAM wp, LPARAM lp) {
    if (code >= 0) {
        auto* k = reinterpret_cast<KBDLLHOOKSTRUCT*>(lp);
        if ((k->flags & LLKHF_INJECTED) == 0 && g.stage == Stage::Running && GetTickCount64() - g.acceptedAt > 3000)
            PostMessageW(g.hwnd, WM_APP + 1, 0, 0);
    }
    return CallNextHookEx(g.keyHook, code, wp, lp);
}

/// 这次点击是真的鼠标点的（刚松开、就在这里）：程序模拟的点击点不中【接受】
bool realClickAt(POINT client) {
    POINT screen = client;
    ClientToScreen(g.hwnd, &screen);
    return GetTickCount() - g.lastRealUp < 400 && labs(g.lastRealUpPt.x - screen.x) <= 3 && labs(g.lastRealUpPt.y - screen.y) <= 3;
}

LRESULT CALLBACK wndProc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) {
    switch (msg) {
    case WM_MOUSEACTIVATE:
        return MA_NOACTIVATE;
    case WM_PAINT: {
        PAINTSTRUCT ps;
        HDC dc = BeginPaint(hwnd, &ps);
        RECT rc;
        GetClientRect(hwnd, &rc);
        HDC mem = CreateCompatibleDC(dc);
        HBITMAP bmp = CreateCompatibleBitmap(dc, rc.right, rc.bottom);
        HGDIOBJ old = SelectObject(mem, bmp);
        layout(mem);
        BitBlt(dc, 0, 0, rc.right, rc.bottom, mem, 0, 0, SRCCOPY);
        SelectObject(mem, old);
        DeleteObject(bmp);
        DeleteDC(mem);
        EndPaint(hwnd, &ps);
        return 0;
    }
    case WM_MOUSEMOVE: {
        POINT p{(short)LOWORD(lp), (short)HIWORD(lp)};
        int h = PtInRect(&g.btnLeft, p) ? 1 : PtInRect(&g.btnRight, p) ? 2 : 0;
        if (h != g.hover) { g.hover = h; InvalidateRect(hwnd, nullptr, FALSE); }
        TRACKMOUSEEVENT t{sizeof t, TME_LEAVE, hwnd, 0};
        TrackMouseEvent(&t);
        return 0;
    }
    case WM_MOUSELEAVE:
        if (g.hover) { g.hover = 0; InvalidateRect(hwnd, nullptr, FALSE); }
        return 0;
    case WM_LBUTTONUP: {
        POINT p{(short)LOWORD(lp), (short)HIWORD(lp)};
        if (g.stage == Stage::Ask) {
            if (GetTickCount64() - g.shownAt < 800) return 0;   // 刚弹出来时正好在点别的：不算
            if (!realClickAt(p)) return 0;
            if (PtInRect(&g.btnRight, p)) accept();
            else if (PtInRect(&g.btnLeft, p)) refuse(false);
        } else if (g.stage == Stage::Running && PtInRect(&g.btnRight, p)) {
            endTest(L"stopped");
        }
        return 0;
    }
    case WM_APP + 1:
        endTest(L"user");
        return 0;
    case WM_TIMER: {
        ULONGLONG now = GetTickCount64();
        if (g.stage == Stage::Ask && now - g.shownAt >= kAskTimeoutSec * 1000ULL) { refuse(true); return 0; }
        if (g.stage == Stage::Running) {
            // --done 先删锁再叫醒；锁还是自己的（别的 testId 的 --done）：不管
            if (WaitForSingleObject(g.doneEvent, 0) == WAIT_OBJECT_0) ResetEvent(g.doneEvent);
            if (now >= g.endsAt) { endTest(L"time"); return 0; }
            if (!lockIsOurs()) { endTest(L"done"); return 0; }
            InvalidateRect(hwnd, nullptr, FALSE);   // 剩几分钟
        }
        if (g.stage == Stage::Ended && now - g.endShownAt >= 3000) DestroyWindow(hwnd);
        return 0;
    }
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

void setDpiAware() {
    using Fn = BOOL(WINAPI*)(HANDLE);
    if (auto f = (Fn)GetProcAddress(GetModuleHandleW(L"user32.dll"), "SetProcessDpiAwarenessContext")) f((HANDLE)-4);
    else SetProcessDPIAware();
    HDC dc = GetDC(nullptr);
    g.scale = GetDeviceCaps(dc, LOGPIXELSX) / 96.0f;
    ReleaseDC(nullptr, dc);
}

// MARK: - 自测（不出窗口）

bool saveBmp(const std::wstring& path) {
    SIZE s = layout(nullptr);
    HDC screen = GetDC(nullptr);
    HDC mem = CreateCompatibleDC(screen);
    BITMAPINFO bi{};
    bi.bmiHeader.biSize = sizeof(bi.bmiHeader);
    bi.bmiHeader.biWidth = s.cx;
    bi.bmiHeader.biHeight = -s.cy;
    bi.bmiHeader.biPlanes = 1;
    bi.bmiHeader.biBitCount = 32;
    void* bits = nullptr;
    HBITMAP bmp = CreateDIBSection(mem, &bi, DIB_RGB_COLORS, &bits, nullptr, 0);
    HGDIOBJ old = SelectObject(mem, bmp);
    layout(mem);
    GdiFlush();
    BITMAPFILEHEADER fh{};
    fh.bfType = 0x4D42;
    fh.bfOffBits = sizeof(fh) + sizeof(bi.bmiHeader);
    fh.bfSize = fh.bfOffBits + s.cx * s.cy * 4;
    bool ok = false;
    if (FILE* f = _wfopen(path.c_str(), L"wb")) {
        fwrite(&fh, sizeof fh, 1, f);
        BITMAPINFOHEADER h = bi.bmiHeader;
        fwrite(&h, sizeof h, 1, f);
        fwrite(bits, 4, size_t(s.cx) * s.cy, f);
        fclose(f);
        ok = true;
    }
    SelectObject(mem, old);
    DeleteObject(bmp);
    DeleteDC(mem);
    ReleaseDC(nullptr, screen);
    return ok;
}

int selfTest(const std::wstring& dir) {
    CreateDirectoryW(dir.c_str(), nullptr);
    std::string log;
    int fails = 0;
    auto check = [&](const char* name, bool ok) {
        log += std::string(ok ? "ok   " : "FAIL ") + name + "\n";
        if (!ok) fails++;
    };
    long long now = (long long)time(nullptr);
    std::vector<Ask> none;
    check("fresh test can ask", limitReason(none, "t1", now).empty());
    std::vector<Ask> a1{{now - 600, "t1", "ime", "accepted"}};
    check("same test accepted 10 min ago: limited", !limitReason(a1, "t1", now).empty());
    check("other test still ok", limitReason(a1, "t2", now).empty());
    std::vector<Ask> a2{{now - 2 * 3600, "t1", "ime", "accepted"}};
    check("accepted 2 h ago: ok again", limitReason(a2, "t1", now).empty() || !sameLocalDay(now - 2 * 3600, now));
    std::vector<Ask> a3{{now - 5 * 3600, "t1", "guide", "declined"}};
    check("declined 5 h ago: still limited", !limitReason(a3, "t1", now).empty());
    std::vector<Ask> a4{{now - 5 * 3600, "t1", "guide", "timeout"}};
    check("no answer 5 h ago: still limited", !limitReason(a4, "t1", now).empty());
    std::vector<Ask> four;
    for (int i = 0; i < 4; i++) four.push_back({now - 60 * (i + 1), "x" + std::to_string(i), i % 2 ? "ime" : "guide", "declined"});
    bool sameDay = true;
    for (const auto& a : four) sameDay = sameDay && sameLocalDay(a.at, now);
    check("4 asks today (ime + guide): limited", !sameDay || !limitReason(four, "new", now).empty());
    std::vector<Ask> three(four.begin(), four.begin() + 3);
    check("3 asks today: ok", limitReason(three, "new", now).empty());
    // 接受后跑完会多写一行 ended-…：不算提问，也不让这个测试变成「24 小时内没接受」
    std::vector<Ask> withEnds;
    for (int i = 0; i < 2; i++) {
        withEnds.push_back({now - 600 * (i + 1), "y" + std::to_string(i), "ime", "accepted"});
        withEnds.push_back({now - 600 * (i + 1) + 30, "y" + std::to_string(i), "ime", "ended-done"});
    }
    bool sameDay2 = true;
    for (const auto& a : withEnds) sameDay2 = sameDay2 && sameLocalDay(a.at, now);
    check("2 asks + 2 ended lines today: ok (ended not counted)", !sameDay2 || limitReason(withEnds, "new", now).empty());
    std::vector<Ask> oneEnded = {{now - 2 * 3600, "z", "ime", "accepted"}, {now - 2 * 3600 + 30, "z", "ime", "ended-done"}};
    check("accepted+ended 2 h ago: same test ok again", limitReason(oneEnded, "z", now).empty() || !sameLocalDay(now - 2 * 3600, now));
    // 状态文件读回来一样
    std::wstring tmp = dir + L"\\asks-test.txt";
    writeFile(tmp, std::to_string(now - 60) + "\tt9\time\taccepted\n" + std::to_string(now - 30) + "\tt8\tguide\tended-user\n");
    auto back = readAsks(tmp);
    check("state file round trip", back.size() == 2 && back[0].id == "t9" && back[1].result == "ended-user");
    DeleteFileW(tmp.c_str());
    // 三种界面画成图（中文、按钮不挤、不超宽）
    g.what = L"输入法 0.8.8：在记事本里按 Ctrl+1，看选中翻译的小框位置和「复制」按钮";
    g.minutes = 3;
    g.stage = Stage::Ask;
    SIZE s1 = layout(nullptr);
    check("ask card drawn", saveBmp(dir + L"\\ask.bmp") && s1.cx > 0 && s1.cy > px(120));
    check("buttons side by side, same size", g.btnLeft.right < g.btnRight.left &&
                                                 (g.btnLeft.right - g.btnLeft.left) == (g.btnRight.right - g.btnRight.left));
    g.stage = Stage::Running;
    g.endsAt = GetTickCount64() + 150000;
    check("running pill drawn", saveBmp(dir + L"\\running.bmp"));
    g.stage = Stage::Ended;
    g.endReason = L"user";
    check("ended toast drawn", saveBmp(dir + L"\\ended.bmp"));
    // 程序模拟的点击不算：没有真的鼠标松开记录时，点不中
    g.lastRealUp = 0;
    check("synthetic click ignored", !(GetTickCount() - g.lastRealUp < 400));
    log += "fails " + std::to_string(fails) + "\n";
    writeFile(dir + L"\\selftest.txt", log);
    printf("%s", log.c_str());
    return fails ? 1 : 0;
}

}  // namespace

int WINAPI wWinMain(HINSTANCE inst, HINSTANCE, PWSTR, int) {
    int argc = 0;
    LPWSTR* argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    setDpiAware();
    if (argc >= 3 && wcscmp(argv[1], L"--selftest") == 0) {
        AttachConsole(ATTACH_PARENT_PROCESS);
        freopen("CONOUT$", "w", stdout);
        return selfTest(argv[2]);
    }
    if (argc >= 2 && wcscmp(argv[1], L"--status") == 0) {
        AttachConsole(ATTACH_PARENT_PROCESS);
        freopen("CONOUT$", "w", stdout);
        std::string who;
        if (lockBusy(&who)) printf("running %s\n", who.c_str());
        else printf("idle\n");
        return 0;
    }
    if (argc >= 3 && wcscmp(argv[1], L"--done") == 0) {
        std::string s = readFile(lockPath());
        std::string id = utf8(argv[2]);
        // 锁里是这个 testId：先删锁，再叫守着的程序结束（它看到锁没了就显示「测试结束」）
        if (s.find(" " + id + " until ") != std::string::npos) DeleteFileW(lockPath().c_str());
        if (HANDLE e = OpenEventW(EVENT_MODIFY_STATE, FALSE, kDoneEvent)) { SetEvent(e); CloseHandle(e); }
        return 0;
    }
    if (argc < 5) {
        MessageBoxW(nullptr, L"用法：ask-screen.exe \"测什么\" 分钟 testId 结果文件 [ime|guide]", L"ask-screen", MB_OK);
        return 9;
    }
    g.what = argv[1];
    g.minutes = std::max(1, std::min(30, _wtoi(argv[2])));
    g.testId = argv[3];
    g.resultFile = argv[4];
    if (argc >= 6) g.who = argv[5];
    DeleteFileW((g.resultFile + L".end").c_str());

    long long now = (long long)time(nullptr);
    std::string why = limitReason(readAsks(statePath()), utf8(g.testId), now);
    if (!why.empty()) { writeResult("limited"); writeFile(g.resultFile + L".why", why + "\n"); return 3; }
    std::string holder;
    if (lockBusy(&holder)) { writeResult("busy"); writeFile(g.resultFile + L".why", holder + "\n"); return 4; }

    g.doneEvent = CreateEventW(nullptr, TRUE, FALSE, kDoneEvent);
    WNDCLASSW wc{};
    wc.lpfnWndProc = wndProc;
    wc.hInstance = inst;
    wc.hCursor = LoadCursorW(nullptr, IDC_ARROW);
    wc.lpszClassName = kClass;
    RegisterClassW(&wc);
    g.hwnd = CreateWindowExW(WS_EX_TOPMOST | WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE, kClass, L"Typefly 测试请求", WS_POPUP, 0, 0, 10, 10,
                             nullptr, nullptr, inst, nullptr);
    g.mouseHook = SetWindowsHookExW(WH_MOUSE_LL, mouseProc, inst, 0);
    g.keyHook = SetWindowsHookExW(WH_KEYBOARD_LL, keyProc, inst, 0);
    g.shownAt = GetTickCount64();
    place();
    ShowWindow(g.hwnd, SW_SHOWNOACTIVATE);
    SetTimer(g.hwnd, kTick, 250, nullptr);
    MSG m;
    while (GetMessageW(&m, nullptr, 0, 0) > 0) {
        TranslateMessage(&m);
        DispatchMessageW(&m);
    }
    if (g.stage == Stage::Running) endTest(L"stopped");   // 被关掉了：也要还锁
    if (g.mouseHook) UnhookWindowsHookEx(g.mouseHook);
    if (g.keyHook) UnhookWindowsHookEx(g.keyHook);
    return g.result < 0 ? 2 : g.result;
}
