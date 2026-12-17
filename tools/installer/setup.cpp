// BG3 Access installer: one exe for the testers. It holds no mod files: it downloads the
// newest release from GitHub (<repo>/releases, asset BG3Access-<version>.zip), and updates
// itself to the installer published with that release when it is older. Running it again
// updates the mod (it compares the installed version), removes it, or collects the logs.
//
// The release zip (tools/package-release.ps1) holds:
//   bin\         BG3ScriptExtender.dll (our Script Extender build with native speech),
//                prism.dll (speech through the screen reader), DWrite.dll (the Script
//                Extender loader, 2026-03 or newer: older ones ignore DebugLoadSE)
//   appdata\     files for %LOCALAPPDATA%\Larian Studios\Baldur's Gate 3:
//                Mods\BG3Access.pak and Script Extender\A11y\ (loose Lua and sounds; the
//                bootstrap prefers them over the pak, so a stale set must never stay)
//   meta.lsx     the module's identity for modsettings.lsx
//   proven.txt   "<exe> <PE timestamp hex> <size>" of the game builds the release was tested on
//   setup.txt    version=, sha256=, size= of the BG3Access-Setup.exe published with it
//   licenses\
//
// Steps: finds the game (Steam libraries, GOG, the installer's folder, or a folder by hand);
// waits while it runs; downloads and unpacks the release (tar.exe); updates itself first when
// the release names a newer installer (setup.txt, see the self-update section); warns when the
// game is not a proven build; needs the player profile the game makes at its first start
// (modsettings.lsx); removes what the old installer (releases 0.1-0.6) left (the GustavX
// graft, the speech companion); copies the files, backing up any foreign file in bin as
// <name>.before-bg3access; sets DebugLoadSE and DisableUpdates in
// bin\ScriptExtenderUpdaterConfig.json and DeveloperMode and LogRuntime in
// ScriptExtenderSettings.json (the Script Extender's runtime log, which a bug report needs);
// keeps Windows crash dumps of bg3.exe and bg3_dx11.exe (Windows Error Reporting LocalDumps,
// unless the player has set them up already); switches the mod on in modsettings.lsx; asks to
// accept Larian's mod policy in PlayerProfiles\Public\config.lsf (the game loads no mod
// without it) and switches off the game's edge panning there (a mouse pointer left at a screen
// edge slid the camera off the character); moves the game actions whose keys the mod takes onto Ctrl+key in
// inputconfig_p1.json (from the game's own defaults in Data\Engine.pak when the player has no
// such file); offers --skip-launcher in Steam's launch options, or for a copy outside Steam a
// desktop shortcut that starts the game without the launcher. All of it is written to Script
// Extender\A11y\install.txt so removal puts back exactly what changed.
//
// Only standard Windows dialogs (message boxes and task dialogs with named buttons), which
// screen readers read at once.
//
// Command line (tests): /auto answers every question with its default and shows no window;
// /uninstall removes; /game:<folder> uses that game folder; /appdata:<folder> replaces
// %LOCALAPPDATA%\Larian Studios\Baldur's Gate 3; /source:<zip or folder> installs a local
// release instead of GitHub; /repo:<owner/name> reads releases of another repository;
// /steam:<Steam folder> uses that folder's userdata and never closes or starts Steam;
// /desktop:<folder> puts the shortcut of a copy outside Steam there instead of the desktop;
// /check only finds, downloads and unpacks the newest release; /find only logs the game
// folders found; /collect puts the logs and crash dumps into one zip in Downloads (also
// offered when the mod is installed), /collectto:<folder> into that folder; /wer:<key> keeps
// the Windows crash-dump keys under HKCU\<key> instead of HKLM; /noselfupdate never updates
// the installer itself; /setupsource:<exe> takes that exe as the newer installer (tests; it
// must match the release's setup.txt); /updated:<version>, /from:<url> are what a
// self-updated installer is started with.
// Log: %TEMP%\BG3Access-setup.log (and Script Extender\A11y\setup.log).
#include <windows.h>
#include <commctrl.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <tlhelp32.h>
#include <shellapi.h>
#include <winhttp.h>
#include <bcrypt.h>
#include <exdisp.h>
#include <shlguid.h>
#include <shldisp.h>
#include <string>
#include <vector>
#include <utility>
#include <algorithm>
#include <cstring>
#include <cstdint>

#pragma comment(linker, "\"/manifestdependency:type='win32' name='Microsoft.Windows.Common-Controls' " \
                        "version='6.0.0.0' processorArchitecture='*' publicKeyToken='6595b64144ccf1df' language='*'\"")
#pragma comment(lib, "oleaut32.lib")
#pragma comment(lib, "uuid.lib")

static const wchar_t kSetupVersion[] = L"1.7";
#ifdef BG3ACCESS_REPO
static const wchar_t kDefaultRepo[] = BG3ACCESS_REPO;
#else
static const wchar_t kDefaultRepo[] = L"blindadventurer/BG3Access";
#endif
static const wchar_t kMod[] = L"BG3Access";
static const char kSteamApp[] = "1086940";
static const char kSkipLauncher[] = "--skip-launcher";
static const wchar_t kBackupSuffix[] = L".before-bg3access";

static bool g_ru = true, g_auto = false, g_uninstall = false;
static volatile bool g_cancel = false;  // Cancel pressed in a busy dialog: downloads stop at the next read
static std::wstring g_gameArg, g_appDataArg, g_source, g_steamArg, g_desktopArg, g_werArg, g_collectArg, g_repo = kDefaultRepo;
static bool g_collect = false, g_noSelfUpdate = false, g_handedOver = false;
static std::wstring g_updatedFrom, g_setupSourceArg, g_fromArg;
static std::wstring g_modset, g_downloadsArg;  // /modset:on|off (the Trials shortcuts), /downloads:<folder> (tests)
static bool g_trials = false;                  // /trials: straight to the Trials of Tav set (tests)
// /archivers:<list> (tests): the archive programs the Trials scan may use, of 7zip, winrar and
// tar (tar for 7z and rar; it always unpacks zip). "/archivers:" alone plays a Windows 10 with
// neither 7-Zip nor WinRAR, whose tar.exe reads no 7z.
static std::wstring g_archiversArg = L"*";
static std::vector<std::wstring> g_log;

static void Log(const std::wstring& s) { g_log.push_back(s); }
static std::wstring T(const wchar_t* ru, const wchar_t* en) { return g_ru ? ru : en; }
static std::wstring Caption() { return T(L"Установка BG3 Access", L"BG3 Access setup"); }

static int Ask(const std::wstring& text, UINT type, int autoAnswer) {
    Log(L"ask: " + text);
    int r = autoAnswer;
    if (!g_auto) r = MessageBoxW(nullptr, text.c_str(), Caption().c_str(), type | MB_SETFOREGROUND | MB_TOPMOST);
    Log(L"answer: " + std::to_wstring(r) + (g_auto ? L" (auto)" : L""));
    return r;
}

static void Tell(const std::wstring& text, UINT icon = MB_ICONINFORMATION) {
    Log(L"tell: " + text);
    if (!g_auto) MessageBoxW(nullptr, text.c_str(), Caption().c_str(), MB_OK | icon | MB_SETFOREGROUND | MB_TOPMOST);
}

static HRESULT CALLBACK ForegroundCb(HWND h, UINT msg, WPARAM, LPARAM, LONG_PTR) {
    if (msg == TDN_CREATED) SetForegroundWindow(h);
    return S_OK;
}

// A task dialog with named command buttons ("Обновить до 0.8.0", "Удалить мод") and
// Cancel. Returns the chosen id, or IDCANCEL.
struct Choice { int id; std::wstring text; };
static int Choose(const std::wstring& title, const std::wstring& text, const std::vector<Choice>& choices, int autoAnswer) {
    std::wstring s = L"choose: " + title + L" | " + text + L" |";
    for (const Choice& c : choices) s += L" [" + std::to_wstring(c.id) + L"] " + c.text;
    Log(s);
    if (g_auto) { Log(L"answer: " + std::to_wstring(autoAnswer) + L" (auto)"); return autoAnswer; }
    std::vector<TASKDIALOG_BUTTON> buttons;
    for (const Choice& c : choices) buttons.push_back({c.id, c.text.c_str()});
    std::wstring caption = Caption();
    TASKDIALOGCONFIG cfg = {sizeof cfg};
    cfg.dwFlags = TDF_USE_COMMAND_LINKS | TDF_ALLOW_DIALOG_CANCELLATION;
    cfg.pszWindowTitle = caption.c_str();
    cfg.pszMainInstruction = title.c_str();
    cfg.pszContent = text.empty() ? nullptr : text.c_str();
    cfg.cButtons = (UINT)buttons.size();
    cfg.pButtons = buttons.data();
    cfg.nDefaultButton = choices.empty() ? IDCANCEL : choices[0].id;
    cfg.dwCommonButtons = TDCBF_CANCEL_BUTTON;
    cfg.pfCallback = ForegroundCb;
    int r = IDCANCEL;
    if (FAILED(TaskDialogIndirect(&cfg, &r, nullptr, nullptr))) r = IDCANCEL;
    Log(L"answer: " + std::to_wstring(r));
    return r;
}

// Runs work on a thread while a task dialog with a moving progress bar says what is going
// on (a download takes some seconds of silence otherwise).
struct BusyWork {
    bool (*fn)(void*) = nullptr;
    void* arg = nullptr;
    bool ok = false, done = false, cancelled = false;
};
static DWORD WINAPI BusyThread(LPVOID p) {
    auto* w = (BusyWork*)p;
    w->ok = w->fn(w->arg);
    return 0;
}
struct BusyCtx { BusyWork* work; HANDLE thread; };
static HRESULT CALLBACK BusyCb(HWND h, UINT msg, WPARAM wp, LPARAM, LONG_PTR ref) {
    auto* c = (BusyCtx*)ref;
    if (msg == TDN_CREATED) {
        SetForegroundWindow(h);
        SendMessageW(h, TDM_SET_PROGRESS_BAR_MARQUEE, TRUE, 0);
    } else if (msg == TDN_TIMER) {
        if (WaitForSingleObject(c->thread, 0) == WAIT_OBJECT_0) {
            c->work->done = true;
            SendMessageW(h, TDM_CLICK_BUTTON, IDCANCEL, 0);
        }
    } else if (msg == TDN_BUTTON_CLICKED && (int)wp == IDCANCEL && !c->work->done) {
        c->work->cancelled = true;
        g_cancel = true;  // the download stops at its next read instead of running on unseen
    }
    return S_OK;
}
static bool RunBusy(const std::wstring& text, bool (*fn)(void*), void* arg) {
    BusyWork w;
    w.fn = fn;
    w.arg = arg;
    g_cancel = false;
    if (g_auto) return fn(arg);
    HANDLE th = CreateThread(nullptr, 0, BusyThread, &w, 0, nullptr);
    if (!th) return fn(arg);
    BusyCtx ctx{&w, th};
    std::wstring caption = Caption();
    TASKDIALOGCONFIG cfg = {sizeof cfg};
    cfg.dwFlags = TDF_SHOW_MARQUEE_PROGRESS_BAR | TDF_CALLBACK_TIMER | TDF_ALLOW_DIALOG_CANCELLATION;
    cfg.pszWindowTitle = caption.c_str();
    cfg.pszMainInstruction = text.c_str();
    cfg.dwCommonButtons = TDCBF_CANCEL_BUTTON;
    cfg.pfCallback = BusyCb;
    cfg.lpCallbackData = (LONG_PTR)&ctx;
    TaskDialogIndirect(&cfg, nullptr, nullptr, nullptr);
    // A cancelled download ends at its next read (g_cancel), or at the receive timeout when the
    // connection has stalled: never silently for as long as the whole download would take.
    WaitForSingleObject(th, INFINITE);
    CloseHandle(th);
    if (w.cancelled) { Log(L"busy: cancelled by the player"); return false; }
    return w.ok;
}

// ---------------------------------------------------------------- files

static bool FileExists(const std::wstring& p) {
    DWORD a = GetFileAttributesW(p.c_str());
    return a != INVALID_FILE_ATTRIBUTES && !(a & FILE_ATTRIBUTE_DIRECTORY);
}

static bool DirExists(const std::wstring& p) {
    DWORD a = GetFileAttributesW(p.c_str());
    return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY);
}

static std::wstring Parent(const std::wstring& p) {
    size_t i = p.find_last_of(L"\\/");
    return i == std::wstring::npos ? L"" : p.substr(0, i);
}

static std::wstring FileName(const std::wstring& p) {
    size_t i = p.find_last_of(L"\\/");
    return i == std::wstring::npos ? p : p.substr(i + 1);
}

static std::wstring Lower(std::wstring s) {
    if (!s.empty()) CharLowerBuffW(&s[0], (DWORD)s.size());
    return s;
}

static std::wstring ErrText(DWORD e) {
    wchar_t* buf = nullptr;
    FormatMessageW(FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM | FORMAT_MESSAGE_IGNORE_INSERTS,
                   nullptr, e, 0, (LPWSTR)&buf, 0, nullptr);
    std::wstring s = buf ? buf : L"";
    if (buf) LocalFree(buf);
    while (!s.empty() && (s.back() == L'\n' || s.back() == L'\r' || s.back() == L' ')) s.pop_back();
    return s + L" (" + std::to_wstring(e) + L")";
}

static bool ReadAll(const std::wstring& p, std::string& out) {
    HANDLE h = CreateFileW(p.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, nullptr, OPEN_EXISTING, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER size;
    bool ok = GetFileSizeEx(h, &size) && size.QuadPart < 0x40000000;
    if (ok) {
        out.resize((size_t)size.QuadPart);
        DWORD got = 0;
        ok = out.empty() || (ReadFile(h, &out[0], (DWORD)out.size(), &got, nullptr) && got == out.size());
    }
    CloseHandle(h);
    return ok;
}

// Writes through a temporary file next to the target, then replaces the target.
static bool WriteAll(const std::wstring& p, const void* data, size_t n, std::wstring& err) {
    std::wstring tmp = p + L".setup-tmp";
    HANDLE h = CreateFileW(tmp.c_str(), GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (h == INVALID_HANDLE_VALUE) { err = ErrText(GetLastError()); return false; }
    DWORD put = 0;
    bool ok = n == 0 || (WriteFile(h, data, (DWORD)n, &put, nullptr) && put == n);
    DWORD e = GetLastError();
    CloseHandle(h);
    if (ok) {
        SetFileAttributesW(p.c_str(), FILE_ATTRIBUTE_NORMAL);  // a read-only target cannot be replaced
        ok = MoveFileExW(tmp.c_str(), p.c_str(), MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH) != 0;
        e = GetLastError();
    }
    if (!ok) { DeleteFileW(tmp.c_str()); err = ErrText(e); }
    return ok;
}

static bool WriteText(const std::wstring& p, const std::string& s, std::wstring& err) { return WriteAll(p, s.data(), s.size(), err); }

static void MakeDirs(const std::wstring& dir) { SHCreateDirectoryExW(nullptr, dir.c_str(), nullptr); }

// Copies a file to a backup name unless that backup already exists (the first backup is
// the original and must not be overwritten by a later run).
static bool Backup(const std::wstring& p, const std::wstring& backup) {
    if (FileExists(backup)) { Log(L"backup kept: " + backup); return true; }
    bool ok = CopyFileW(p.c_str(), backup.c_str(), TRUE) != 0;
    Log((ok ? L"backup made: " : L"backup FAILED: ") + backup);
    return ok;
}

// A folder path this installer may list or delete: absolute ("X:\...") and not a drive
// root. An empty path would mean the current drive's root.
static bool SafeDir(const std::wstring& dir) {
    bool ok = dir.size() > 3 && dir[1] == L':' && (dir[2] == L'\\' || dir[2] == L'/');
    if (!ok) Log(L"refused unsafe folder path \"" + dir + L"\"");
    return ok;
}

static void DeleteTree(const std::wstring& dir) {
    if (!SafeDir(dir)) return;
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW((dir + L"\\*").c_str(), &fd);
    if (h != INVALID_HANDLE_VALUE) {
        do {
            std::wstring n = fd.cFileName;
            if (n == L"." || n == L"..") continue;
            std::wstring p = dir + L"\\" + n;
            if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) DeleteTree(p);
            else { SetFileAttributesW(p.c_str(), FILE_ATTRIBUTE_NORMAL); DeleteFileW(p.c_str()); }
        } while (FindNextFileW(h, &fd));
        FindClose(h);
    }
    RemoveDirectoryW(dir.c_str());
}

// Removes the folders under dir (and dir) that hold no files.
static void RemoveEmptyDirs(const std::wstring& dir) {
    if (!SafeDir(dir)) return;
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW((dir + L"\\*").c_str(), &fd);
    if (h != INVALID_HANDLE_VALUE) {
        do {
            std::wstring n = fd.cFileName;
            if (n != L"." && n != L".." && (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) RemoveEmptyDirs(dir + L"\\" + n);
        } while (FindNextFileW(h, &fd));
        FindClose(h);
    }
    RemoveDirectoryW(dir.c_str());
}

// Relative paths of every file under dir ("Mods\\BG3Access.pak").
static void ListFiles(const std::wstring& dir, const std::wstring& rel, std::vector<std::wstring>& out) {
    if (!SafeDir(dir)) return;
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW((dir + (rel.empty() ? L"" : L"\\" + rel) + L"\\*").c_str(), &fd);
    if (h == INVALID_HANDLE_VALUE) return;
    do {
        std::wstring n = fd.cFileName;
        if (n == L"." || n == L"..") continue;
        std::wstring r = rel.empty() ? n : rel + L"\\" + n;
        if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) ListFiles(dir, r, out);
        else out.push_back(r);
    } while (FindNextFileW(h, &fd));
    FindClose(h);
}

static std::wstring Widen(const std::string& s) {
    if (s.empty()) return L"";
    int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), nullptr, 0);
    std::wstring w(n, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.data(), (int)s.size(), &w[0], n);
    return w;
}

static std::string Narrow(const std::wstring& w) {
    if (w.empty()) return "";
    int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), nullptr, 0, nullptr, nullptr);
    std::string s(n, '\0');
    WideCharToMultiByte(CP_UTF8, 0, w.data(), (int)w.size(), &s[0], n, nullptr, nullptr);
    return s;
}

static std::string Sha256(const std::string& data) {
    BCRYPT_ALG_HANDLE alg = nullptr;
    unsigned char hash[32] = {};
    std::string hex;
    if (BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, nullptr, 0) == 0) {
        if (BCryptHash(alg, nullptr, 0, (PUCHAR)data.data(), (ULONG)data.size(), hash, 32) == 0) {
            static const char* d = "0123456789abcdef";
            for (unsigned char b : hash) { hex += d[b >> 4]; hex += d[b & 15]; }
        }
        BCryptCloseAlgorithmProvider(alg, 0);
    }
    return hex;
}

static std::string FileSha256(const std::wstring& p) {
    std::string data;
    return ReadAll(p, data) ? Sha256(data) : "";
}

static std::wstring Env(const wchar_t* name) {
    wchar_t buf[MAX_PATH * 2];
    DWORD n = GetEnvironmentVariableW(name, buf, MAX_PATH * 2);
    return n && n < MAX_PATH * 2 ? buf : L"";
}

// The text's lines without their line ends.
static std::vector<std::string> Lines(const std::string& text) {
    std::vector<std::string> out;
    size_t pos = 0;
    while (pos < text.size()) {
        size_t end = text.find('\n', pos);
        if (end == std::string::npos) end = text.size();
        std::string line = text.substr(pos, end - pos);
        if (!line.empty() && line.back() == '\r') line.pop_back();
        out.push_back(line);
        pos = end + 1;
    }
    return out;
}

static bool StartsWith(const std::string& s, const char* prefix) { return s.compare(0, strlen(prefix), prefix) == 0; }

// ---------------------------------------------------------------- versions

static std::vector<int> VersionParts(const std::wstring& v) {
    std::vector<int> parts;
    int cur = -1;
    for (wchar_t c : v) {
        if (c >= L'0' && c <= L'9') cur = (cur < 0 ? 0 : cur * 10) + (c - L'0');
        else if (cur >= 0) { parts.push_back(cur); cur = -1; }
    }
    if (cur >= 0) parts.push_back(cur);
    return parts;
}

// <0 when a is older than b, 0 equal, >0 newer.
static int CompareVersions(const std::wstring& a, const std::wstring& b) {
    std::vector<int> x = VersionParts(a), y = VersionParts(b);
    for (size_t i = 0; i < x.size() || i < y.size(); ++i) {
        int p = i < x.size() ? x[i] : 0, q = i < y.size() ? y[i] : 0;
        if (p != q) return p < q ? -1 : 1;
    }
    return 0;
}

// ---------------------------------------------------------------- download

// GET over HTTPS. With location != nullptr redirects are not followed: a 3xx answer
// returns its Location header there (and true). A body shorter than its Content-Length (a
// connection that dropped) is a failure, not a download: tar would only say "exit 1" about it.
// status gets the HTTP status (0 when no answer came).
static bool HttpGet(const std::wstring& url, std::string& body, std::wstring& err, std::wstring* location = nullptr,
                    DWORD* statusOut = nullptr) {
    body.clear();
    err.clear();
    if (statusOut) *statusOut = 0;
    wchar_t host[256] = L"", path[2048] = L"", extra[2048] = L"";
    URL_COMPONENTS u = {sizeof u};
    u.lpszHostName = host; u.dwHostNameLength = 256;
    u.lpszUrlPath = path; u.dwUrlPathLength = 2048;
    u.lpszExtraInfo = extra; u.dwExtraInfoLength = 2048;
    if (!WinHttpCrackUrl(url.c_str(), 0, 0, &u)) { err = L"bad URL " + url; return false; }
    HINTERNET s = WinHttpOpen(L"BG3Access-Setup", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY,
                              WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!s) s = WinHttpOpen(L"BG3Access-Setup", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,
                            WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!s) { err = L"WinHttpOpen " + ErrText(GetLastError()); return false; }
    // A stalled connection gives up after 30 s instead of WinHTTP's unlimited name lookup.
    WinHttpSetTimeouts(s, 15000, 15000, 30000, 30000);
    bool ok = false;
    HINTERNET c = WinHttpConnect(s, host, u.nPort, 0);
    HINTERNET r = c ? WinHttpOpenRequest(c, L"GET", (std::wstring(path) + extra).c_str(), nullptr, WINHTTP_NO_REFERER,
                                         WINHTTP_DEFAULT_ACCEPT_TYPES,
                                         u.nScheme == INTERNET_SCHEME_HTTPS ? WINHTTP_FLAG_SECURE : 0)
                    : nullptr;
    if (r && location) {
        DWORD never = WINHTTP_OPTION_REDIRECT_POLICY_NEVER;
        WinHttpSetOption(r, WINHTTP_OPTION_REDIRECT_POLICY, &never, sizeof never);
    }
    if (r) {
        const wchar_t* headers = L"Accept: application/vnd.github+json\r\n";
        if (WinHttpSendRequest(r, headers, (DWORD)-1L, WINHTTP_NO_REQUEST_DATA, 0, 0, 0) &&
            WinHttpReceiveResponse(r, nullptr)) {
            DWORD status = 0, len = sizeof status;
            WinHttpQueryHeaders(r, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX,
                                &status, &len, WINHTTP_NO_HEADER_INDEX);
            if (statusOut) *statusOut = status;
            DWORD expected = 0;
            len = sizeof expected;
            bool sized = WinHttpQueryHeaders(r, WINHTTP_QUERY_CONTENT_LENGTH | WINHTTP_QUERY_FLAG_NUMBER,
                                             WINHTTP_HEADER_NAME_BY_INDEX, &expected, &len, WINHTTP_NO_HEADER_INDEX) != 0;
            DWORD readErr = 0;
            for (;;) {
                if (g_cancel) { readErr = ERROR_CANCELLED; break; }
                DWORD avail = 0;
                if (!WinHttpQueryDataAvailable(r, &avail)) { readErr = GetLastError(); break; }
                if (avail == 0) break;
                std::string chunk(avail, '\0');
                DWORD got = 0;
                if (!WinHttpReadData(r, &chunk[0], avail, &got)) { readErr = GetLastError(); break; }
                if (got == 0) break;
                body.append(chunk.data(), got);
            }
            ok = status == 200;
            if (ok && readErr == ERROR_CANCELLED) {
                ok = false;
                err = T(L"отменено", L"cancelled");
            } else if (ok && (readErr != 0 || (sized && body.size() != expected))) {
                ok = false;
                err = T(L"загрузка оборвалась: получено ", L"the download broke off: got ") + std::to_wstring(body.size()) +
                      T(L" байт из ", L" of ") + (sized ? std::to_wstring(expected) : L"?") + T(L"", L" bytes") +
                      (readErr ? L", " + ErrText(readErr) : L"");
            }
            if (location && status >= 300 && status < 400) {
                wchar_t loc[2048] = L"";
                DWORD size = sizeof loc;
                if (WinHttpQueryHeaders(r, WINHTTP_QUERY_LOCATION, WINHTTP_HEADER_NAME_BY_INDEX, loc, &size,
                                        WINHTTP_NO_HEADER_INDEX))
                    *location = loc;
                ok = !location->empty();
            }
            if (!ok && err.empty()) {
                err = L"HTTP " + std::to_wstring(status);
                if ((status == 403 || status == 429) && url.find(L"api.github.com") != std::wstring::npos)
                    err += T(L" (GitHub разрешает 60 запросов в час с одного адреса; попробуйте через час)",
                             L" (GitHub allows 60 lookups an hour from one address; try again in an hour)");
            }
        } else {
            err = ErrText(GetLastError());
        }
    } else {
        err = ErrText(GetLastError());
    }
    if (r) WinHttpCloseHandle(r);
    if (c) WinHttpCloseHandle(c);
    WinHttpCloseHandle(s);
    Log(L"http " + url + L" -> " + (ok ? std::to_wstring(body.size()) + L" bytes" : L"FAILED " + err));
    return ok;
}

// A release ready to install: dir holds bin\, appdata\, meta.lsx and proven.txt.
struct Package { std::wstring dir, version, source, tag; };

// Runs a command line without a window and waits for it; false when it could not start,
// ran past the timeout (then it is ended) or exited with a code other than 0. With outPath
// its output and errors go to that file.
static bool RunHidden(std::wstring cmd, const std::wstring& cwd, DWORD timeoutMs, const wchar_t* name, std::wstring& err,
                      const std::wstring& outPath = L"") {
    STARTUPINFOW si = {sizeof si};
    si.dwFlags = STARTF_USESHOWWINDOW;
    si.wShowWindow = SW_HIDE;
    HANDLE out = INVALID_HANDLE_VALUE;
    if (!outPath.empty()) {
        SECURITY_ATTRIBUTES sa = {sizeof sa, nullptr, TRUE};
        out = CreateFileW(outPath.c_str(), GENERIC_WRITE, FILE_SHARE_READ, &sa, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (out != INVALID_HANDLE_VALUE) {
            si.dwFlags |= STARTF_USESTDHANDLES;
            si.hStdOutput = si.hStdError = out;
        }
    }
    PROCESS_INFORMATION pi = {};
    BOOL started = CreateProcessW(nullptr, &cmd[0], nullptr, nullptr, out != INVALID_HANDLE_VALUE, CREATE_NO_WINDOW, nullptr,
                                  cwd.empty() ? nullptr : cwd.c_str(), &si, &pi);
    DWORD startErr = GetLastError();
    if (out != INVALID_HANDLE_VALUE) CloseHandle(out);
    if (!started) {
        err = std::wstring(name) + L" " + ErrText(startErr);
        return false;
    }
    if (WaitForSingleObject(pi.hProcess, timeoutMs) == WAIT_TIMEOUT) TerminateProcess(pi.hProcess, 1);
    DWORD code = 1;
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hThread);
    CloseHandle(pi.hProcess);
    Log(std::wstring(name) + L" exit " + std::to_wstring(code));
    if (code != 0) { err = std::wstring(name) + L" exit " + std::to_wstring(code); return false; }
    return true;
}

static bool Unzip(const std::wstring& zip, const std::wstring& dir, std::wstring& err) {
    DeleteTree(dir);
    MakeDirs(dir);
    std::wstring cmd = L"\"" + Env(L"SystemRoot") + L"\\System32\\tar.exe\" -x -f \"" + zip + L"\" -C \"" + dir + L"\"";
    return RunHidden(cmd, L"", 180000, L"tar.exe", err);
}

static std::wstring WorkDir() {
    std::wstring d = Env(L"TEMP") + L"\\BG3Access-setup";
    MakeDirs(d);
    return d;
}

static bool CheckPackage(const Package& p, std::wstring& err) {
    for (const wchar_t* f : {L"bin\\BG3ScriptExtender.dll", L"bin\\prism.dll", L"bin\\DWrite.dll",
                             L"appdata\\Mods\\BG3Access.pak", L"meta.lsx"}) {
        if (!FileExists(p.dir + L"\\" + f)) {
            err = T(L"в архиве нет файла ", L"the archive has no ") + f;
            return false;
        }
    }
    return true;
}

// The version in an asset name "BG3Access-<version>.zip" (any case), or false for another file.
static bool ZipVersion(const std::wstring& name, std::wstring& version) {
    std::wstring file = Lower(name), prefix = Lower(kMod) + L"-";
    if (file.compare(0, prefix.size(), prefix) != 0 || file.size() < prefix.size() + 5) return false;
    if (file.compare(file.size() - 4, 4, L".zip") != 0) return false;
    std::wstring v = name.substr(prefix.size(), name.size() - prefix.size() - 4);
    if (VersionParts(v).empty() || Lower(v).find(L"setup") != std::wstring::npos) return false;
    version = v;
    return true;
}

static std::string LowerAscii(std::string s) {
    for (char& c : s) if (c >= 'A' && c <= 'Z') c = (char)(c - 'A' + 'a');
    return s;
}

// GET with up to three tries, two and four seconds apart: a dropped connection or a GitHub
// hiccup costs a retry, not the install. An answer that will not change (404, 403) is final.
static bool HttpGetRetry(const std::wstring& url, std::string& body, std::wstring& err) {
    for (int attempt = 1;; ++attempt) {
        DWORD status = 0;
        if (HttpGet(url, body, err, nullptr, &status)) return true;
        if (g_cancel || attempt == 3 || (status >= 400 && status < 500)) return false;
        Log(L"retry " + std::to_wstring(attempt) + L" after: " + err);
        Sleep(2000 * attempt);
    }
}

// The newest release: tag, and URL and version of its asset BG3Access-<version>.zip.
//
// Only github.com pages first, which have no rate limit (the REST API allows 60 requests an
// hour per address, and testers behind one address run out of them):
//  1. github.com/<repo>/releases/latest redirects to .../releases/tag/<tag>. It needs releases
//     published as normal releases (a prerelease is never "latest").
//  2. github.com/<repo>/releases/expanded_assets/<tag> is the release's asset list (the page
//     the release page loads it from); its links name the zip as it really is. When that page
//     cannot be read, the name is made from the tag (tag v0.8.0 -> BG3Access-0.8.0.zip).
// Only when the redirect fails, the REST releases list (newest first, prereleases included).
static bool FindLatest(std::wstring& url, std::wstring& version, std::wstring& tag, std::wstring& err) {
#ifdef BG3ACCESS_DEV
    // The rolling prerelease is deliberately excluded from GitHub's /releases/latest.
    tag = version = L"dev";
    url = L"https://github.com/" + g_repo + L"/releases/download/dev/BG3Access-dev.zip";
    return true;
#else
    std::string page;
    std::wstring loc;
    for (int attempt = 1; attempt <= 3 && !g_cancel; ++attempt) {
        DWORD status = 0;
        if (HttpGet(L"https://github.com/" + g_repo + L"/releases/latest", page, err, &loc, &status) && !loc.empty()) break;
        if (status >= 400 && status < 500) break;  // no release, or no such repository: final
        if (attempt < 3) Sleep(2000 * attempt);
    }
    size_t t = loc.find(L"/releases/tag/");
    if (t != std::wstring::npos) {
        tag = loc.substr(t + 14);
        std::string assets;
        std::wstring assetsErr;
        if (HttpGetRetry(L"https://github.com/" + g_repo + L"/releases/expanded_assets/" + tag, assets, assetsErr)) {
            std::string low = LowerAscii(assets);
            std::string link = LowerAscii("/" + Narrow(g_repo) + "/releases/download/" + Narrow(tag) + "/");
            for (size_t pos = 0; (pos = low.find(link, pos)) != std::string::npos;) {
                size_t a = pos + link.size(), b = assets.find('"', a);
                pos = a;
                if (b == std::string::npos) break;
                std::wstring name = Widen(assets.substr(a, b - a));
                if (!ZipVersion(name, version)) continue;
                url = L"https://github.com" + Widen(assets.substr(pos - link.size(), b - pos + link.size()));
                Log(L"latest (release page): " + tag + L" " + url);
                return true;
            }
            Log(L"release page lists no " + std::wstring(kMod) + L"-<version>.zip");
        }
        std::wstring v = (!tag.empty() && (tag[0] == L'v' || tag[0] == L'V')) ? tag.substr(1) : tag;
        if (!VersionParts(v).empty()) {
            url = L"https://github.com/" + g_repo + L"/releases/download/" + tag + L"/" + kMod + L"-" + v + L".zip";
            version = v;
            Log(L"latest (name from the tag): " + version + L" " + url);
            return true;
        }
    }
    if (g_cancel) return false;
    Log(L"latest redirect not understood: " + loc);
    std::string json;
    if (!HttpGetRetry(L"https://api.github.com/repos/" + g_repo + L"/releases?per_page=30", json, err)) return false;
    const std::string key = "\"browser_download_url\"";
    for (size_t pos = 0; (pos = json.find(key, pos)) != std::string::npos;) {
        size_t a = json.find('"', json.find(':', pos + key.size()) + 1);
        size_t b = a == std::string::npos ? a : json.find('"', a + 1);
        if (b == std::string::npos) break;
        std::wstring u = Widen(json.substr(a + 1, b - a - 1));
        pos = b + 1;
        if (!ZipVersion(FileName(u), version)) continue;
        url = u;
        size_t d = u.find(L"/releases/download/");
        tag = d == std::wstring::npos ? L"" : u.substr(d + 19, u.find(L'/', d + 19) - d - 19);
        Log(L"latest (API): " + version + L" " + url);
        return true;
    }
    err = T(L"в разделе Releases нет архива BG3Access-<версия>.zip", L"Releases have no archive BG3Access-<version>.zip");
    return false;
#endif
}

struct FetchJob { Package pkg; std::wstring err, tag; };

static bool FetchWork(void* p) {
    auto* job = (FetchJob*)p;
    std::wstring url, version;
    if (!FindLatest(url, version, job->tag, job->err)) return false;
    std::string data;
    if (!HttpGetRetry(url, data, job->err)) return false;
    std::wstring zip = WorkDir() + L"\\" + FileName(url);
    if (!WriteText(zip, data, job->err)) return false;
    job->pkg.dir = WorkDir() + L"\\" + kMod + L"-" + version;
    job->pkg.version = version;
    job->pkg.source = url;
    job->pkg.tag = job->tag;
    if (!Unzip(zip, job->pkg.dir, job->err)) return false;
    return CheckPackage(job->pkg, job->err);
}

// The release to install: /source (a zip or an unpacked folder) or GitHub.
static bool GetPackage(Package& pkg, std::wstring& err) {
    if (!g_source.empty()) {
        pkg.source = g_fromArg.empty() ? g_source : g_fromArg;
        std::wstring name = FileName(g_source);
        std::wstring low = Lower(name), prefix = Lower(kMod) + L"-";
        pkg.version = low.compare(0, prefix.size(), prefix) == 0 ? name.substr(prefix.size()) : L"local";
        if (pkg.version.size() > 4 && Lower(pkg.version).compare(pkg.version.size() - 4, 4, L".zip") == 0)
            pkg.version.resize(pkg.version.size() - 4);
        if (DirExists(g_source)) pkg.dir = g_source;
        else {
            pkg.dir = WorkDir() + L"\\local-" + kMod;
            if (!Unzip(g_source, pkg.dir, err)) return false;
        }
        Log(L"package from " + g_source + L" version " + pkg.version);
        return CheckPackage(pkg, err);
    }
    FetchJob job;
    bool ok = RunBusy(T(L"Проверяю и скачиваю последнюю версию мода...", L"Checking and downloading the newest mod..."),
                      FetchWork, &job);
    if (!ok && job.err.empty()) job.err = T(L"отменено", L"cancelled");
    err = job.err;
    pkg = job.pkg;
    return ok;
}

// ---------------------------------------------------------------- the game's exe and Engine.pak

// TimeDateStamp of a PE file and the file size: what tells one game build from another
// (the exes' version resource says 1.0.0.0 in every build).
struct ExeStamp { bool ok = false; DWORD ts = 0; unsigned long long size = 0; };

static ExeStamp ReadStamp(const std::wstring& path) {
    ExeStamp s;
    HANDLE h = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) return s;
    unsigned char buf[1024];
    DWORD got = 0;
    ReadFile(h, buf, sizeof buf, &got, nullptr);
    LARGE_INTEGER size;
    bool sized = GetFileSizeEx(h, &size) != 0;
    CloseHandle(h);
    if (!sized || got < 0x40 || buf[0] != 'M' || buf[1] != 'Z') return s;
    DWORD off = *(DWORD*)(buf + 0x3C);
    if (off + 12 > got || memcmp(buf + off, "PE\0\0", 4) != 0) return s;
    s.ok = true;
    s.ts = *(DWORD*)(buf + off + 8);
    s.size = (unsigned long long)size.QuadPart;
    return s;
}

static std::wstring Hex(DWORD v) {
    wchar_t s[16];
    swprintf_s(s, L"%08x", v);
    return s;
}

// LZ4 block format (what LSPK v18 uses for its file list and most files).
static bool Lz4Block(const unsigned char* src, size_t n, std::string& out, size_t want) {
    out.clear();
    out.reserve(want);
    size_t i = 0;
    while (i < n) {
        unsigned t = src[i++];
        size_t lit = t >> 4;
        if (lit == 15) {
            unsigned char b;
            do { if (i >= n) return false; b = src[i++]; lit += b; } while (b == 255);
        }
        if (i + lit > n) return false;
        out.append((const char*)src + i, lit);
        i += lit;
        if (i >= n) break;  // the last sequence has literals only
        if (i + 2 > n) return false;
        size_t off = src[i] | (src[i + 1] << 8);
        i += 2;
        size_t len = t & 15;
        if (len == 15) {
            unsigned char b;
            do { if (i >= n) return false; b = src[i++]; len += b; } while (b == 255);
        }
        len += 4;
        if (off == 0 || off > out.size()) return false;
        size_t from = out.size() - off;
        for (size_t k = 0; k < len; ++k) out.push_back(out[from + k]);
        if (out.size() > want) return false;
    }
    return out.size() == want;
}

// One file out of a Larian package, LSPK version 18 (Patch 7 and later): header
// "LSPK", uint32 version, uint64 file list offset; at that offset uint32 file count,
// uint32 compressed size, then the LZ4-compressed list of 272-byte entries (name[256],
// uint32 offset low, uint16 offset high, uint8 part, uint8 flags, uint32 size on disk,
// uint32 size). Flags & 15: 0 stored, 2 LZ4. Checked on Engine.pak 2026-12-03.
// An entry name in a pak against the one asked for; "Mods/*/meta.lsx" matches the meta.lsx
// of any one module folder (a mod's pak names its folder only there).
static bool PakNameMatch(const char* entry, const std::string& name) {
    const std::string any = "Mods/*/meta.lsx";
    if (name != any) return strncmp(entry, name.c_str(), 256) == 0;
    std::string e(entry, strnlen(entry, 256));
    if (e.size() <= 14 || e.compare(0, 5, "Mods/") != 0 || e.compare(e.size() - 9, 9, "/meta.lsx") != 0) return false;
    return e.find('/', 5) == e.size() - 9;
}

static bool PakFile(const std::wstring& pak, const std::string& name, std::string& out, std::wstring& err) {
    HANDLE h = CreateFileW(pak.c_str(), GENERIC_READ, FILE_SHARE_READ, nullptr, OPEN_EXISTING, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) { err = ErrText(GetLastError()); return false; }
    auto readAt = [&](unsigned long long at, void* dst, DWORD n) {
        LARGE_INTEGER li;
        li.QuadPart = (LONGLONG)at;
        DWORD got = 0;
        return SetFilePointerEx(h, li, nullptr, FILE_BEGIN) && ReadFile(h, dst, n, &got, nullptr) && got == n;
    };
    bool ok = false;
    unsigned char head[16];
    err = FileName(pak) + L": unknown format";
    if (readAt(0, head, 16) && memcmp(head, "LSPK", 4) == 0 && *(DWORD*)(head + 4) == 18) {
        unsigned long long listAt = *(unsigned long long*)(head + 8);
        DWORD counts[2];
        if (readAt(listAt, counts, 8) && counts[0] > 0 && counts[0] < 200000 && counts[1] < 0x10000000) {
            std::string packed(counts[1], '\0'), list;
            if (readAt(listAt + 8, &packed[0], counts[1]) &&
                Lz4Block((const unsigned char*)packed.data(), packed.size(), list, (size_t)counts[0] * 272)) {
                err = FileName(pak) + L": no " + Widen(name);
                for (DWORD k = 0; k < counts[0]; ++k) {
                    const char* e = list.data() + (size_t)k * 272;
                    if (!PakNameMatch(e, name)) continue;
                    unsigned long long at = *(DWORD*)(e + 256) | ((unsigned long long)*(WORD*)(e + 260) << 32);
                    unsigned char part = (unsigned char)e[262], flags = (unsigned char)e[263];
                    DWORD disk = *(DWORD*)(e + 264), size = *(DWORD*)(e + 268);
                    if (part != 0 || disk > 0x1000000 || size > 0x1000000) { err = FileName(pak) + L": entry not understood"; break; }
                    std::string raw(disk, '\0');
                    if (!readAt(at, &raw[0], disk)) { err = ErrText(GetLastError()); break; }
                    if ((flags & 15) == 0) { out = raw; ok = true; }
                    else if ((flags & 15) == 2) ok = Lz4Block((const unsigned char*)raw.data(), raw.size(), out, size);
                    else err = FileName(pak) + L": compression " + std::to_wstring(flags & 15) + L" not supported";
                    if (!ok && (flags & 15) == 2) err = FileName(pak) + L": LZ4 data not understood";
                    break;
                }
            }
        }
    }
    CloseHandle(h);
    Log(FileName(pak) + L" " + Widen(name) + (ok ? L": " + std::to_wstring(out.size()) + L" bytes" : L": FAILED " + err));
    return ok;
}

// ---------------------------------------------------------------- small text formats

// A value in a flat JSON object ("DebugLoadSE": true): the text of the value
// (true / false / a number / "a string"), and where it lies. Our two Script Extender
// settings files are flat objects.
struct JsonVal { bool found = false; size_t keyAt = 0, at = 0, end = 0; std::string text; };

static JsonVal JsonGet(const std::string& s, const std::string& key) {
    JsonVal v;
    std::string q = "\"" + key + "\"";
    for (size_t pos = 0; (pos = s.find(q, pos)) != std::string::npos; pos += q.size()) {
        size_t c = s.find_first_not_of(" \t\r\n", pos + q.size());
        if (c == std::string::npos || s[c] != ':') continue;
        size_t a = s.find_first_not_of(" \t\r\n", c + 1);
        if (a == std::string::npos) return v;
        size_t e = a;
        if (s[a] == '"') {
            for (e = a + 1; e < s.size() && s[e] != '"'; ++e)
                if (s[e] == '\\') ++e;
            ++e;
        } else {
            while (e < s.size() && s[e] != ',' && s[e] != '}' && s[e] != '\r' && s[e] != '\n' && s[e] != ' ' && s[e] != '\t') ++e;
        }
        v.found = true;
        v.keyAt = pos;
        v.at = a;
        v.end = e;
        v.text = s.substr(a, e - a);
        return v;
    }
    return v;
}

// Sets key to value (a JSON literal), adding the key when missing.
static void JsonSet(std::string& s, const std::string& key, const std::string& value) {
    JsonVal v = JsonGet(s, key);
    if (v.found) { s.replace(v.at, v.end - v.at, value); return; }
    size_t close = s.rfind('}');
    if (close == std::string::npos) { s = "{\n  \"" + key + "\": " + value + "\n}\n"; return; }
    size_t last = s.find_last_not_of(" \t\r\n", close - 1);
    std::string entry = "\n  \"" + key + "\": " + value;
    if (last == std::string::npos || s[last] == '{') s.insert(close, entry.substr(0) + "\n");
    else s.insert(last + 1, "," + entry);
}

// Removes the key and its value (and the comma that joined it to the others).
static void JsonRemove(std::string& s, const std::string& key) {
    JsonVal v = JsonGet(s, key);
    if (!v.found) return;
    size_t from = v.keyAt, to = v.end;
    size_t after = s.find_first_not_of(" \t\r\n", to);
    if (after != std::string::npos && s[after] == ',') to = after + 1;
    else {
        size_t before = s.find_last_not_of(" \t\r\n", from - 1);
        if (before != std::string::npos && s[before] == ',') from = before;
    }
    s.erase(from, to - from);
}

// An attribute value of the first <attribute id="id" ... value="..."/> in an .lsx text.
static std::string LsxAttr(const std::string& s, const std::string& id) {
    size_t a = s.find("<attribute id=\"" + id + "\"");
    if (a == std::string::npos) return "";
    size_t close = s.find("/>", a);
    size_t v = s.find("value=\"", a);
    if (v == std::string::npos || v > close) return "";
    size_t e = s.find('"', v + 7);
    return e == std::string::npos ? "" : s.substr(v + 7, e - v - 7);
}

// modsettings.lsx: the <node id="ModuleShortDesc"> ... </node> of the module with this
// Folder, from the start of its line to the end of the line of its </node>.
static bool ModEntryWith(const std::string& s, const char* attr, const std::string& value, size_t& from, size_t& to) {
    const std::string open = "<node id=\"ModuleShortDesc\">";
    for (size_t pos = 0; (pos = s.find(open, pos)) != std::string::npos; pos += open.size()) {
        size_t end = s.find("</node>", pos);
        if (end == std::string::npos) return false;
        if (LsxAttr(s.substr(pos, end - pos), attr) != value) continue;
        from = s.rfind('\n', pos);
        from = from == std::string::npos ? pos : from + 1;
        to = s.find('\n', end);
        to = to == std::string::npos ? s.size() : to + 1;
        return true;
    }
    return false;
}
static bool ModEntry(const std::string& s, const std::string& folder, size_t& from, size_t& to) {
    return ModEntryWith(s, "Folder", folder, from, to);
}

// Adds the module as the last entry of Mods (attributes and types as the game writes them).
static bool AddModEntry(std::string& s, const std::string& meta) {
    std::string nl = s.find("\r\n") != std::string::npos ? "\r\n" : "\n";
    size_t mods = s.find("<node id=\"Mods\"");
    if (mods == std::string::npos) return false;
    size_t tagEnd = s.find('>', mods);
    if (tagEnd == std::string::npos) return false;
    size_t lineStart = s.rfind('\n', mods);
    std::string indent = s.substr(lineStart + 1, mods - lineStart - 1);
    if (indent.find_first_not_of(" \t") != std::string::npos) indent.clear();
    std::string in1 = indent + "    ", in2 = in1 + "    ", in3 = in2 + "    ";
    std::string version = LsxAttr(meta, "Version64");
    if (version.empty()) version = "36028797018963968";
    std::string handle = LsxAttr(meta, "PublishHandle");
    if (handle.empty()) handle = "0";
    std::string entry = in2 + "<node id=\"ModuleShortDesc\">" + nl +
                        in3 + "<attribute id=\"Folder\" type=\"LSString\" value=\"" + LsxAttr(meta, "Folder") + "\"/>" + nl +
                        in3 + "<attribute id=\"MD5\" type=\"LSString\" value=\"" + LsxAttr(meta, "MD5") + "\"/>" + nl +
                        in3 + "<attribute id=\"Name\" type=\"LSString\" value=\"" + LsxAttr(meta, "Name") + "\"/>" + nl +
                        in3 + "<attribute id=\"PublishHandle\" type=\"uint64\" value=\"" + handle + "\"/>" + nl +
                        in3 + "<attribute id=\"UUID\" type=\"guid\" value=\"" + LsxAttr(meta, "UUID") + "\"/>" + nl +
                        in3 + "<attribute id=\"Version64\" type=\"int64\" value=\"" + version + "\"/>" + nl +
                        in2 + "</node>" + nl;
    if (s[tagEnd - 1] == '/') {  // <node id="Mods"/>: no entries at all
        s.replace(mods, tagEnd + 1 - mods, "<node id=\"Mods\">" + nl + in1 + "<children>" + nl + entry + in1 + "</children>" + nl +
                                               indent + "</node>");
        return true;
    }
    size_t children = s.find("<children>", tagEnd);
    size_t nodeEnd = s.find("</node>", tagEnd);
    if (children == std::string::npos || (nodeEnd != std::string::npos && nodeEnd < children &&
                                          s.find("<node", tagEnd) > nodeEnd)) {
        return false;  // a Mods node without children: not a shape seen in Patch 8
    }
    // The </children> that closes Mods: entries hold no <children> of their own.
    size_t close = s.find("</children>", children);
    if (close == std::string::npos) return false;
    size_t at = s.rfind('\n', close);
    if (at == std::string::npos || at < children) return false;
    s.insert(at + 1, entry);
    return true;
}

// ---------------------------------------------------------------- key bindings

// Game actions whose plain key the mod takes in the world (agreed with the player
// 2026-11-20, tools/rebind-vanilla.ps1): each moves to Ctrl + the same key in the
// player's own bindings file, which the game's key settings screen writes too.
struct KeyMove { const char* action; const char* key; };
static const KeyMove kKeyMoves[] = {
    {"ToggleSneak", "c"}, {"ToggleMap", "m"}, {"UIToggleTadpolePowers", "b"}, {"ToggleCharacterOverview", "n"},
    {"Shove", "v"}, {"ToggleInventory", "i"}, {"ToggleSpells", "k"}, {"Throw", "x"}, {"Jump", "z"},
    {"ShortRest", "y"}, {"ToggleTacticalCamera", "o"}, {"ToggleReactions", "l"}, {"TogglePartyCharacterView", "tab"},
    {"ToggleDualWielding", "r"}, {"ToggleCombatMode", "u"},
};

// Replaces the binding `from` with `to` inside the action's own list ("Action": [ ... ]).
// The quotes are part of both, so "key:m" never matches inside "ctrl+key:m".
static bool SwapBinding(std::string& s, const std::string& action, const std::string& from, const std::string& to) {
    std::string q = "\"" + action + "\"";
    for (size_t pos = 0; (pos = s.find(q, pos)) != std::string::npos; pos += q.size()) {
        size_t c = s.find_first_not_of(" \t\r\n", pos + q.size());
        if (c == std::string::npos || s[c] != ':') continue;
        size_t lb = s.find_first_not_of(" \t\r\n", c + 1);
        if (lb == std::string::npos || s[lb] != '[') continue;
        size_t rb = s.find(']', lb);
        if (rb == std::string::npos) return false;
        size_t k = s.find(from, lb);
        if (k == std::string::npos || k > rb) return false;
        s.replace(k, from.size(), to);
        return true;
    }
    return false;
}

// A binding file's entries in file order: "Action": [ "binding", ... ]. Strings are kept raw,
// escapes included, so writing them back changes nothing. False when the text is not that shape.
using Bindings = std::vector<std::pair<std::string, std::vector<std::string>>>;
static bool ParseBindings(const std::string& s, Bindings& out) {
    auto str = [&s](size_t& i, std::string& v) {  // at the opening quote; leaves i after the closing one
        size_t e = i + 1;
        while (e < s.size() && s[e] != '"') e += s[e] == '\\' ? 2 : 1;
        if (e >= s.size()) return false;
        v = s.substr(i + 1, e - i - 1);
        i = e + 1;
        return true;
    };
    const char* ws = " \t\r\n";
    size_t i = s.find_first_not_of(ws);
    if (i == std::string::npos || s[i] != '{') return false;
    ++i;
    for (;;) {
        i = s.find_first_not_of(" \t\r\n,", i);
        if (i == std::string::npos) return false;
        if (s[i] == '}') return true;
        std::string name;
        if (s[i] != '"' || !str(i, name)) return false;
        i = s.find_first_not_of(ws, i);
        if (i == std::string::npos || s[i] != ':') return false;
        i = s.find_first_not_of(ws, i + 1);
        if (i == std::string::npos || s[i] != '[') return false;
        ++i;
        std::vector<std::string> list;
        for (;;) {
            i = s.find_first_not_of(" \t\r\n,", i);
            if (i == std::string::npos) return false;
            if (s[i] == ']') { ++i; break; }
            std::string v;
            if (s[i] != '"' || !str(i, v)) return false;
            list.push_back(v);
        }
        out.emplace_back(name, list);
    }
}

// The game reads inputconfig_p1.json as the player's whole binding set, pad included (measured
// 2026-12-02: keyboard_1.json alone left A, B and the d-pad doing nothing on every controller
// screen), so a file made from the keyboard defaults gets the controller defaults as well,
// action by action after the keyboard ones, as tools\rebind-vanilla.ps1 does. Returns how many
// bindings were added; 0 and `keys` untouched when either text is not a binding file.
static int AddPadBindings(std::string& keys, const std::string& pad) {
    Bindings k, c;
    if (!ParseBindings(keys, k) || !ParseBindings(pad, c)) { Log(L"pad bindings: a binding file was not understood"); return 0; }
    int added = 0;
    for (const auto& entry : c) {
        auto it = std::find_if(k.begin(), k.end(), [&](const auto& e) { return e.first == entry.first; });
        if (it == k.end()) {
            k.emplace_back(entry.first, std::vector<std::string>());
            it = k.end() - 1;
        }
        for (const std::string& b : entry.second)
            if (std::find(it->second.begin(), it->second.end(), b) == it->second.end()) { it->second.push_back(b); ++added; }
    }
    if (added == 0) return 0;
    std::string r = "{\r\n";
    for (size_t n = 0; n < k.size(); ++n) {
        r += "  \"" + k[n].first + "\": [";
        for (size_t b = 0; b < k[n].second.size(); ++b) r += (b ? ", \"" : " \"") + k[n].second[b] + "\"";
        r += k[n].second.empty() ? "]" : " ]";
        r += n + 1 < k.size() ? ",\r\n" : "\r\n";
    }
    keys = r + "}\r\n";
    return added;
}

// ---------------------------------------------------------------- finding the game

static bool GameRoot(std::wstring dir, std::wstring& root) {
    while (!dir.empty() && (dir.back() == L'\\' || dir.back() == L'/' || dir.back() == L'"')) dir.pop_back();
    if (!dir.empty() && dir[0] == L'"') dir.erase(0, 1);
    if (dir.empty()) return false;
    auto isGame = [](const std::wstring& d) {
        return (FileExists(d + L"\\bin\\bg3.exe") || FileExists(d + L"\\bin\\bg3_dx11.exe")) && DirExists(d + L"\\Data");
    };
    if (isGame(dir)) { root = dir; return true; }
    if (Lower(FileName(dir)) == L"bin" && isGame(Parent(dir))) { root = Parent(dir); return true; }
    return false;
}

static void AddCandidate(std::vector<std::wstring>& list, const std::wstring& dir, const wchar_t* source) {
    std::wstring root;
    if (!GameRoot(dir, root)) return;
    wchar_t full[MAX_PATH * 2];
    if (GetFullPathNameW(root.c_str(), MAX_PATH * 2, full, nullptr)) root = full;
    for (const std::wstring& r : list)
        if (Lower(r) == Lower(root)) return;
    Log(std::wstring(L"found the game (") + source + L"): " + root);
    list.push_back(root);
}

static std::wstring RegString(HKEY root, const std::wstring& key, const wchar_t* value, REGSAM view) {
    HKEY k;
    if (RegOpenKeyExW(root, key.c_str(), 0, KEY_READ | view, &k) != ERROR_SUCCESS) return L"";
    wchar_t buf[1024];
    DWORD size = sizeof buf - sizeof(wchar_t), type = 0;
    std::wstring s;
    if (RegQueryValueExW(k, value, nullptr, &type, (BYTE*)buf, &size) == ERROR_SUCCESS && (type == REG_SZ || type == REG_EXPAND_SZ)) {
        buf[size / sizeof(wchar_t)] = 0;
        s = buf;
    }
    RegCloseKey(k);
    return s;
}

static std::wstring SteamFolder() {
    if (!g_steamArg.empty()) return g_steamArg;
    std::wstring s = RegString(HKEY_CURRENT_USER, L"Software\\Valve\\Steam", L"SteamPath", 0);
    for (wchar_t& c : s) if (c == L'/') c = L'\\';
    return s;
}

static std::vector<std::wstring> FindGame() {
    std::vector<std::wstring> list;
    if (!g_gameArg.empty()) { AddCandidate(list, g_gameArg, L"command line"); return list; }

    // The installer's own folder and the folders above it.
    wchar_t self[MAX_PATH * 2];
    GetModuleFileNameW(nullptr, self, MAX_PATH * 2);
    std::wstring d = Parent(self);
    for (int i = 0; i < 3 && !d.empty(); ++i, d = Parent(d)) AddCandidate(list, d, L"installer folder");

    // Steam: SteamPath plus the libraries in steamapps\libraryfolders.vdf ("path" entries).
    std::wstring steam = SteamFolder();
    if (!steam.empty()) {
        std::vector<std::wstring> libs = {steam};
        std::string vdf;
        if (ReadAll(steam + L"\\steamapps\\libraryfolders.vdf", vdf)) {
            size_t pos = 0;
            while ((pos = vdf.find("\"path\"", pos)) != std::string::npos) {
                size_t a = vdf.find('"', pos + 6);
                size_t b = a == std::string::npos ? a : vdf.find('"', a + 1);
                if (b == std::string::npos) break;
                std::string p = vdf.substr(a + 1, b - a - 1), u;
                for (size_t i = 0; i < p.size(); ++i) {
                    if (p[i] == '\\' && i + 1 < p.size() && p[i + 1] == '\\') ++i;
                    u += p[i];
                }
                libs.push_back(Widen(u));
                pos = b + 1;
            }
        }
        for (const std::wstring& lib : libs) AddCandidate(list, lib + L"\\steamapps\\common\\Baldurs Gate 3", L"Steam");
    }

    // GOG Galaxy and GOG installers: HKLM\SOFTWARE\GOG.com\Games\<id>, value path.
    for (REGSAM view : {KEY_WOW64_32KEY, KEY_WOW64_64KEY}) {
        HKEY k;
        if (RegOpenKeyExW(HKEY_LOCAL_MACHINE, L"SOFTWARE\\GOG.com\\Games", 0, KEY_READ | view, &k) != ERROR_SUCCESS) continue;
        wchar_t name[256];
        for (DWORD i = 0;; ++i) {
            DWORD len = 256;
            if (RegEnumKeyExW(k, i, name, &len, nullptr, nullptr, nullptr, nullptr) != ERROR_SUCCESS) break;
            AddCandidate(list, RegString(HKEY_LOCAL_MACHINE, std::wstring(L"SOFTWARE\\GOG.com\\Games\\") + name, L"path", view), L"GOG");
        }
        RegCloseKey(k);
    }
    std::wstring pf86 = Env(L"ProgramFiles(x86)");
    AddCandidate(list, pf86 + L"\\GOG Galaxy\\Games\\Baldurs Gate 3", L"GOG folder");
    AddCandidate(list, L"C:\\GOG Games\\Baldurs Gate 3", L"GOG folder");
    return list;
}

static bool PickFolder(std::wstring& out, std::wstring title = L"", const std::wstring& start = L"") {
    IFileOpenDialog* dlg = nullptr;
    if (FAILED(CoCreateInstance(CLSID_FileOpenDialog, nullptr, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dlg)))) return false;
    DWORD opt = 0;
    dlg->GetOptions(&opt);
    dlg->SetOptions(opt | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM | FOS_PATHMUSTEXIST);
    if (!start.empty()) {  // opens there, that folder already chosen
        IShellItem* at = nullptr;
        if (SUCCEEDED(SHCreateItemFromParsingName(start.c_str(), nullptr, IID_PPV_ARGS(&at)))) {
            dlg->SetFolder(at);
            at->Release();
        }
    }
    if (title.empty()) title = T(L"Выберите папку игры Baldur's Gate 3", L"Choose the Baldur's Gate 3 game folder");
    dlg->SetTitle(title.c_str());
    bool ok = false;
    if (dlg->Show(nullptr) == S_OK) {
        IShellItem* item = nullptr;
        if (SUCCEEDED(dlg->GetResult(&item))) {
            PWSTR p = nullptr;
            if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &p))) { out = p; CoTaskMemFree(p); ok = true; }
            item->Release();
        }
    }
    dlg->Release();
    return ok;
}

static bool ProcessRunning(const wchar_t* name) {
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return false;
    PROCESSENTRY32W pe = {sizeof pe};
    bool found = false;
    for (BOOL ok = Process32FirstW(snap, &pe); ok && !found; ok = Process32NextW(snap, &pe))
        found = _wcsicmp(pe.szExeFile, name) == 0;
    CloseHandle(snap);
    return found;
}

static std::wstring GameRunning() {
    for (const wchar_t* n : {L"bg3.exe", L"bg3_dx11.exe"})
        if (ProcessRunning(n)) return n;
    return L"";
}

// ---------------------------------------------------------------- paths and the record

struct Paths {
    std::wstring game, bin, data, appData, profile, settings, inputs, loose, record, graft;
};

static Paths MakePaths(const std::wstring& game) {
    Paths p;
    p.game = game;
    p.bin = game + L"\\bin";
    p.data = game + L"\\Data";
    p.appData = !g_appDataArg.empty() ? g_appDataArg : Env(L"LOCALAPPDATA") + L"\\Larian Studios\\Baldur's Gate 3";
    p.profile = p.appData + L"\\PlayerProfiles\\Public";
    p.settings = p.profile + L"\\modsettings.lsx";
    p.inputs = p.profile + L"\\inputconfig_p1.json";
    p.loose = p.appData + L"\\Script Extender\\A11y";
    p.record = p.loose + L"\\install.txt";
    p.graft = p.data + L"\\Mods\\GustavX";
    return p;
}

// Script Extender\A11y\install.txt: what this installer did.
//   version=, setup=, source=, game=
//   file=bin:<path>|<sha256>[|keep]   a file in the game's bin folder (removed only while
//                              unchanged; "keep": the same file was there before, so it stays)
//   file=app:<path>            a file under %LOCALAPPDATA%\Larian Studios\Baldur's Gate 3
//   json=<file>|<key>|<value before, or * when the key was absent>   (kept across updates)
//   key=<action>               a game action moved to Ctrl (kept across updates)
//   keysfile=created           inputconfig_p1.json was made by this installer
//   steamlaunch=<Steam account id>|<launch options before>       (kept across updates)
//   shortcut=<path>            the desktop shortcut without the launcher (kept across updates)
//   wer=<exe>                  Windows crash dumps for that exe switched on by this installer
//                              (kept across updates; removal switches them off again)
//   modpolicy=accepted         Larian's mod policy accepted in config.lsf on the player's word
//                              (kept across updates; removal leaves it: other mods need it too)
//   edgepan=<0|missing>        DisableEdgePanning set to 1 in config.lsf, and what it was
//                              (kept across updates; removal switches it back on if it was 0)
struct Record {
    bool ok = false, keysCreated = false, modPolicy = false;
    std::wstring version;
    std::string edgePan;  // DisableEdgePanning before this installer switched it off ("0", "missing")
    struct BinFile { std::wstring path; std::string sha; bool keep = false; };
    std::vector<BinFile> binFiles;
    std::vector<std::wstring> appFiles, steamLaunch, shortcuts, wer;
    std::vector<std::string> json, keys;
};

static Record ReadRecord(const Paths& p) {
    Record r;
    std::string data;
    if (!ReadAll(p.record, data)) return r;
    r.ok = true;
    for (const std::string& line : Lines(data)) {
        if (StartsWith(line, "version=")) r.version = Widen(line.substr(8));
        else if (StartsWith(line, "file=bin:")) {
            std::string v = line.substr(9);
            size_t bar = v.find('|');
            Record::BinFile f;
            f.path = Widen(v.substr(0, bar));
            if (bar != std::string::npos) {
                std::string rest = v.substr(bar + 1);
                size_t k = rest.find('|');
                f.sha = rest.substr(0, k);
                f.keep = k != std::string::npos && rest.substr(k + 1) == "keep";
            }
            r.binFiles.push_back(f);
        } else if (StartsWith(line, "file=app:")) r.appFiles.push_back(Widen(line.substr(9)));
        else if (StartsWith(line, "json=")) r.json.push_back(line.substr(5));
        else if (StartsWith(line, "key=")) r.keys.push_back(line.substr(4));
        else if (line == "keysfile=created") r.keysCreated = true;
        else if (line == "modpolicy=accepted") r.modPolicy = true;
        else if (StartsWith(line, "edgepan=")) r.edgePan = line.substr(8);
        else if (StartsWith(line, "steamlaunch=")) r.steamLaunch.push_back(Widen(line.substr(12)));
        else if (StartsWith(line, "shortcut=")) r.shortcuts.push_back(Widen(line.substr(9)));
        else if (StartsWith(line, "wer=")) r.wer.push_back(Widen(line.substr(4)));
    }
    return r;
}

static const Record::BinFile* RecordedBin(const Record& r, const std::wstring& rel) {
    for (const auto& f : r.binFiles)
        if (Lower(f.path) == Lower(rel)) return &f;
    return nullptr;
}

// ---------------------------------------------------------------- Steam launch options

// Steam starts Larian's launcher before the game unless the launch options hold
// --skip-launcher (the player's own setup). Steam keeps launch options per account in
// <Steam>\userdata\<account id>\config\localconfig.vdf, block
// UserLocalConfigStore\Software\Valve\Steam\apps\<app id>, value LaunchOptions; it reads the
// file when it starts and writes it when it exits, so a running Steam is closed while the
// file changes and started again afterwards. Code from the Dragon Age installer, where it
// is proven.

// A VDF (Valve KeyValues text) token: a quoted string, '{' or '}'. depth: braces open before
// it ('{' and its '}' get the same depth, the keys inside one more).
struct VdfTok { char type; size_t begin, end; int depth; std::string value; };
static const size_t kNone = std::string::npos;

static bool VdfTokens(const std::string& s, std::vector<VdfTok>& t) {
    t.clear();
    int depth = 0;
    for (size_t i = 0; i < s.size();) {
        char c = s[i];
        if (c == '/' && i + 1 < s.size() && s[i + 1] == '/') {  // comment to the end of the line
            i = s.find('\n', i);
            if (i == kNone) break;
        } else if (c == '{') {
            t.push_back({'{', i, i + 1, depth++, ""});
            ++i;
        } else if (c == '}') {
            if (depth == 0) return false;
            t.push_back({'}', i, i + 1, --depth, ""});
            ++i;
        } else if (c == '"') {
            VdfTok k{'"', i, 0, depth, ""};
            for (++i; i < s.size() && s[i] != '"'; ++i) {
                if (s[i] == '\\' && i + 1 < s.size()) {
                    ++i;
                    k.value += s[i] == 'n' ? '\n' : s[i] == 't' ? '\t' : s[i];
                } else {
                    k.value += s[i];
                }
            }
            if (i >= s.size()) return false;
            k.end = ++i;
            t.push_back(k);
        } else {
            ++i;
        }
    }
    return depth == 0;
}

// The token of key `key` (any case) directly inside the block whose '{' is t[open]
// (kNone: the top level), or kNone.
static size_t VdfKey(const std::vector<VdfTok>& t, size_t open, const char* key) {
    int depth = open == kNone ? 0 : t[open].depth + 1;
    for (size_t i = open == kNone ? 0 : open + 1; i < t.size(); ++i) {
        if (t[i].depth < depth) break;  // the block's '}'
        if (t[i].type != '"' || t[i].depth != depth) continue;
        if (_stricmp(t[i].value.c_str(), key) == 0) return i;
        ++i;  // its value, or the '{' of its block (whose tokens lie deeper)
    }
    return kNone;
}

static size_t VdfBlock(const std::vector<VdfTok>& t, size_t open, const char* key) {
    size_t k = VdfKey(t, open, key);
    return k != kNone && k + 1 < t.size() && t[k + 1].type == '{' ? k + 1 : kNone;
}

static size_t VdfApps(const std::vector<VdfTok>& t) {
    size_t b = kNone;
    for (const char* k : {"UserLocalConfigStore", "Software", "Valve", "Steam", "apps"})
        if ((b = VdfBlock(t, b, k)) == kNone) break;
    return b;
}

static std::string VdfQuote(const std::string& v) {
    std::string q = "\"";
    for (char c : v) {
        if (c == '\\' || c == '"') q += '\\';
        q += c;
    }
    return q + "\"";
}

struct LaunchOpt { bool ok = false; std::string value; };
static LaunchOpt VdfLaunch(const std::string& s, const std::string& app) {
    LaunchOpt r;
    std::vector<VdfTok> t;
    if (!VdfTokens(s, t)) return r;
    size_t apps = VdfApps(t);
    if (apps == kNone) return r;
    r.ok = true;
    size_t a = VdfBlock(t, apps, app.c_str());
    size_t k = a == kNone ? kNone : VdfKey(t, a, "LaunchOptions");
    if (k != kNone && k + 1 < t.size() && t[k + 1].type == '"') r.value = t[k + 1].value;
    return r;
}

static bool VdfSetLaunch(std::string& s, const std::string& app, const std::string& value) {
    std::vector<VdfTok> t;
    if (!VdfTokens(s, t)) return false;
    size_t apps = VdfApps(t);
    if (apps == kNone) return false;
    size_t a = VdfBlock(t, apps, app.c_str());
    if (a == kNone) {
        std::string tabs(t[apps].depth + 1, '\t');
        s.insert(t[apps].end, "\n" + tabs + VdfQuote(app) + "\n" + tabs + "{\n" + tabs + "\t\"LaunchOptions\"\t\t" +
                                  VdfQuote(value) + "\n" + tabs + "}");
        return true;
    }
    size_t k = VdfKey(t, a, "LaunchOptions");
    if (k != kNone && k + 1 < t.size() && t[k + 1].type == '"')
        s.replace(t[k + 1].begin, t[k + 1].end - t[k + 1].begin, VdfQuote(value));
    else
        s.insert(t[a].end, "\n" + std::string(t[a].depth + 1, '\t') + "\"LaunchOptions\"\t\t" + VdfQuote(value));
    return true;
}

static std::wstring SteamConfig(const std::wstring& steam, const std::wstring& id) {
    return steam + L"\\userdata\\" + id + L"\\config\\localconfig.vdf";
}

// Steam accounts whose launch options change: the account signed in now (while Steam
// runs); else every account whose settings already hold the game; else the account that
// signed in last (config\loginusers.vdf, newest "timestamp"; userdata uses the low 32 bits
// of the SteamID64).
static std::vector<std::wstring> SteamUsers(const std::wstring& steam, const std::string& app) {
    std::vector<std::wstring> users;
    DWORD active = 0, size = sizeof active;
    if (g_steamArg.empty() &&
        RegGetValueW(HKEY_CURRENT_USER, L"Software\\Valve\\Steam\\ActiveProcess", L"ActiveUser", RRF_RT_REG_DWORD,
                     nullptr, &active, &size) == ERROR_SUCCESS &&
        active && FileExists(SteamConfig(steam, std::to_wstring(active)))) {
        Log(L"Steam account signed in: " + std::to_wstring(active));
        return {std::to_wstring(active)};
    }
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW((steam + L"\\userdata\\*").c_str(), &fd);
    if (h != INVALID_HANDLE_VALUE) {
        do {
            std::wstring n = fd.cFileName;
            if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) || n == L"." || n == L".." || n == L"0") continue;
            std::string s;
            std::vector<VdfTok> t;
            if (!ReadAll(SteamConfig(steam, n), s) || !VdfTokens(s, t)) continue;
            size_t apps = VdfApps(t);
            if (apps != kNone && VdfBlock(t, apps, app.c_str()) != kNone) users.push_back(n);
        } while (FindNextFileW(h, &fd));
        FindClose(h);
    }
    for (const std::wstring& u : users) Log(L"Steam account with the game: " + u);
    if (!users.empty()) return users;
    std::string s;
    std::vector<VdfTok> t;
    if (ReadAll(steam + L"\\config\\loginusers.vdf", s) && VdfTokens(s, t)) {
        size_t list = VdfBlock(t, kNone, "users");
        unsigned long long best = 0, bestTime = 0;
        for (size_t i = list == kNone ? t.size() : list + 1; i + 1 < t.size() && t[i].depth > t[list].depth; ++i) {
            if (t[i].type != '"' || t[i].depth != t[list].depth + 1 || t[i + 1].type != '{') continue;
            size_t ts = VdfKey(t, i + 1, "timestamp");
            unsigned long long when = ts != kNone && ts + 1 < t.size() ? _strtoui64(t[ts + 1].value.c_str(), nullptr, 10) : 0;
            unsigned long long id = _strtoui64(t[i].value.c_str(), nullptr, 10);
            if (id > 76561197960265728ULL && when >= bestTime) { best = id; bestTime = when; }
        }
        std::wstring id = best ? std::to_wstring(best - 76561197960265728ULL) : L"";
        if (!id.empty() && FileExists(SteamConfig(steam, id))) {
            Log(L"Steam account signed in last: " + id);
            users.push_back(id);
        }
    }
    return users;
}

// Starts a program as the signed-in user without administrator rights: the installer runs
// elevated, and Steam must not. Asks Explorer's desktop to start it.
static bool ShellRunUnelevated(const std::wstring& file, const std::wstring& args) {
    bool ok = false;
    IShellWindows* windows = nullptr;
    if (FAILED(CoCreateInstance(CLSID_ShellWindows, nullptr, CLSCTX_LOCAL_SERVER, IID_PPV_ARGS(&windows)))) return false;
    VARIANT loc, empty;
    VariantInit(&loc);
    VariantInit(&empty);
    loc.vt = VT_I4;
    loc.lVal = CSIDL_DESKTOP;
    long hwnd = 0;
    IDispatch* desk = nullptr;
    IServiceProvider* sp = nullptr;
    IShellBrowser* browser = nullptr;
    IShellView* view = nullptr;
    IDispatch* bg = nullptr;
    IShellFolderViewDual* folder = nullptr;
    IDispatch* appDisp = nullptr;
    IShellDispatch2* shell = nullptr;
    if (windows->FindWindowSW(&loc, &empty, SWC_DESKTOP, &hwnd, SWFO_NEEDDISPATCH, &desk) == S_OK && desk &&
        SUCCEEDED(desk->QueryInterface(IID_PPV_ARGS(&sp))) &&
        SUCCEEDED(sp->QueryService(SID_STopLevelBrowser, IID_PPV_ARGS(&browser))) &&
        SUCCEEDED(browser->QueryActiveShellView(&view)) &&
        SUCCEEDED(view->GetItemObject(SVGIO_BACKGROUND, IID_PPV_ARGS(&bg))) &&
        SUCCEEDED(bg->QueryInterface(IID_PPV_ARGS(&folder))) && SUCCEEDED(folder->get_Application(&appDisp)) &&
        SUCCEEDED(appDisp->QueryInterface(IID_PPV_ARGS(&shell)))) {
        BSTR f = SysAllocString(file.c_str());
        VARIANT a;
        VariantInit(&a);
        a.vt = VT_BSTR;
        a.bstrVal = SysAllocString(args.c_str());
        ok = SUCCEEDED(shell->ShellExecute(f, a, empty, empty, empty));
        VariantClear(&a);
        SysFreeString(f);
    }
    for (IUnknown* u : std::initializer_list<IUnknown*>{shell, appDisp, folder, bg, view, browser, sp, desk, windows})
        if (u) u->Release();
    Log(L"started unelevated: \"" + file + L"\" " + args + (ok ? L"" : L" FAILED"));
    return ok;
}

static bool WaitSteamExit(void*) {
    for (int i = 0; i < 90; ++i) {
        if (!ProcessRunning(L"steam.exe")) return true;
        Sleep(500);
    }
    return false;
}

static bool CloseSteam(const std::wstring& steamExe) {
    ShellRunUnelevated(steamExe, L"-shutdown");
    for (;;) {
        if (RunBusy(T(L"Закрываю Steam...", L"Closing Steam..."), WaitSteamExit, nullptr)) {
            Log(L"Steam closed");
            Sleep(1000);
            return true;
        }
        int r = Ask(T(L"Steam не закрылся. Закройте его сами: в окне Steam меню Steam, пункт «Выход». Потом нажмите «Повторить».",
                      L"Steam did not close. Close it yourself (Steam menu, Exit), then press Retry."),
                    MB_RETRYCANCEL | MB_ICONWARNING, IDCANCEL);
        if (r != IDRETRY) return false;
    }
}

static bool SetSteamLaunch(const std::wstring& steam, const std::wstring& id, const std::string& value, std::wstring& err) {
    std::wstring file = SteamConfig(steam, id);
    std::string s;
    if (!ReadAll(file, s)) { err = ErrText(GetLastError()); return false; }
    if (!VdfSetLaunch(s, kSteamApp, value)) { err = T(L"файл настроек Steam не распознан", L"the Steam settings file was not understood"); return false; }
    if (!Backup(file, file + kBackupSuffix)) { err = T(L"не удалось сделать копию файла настроек Steam", L"could not back up the Steam settings file"); return false; }
    if (!WriteText(file, s, err)) return false;
    Log(L"Steam account " + id + L" launch options set: " + Widen(value));
    return true;
}

static LaunchOpt SteamLaunchOf(const std::wstring& steam, const std::wstring& id) {
    std::string s;
    LaunchOpt cur;
    if (ReadAll(SteamConfig(steam, id), s)) cur = VdfLaunch(s, kSteamApp);
    Log(L"Steam account " + id + (cur.ok ? L" launch options: \"" + Widen(cur.value) + L"\"" : L": settings not understood"));
    return cur;
}

static bool SkipsLauncher(const LaunchOpt& cur) {
    return cur.ok && Lower(Widen(cur.value)).find(Widen(kSkipLauncher)) != std::wstring::npos;
}

// --skip-launcher among the game's own arguments, keeping whatever options the player had
// (after %command% when they use it).
static std::string MergeLaunch(const std::string& before) {
    if (before.find_first_not_of(" \t") == std::string::npos) return kSkipLauncher;
    size_t c = before.find("%command%");
    if (c != std::string::npos) return before.substr(0, c + 9) + " " + kSkipLauncher + before.substr(c + 9);
    return before + " " + kSkipLauncher;
}

// The game is in a Steam library: <library>\steamapps\common\<folder> with
// steamapps\appmanifest_1086940.acf.
static bool SteamCopy(const Paths& p) {
    std::wstring common = Parent(p.game), lib = Parent(common);
    return Lower(FileName(common)) == L"common" && Lower(FileName(lib)) == L"steamapps" &&
           FileExists(lib + L"\\appmanifest_" + Widen(kSteamApp) + L".acf");
}

static void SteamLaunchOption(const Paths& p, const Record& old, std::string& record, std::wstring& report) {
    std::vector<std::wstring> changed = old.steamLaunch;
    auto finish = [&]() {
        for (const std::wstring& l : changed) record += "steamlaunch=" + Narrow(l) + "\r\n";
    };
    if (!SteamCopy(p)) {
        Log(L"Steam launch option: not a Steam copy");
        return finish();
    }
    std::wstring steam = SteamFolder(), steamExe = steam + L"\\steam.exe";
    std::wstring byHand = T(L" Это можно сделать вручную: в Steam откройте свойства игры, раздел «Общие», и в поле «Параметры запуска» впишите: ",
                            L" You can do it by hand: in Steam open the game's properties, General, and type into Launch options: ") +
                          Widen(kSkipLauncher);
    std::vector<std::wstring> users = SteamUsers(steam, kSteamApp);
    std::vector<std::pair<std::wstring, std::string>> todo;
    auto plan = [&]() {
        todo.clear();
        int understood = 0;
        for (const std::wstring& id : users) {
            LaunchOpt cur = SteamLaunchOf(steam, id);
            if (!cur.ok) continue;
            ++understood;
            if (!SkipsLauncher(cur)) todo.push_back({id, cur.value});
        }
        return understood;
    };
    if (users.empty() || plan() == 0) {
        report += T(L"\n- не удалось найти настройки Steam, игра будет запускаться через лаунчер Larian.",
                    L"\n- Steam's settings were not found, the game starts through Larian's launcher.") + byHand;
        return finish();
    }
    if (todo.empty()) {
        report += T(L"\n- Steam запускает игру сразу, без лаунчера Larian", L"\n- Steam starts the game directly, without Larian's launcher");
        return finish();
    }
    bool running = g_steamArg.empty() && ProcessRunning(L"steam.exe");
    if (running && g_auto) {
        Log(L"Steam launch option skipped: Steam is running (auto mode)");
        report += T(L"\n- параметры запуска в Steam не изменены: Steam открыт", L"\n- Steam launch options unchanged: Steam is open");
        return finish();
    }
    int r = Ask(T(L"Запускать игру из Steam сразу, без лаунчера Larian?\n\nСейчас Steam сначала открывает лаунчер Larian, и в нём нужно найти кнопку «Играть». Установщик впишет в свойства игры в Steam параметр запуска ",
                  L"Start the game from Steam directly, without Larian's launcher?\n\nSteam now opens Larian's launcher first, where you have to find the Play button. The installer puts the launch option ") +
                    Widen(kSkipLauncher) +
                    T(L", с ним Steam сразу запускает саму игру. Копия файла настроек Steam сохранится как localconfig.vdf.before-bg3access.",
                      L" into the game's properties in Steam; with it Steam starts the game itself. The Steam settings file is backed up as localconfig.vdf.before-bg3access.") +
                    (running ? T(L"\n\nSteam сейчас открыт. Чтобы изменить его настройки, установщик закроет Steam, а потом откроет снова.",
                                 L"\n\nSteam is open now. To change its settings the installer closes Steam and then opens it again.")
                             : L""),
                MB_YESNO | MB_ICONQUESTION, IDYES);
    if (r != IDYES) {
        report += T(L"\n- Steam по-прежнему запускает игру через лаунчер Larian", L"\n- Steam still starts the game through Larian's launcher");
        return finish();
    }
    if (running && !CloseSteam(steamExe)) {
        report += T(L"\n- параметры запуска в Steam не изменены: Steam не закрылся.", L"\n- Steam launch options unchanged: Steam did not close.") + byHand;
        return finish();
    }
    plan();  // again: Steam wrote its settings as it closed
    std::wstring failed;
    for (const auto& c : todo) {
        std::wstring err;
        if (SetSteamLaunch(steam, c.first, MergeLaunch(c.second), err)) {
            std::wstring prefix = c.first + L"|";
            bool known = false;  // the first value before stays (a later run sees ours)
            for (const std::wstring& l : changed) known = known || l.compare(0, prefix.size(), prefix) == 0;
            if (!known) changed.push_back(prefix + Widen(c.second));
        } else {
            Log(L"Steam account " + c.first + L" launch options FAILED: " + err);
            failed += L" " + err;
        }
    }
    if (failed.empty())
        report += T(L"\n- Steam будет запускать игру сразу, без лаунчера Larian", L"\n- Steam will start the game directly, without Larian's launcher");
    else
        report += T(L"\n- не удалось изменить параметры запуска в Steam:", L"\n- could not change the Steam launch options:") + failed + L"." + byHand;
    if (running && !ShellRunUnelevated(steamExe, L""))
        report += T(L"\n- Steam закрыт, откройте его снова сами", L"\n- Steam is closed, open it again yourself");
    finish();
}

// ---------------------------------------------------------------- a shortcut without the launcher

// A copy outside Steam (GOG and others) has no launch options to change, and its own
// shortcuts open Larian's launcher, whose window screen readers cannot read. The installer
// offers a desktop shortcut that runs Launcher\LariLauncher.exe --skip-launcher: the same
// command Steam runs with that launch option, so the launcher starts the game at once.
static const wchar_t kShortcutName[] = L"Baldur's Gate 3 (BG3 Access).lnk";

static std::wstring DesktopFolder() {
    if (!g_desktopArg.empty()) return g_desktopArg;
    PWSTR path = nullptr;
    std::wstring out;
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_Desktop, 0, nullptr, &path))) out = path;
    CoTaskMemFree(path);
    return out;
}

static bool MakeShortcut(const std::wstring& link, const std::wstring& target, const std::wstring& args,
                         const std::wstring& dir, const std::wstring& icon, std::wstring& err,
                         const std::wstring& description = L"Baldur's Gate 3 without Larian's launcher (BG3 Access)") {
    IShellLinkW* sl = nullptr;
    HRESULT hr = CoCreateInstance(CLSID_ShellLink, nullptr, CLSCTX_INPROC_SERVER, IID_IShellLinkW, (void**)&sl);
    if (FAILED(hr)) { err = L"ShellLink " + std::to_wstring((unsigned)hr); return false; }
    sl->SetPath(target.c_str());
    sl->SetArguments(args.c_str());
    sl->SetWorkingDirectory(dir.c_str());
    if (!icon.empty()) sl->SetIconLocation(icon.c_str(), 0);
    sl->SetDescription(description.c_str());
    IPersistFile* pf = nullptr;
    hr = sl->QueryInterface(IID_IPersistFile, (void**)&pf);
    if (SUCCEEDED(hr)) {
        hr = pf->Save(link.c_str(), TRUE);
        pf->Release();
    }
    sl->Release();
    if (FAILED(hr)) { err = L"save " + std::to_wstring((unsigned)hr); return false; }
    return true;
}

static void LauncherShortcut(const Paths& p, const Record& old, std::string& record, std::wstring& report) {
    std::vector<std::wstring> made = old.shortcuts;
    auto finish = [&]() {
        for (const std::wstring& l : made) record += "shortcut=" + Narrow(l) + "\r\n";
    };
    std::wstring launcher = p.game + L"\\Launcher\\LariLauncher.exe";
    if (SteamCopy(p) || !FileExists(launcher)) {
        Log(SteamCopy(p) ? L"launcher shortcut: a Steam copy" : L"launcher shortcut: no launcher in " + launcher);
        return finish();
    }
    std::wstring desktop = DesktopFolder(), link = desktop + L"\\" + kShortcutName;
    if (desktop.empty()) {
        Log(L"launcher shortcut: no desktop folder");
        return finish();
    }
    bool ours = false;
    for (const std::wstring& l : made) ours = ours || Lower(l) == Lower(link);
    if (ours && FileExists(link)) {
        report += T(L"\n- на рабочем столе есть ярлык «Baldur's Gate 3 (BG3 Access)»: он запускает игру сразу, без лаунчера Larian",
                    L"\n- the desktop shortcut \"Baldur's Gate 3 (BG3 Access)\" starts the game directly, without Larian's launcher");
        return finish();
    }
    int r = Ask(T(L"Создать на рабочем столе ярлык, который запускает игру сразу, без лаунчера Larian?\n\nЛаунчер Larian не читается программами экранного доступа, и в нём нужно найти кнопку «Играть». Ярлык «Baldur's Gate 3 (BG3 Access)» запустит лаунчер с параметром ",
                  L"Make a desktop shortcut that starts the game directly, without Larian's launcher?\n\nScreen readers cannot read Larian's launcher, where you have to find the Play button. The shortcut \"Baldur's Gate 3 (BG3 Access)\" runs the launcher with ") +
                    std::wstring(L"--skip-launcher") +
                    T(L", и он сразу откроет саму игру. Запускайте игру этим ярлыком.",
                      L", which opens the game itself at once. Start the game with this shortcut."),
                MB_YESNO | MB_ICONQUESTION, IDYES);
    if (r != IDYES) {
        report += T(L"\n- ярлык без лаунчера не создан: игра запускается через лаунчер Larian",
                    L"\n- no shortcut without the launcher: the game starts through Larian's launcher");
        return finish();
    }
    std::wstring err;
    std::wstring icon = FileExists(p.bin + L"\\bg3.exe") ? p.bin + L"\\bg3.exe" : p.bin + L"\\bg3_dx11.exe";
    if (MakeShortcut(link, launcher, L"--skip-launcher", p.game + L"\\Launcher", icon, err)) {
        Log(L"launcher shortcut made: " + link);
        if (!ours) made.push_back(link);
        report += T(L"\n- на рабочем столе создан ярлык «Baldur's Gate 3 (BG3 Access)»: он запускает игру сразу, без лаунчера Larian",
                    L"\n- the desktop shortcut \"Baldur's Gate 3 (BG3 Access)\" was made: it starts the game directly, without Larian's launcher");
    } else {
        Log(L"launcher shortcut FAILED: " + err);
        report += T(L"\n- не удалось создать ярлык без лаунчера: ", L"\n- could not make the shortcut without the launcher: ") + err;
    }
    finish();
}

// ---------------------------------------------------------------- the Trials of Tav set

// Trials of Tav - Reloaded (arenas of combat waves, a roguelike) and the mods it goes with
// come from Nexus Mods, which hands files only to a signed-in person. So the player
// downloads the archives; this installer finds them (in Downloads, or a folder the player
// picks), puts their .pak files in Mods, and makes two desktop shortcuts that switch the set
// on and off in modsettings.lsx while the game is closed. BG3Access and every other mod stay.
// The shortcuts run BG3Access-ModSet.exe: this source built with MODSET_ONLY and without the
// administrator request (build-setup.ps1 carries it as resource 102), copied to the mod's
// folder. Load order (the paks' meta.lsx, 2026-11-29, and the Trials page): MCM is a library,
// first; both spell mods merge into Expansion's level-20 lists, so Expansion before them;
// Spells of Exandria and Trials depend on Advanced Tabletop Spells; Trials last. A new mod of
// the set is one more line here, in its place in the order.
struct SetMod { int nexus; const char* uuid; const wchar_t* name; bool required; };
static const SetMod kTrialsSet[] = {
    {9162, "755a8a72-407f-4f0d-9a33-274ac0f0b53d", L"Mod Configuration Menu", false},
    {279, "a2c4b0fc-e745-41df-81b7-fa53950d86a0", L"Expansion", false},
    {24088, "2c92a4e4-a565-a60d-df27-120fbe28dce4", L"Level 9 Hotbar Slots", false},
    {14429, "fa49db03-caa7-49c8-7c76-e6c38b60267a", L"Advanced Tabletop Spells", true},
    {18441, "a27fdbe3-4d1a-641d-d05f-1ba4ee529da8", L"Spells of Exandria", false},
    {14430, "e6f0c417-36f9-42d6-9617-fd7fe2efd626", L"Trials of Tav - Reloaded", true},
};
static const size_t kSetCount = sizeof kTrialsSet / sizeof kTrialsSet[0];
static const wchar_t kModSetExe[] = L"BG3Access-ModSet.exe";
static const wchar_t kAsideSuffixPak[] = L".old";  // an older pak of a set mod, kept out of the game's sight

static std::wstring ModSetExePath(const Paths& p) { return p.loose + L"\\" + kModSetExe; }
static std::wstring ModsDir(const Paths& p) { return p.appData + L"\\Mods"; }
// The folder the player last chose for the Trials archives.
static std::wstring TrialsFolderFile(const Paths& p) { return p.loose + L"\\trials-folder.txt"; }

static std::wstring NexusPage(int id) {
    return L"https://www.nexusmods.com/baldursgate3/mods/" + std::to_wstring(id) + L"?tab=files";
}

// The switch the shortcuts run, written out of this exe.
static bool WriteModSetExe(const Paths& p, std::wstring& err) {
    HRSRC r = FindResourceW(nullptr, MAKEINTRESOURCEW(102), MAKEINTRESOURCEW(10));  // 10: RT_RCDATA
    HGLOBAL g = r ? LoadResource(nullptr, r) : nullptr;
    const char* data = g ? (const char*)LockResource(g) : nullptr;
    if (!data) { err = L"the switch is not built into this installer"; return false; }
    MakeDirs(p.loose);
    return WriteAll(ModSetExePath(p), data, SizeofResource(nullptr, r), err);
}

// A mod's own entry in its meta.lsx: the ModuleInfo node. The Dependencies node before it
// names other modules with the same attributes (Trials names Advanced Tabletop Spells).
static std::string ModuleInfo(const std::string& meta) {
    size_t at = meta.find("<node id=\"ModuleInfo\"");
    return at == std::string::npos ? "" : meta.substr(at);
}

struct PakMod { std::wstring path; std::string info; long long version = 0; };

static bool ReadPakMod(const std::wstring& pak, PakMod& out) {
    std::string meta;
    std::wstring err;
    if (!PakFile(pak, "Mods/*/meta.lsx", meta, err)) return false;
    out.path = pak;
    out.info = ModuleInfo(meta);
    out.version = _atoi64(LsxAttr(out.info, "Version64").c_str());
    return !LsxAttr(out.info, "UUID").empty() && !LsxAttr(out.info, "Folder").empty();
}

static int SetIndex(const std::string& uuid) {
    for (size_t i = 0; i < kSetCount; ++i)
        if (_stricmp(uuid.c_str(), kTrialsSet[i].uuid) == 0) return (int)i;
    return -1;
}

// "2.3.5.1" from Version64 (major << 55 | minor << 47 | revision << 31 | build).
static std::wstring ModVersion(long long v) {
    unsigned long long u = (unsigned long long)v;
    return std::to_wstring(u >> 55) + L"." + std::to_wstring((u >> 47) & 0xFF) + L"." + std::to_wstring((u >> 31) & 0xFFFF) +
           L"." + std::to_wstring(u & 0x7FFFFFFF);
}

static std::vector<std::wstring> FilesMatching(const std::wstring& dir, const wchar_t* pattern) {
    std::vector<std::wstring> out;
    if (!SafeDir(dir)) return out;
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW((dir + L"\\" + pattern).c_str(), &fd);
    if (h == INVALID_HANDLE_VALUE) return out;
    do {
        if (!(fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY)) out.push_back(dir + L"\\" + fd.cFileName);
    } while (FindNextFileW(h, &fd));
    FindClose(h);
    return out;
}

// The set's paks in Mods, by place in kTrialsSet (the newest when one is there twice).
static void InstalledSet(const Paths& p, std::vector<PakMod>& have) {
    have.assign(kSetCount, PakMod());
    for (const std::wstring& pak : FilesMatching(ModsDir(p), L"*.pak")) {
        PakMod m;
        if (!ReadPakMod(pak, m)) continue;
        int i = SetIndex(LsxAttr(m.info, "UUID"));
        if (i >= 0 && (have[i].path.empty() || m.version > have[i].version)) have[i] = m;
    }
}

// The Nexus id in a downloaded file's name, standing alone: Nexus names a manual download
// "<file name> <mod id> <version> <date> <hash>.zip" (2026) or "<name>-<mod id>-<version>-<time>.zip".
static bool HasNexusId(const std::wstring& name, int id) {
    std::wstring n = std::to_wstring(id);
    for (size_t at = name.find(n); at != std::wstring::npos; at = name.find(n, at + 1)) {
        bool before = at == 0 || name[at - 1] < L'0' || name[at - 1] > L'9';
        bool after = at + n.size() >= name.size() || name[at + n.size()] < L'0' || name[at + n.size()] > L'9';
        if (before && after) return true;
    }
    return false;
}

struct TrialsJob {
    Paths p;
    std::vector<std::wstring> folders;
    std::vector<PakMod> have;
    std::vector<std::wstring> added, failed;
    bool noArchiver = false;  // a 7z or rar failed, and neither 7-Zip nor WinRAR is here
};

static bool ArchiverAllowed(const wchar_t* name) {
    return g_archiversArg == L"*" || (L"," + Lower(g_archiversArg) + L",").find(L"," + std::wstring(name) + L",") != std::wstring::npos;
}

// 7-Zip's console program: from 7-Zip's registry entry, else Program Files.
static std::wstring SevenZipExe() {
    if (!ArchiverAllowed(L"7zip")) return L"";
    for (HKEY root : {HKEY_LOCAL_MACHINE, HKEY_CURRENT_USER})
        for (REGSAM view : {(REGSAM)KEY_WOW64_64KEY, (REGSAM)KEY_WOW64_32KEY})
            for (const wchar_t* value : {L"Path64", L"Path"}) {
                std::wstring d = RegString(root, L"SOFTWARE\\7-Zip", value, view);
                if (d.empty()) continue;
                if (d.back() != L'\\') d += L'\\';
                if (FileExists(d + L"7z.exe")) return d + L"7z.exe";
            }
    for (const wchar_t* pf : {L"ProgramW6432", L"ProgramFiles", L"ProgramFiles(x86)"})
        if (!Env(pf).empty() && FileExists(Env(pf) + L"\\7-Zip\\7z.exe")) return Env(pf) + L"\\7-Zip\\7z.exe";
    return L"";
}

// WinRAR.exe, which unpacks rar, 7z and zip without a window (-ibck).
static std::wstring WinRarExe() {
    if (!ArchiverAllowed(L"winrar")) return L"";
    for (REGSAM view : {(REGSAM)KEY_WOW64_64KEY, (REGSAM)KEY_WOW64_32KEY})
        for (const wchar_t* value : {L"exe64", L"exe32"}) {
            std::wstring e = RegString(HKEY_LOCAL_MACHINE, L"SOFTWARE\\WinRAR", value, view);
            if (!e.empty() && FileExists(e)) return e;
        }
    for (const wchar_t* pf : {L"ProgramW6432", L"ProgramFiles", L"ProgramFiles(x86)"})
        if (!Env(pf).empty() && FileExists(Env(pf) + L"\\WinRAR\\WinRAR.exe")) return Env(pf) + L"\\WinRAR\\WinRAR.exe";
    return L"";
}

// The end of what a program wrote to its output file, on one line, for the log.
static std::wstring OutputTail(const std::wstring& path) {
    std::string s;
    if (!ReadAll(path, s)) return L"";
    if (s.size() > 400) s = s.substr(s.size() - 400);
    int n = MultiByteToWideChar(CP_OEMCP, 0, s.data(), (int)s.size(), nullptr, 0);
    std::wstring w(n, L'\0');
    if (n) MultiByteToWideChar(CP_OEMCP, 0, s.data(), (int)s.size(), &w[0], n);
    std::wstring out;
    for (wchar_t c : w) {
        if (c == L'\r' || c == L'\n' || c == L'\t') c = L' ';
        if (c == L' ' && (out.empty() || out.back() == L' ')) continue;
        out += c;
    }
    while (!out.empty() && out.back() == L' ') out.pop_back();
    return out;
}

// Unpacks a downloaded archive into dir. Windows' own tar.exe reads zip everywhere, but 7z and
// rar only on Windows 11: Windows 10's has no LZMA (a tester's two 7z, 2026-12-14). So zip:
// tar, then 7-Zip, then WinRAR; 7z and rar: 7-Zip, WinRAR, then tar. noArchiver is set when
// a 7z or rar fails with neither 7-Zip nor WinRAR here.
static bool UnpackArchive(const std::wstring& archive, const std::wstring& dir, std::wstring& err, bool& noArchiver) {
    std::wstring l = Lower(archive);
    bool zip = l.size() > 4 && l.compare(l.size() - 4, 4, L".zip") == 0;
    std::wstring tar = L"\"" + Env(L"SystemRoot") + L"\\System32\\tar.exe\" -x -f \"" + archive + L"\" -C \"" + dir + L"\"";
    std::wstring seven = SevenZipExe(), rar = WinRarExe();
    std::vector<std::pair<std::wstring, std::wstring>> tries;  // the program's name, its command line
    if (zip) tries.push_back({L"tar.exe", tar});
    if (!seven.empty()) tries.push_back({L"7z.exe", L"\"" + seven + L"\" x -y -bso0 -bsp0 \"-o" + dir + L"\" \"" + archive + L"\""});
    if (!rar.empty()) tries.push_back({L"WinRAR.exe", L"\"" + rar + L"\" x -ibck -inul -y \"" + archive + L"\" \"" + dir + L"\\\""});
    if (!zip && ArchiverAllowed(L"tar")) tries.push_back({L"tar.exe", tar});
    std::wstring out = WorkDir() + L"\\unpack-output.txt";
    err.clear();
    for (const auto& t : tries) {
        DeleteTree(dir);
        MakeDirs(dir);
        std::wstring e;
        bool ok = RunHidden(t.second, L"", 300000, t.first.c_str(), e, out);
        std::wstring said = OutputTail(out);
        DeleteFileW(out.c_str());
        if (ok) return true;
        if (!said.empty()) Log(t.first + L" said: " + said);
        err += (err.empty() ? L"" : L"; ") + e + (said.empty() ? L"" : L" (" + said + L")");
    }
    if (tries.empty()) err = L"no program here unpacks it";
    if (!zip && seven.empty() && rar.empty()) noArchiver = true;
    return false;
}

// Takes a pak of the set into Mods when it is newer than the one there (an older copy under
// another name is set aside as .old, or the game would load the mod twice). Paks are told by
// their UUID, never by name. from says where it came from.
static void TakeSetPak(TrialsJob* j, const std::wstring& pak, const std::wstring& from) {
    PakMod m;
    if (!ReadPakMod(pak, m)) return;
    int i = SetIndex(LsxAttr(m.info, "UUID"));
    if (i < 0) return;
    PakMod& had = j->have[i];
    if (!had.path.empty() && had.version >= m.version) {
        Log(L"trials: " + std::wstring(kTrialsSet[i].name) + L" " + ModVersion(m.version) + L" from " + from + L": Mods has " +
            ModVersion(had.version));
        return;
    }
    std::wstring dest = ModsDir(j->p) + L"\\" + FileName(pak);
    MakeDirs(ModsDir(j->p));
    if (!had.path.empty() && Lower(had.path) != Lower(dest))
        Log((MoveFileExW(had.path.c_str(), (had.path + kAsideSuffixPak).c_str(), MOVEFILE_REPLACE_EXISTING) ? L"trials: set aside "
                                                                                                             : L"trials: set aside FAILED ") +
            had.path);
    if (!CopyFileW(m.path.c_str(), dest.c_str(), FALSE)) {
        Log(L"trials: copy FAILED " + dest + L": " + ErrText(GetLastError()));
        j->failed.push_back(FileName(from));
        return;
    }
    Log(L"trials: copied " + dest + L" from " + from + L" (" + ModVersion(m.version) + L")");
    m.path = dest;
    had = m;
    j->added.push_back(std::wstring(kTrialsSet[i].name) + L" " + ModVersion(m.version));
}

// Looks through the folders with their subfolders (a player may keep each mod in a folder of
// its own): takes the set's paks lying there unpacked (by any program), and unpacks every
// archive whose name holds a Nexus id of the set and takes the set's paks from it.
static bool SetScanWork(void* arg) {
    auto* j = (TrialsJob*)arg;
    InstalledSet(j->p, j->have);
    std::wstring work = WorkDir() + L"\\trials", mods = Lower(ModsDir(j->p));
    int n = 0;
    for (const std::wstring& folder : j->folders) {
        std::vector<std::wstring> all, archives, paks;
        ListFiles(folder, L"", all);
        for (const std::wstring& rel : all) {
            std::wstring l = Lower(rel);
            for (const wchar_t* ext : {L".zip", L".7z", L".rar", L".pak"}) {
                size_t len = wcslen(ext);
                if (l.size() <= len || l.compare(l.size() - len, len, ext) != 0) continue;
                (wcscmp(ext, L".pak") == 0 ? paks : archives).push_back(folder + L"\\" + rel);
            }
        }
        for (const std::wstring& pak : paks) {
            if (g_cancel) return false;
            if (Lower(Parent(pak)) != mods) TakeSetPak(j, pak, pak);
        }
        for (const std::wstring& archive : archives) {
            bool wanted = false;
            for (const SetMod& m : kTrialsSet) wanted = wanted || HasNexusId(FileName(archive), m.nexus);
            if (!wanted) continue;
            if (g_cancel) return false;
            std::wstring dir = work + L"\\" + std::to_wstring(n++), err;
            if (!UnpackArchive(archive, dir, err, j->noArchiver)) {
                Log(L"trials: could not unpack " + archive + L": " + err);
                j->failed.push_back(FileName(archive));
                continue;
            }
            std::vector<std::wstring> files;
            ListFiles(dir, L"", files);
            for (const std::wstring& f : files)
                if (f.size() > 4 && Lower(f.substr(f.size() - 4)) == L".pak") TakeSetPak(j, dir + L"\\" + f, FileName(archive));
        }
    }
    DeleteTree(work);
    return true;
}

// modsettings.lsx with the set's entries taken out and, when on, put back after every other
// mod in kTrialsSet's order: only the mods whose pak is in Mods. The list as it was before
// each switch stays beside it as modsettings.lsx.before-modset.
static bool ApplySet(const Paths& p, bool on, const std::vector<PakMod>& have, std::wstring& err) {
    std::string s;
    if (!ReadAll(p.settings, s)) {
        err = T(L"не удалось прочитать список модов игры: ", L"could not read the game's mod list: ") + ErrText(GetLastError());
        return false;
    }
    size_t from = 0, to = 0;
    for (const SetMod& m : kTrialsSet)
        while (ModEntryWith(s, "UUID", m.uuid, from, to)) s.erase(from, to - from);
    if (on)
        for (size_t i = 0; i < kSetCount; ++i)
            if (!have[i].path.empty() && !AddModEntry(s, have[i].info)) {
                err = T(L"список модов игры не распознан", L"the game's mod list was not understood");
                return false;
            }
    CopyFileW(p.settings.c_str(), (p.settings + L".before-modset").c_str(), FALSE);
    if (!WriteText(p.settings, s, err)) return false;
    Log(std::wstring(L"modsettings: Trials set ") + (on ? L"on" : L"off"));
    return true;
}

static std::wstring SetShortcutName(bool on) {
    return on ? T(L"BG3 испытания", L"BG3 Trials") : T(L"BG3 без испытаний", L"BG3 without Trials");
}

// What a Trials shortcut does: the set on or off, said in one message box.
static std::wstring ModSetSwitch(const Paths& p, bool on, bool& ok) {
    ok = false;
    if (!FileExists(p.settings)) return T(L"Не найден список модов игры: ", L"The game's mod list was not found: ") + p.settings;
    std::wstring running = GameRunning();
    if (!running.empty())
        return T(L"Игра запущена. Закройте Baldur's Gate 3 и откройте ярлык ещё раз: игра читает список модов только при запуске.",
                 L"The game is running. Close Baldur's Gate 3 and open the shortcut again: the game reads its mod list only when it starts.");
    std::vector<PakMod> have;
    InstalledSet(p, have);
    std::wstring missing, names;
    int count = 0;
    for (size_t i = 0; i < kSetCount; ++i) {
        if (have[i].path.empty()) {
            if (kTrialsSet[i].required) missing += (missing.empty() ? L"" : L", ") + std::wstring(kTrialsSet[i].name);
            continue;
        }
        ++count;
        names += (names.empty() ? L"" : L", ") + std::wstring(kTrialsSet[i].name);
    }
    if (on && !missing.empty())
        return T(L"В папке модов нет: ", L"The mods folder lacks: ") + missing +
               T(L". Запустите установщик BG3 Access и выберите «Испытания Trials of Tav».",
                 L". Run the BG3 Access installer and choose \"Trials of Tav\".");
    std::wstring err;
    if (!ApplySet(p, on, have, err)) return T(L"Набор испытаний не переключён: ", L"The Trials set was not switched: ") + err;
    ok = true;
    if (on)
        return T(L"Готово: набор испытаний включён, модов: ", L"Done: the Trials set is on, mods: ") + std::to_wstring(count) + L" (" + names + L").\n\n" +
               T(L"Запускайте игру. В новой игре Trials of Tav спросит «Start playing?»: ответьте Yes. В сюжетном сохранении отвечайте No, и сюжет останется прежним. Вернуться к игре без испытаний: ярлык «",
                 L"Start the game. In a new game Trials of Tav asks \"Start playing?\": answer Yes. In a story save answer No, and the story stays as it was. Back to the game without Trials: the shortcut \"") +
               SetShortcutName(false) + T(L"».", L"\".");
    return T(L"Готово: набор испытаний выключен. BG3 Access и другие моды остались включены, можно играть в сюжет. Сохранения, сделанные с испытаниями, могут требовать их моды.",
             L"Done: the Trials set is off. BG3 Access and the other mods stay on, ready for the story. Saves made with the Trials set may need its mods.");
}

static std::wstring DownloadsFolder() {
    if (!g_downloadsArg.empty()) return g_downloadsArg;
    PWSTR path = nullptr;
    std::wstring out;
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_Downloads, 0, nullptr, &path))) out = path;
    CoTaskMemFree(path);
    return out;
}

// The two desktop shortcuts, written into install.txt so removing the mod takes them away.
static void SetShortcuts(const Paths& p, std::wstring& report) {
    std::wstring err, desktop = DesktopFolder();
    if (!WriteModSetExe(p, err)) {
        Log(L"mod set switch FAILED: " + err);
        report += T(L"\n- не удалось создать ярлыки переключения: ", L"\n- could not make the switch shortcuts: ") + err;
        return;
    }
    if (desktop.empty()) {
        report += T(L"\n- не найден рабочий стол, ярлыки не созданы", L"\n- no desktop folder, no shortcuts made");
        return;
    }
    std::string rec;
    ReadAll(p.record, rec);
    std::wstring icon = FileExists(p.bin + L"\\bg3.exe") ? p.bin + L"\\bg3.exe" : p.bin + L"\\bg3_dx11.exe";
    std::wstring extra = g_appDataArg.empty() ? L"" : L" \"/appdata:" + g_appDataArg + L"\"";
    bool made = true;
    for (bool on : {true, false}) {
        std::wstring link = desktop + L"\\" + SetShortcutName(on) + L".lnk";
        std::wstring what = on ? L"Switch the Trials of Tav set on (BG3 Access)" : L"Switch the Trials of Tav set off (BG3 Access)";
        if (!MakeShortcut(link, ModSetExePath(p), std::wstring(L"/modset:") + (on ? L"on" : L"off") + extra, p.loose,
                          FileExists(icon) ? icon : L"", err, what)) {
            Log(L"set shortcut FAILED " + link + L": " + err);
            made = false;
            continue;
        }
        Log(L"set shortcut made: " + link);
        std::string line = "shortcut=" + Narrow(link) + "\r\n";
        if (Lower(Widen(rec)).find(Lower(Widen(line))) == std::wstring::npos) rec += line;
    }
    if (FileExists(p.record)) WriteText(p.record, rec, err);
    report += made ? T(L"\n- на рабочем столе ярлыки «", L"\n- desktop shortcuts \"") + SetShortcutName(true) + T(L"» и «", L"\" and \"") +
                         SetShortcutName(false) + T(L"»: они включают и выключают набор, когда игра закрыта",
                                                    L"\": they switch the set on and off while the game is closed")
                   : T(L"\n- не удалось создать ярлыки: ", L"\n- could not make the shortcuts: ") + err;
}

// The installer's "Trials of Tav" choice.
static std::wstring TrialsSetup(const Paths& p) {
    std::wstring head = T(L"Испытания Trials of Tav:", L"Trials of Tav:");
    // The folder the player keeps the downloaded archives in, asked first (subfolders
    // included) and remembered for the next run; Downloads the first time.
    std::string last;
    ReadAll(TrialsFolderFile(p), last);
    while (!last.empty() && (last.back() == '\r' || last.back() == '\n' || last.back() == ' ')) last.pop_back();
    std::wstring folder = !last.empty() && DirExists(Widen(last)) ? Widen(last) : DownloadsFolder();
    if (!g_auto) {
        std::wstring picked;
        if (!PickFolder(picked, T(L"Выберите папку, в которой лежат скачанные архивы модов испытаний или их распакованные файлы .pak. Вложенные папки тоже просматриваются",
                                  L"Choose the folder that holds the downloaded archives of the Trials mods or their unpacked .pak files. Its subfolders are searched too"),
                        folder))
            return head + T(L" отменено. Ничего не изменено.", L" cancelled. Nothing changed.");
        folder = picked;
    }
    std::wstring ferr;
    if (!folder.empty()) WriteText(TrialsFolderFile(p), Narrow(folder), ferr);
    std::vector<std::wstring> folders;
    if (!folder.empty()) folders.push_back(folder);
    std::vector<std::wstring> added, failed;
    bool noArchiver = false;
    std::vector<PakMod> have;
    enum { kGo = 301, kOpen = 302, kAgain = 303, kFolder = 304 };
    for (bool scan = true;;) {
        if (scan) {
            TrialsJob job;
            job.p = p;
            job.folders = folders;
            if (!RunBusy(T(L"Поиск и установка модов испытаний. Большие архивы распаковываются до минуты.",
                           L"Finding and installing the Trials mods. Big archives take up to a minute to unpack."),
                         SetScanWork, &job))
                return head + T(L" отменено.", L" cancelled.") +
                       (added.empty() ? L"" : T(L" Уже скопированы в папку Mods: ", L" Already copied into Mods: ") + added[0] + L"...");
            for (const std::wstring& a : job.added) added.push_back(a);
            failed = job.failed;  // each search tries every archive again
            noArchiver = job.noArchiver;
            have = job.have;
            scan = false;
        }
        std::wstring needed, optional;
        for (size_t i = 0; i < kSetCount; ++i) {
            if (!have[i].path.empty()) continue;
            std::wstring& to = kTrialsSet[i].required ? needed : optional;
            to += L"\n- " + std::wstring(kTrialsSet[i].name);
        }
        if (needed.empty() && optional.empty()) break;
        // The archives that would not open, of the mods still missing (told by the Nexus id
        // in the name), every one named.
        std::wstring unopened;
        std::vector<std::wstring> named;
        for (const std::wstring& f : failed) {
            bool missing = false;
            for (size_t i = 0; i < kSetCount; ++i) missing = missing || (have[i].path.empty() && HasNexusId(f, kTrialsSet[i].nexus));
            if (!missing || std::find(named.begin(), named.end(), f) != named.end()) continue;
            named.push_back(f);
            unopened += L"\n- " + f;
        }
        std::wstring text = (needed.empty() ? L"" : T(L"Обязательные, не найдены:", L"Required, not found:") + needed + L"\n") +
                            (optional.empty() ? L"" : T(L"Необязательные, не найдены:", L"Optional, not found:") + optional + L"\n") +
                            T(L"\nСкачайте их с Nexus Mods: на странице мода откройте вкладку Files и нажмите Manual download (нужна учётная запись Nexus). Положите архивы в папку ",
                              L"\nDownload them from Nexus Mods: on the mod's page open the Files tab and press Manual download (a Nexus account is needed). Put the archives in the folder ") +
                            (folders.empty() ? L"" : folders.back()) +
                            T(L" или в любую её вложенную папку. Распаковывать их не нужно, но можно: установщик найдёт и распакованные файлы .pak.",
                              L" or any folder inside it. No need to unpack them, but you may: the installer finds unpacked .pak files too.") +
                            (unopened.empty() ? L""
                             : T(L"\n\nНе удалось распаковать:", L"\n\nCould not unpack:") + unopened + L"\n" +
                                   (noArchiver ? T(L"Для архивов 7z и rar нужен архиватор: установите 7-Zip (сайт 7-zip.org) и нажмите «Искать снова». Или распакуйте их любым архиватором в эту же папку.",
                                                   L"Archives in 7z and rar need an archiver: install 7-Zip (7-zip.org) and press Search again. Or unpack them with any archiver into the same folder.")
                                               : T(L"Возможно, архив скачался не полностью: скачайте его снова. Или распакуйте его любым архиватором в эту же папку и нажмите «Искать снова».",
                                                   L"The archive may not have downloaded in full: download it again. Or unpack it with any archiver into the same folder and press Search again.")));
        std::vector<Choice> choices;
        if (needed.empty())
            choices.push_back({kGo, T(L"Продолжить без необязательных модов", L"Go on without the optional mods")});
        choices.push_back({kOpen, T(L"Открыть страницы этих модов на Nexus Mods\nОни откроются в браузере", L"Open these mods' pages on Nexus Mods\nThey open in the browser")});
        choices.push_back({kAgain, T(L"Искать снова\nКогда архивы скачаны", L"Search again\nOnce the archives are downloaded")});
        choices.push_back({kFolder, T(L"Моды лежат в другой папке\nВыбрать другую папку", L"The mods are in another folder\nChoose another folder")});
        int r = Choose(needed.empty() ? T(L"Не все моды набора найдены", L"Not every mod of the set was found")
                                      : T(L"Для испытаний нужны моды с Nexus Mods", L"The Trials need mods from Nexus Mods"),
                       text, choices, needed.empty() ? kGo : IDCANCEL);
        if (r == kGo) break;
        if (r == kOpen) {
            for (size_t i = 0; i < kSetCount; ++i)
                if (have[i].path.empty() && !g_auto && !ShellRunUnelevated(NexusPage(kTrialsSet[i].nexus), L""))
                    ShellExecuteW(nullptr, L"open", NexusPage(kTrialsSet[i].nexus).c_str(), nullptr, nullptr, SW_SHOWNORMAL);
            continue;
        }
        if (r == kAgain) { scan = true; continue; }
        if (r == kFolder) {
            std::wstring f;
            if (PickFolder(f, T(L"Выберите папку со скачанными архивами модов или их распакованными файлами .pak. Вложенные папки тоже просматриваются",
                                L"Choose the folder with the downloaded mod archives or their unpacked .pak files. Its subfolders are searched too"),
                           folders.empty() ? L"" : folders.back())) {
                folders.push_back(f);
                WriteText(TrialsFolderFile(p), Narrow(f), ferr);
                scan = true;
            }
            continue;
        }
        return head + T(L" отменено.", L" cancelled.") +
               (added.empty() ? T(L" Ничего не изменено.", L" Nothing changed.") : T(L" Моды, найденные до этого, уже скопированы в папку Mods.", L" The mods found so far are already in Mods."));
    }

    std::wstring report = head;
    for (size_t i = 0; i < kSetCount; ++i)
        if (!have[i].path.empty())
            report += L"\n- " + std::wstring(kTrialsSet[i].name) + L" " + ModVersion(have[i].version) + T(L" в папке Mods", L" in Mods");
    if (!added.empty()) report += T(L"\n- скопировано из архивов: ", L"\n- copied from the archives: ") + std::to_wstring(added.size());
    SetShortcuts(p, report);
    int r = Ask(T(L"Включить набор испытаний сейчас?\n\nПотом его включает ярлык «", L"Switch the Trials set on now?\n\nLater the shortcut \"") + SetShortcutName(true) +
                    T(L"», а выключает ярлык «", L"\" switches it on and \"") + SetShortcutName(false) +
                    T(L"». BG3 Access и другие моды остаются включены.", L"\" switches it off. BG3 Access and the other mods stay on."),
                MB_YESNO | MB_ICONQUESTION, IDYES);
    std::wstring err;
    if (r == IDYES) {
        report += ApplySet(p, true, have, err) ? T(L"\n- набор включён", L"\n- the set is on") : T(L"\n- набор не включён: ", L"\n- the set is not on: ") + err;
        report += T(L"\nЗапустите игру и начните новую игру. Trials of Tav спросит «Start playing?»: ответьте Yes. В сюжетном сохранении отвечайте No.",
                    L"\nStart the game and begin a new game. Trials of Tav asks \"Start playing?\": answer Yes. In a story save answer No.");
    } else {
        report += T(L"\n- набор пока выключен", L"\n- the set stays off for now");
    }
    return report;
}

// ---------------------------------------------------------------- what the old installer left

// Releases 0.1-0.6 (removed 2026-12-02) installed the mod as a graft into the game's
// Data\Mods\GustavX\ScriptExtender (with "ModTable": "BG3Access") and a PowerShell speech
// companion started at logon (task "BG3Access Speech", Startup\BG3 Access Speech.vbs,
// files in %LOCALAPPDATA%\BG3Access). The graft would load the mod a second time beside
// the pak; the companion would speak a second time.
static void CleanOldInstall(const Paths& p, std::wstring& report) {
    std::wstring graftSe = p.graft + L"\\ScriptExtender", config = graftSe + L"\\Config.json";
    std::string cfg;
    if (ReadAll(config, cfg) && cfg.find("\"BG3Access\"") != std::string::npos) {
        DeleteTree(graftSe);
        for (const wchar_t* lang : {L"English", L"Russian"}) {
            std::wstring dir = p.graft + L"\\Localization\\" + lang, f = dir + L"\\BG3Access.xml";
            if (FileExists(f)) Log((DeleteFileW(f.c_str()) ? L"deleted " : L"delete FAILED ") + f);
            RemoveDirectoryW(dir.c_str());
        }
        RemoveDirectoryW((p.graft + L"\\Localization").c_str());
        RemoveDirectoryW(p.graft.c_str());  // only when empty
        RemoveDirectoryW((p.data + L"\\Mods").c_str());
        Log(L"old graft removed: " + graftSe);
        report += T(L"\n- убрана старая установка мода из папки игры (Data\\Mods\\GustavX)",
                    L"\n- the old mod install in the game folder (Data\\Mods\\GustavX) was removed");
    }
    if (!g_appDataArg.empty()) return;  // tests: nothing of the real user is touched
    bool companion = false;
    std::wstring err;
    if (RunHidden(L"\"" + Env(L"SystemRoot") + L"\\System32\\schtasks.exe\" /Query /TN \"BG3Access Speech\"", L"", 30000,
                  L"schtasks query", err)) {
        companion = true;
        RunHidden(L"\"" + Env(L"SystemRoot") + L"\\System32\\schtasks.exe\" /Delete /TN \"BG3Access Speech\" /F", L"", 30000,
                  L"schtasks delete", err);
    }
    PWSTR startup = nullptr;
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_Startup, 0, nullptr, &startup))) {
        std::wstring vbs = std::wstring(startup) + L"\\BG3 Access Speech.vbs";
        if (FileExists(vbs)) {
            companion = true;
            Log((DeleteFileW(vbs.c_str()) ? L"deleted " : L"delete FAILED ") + vbs);
        }
    }
    CoTaskMemFree(startup);
    std::wstring old = Env(L"LOCALAPPDATA") + L"\\BG3Access";
    if (FileExists(old + L"\\speak.ps1")) {
        companion = true;
        DeleteTree(old);
        Log(L"old speech companion files removed: " + old);
    }
    if (companion)
        report += T(L"\n- отключена старая программа озвучки из прошлых версий; если мод говорит дважды, перезагрузите компьютер",
                    L"\n- the old speech companion of earlier versions is switched off; if the mod speaks twice, restart the computer");
}

// ---------------------------------------------------------------- Larian's mod policy
//
// The game loads no mod at all until the profile has accepted Larian's modding terms and
// privacy policy (proven 2026-12-04: with the flag at 0 our Script Extender was in the process
// and no mod's code ran). The game asks only in its own Mod Manager (ModBrowserSplashScreen),
// and the mod cannot read that page because it is not loaded yet. The flag lives in
// PlayerProfiles\Public\config.lsf: region Config, a ConfigEntry per setting (MapKey
// FixedString, Type int32, Value int32), entry WasLarianModPolicyAccepted.
//
// LSF version 6/7 as the game writes it (uncompressed): "LSOF", uint32 version, uint64 engine
// version, then uint32 pairs (uncompressed, on disk) for strings, keys, nodes, attributes and
// values, a compression byte, 3 bytes, uint32 sibling data; the sections follow in the order
// strings, nodes, attributes, values, keys. Strings: uint32 bucket count, per bucket uint16
// count, per string uint16 length and the bytes; a name is (bucket << 16) | index. Nodes (16
// bytes): name, parent, next sibling, first attribute. Attributes (16 bytes): name, type |
// length << 6, next attribute, value offset. Keys (8 bytes): node, key name. The game reads
// any bucket placement (LSLib's random one loaded fine).

static const char kPolicyKey[] = "WasLarianModPolicyAccepted";

static uint32_t U32(const std::string& s, size_t at) { uint32_t v; memcpy(&v, s.data() + at, 4); return v; }
static void PutU32(std::string& s, size_t at, uint32_t v) { memcpy(&s[at], &v, 4); }
static void AddU32(std::string& s, uint32_t v) { s.append((const char*)&v, 4); }

// An integer setting of config.lsf: its value, kConfigMissing when the profile has no entry for
// it, or -1 when the file is not understood. With want, the file is changed to hold that value
// (the entry's value set, or the entry added) unless it holds it already.
static const int kConfigMissing = -2;
static int ConfigInt(std::string& file, const char* setting, const uint32_t* want, std::wstring& err) {
    if (file.size() < 64 || file.compare(0, 4, "LSOF") != 0) { err = L"not LSOF"; return -1; }
    uint32_t version = U32(file, 4);
    if (version < 6 || version > 7) { err = L"LSF version " + std::to_wstring(version); return -1; }
    // Metadata from offset 16: strings, keys, nodes, attributes, values (uncompressed, on disk).
    uint32_t size[5], disk[5];
    for (int i = 0; i < 5; ++i) { size[i] = U32(file, 16 + i * 8); disk[i] = U32(file, 20 + i * 8); }
    if (disk[0] || disk[1] || disk[2] || disk[3] || disk[4] || (unsigned char)file[56] != 0) { err = L"compressed"; return -1; }
    if (U32(file, 60) != 1) { err = L"no sibling data"; return -1; }
    // File order: strings, nodes, attributes, values, keys.
    const int order[5] = {0, 2, 3, 4, 1};
    std::string sec[5];
    size_t pos = 64;
    for (int k : order) {
        if (pos + size[k] > file.size()) { err = L"truncated"; return -1; }
        sec[k] = file.substr(pos, size[k]);
        pos += size[k];
    }
    std::string& strings = sec[0];
    std::string& keys = sec[1];
    std::string& nodes = sec[2];
    std::string& attrs = sec[3];
    std::string& values = sec[4];
    if (nodes.size() % 16 || attrs.size() % 16 || keys.size() % 8 || strings.size() < 4) { err = L"bad sections"; return -1; }

    // Names.
    std::vector<std::pair<uint32_t, std::string>> names;
    size_t at = 4;
    uint32_t buckets = U32(strings, 0);
    for (uint32_t b = 0; b < buckets; ++b) {
        if (at + 2 > strings.size()) { err = L"bad strings"; return -1; }
        unsigned count = (unsigned char)strings[at] | ((unsigned char)strings[at + 1] << 8);
        at += 2;
        for (unsigned i = 0; i < count; ++i) {
            if (at + 2 > strings.size()) { err = L"bad strings"; return -1; }
            unsigned len = (unsigned char)strings[at] | ((unsigned char)strings[at + 1] << 8);
            at += 2;
            if (at + len > strings.size()) { err = L"bad strings"; return -1; }
            names.push_back({(b << 16) | i, strings.substr(at, len)});
            at += len;
        }
    }
    auto nameId = [&](const char* s, uint32_t& id) {
        for (const auto& n : names) if (n.second == s) { id = n.first; return true; }
        return false;
    };
    uint32_t nConfig, nEntry, nMapKey, nType, nValue;
    if (!nameId("Config", nConfig)) { err = L"no Config"; return -1; }

    size_t nodeCount = nodes.size() / 16, attrCount = attrs.size() / 16;
    int config = -1;
    for (size_t i = 0; i < nodeCount && config < 0; ++i)
        if (U32(nodes, i * 16) == nConfig && (int32_t)U32(nodes, i * 16 + 4) == -1) config = (int)i;
    if (config < 0) { err = L"no Config node"; return -1; }

    bool haveEntry = nameId("ConfigEntry", nEntry), haveMapKey = nameId("MapKey", nMapKey),
         haveType = nameId("Type", nType), haveValue = nameId("Value", nValue);
    int last = -1;
    if (haveEntry && haveMapKey && haveValue) {
        for (size_t i = 0; i < nodeCount; ++i) {
            if (U32(nodes, i * 16) != nEntry || (int32_t)U32(nodes, i * 16 + 4) != config) continue;
            if ((int32_t)U32(nodes, i * 16 + 8) == -1) last = (int)i;
            std::string key;
            int valueAttr = -1;
            int a = (int32_t)U32(nodes, i * 16 + 12);
            for (size_t guard = 0; a >= 0 && (size_t)a < attrCount && guard < attrCount; ++guard) {
                uint32_t name = U32(attrs, a * 16), tl = U32(attrs, a * 16 + 4), off = U32(attrs, a * 16 + 12);
                uint32_t type = tl & 63, len = tl >> 6;
                if (off + (size_t)len > values.size()) { err = L"bad value offset"; return -1; }
                if (name == nMapKey && (type == 20 || type == 22 || type == 23)) {
                    key = values.substr(off, len);
                    while (!key.empty() && key.back() == '\0') key.pop_back();
                }
                if (name == nValue && type == 4 && len == 4) valueAttr = a;
                a = (int32_t)U32(attrs, a * 16 + 8);
            }
            if (key != setting) continue;
            if (valueAttr < 0) { err = Widen(setting) + L" value not int32"; return -1; }
            uint32_t off = U32(attrs, valueAttr * 16 + 12);
            uint32_t now = U32(values, off);
            if (want && now != *want) {
                PutU32(values, off, *want);
                PutU32(file, 64 + strings.size() + nodes.size() + attrs.size() + off, *want);
            }
            return (int)now;
        }
    }
    if (!want) return kConfigMissing;
    // No entry yet: append one after the last ConfigEntry, as the game itself would hold it.
    if (!haveEntry || !haveMapKey || !haveType || !haveValue) { err = L"no ConfigEntry names to add with"; return -1; }
    uint32_t node = (uint32_t)nodeCount, attr = (uint32_t)attrCount, voff = (uint32_t)values.size();
    if (last >= 0) PutU32(nodes, last * 16 + 8, node);
    AddU32(nodes, nEntry); AddU32(nodes, (uint32_t)config); AddU32(nodes, 0xFFFFFFFF); AddU32(nodes, attr);
    uint32_t keyLen = (uint32_t)strlen(setting) + 1;
    AddU32(attrs, nMapKey); AddU32(attrs, 22 | (keyLen << 6)); AddU32(attrs, attr + 1); AddU32(attrs, voff);
    AddU32(attrs, nType); AddU32(attrs, 4 | (4 << 6)); AddU32(attrs, attr + 2); AddU32(attrs, voff + keyLen);
    AddU32(attrs, nValue); AddU32(attrs, 4 | (4 << 6)); AddU32(attrs, 0xFFFFFFFF); AddU32(attrs, voff + keyLen + 4);
    values.append(setting, keyLen);
    AddU32(values, 0);  // Type: an integer setting
    AddU32(values, *want);
    if (size[1] > 0 || !keys.empty()) { AddU32(keys, node); AddU32(keys, nMapKey); }
    std::string out = file.substr(0, 64);
    PutU32(out, 16 + 1 * 8, (uint32_t)keys.size());
    PutU32(out, 16 + 2 * 8, (uint32_t)nodes.size());
    PutU32(out, 16 + 3 * 8, (uint32_t)attrs.size());
    PutU32(out, 16 + 4 * 8, (uint32_t)values.size());
    out += strings + nodes + attrs + values + keys;
    file = out;
    return kConfigMissing;
}

// -1: the file is not understood; 0: not accepted; 1: accepted. With accept, the file is
// changed to accepted (the entry's value set to 1, or the entry added).
static int ModPolicy(std::string& file, bool accept, std::wstring& err) {
    const uint32_t yes = 1;
    int now = ConfigInt(file, kPolicyKey, nullptr, err);
    if (now < 0 && now != kConfigMissing) return -1;
    if (now > 0) return 1;
    if (!accept) return 0;
    return ConfigInt(file, kPolicyKey, &yes, err) == -1 ? -1 : 1;
}

// Asks before accepting on the player's behalf, the same two documents the game's page shows.
static void LarianModPolicy(const Paths& p, const Record& old, std::string& record, std::wstring& report) {
    std::wstring path = p.profile + L"\\config.lsf", err;
    std::wstring inGame = T(L" Примите их в игре: главное меню, «Моды», отметьте оба флажка и нажмите «Принять», затем перезапустите игру.",
                            L" Accept them in the game: main menu, Mods, tick both boxes and press Accept, then restart the game.");
    std::string file;
    if (!ReadAll(path, file)) {
        // No settings saved yet: the first start was not finished. Mods load without the file
        // (proven live 2026-12-12: with no config.lsf, and after the first start with a
        // config.lsf that has no policy entry, the mod spoke both times): nothing to warn of.
        Log(L"mod policy: no " + path + L" (the first start not finished yet)");
        return;
    }
    std::string probe = file;
    int state = ModPolicy(probe, false, err);
    if (state == 1) {
        Log(L"mod policy: already accepted");
        if (old.modPolicy) record += "modpolicy=accepted\r\n";
        return;
    }
    if (state < 0) {
        Log(L"mod policy: config.lsf not understood: " + err);
        report += T(L"\n- не удалось проверить, приняты ли правила модов Larian. Без них игра не загружает моды.",
                    L"\n- could not check Larian's mod policy. Without it the game loads no mods.") + inGame;
        return;
    }
    int r = Ask(T(L"Принять правила модов Larian?\n\nBaldur's Gate 3 не загружает ни одного мода, пока вы не приняли правила модов Larian:\n"
                  L"- Политику конфиденциальности моддинга: https://baldursgate3.game/modding-privacy/\n"
                  L"- Условия использования моддинга: https://baldursgate3.game/modding-terms/\n\n"
                  L"Игра спрашивает об этом только в своём меню «Моды», а мод не может прочитать это окно: до принятия правил он ещё не загружен.\n\n"
                  L"«Да»: установщик отметит в настройках игры, что вы приняли оба документа, так же, как это делает кнопка «Принять» в игре. "
                  L"«Нет»: мод заговорит только после того, как вы примете их в игре и перезапустите её.",
                  L"Accept Larian's mod policy?\n\nBaldur's Gate 3 loads no mod at all until you accept Larian's modding policies:\n"
                  L"- Modding Privacy Policy: https://baldursgate3.game/modding-privacy/\n"
                  L"- Modding Terms of Use: https://baldursgate3.game/modding-terms/\n\n"
                  L"The game asks only in its own Mods menu, and the mod cannot read that window: it is not loaded until they are accepted.\n\n"
                  L"Yes: the installer marks both as accepted in the game's settings, as the game's own Accept button does. "
                  L"No: the mod speaks only after you accept them in the game and restart it."),
                MB_YESNO | MB_ICONQUESTION, IDYES);
    if (r != IDYES) {
        Log(L"mod policy: declined");
        report += T(L"\n- правила модов Larian не приняты: игра не загрузит мод.", L"\n- Larian's mod policy not accepted: the game will not load the mod.") + inGame;
        return;
    }
    std::string changed = file;
    if (ModPolicy(changed, true, err) != 1 || !Backup(path, path + kBackupSuffix) || !WriteText(path, changed, err)) {
        Log(L"mod policy: FAILED " + err);
        report += T(L"\n- не удалось отметить правила модов Larian как принятые: ", L"\n- could not mark Larian's mod policy accepted: ") + err + L"." + inGame;
        return;
    }
    Log(L"mod policy: accepted in " + path);
    record += "modpolicy=accepted\r\n";
    report += T(L"\n- правила модов Larian приняты: игра будет загружать моды", L"\n- Larian's mod policy accepted: the game loads mods");
}

// ---------------------------------------------------------------- edge panning
//
// With keyboard and mouse the game slides the camera toward any screen edge the mouse pointer
// rests on. A blind player's pointer lies wherever it was left; at a corner the view slid 46 m
// off the character within two seconds, again each time it came back, the footsteps went
// unheard and "Camera is far away" was said over and over (proven 2026-12-11 by moving the
// pointer from corner to corner on a schedule). The game's own switch is Options > Game,
// "Edge Panning" (DisableEdgePanning in config.lsf); the pad has no edge panning at all.
static const char kEdgePanKey[] = "DisableEdgePanning";

static void EdgePanning(const Paths& p, const Record& old, std::string& record, std::wstring& report) {
    std::wstring path = p.profile + L"\\config.lsf", err;
    std::string file;
    if (!ReadAll(path, file)) { Log(L"edge panning: no " + path); return; }
    std::string probe = file;
    int now = ConfigInt(probe, kEdgePanKey, nullptr, err);
    if (now == -1) { Log(L"edge panning: config.lsf not understood: " + err); return; }
    if (now > 0) {
        // Already off: ours from an earlier run stays recorded, the player's own is left alone.
        Log(L"edge panning: already off");
        if (!old.edgePan.empty()) record += "edgepan=" + old.edgePan + "\r\n";
        return;
    }
    const uint32_t off = 1;
    std::string changed = file;
    if (ConfigInt(changed, kEdgePanKey, &off, err) == -1 || !Backup(path, path + kBackupSuffix) || !WriteText(path, changed, err)) {
        Log(L"edge panning: FAILED " + err);
        report += T(L"\n- не удалось выключить в игре перемещение камеры курсором: выключите его сами в «Параметры», «Игра»",
                    L"\n- could not switch off the game's edge panning: switch it off in Options, Game");
        return;
    }
    std::string before = now == kConfigMissing ? "missing" : std::to_string(now);
    Log(L"edge panning: switched off (was " + Widen(before) + L")");
    record += "edgepan=" + before + "\r\n";
    report += T(L"\n- перемещение камеры курсором выключено: мышь у края экрана больше не уводит камеру от персонажа",
                L"\n- edge panning switched off: a mouse pointer at a screen edge no longer slides the camera off the character");
}

// Removal gives edge panning back when the profile had it on (DisableEdgePanning=0). A profile
// with no entry had it off already: the game leaves out a setting at its default, and a save
// with panning off dropped the entry (2026-12-11), so 1 stays.
static void EdgePanningBack(const Paths& p, const Record& rec, std::wstring& report) {
    if (rec.edgePan != "0") return;
    std::wstring path = p.profile + L"\\config.lsf", err;
    std::string file;
    const uint32_t on = 0;
    if (!ReadAll(path, file) || ConfigInt(file, kEdgePanKey, &on, err) == -1 || !WriteText(path, file, err)) {
        Log(L"edge panning: could not switch it back on: " + err);
        report += T(L"\n- не удалось вернуть перемещение камеры курсором", L"\n- could not switch edge panning back on");
        return;
    }
    Log(L"edge panning: back on");
}

// ---------------------------------------------------------------- crash dumps

// Windows keeps a dump of a crashing program when HKLM\SOFTWARE\Microsoft\Windows\Windows
// Error Reporting\LocalDumps\<exe> exists. The game's own crash handler writes a small dump
// (bin\CrashDump - <date>.dmp) for most crashes; Windows' dump is the one left when that
// handler cannot run, and with these flags it holds what a crash in the layer needs:
//   0x0001 MiniDumpWithDataSegs                   globals
//   0x0040 MiniDumpWithIndirectlyReferencedMemory heap pages the stacks and registers point at
//                                                 (the object a native call was reading)
//   0x0100 MiniDumpWithProcessThreadData          process and per-thread state
// A full dump runs to gigabytes for this game. The same level as the KOTOR accessibility
// installer's, without code segments: bg3's code is not packed on disk.
static const wchar_t* const kGameExes[] = {L"bg3.exe", L"bg3_dx11.exe"};

// The key for one exe: HKLM, or for tests (/wer:<path>) a key under HKCU.
static HKEY WerRoot() { return g_werArg.empty() ? HKEY_LOCAL_MACHINE : HKEY_CURRENT_USER; }
static std::wstring WerKey(const std::wstring& exe) {
    return (g_werArg.empty() ? std::wstring(L"SOFTWARE\\Microsoft\\Windows\\Windows Error Reporting\\LocalDumps") : g_werArg) +
           L"\\" + exe;
}

static bool WerExists(const std::wstring& exe) {
    HKEY k = nullptr;
    if (RegOpenKeyExW(WerRoot(), WerKey(exe).c_str(), 0, KEY_READ | KEY_WOW64_64KEY, &k) != ERROR_SUCCESS) return false;
    RegCloseKey(k);
    return true;
}

static bool WerCreate(const std::wstring& exe, std::wstring& err) {
    HKEY k = nullptr;
    LONG r = RegCreateKeyExW(WerRoot(), WerKey(exe).c_str(), 0, nullptr, 0, KEY_SET_VALUE | KEY_WOW64_64KEY, nullptr, &k, nullptr);
    if (r != ERROR_SUCCESS) { err = ErrText((DWORD)r); return false; }
    const wchar_t folder[] = L"%LOCALAPPDATA%\\CrashDumps";
    DWORD count = 10, type = 0, flags = 0x141;
    r = RegSetValueExW(k, L"DumpFolder", 0, REG_EXPAND_SZ, (const BYTE*)folder, sizeof folder);
    if (r == ERROR_SUCCESS) r = RegSetValueExW(k, L"DumpCount", 0, REG_DWORD, (const BYTE*)&count, sizeof count);
    if (r == ERROR_SUCCESS) r = RegSetValueExW(k, L"DumpType", 0, REG_DWORD, (const BYTE*)&type, sizeof type);
    if (r == ERROR_SUCCESS) r = RegSetValueExW(k, L"CustomDumpFlags", 0, REG_DWORD, (const BYTE*)&flags, sizeof flags);
    RegCloseKey(k);
    if (r != ERROR_SUCCESS) { err = ErrText((DWORD)r); return false; }
    return true;
}

// Switches the dumps on for both exes, unless a key is there already (the player's own, or
// ours from an earlier run: the record says which).
static void CrashDumps(const Record& old, std::string& record, std::wstring& report) {
    int made = 0;
    std::wstring failed;
    for (const wchar_t* exe : kGameExes) {
        bool ours = false;
        for (const std::wstring& w : old.wer) ours = ours || Lower(w) == Lower(exe);
        std::wstring err;
        if (WerExists(exe)) {
            Log(std::wstring(L"crash dumps: ") + exe + (ours ? L" on (ours)" : L" already set up, left as it is"));
        } else if (WerCreate(exe, err)) {
            Log(std::wstring(L"crash dumps: switched on for ") + exe);
            ours = true;
            ++made;
        } else {
            Log(std::wstring(L"crash dumps: FAILED for ") + exe + L": " + err);
            failed += std::wstring(L" ") + exe;
            ours = false;
        }
        if (ours) record += "wer=" + Narrow(exe) + "\r\n";
    }
    if (made > 0)
        report += T(L"\n- Windows сохраняет дамп при вылете игры: его можно приложить к сообщению об ошибке",
                    L"\n- Windows keeps a dump when the game crashes, for a bug report");
    if (!failed.empty())
        report += T(L"\n- не удалось включить дампы Windows при вылете:", L"\n- could not switch on Windows crash dumps for:") + failed;
}

static void CrashDumpsOff(const Record& rec) {
    for (const std::wstring& exe : rec.wer) {
        LONG r = RegDeleteKeyExW(WerRoot(), WerKey(exe).c_str(), KEY_WOW64_64KEY, 0);
        Log(L"crash dumps: " + exe + (r == ERROR_SUCCESS || r == ERROR_FILE_NOT_FOUND ? L" off" : L" off FAILED " + ErrText((DWORD)r)));
    }
}

// ---------------------------------------------------------------- install / remove

static std::wstring BinDest(const Paths& p, const std::wstring& rel) { return p.bin + L"\\" + rel; }
static std::wstring AppDest(const Paths& p, const std::wstring& rel) { return p.appData + L"\\" + rel; }

// A JSON option in a bin\ settings file, remembering the value before (kept across updates).
static bool SetOption(const Paths& p, const Record& old, const char* file, const char* key, const char* value,
                      std::string& record, std::wstring& err) {
    std::wstring path = p.bin + L"\\" + Widen(file);
    std::string s;
    bool had = ReadAll(path, s);
    std::string prefix = std::string(file) + "|" + key + "|";
    std::string kept;
    for (const std::string& l : old.json)
        if (l.compare(0, prefix.size(), prefix) == 0) kept = l;
    JsonVal v = had ? JsonGet(s, key) : JsonVal();
    if (kept.empty()) kept = prefix + (v.found ? v.text : "*");
    record += "json=" + kept + "\r\n";
    if (v.found && v.text == value) return true;
    if (!had) s = "{}\n";
    JsonSet(s, key, value);
    Log(L"set " + Widen(key) + L"=" + Widen(value) + L" in " + path);
    return WriteText(path, s, err);
}

static std::wstring Install(const Paths& p, const Package& pkg, bool& ok) {
    ok = false;
    std::wstring head = std::wstring(kMod) + L" " + pkg.version + L":\n";
    std::wstring cancelled = head + T(L"установка отменена, ничего не изменено.", L"cancelled, nothing changed.");

    // The game build the release was proven on (proven.txt: "<exe> <timestamp hex> <size>").
    std::string proven;
    bool provenOk = false;
    std::wstring builds;
    if (ReadAll(pkg.dir + L"\\proven.txt", proven)) {
        for (const std::string& line : Lines(proven)) {
            char exe[64] = "";
            unsigned ts = 0;
            unsigned long long size = 0;
            if (sscanf_s(line.c_str(), "%63s %x %llu", exe, (unsigned)sizeof exe, &ts, &size) != 3) continue;
            ExeStamp s = ReadStamp(p.bin + L"\\" + Widen(exe));
            if (s.ok && s.ts == ts && s.size == size) provenOk = true;
        }
    }
    for (const wchar_t* exe : {L"bg3.exe", L"bg3_dx11.exe"}) {
        ExeStamp s = ReadStamp(p.bin + L"\\" + exe);
        if (s.ok) Log(std::wstring(exe) + L" " + Hex(s.ts) + L" " + std::to_wstring(s.size));
    }
    if (!provenOk) {
        int r = Ask(T(L"Эта версия игры ещё не проверялась с модом: похоже, игра обновилась после выхода этой версии мода.\n\nМод может молчать или работать с ошибками. Если всё же попробуете, расскажите нам, что получилось.\n\nВсё равно установить?",
                      L"This game version has not been tested with the mod: the game seems to have updated since this mod version came out.\n\nThe mod may stay silent or misbehave. If you try anyway, tell us how it went.\n\nInstall anyway?"),
                    MB_YESNO | MB_ICONWARNING | MB_DEFBUTTON2, IDYES);
        if (r != IDYES) return cancelled;
    }

    std::vector<std::wstring> binFiles, appFiles;
    ListFiles(pkg.dir + L"\\bin", L"", binFiles);
    ListFiles(pkg.dir + L"\\appdata", L"", appFiles);
    Record old = ReadRecord(p);
    std::wstring report = head + T(L"- установлен в папку ", L"- installed in ") + p.game;
    CleanOldInstall(p, report);

    // Foreign files in bin (another Script Extender loader, most likely) are backed up
    // first. The very same file already there (the same loader) is marked to stay on removal.
    std::wstring failed;
    std::vector<std::wstring> keep;
    for (const std::wstring& f : binFiles) {
        std::wstring dest = BinDest(p, f);
        const Record::BinFile* was = RecordedBin(old, f);
        if (was && was->keep) { keep.push_back(f); continue; }
        if (!FileExists(dest)) continue;
        std::string have = FileSha256(dest), want = FileSha256(pkg.dir + L"\\bin\\" + f);
        if (was && have == was->sha) continue;  // ours from the previous version
        if (have == want) { keep.push_back(f); continue; }
        if (!Backup(dest, dest + kBackupSuffix)) failed += L"\n" + dest + kBackupSuffix;
    }
    if (!failed.empty()) return head + T(L"не удалось сохранить копии файлов, установка отменена:", L"could not back up files, cancelled:") + failed;

    std::string record = "version=" + Narrow(pkg.version) + "\r\nsetup=" + Narrow(kSetupVersion) + "\r\nsource=" +
                         Narrow(pkg.source) + "\r\ngame=" + Narrow(p.game) + "\r\n";
    auto copy = [&](const std::wstring& from, const std::wstring& dest) {
        std::wstring err;
        std::string data;
        MakeDirs(Parent(dest));
        if (!ReadAll(from, data)) err = ErrText(GetLastError());
        else WriteText(dest, data, err);
        Log((err.empty() ? L"copied " : L"FAILED " + err + L": ") + dest);
        if (!err.empty()) failed += L"\n" + dest + L": " + err;
        return Sha256(data);
    };
    for (const std::wstring& f : binFiles) {
        bool kept = false;
        for (const std::wstring& k : keep) kept = kept || Lower(k) == Lower(f);
        record += "file=bin:" + Narrow(f) + "|" + copy(pkg.dir + L"\\bin\\" + f, BinDest(p, f)) + (kept ? "|keep" : "") + "\r\n";
    }
    for (const std::wstring& f : appFiles) {
        copy(pkg.dir + L"\\appdata\\" + f, AppDest(p, f));
        record += "file=app:" + Narrow(f) + "\r\n";
    }
    if (!failed.empty()) {
        if (GameRunning().size()) failed += T(L"\nИгра запущена, закройте её.", L"\nThe game is running, close it.");
        return head + T(L"не удалось скопировать файлы мода:", L"could not copy the mod files:") + failed;
    }
    // Files of the previous version that this one no longer has (a renamed Lua module).
    for (const std::wstring& f : old.appFiles) {
        bool still = false;
        for (const std::wstring& n : appFiles) still = still || Lower(n) == Lower(f);
        std::wstring dest = AppDest(p, f);
        if (!still && FileExists(dest)) Log((DeleteFileW(dest.c_str()) ? L"deleted old " : L"delete FAILED ") + dest);
    }

    // Read every file back after a moment: an antivirus may quietly remove or block the
    // loader (DWrite.dll) or the Script Extender right after it is written.
    Sleep(g_auto ? 0 : 1500);
    std::wstring missing;
    for (const std::wstring& f : binFiles)
        if (FileSha256(BinDest(p, f)) != FileSha256(pkg.dir + L"\\bin\\" + f)) missing += L"\n" + BinDest(p, f);
    if (!missing.empty()) {
        Log(L"verify FAILED:" + missing);
        return head + T(L"файлы мода пропали или изменились сразу после установки. Скорее всего, их удалил или заблокировал антивирус. Добавьте папку игры в исключения антивируса и запустите установщик ещё раз. Пропали:",
                        L"mod files vanished or changed right after installing. An antivirus most likely removed or blocked them. Add the game folder to the antivirus exclusions and run the installer again. Missing:") +
               missing;
    }

    // The loader must load our Script Extender from bin, and must not update it away. The
    // settings files as they were before are copied once (removal restores the values).
    std::wstring err;
    for (const wchar_t* f : {L"\\ScriptExtenderUpdaterConfig.json", L"\\ScriptExtenderSettings.json"})
        if (FileExists(p.bin + f) && !old.ok) Backup(p.bin + f, p.bin + f + kBackupSuffix);
    if (!SetOption(p, old, "ScriptExtenderUpdaterConfig.json", "DebugLoadSE", "true", record, err) ||
        !SetOption(p, old, "ScriptExtenderUpdaterConfig.json", "DisableUpdates", "true", record, err) ||
        !SetOption(p, old, "ScriptExtenderSettings.json", "DeveloperMode", "true", record, err) ||
        // The Script Extender's runtime log (its console: the layer's prints and Lua errors),
        // in its default folder Script Extender Logs beside Mods. Off by default, and without
        // it a bug report has nothing of the layer's own lines. EnableLogging stays as it is:
        // it adds the Osiris story trace, some 80 MB a session that the layer never needs.
        !SetOption(p, old, "ScriptExtenderSettings.json", "LogRuntime", "true", record, err)) {
        WriteText(p.record, record, err);
        return head + T(L"не удалось изменить настройки Script Extender: ", L"could not change the Script Extender settings: ") + err;
    }
    ok = true;
    report += T(L"\n- Script Extender с речью установлен", L"\n- the Script Extender with speech is installed");
    if (FileExists(p.bin + L"\\DWrite.dll" + kBackupSuffix))
        report += T(L"\n- прежний загрузчик Script Extender сохранён как bin\\DWrite.dll.before-bg3access, при удалении мода он вернётся",
                    L"\n- the previous Script Extender loader is kept as bin\\DWrite.dll.before-bg3access and comes back when the mod is removed");

    // modsettings.lsx: the mod switched on.
    std::string settings, meta;
    ReadAll(pkg.dir + L"\\meta.lsx", meta);
    std::string folder = LsxAttr(meta, "Folder");
    size_t from = 0, to = 0;
    if (!ReadAll(p.settings, settings)) {
        report += T(L"\n- не удалось прочитать список модов игры: ", L"\n- could not read the game's mod list: ") + ErrText(GetLastError());
        ok = false;
    } else if (folder.empty() || LsxAttr(meta, "UUID").empty()) {
        report += T(L"\n- в архиве повреждён meta.lsx", L"\n- meta.lsx in the archive is damaged");
        ok = false;
    } else if (ModEntry(settings, folder, from, to)) {
        Log(L"modsettings: already on");
        report += T(L"\n- мод включён в списке модов игры", L"\n- the mod is on in the game's mod list");
    } else if (!AddModEntry(settings, meta)) {
        report += T(L"\n- список модов игры не распознан, мод не включён", L"\n- the game's mod list was not understood, the mod is not on");
        ok = false;
    } else if (!Backup(p.settings, p.settings + kBackupSuffix) || !WriteText(p.settings, settings, err)) {
        report += T(L"\n- не удалось включить мод в списке модов игры: ", L"\n- could not switch the mod on in the game's mod list: ") + err;
        ok = false;
    } else {
        Log(L"modsettings: mod added");
        report += T(L"\n- мод включён в списке модов игры", L"\n- the mod is switched on in the game's mod list");
    }

    // Larian's mod policy: without it the game loads no mod.
    LarianModPolicy(p, old, record, report);
    // The camera stays on the character whatever edge the mouse pointer was left on.
    EdgePanning(p, old, record, report);

    // Keys: the game's own actions on the mod's letters move to Ctrl.
    std::vector<std::string> moved = old.keys;
    bool created = old.keysCreated;
    std::string keys;
    bool haveFile = ReadAll(p.inputs, keys);
    std::wstring keysErr;
    if (!haveFile && !PakFile(p.data + L"\\Engine.pak", "PlayerProfiles/Eoc/keyboard_1.json", keys, keysErr)) {
        report += T(L"\n- не удалось прочитать клавиши игры, действия игры на клавишах мода не перенесены: ",
                    L"\n- could not read the game's keys, the game's actions on the mod's keys were not moved: ") + keysErr;
    } else {
        // Only a file this installer makes or made gets the pad defaults: one the game's
        // keybinding screen wrote is the player's own.
        int padAdded = 0;
        if (!haveFile || created) {
            std::string pad;
            std::wstring padErr;
            if (PakFile(p.data + L"\\Engine.pak", "PlayerProfiles/Eoc/controller_1.json", pad, padErr))
                padAdded = AddPadBindings(keys, pad);
            else
                Log(L"pad bindings not read: " + padErr);
            Log(L"pad bindings added: " + std::to_wstring(padAdded));
        }
        // A file made by an earlier version without the pad's bindings: repaired as it stands.
        if (haveFile && padAdded > 0) {
            std::wstring padErr;
            if (WriteText(p.inputs, keys, padErr))
                report += T(L"\n- кнопки геймпада возвращены в файл клавиш игры", L"\n- the gamepad's buttons are back in the game's key file");
            else
                Log(L"pad bindings not written: " + padErr);
        }
        std::string after = keys;
        std::vector<std::string> now;
        for (const KeyMove& m : kKeyMoves)
            if (SwapBinding(after, m.action, std::string("\"key:") + m.key + "\"", std::string("\"ctrl+key:") + m.key + "\""))
                now.push_back(m.action);
        if (!now.empty()) {
            int r = Ask(T(L"Перенести действия игры с клавиш мода на Ctrl?\n\nВ мире мод отвечает на клавиши C, M, B, N, V, I, K, X, Z, Y, O, L, Tab, R и U. Действия игры на этих клавишах (скрытность, карта, инвентарь, заклинания, прыжок, бросок, толчок и другие) перейдут на Ctrl плюс та же клавиша, например карта станет Ctrl+M. Это меняется в настройках управления игры.",
                          L"Move the game's actions off the mod's keys onto Ctrl?\n\nIn the world the mod answers C, M, B, N, V, I, K, X, Z, Y, O, L, Tab, R and U. The game's actions on those keys (sneak, map, inventory, spells, jump, throw, shove and others) move to Ctrl plus the same key; the map becomes Ctrl+M, for example. This changes the game's control settings."),
                        MB_YESNO | MB_ICONQUESTION, IDYES);
            if (r == IDYES) {
                if (haveFile && !Backup(p.inputs, p.inputs + kBackupSuffix)) keysErr = L"backup";
                else if (!WriteText(p.inputs, after, keysErr)) {}
                else {
                    if (!haveFile) created = true;
                    for (const std::string& a : now) moved.push_back(a);
                    keysErr.clear();
                }
                report += keysErr.empty() ? T(L"\n- действия игры на клавишах мода перенесены на Ctrl", L"\n- the game's actions on the mod's keys moved to Ctrl")
                                          : T(L"\n- не удалось перенести клавиши: ", L"\n- could not move the keys: ") + keysErr;
            } else {
                report += T(L"\n- клавиши игры не изменены: часть действий игры будет срабатывать вместе с командами мода",
                            L"\n- the game's keys unchanged: some game actions fire together with the mod's commands");
            }
        } else {
            report += T(L"\n- клавиши игры уже настроены для мода", L"\n- the game's keys are already set for the mod");
        }
    }
    for (const std::string& a : moved) record += "key=" + a + "\r\n";
    if (created) record += "keysfile=created\r\n";

    SteamLaunchOption(p, old, record, report);
    LauncherShortcut(p, old, record, report);
    if (FileExists(ModSetExePath(p))) {  // the Trials shortcuts run the switch of this version
        std::wstring setErr;
        if (!WriteModSetExe(p, setErr)) Log(L"mod set switch not refreshed: " + setErr);
    }
    CrashDumps(old, record, report);
    MakeDirs(p.loose);
    WriteText(p.record, record, err);
    report += T(L"\nЗапустите игру как обычно. В главном меню мод начнёт читать пункты меню через вашу программу экранного доступа.",
                L"\nStart the game as usual. In the main menu the mod starts reading the menu items through your screen reader.");
    return report;
}

static std::wstring Uninstall(const Paths& p) {
    Record rec = ReadRecord(p);
    std::wstring report = std::wstring(kMod) + T(L": мод удалён", L": the mod is removed"), err;
    std::vector<Record::BinFile> bin = rec.binFiles;
    if (!rec.ok) {  // installed by `just install` or by hand: our two files by name
        bin.resize(2);
        bin[0].path = L"BG3ScriptExtender.dll";
        bin[1].path = L"prism.dll";
        Log(L"no install.txt: removing the known files");
    }
    std::wstring kept;
    for (const auto& f : bin) {
        std::wstring dest = BinDest(p, f.path), backup = dest + kBackupSuffix;
        if (f.keep) { Log(L"kept, it was there before: " + dest); continue; }
        if (FileExists(dest)) {
            if (!f.sha.empty() && FileSha256(dest) != f.sha) {
                Log(L"kept changed " + dest);
                kept += L" " + f.path;
                continue;
            }
            Log((DeleteFileW(dest.c_str()) ? L"deleted " : L"delete FAILED ") + dest);
        }
        if (!FileExists(dest) && FileExists(backup))
            Log((MoveFileW(backup.c_str(), dest.c_str()) ? L"restored " : L"restore FAILED ") + dest);
    }
    if (!kept.empty())
        report += T(L"\n- оставлены изменённые после установки файлы в папке bin:", L"\n- left files in bin that changed after installing:") + kept;

    // Script Extender options back as they were.
    std::vector<std::string> json = rec.json;
    if (!rec.ok) json = {"ScriptExtenderUpdaterConfig.json|DebugLoadSE|false"};
    for (const std::string& j : json) {
        size_t a = j.find('|'), b = a == std::string::npos ? a : j.find('|', a + 1);
        if (b == std::string::npos) continue;
        std::wstring path = p.bin + L"\\" + Widen(j.substr(0, a));
        std::string key = j.substr(a + 1, b - a - 1), before = j.substr(b + 1), s;
        if (!ReadAll(path, s)) continue;
        if (before == "*") JsonRemove(s, key);
        else JsonSet(s, key, before);
        Log(L"option " + Widen(key) + L" back to " + Widen(before) + L" in " + path);
        std::string bare;
        for (char c : s) if (c != ' ' && c != '\t' && c != '\r' && c != '\n') bare += c;
        if (bare == "{}") Log((DeleteFileW(path.c_str()) ? L"deleted empty " : L"delete FAILED ") + path);  // made by this installer
        else WriteText(path, s, err);
    }
    for (const wchar_t* f : {L"\\ScriptExtenderUpdaterConfig.json", L"\\ScriptExtenderSettings.json"})
        DeleteFileW((p.bin + f + kBackupSuffix).c_str());  // the values are back, the copy is not needed

    // The mod out of the game's mod list, and its files.
    std::string settings;
    size_t from = 0, to = 0;
    if (ReadAll(p.settings, settings) && ModEntry(settings, Narrow(kMod), from, to)) {
        settings.erase(from, to - from);
        if (WriteText(p.settings, settings, err)) Log(L"modsettings: mod removed");
        else report += T(L"\n- не удалось убрать мод из списка модов игры: ", L"\n- could not take the mod out of the game's mod list: ") + err;
    }
    std::vector<std::wstring> app = rec.appFiles;
    app.push_back(L"Mods\\BG3Access.pak");
    for (const std::wstring& f : app) {
        std::wstring dest = AppDest(p, f);
        if (FileExists(dest)) Log((DeleteFileW(dest.c_str()) ? L"deleted " : L"delete FAILED ") + dest);
    }
    RemoveEmptyDirs(p.loose + L"\\audio");
    CleanOldInstall(p, report);
    EdgePanningBack(p, rec, report);
    // Larian's mod policy stays accepted: the player accepted it, and every other mod needs it.
    if (rec.modPolicy || !rec.edgePan.empty()) DeleteFileW((p.profile + L"\\config.lsf" + kBackupSuffix).c_str());
    if (rec.modPolicy) {
        report += T(L"\n- правила модов Larian остаются принятыми: без них игра не загружает и другие моды",
                    L"\n- Larian's mod policy stays accepted: the game needs it for any other mod too");
    }

    // Keys and Steam launch options: only what this installer changed and is still as it left it.
    if (!rec.keys.empty()) {
        std::string keys;
        int back = 0;
        if (ReadAll(p.inputs, keys)) {
            for (const std::string& a : rec.keys)
                for (const KeyMove& m : kKeyMoves)
                    if (a == m.action &&
                        SwapBinding(keys, m.action, std::string("\"ctrl+key:") + m.key + "\"", std::string("\"key:") + m.key + "\""))
                        ++back;
            if (back > 0 && WriteText(p.inputs, keys, err)) {
                Log(L"keys back: " + std::to_wstring(back));
                report += T(L"\n- действия игры вернулись на свои клавиши", L"\n- the game's actions are back on their keys");
            }
        }
    }
    for (const std::wstring& l : rec.shortcuts) {
        if (!FileExists(l)) continue;
        Log((DeleteFileW(l.c_str()) ? L"deleted " : L"delete FAILED ") + l);
        std::wstring name = FileName(l);
        if (name.size() > 4 && Lower(name.substr(name.size() - 4)) == L".lnk") name.resize(name.size() - 4);
        report += T(L"\n- ярлык «", L"\n- the shortcut \"") + name + T(L"» убран с рабочего стола", L"\" was removed from the desktop");
    }
    DeleteFileW(ModSetExePath(p).c_str());  // what those shortcuts ran; the Trials mods stay in Mods
    DeleteFileW(TrialsFolderFile(p).c_str());
    std::wstring steam = SteamFolder();
    std::vector<std::pair<std::wstring, std::string>> steamBack;
    for (const std::wstring& l : rec.steamLaunch) {
        size_t bar = l.find(L'|');
        if (bar == std::wstring::npos) continue;
        if (SkipsLauncher(SteamLaunchOf(steam, l.substr(0, bar)))) steamBack.push_back({l.substr(0, bar), Narrow(l.substr(bar + 1))});
    }
    if (!steamBack.empty()) {
        bool running = g_steamArg.empty() && ProcessRunning(L"steam.exe");
        int r = Ask(T(L"Вернуть запуск игры из Steam через лаунчер Larian, как было до установки мода?",
                      L"Start the game from Steam through Larian's launcher again, as before the mod?") +
                        (running ? T(L"\n\nДля этого установщик закроет Steam, а потом откроет снова.",
                                     L"\n\nFor that the installer closes Steam and then opens it again.")
                                 : L""),
                    MB_YESNO | MB_ICONQUESTION, IDNO);
        if (r == IDYES) {
            std::wstring failed;
            if (running && !CloseSteam(steam + L"\\steam.exe")) failed = T(L" Steam не закрылся", L" Steam did not close");
            else {
                for (const auto& b : steamBack)
                    if (SkipsLauncher(SteamLaunchOf(steam, b.first)) && !SetSteamLaunch(steam, b.first, b.second, err)) failed += L" " + err;
                if (running) ShellRunUnelevated(steam + L"\\steam.exe", L"");
            }
            report += failed.empty() ? T(L"\n- Steam снова запускает игру через лаунчер Larian", L"\n- Steam starts the game through Larian's launcher again")
                                     : T(L"\n- не удалось вернуть параметры запуска в Steam:", L"\n- could not put the Steam launch options back:") + failed;
        }
    }
    CrashDumpsOff(rec);
    DeleteFileW(p.record.c_str());
    DeleteFileW((p.loose + L"\\setup.log").c_str());
    report += T(L"\nСохранения игры не тронуты. Заметки мода (что вы видели и где были) остались в папке Script Extender\\A11y.",
                L"\nYour game saves are untouched. The mod's notes (what you have seen and where you have been) stay in Script Extender\\A11y.");
    return report;
}

// ---------------------------------------------------------------- log bundle

// One zip in Downloads with everything a bug report needs, read by whoever fixes it, never
// sent anywhere by the installer. Modelled on the KOTOR accessibility installer's
// LogCollector, with BG3's places:
//   crash dumps    the game's own (bin\CrashDump - <date>.dmp, small), the Script
//                  Extender's (%TEMP%\OsiExtMiniDump.dmp, one file, the newest crash with
//                  extender code on the stack) and Windows' (%LOCALAPPDATA%\CrashDumps\
//                  bg3*.exe.*.dmp, when the game's handler could not run): the newest three
//                  of each, Windows' made smaller (StripDump) so the zip goes on Discord
//   the Script Extender's runtime logs   the session each of those dumps crashed in, and
//                  the three newest sessions: a crash is followed by a new start, and a report
//                  may come days later. Not the Osiris story trace (too large to send).
//   the mod's files     Script Extender\A11y: its state, settings and logs, the numbered
//                  session logs (log-<session>-...) that started in those game sessions, no
//                  Lua, sounds or map data
//   the game's mod list and key file, the Script Extender's settings, the installer's logs,
//   and the read-only diagnostic (tools\diagnose.bat, carried inside this exe)
// system-info.txt says what was found, what was taken, which log belongs to which dump, and
// what was left out and why: nothing is dropped without a line saying so.
// The game may run meanwhile; its open logs are read as they stand.

struct LogFile { std::wstring path, name; ULONGLONG created = 0, written = 0, size = 0; };

static ULONGLONG Ticks(const FILETIME& f) { return ((ULONGLONG)f.dwHighDateTime << 32) | f.dwLowDateTime; }

static std::wstring UtcText(ULONGLONG t) {
    if (!t) return L"?";
    FILETIME f{(DWORD)t, (DWORD)(t >> 32)};
    SYSTEMTIME st;
    FileTimeToSystemTime(&f, &st);
    wchar_t b[40];
    swprintf_s(b, L"%04d-%02d-%02d %02d:%02d:%02d UTC", st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond);
    return b;
}

static std::wstring SizeText(ULONGLONG n) {
    wchar_t b[40];
    if (n >= 1024 * 1024) swprintf_s(b, L"%.1f MB", n / 1048576.0);
    else swprintf_s(b, L"%llu KB", (n + 1023) / 1024);
    return b;
}

// Files in dir matching pattern (no folders), newest written first.
static std::vector<LogFile> FilesIn(const std::wstring& dir, const wchar_t* pattern) {
    std::vector<LogFile> out;
    if (dir.empty() || !DirExists(dir)) return out;
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW((dir + L"\\" + pattern).c_str(), &fd);
    if (h == INVALID_HANDLE_VALUE) return out;
    do {
        if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) continue;
        LogFile f;
        f.name = fd.cFileName;
        f.path = dir + L"\\" + f.name;
        f.created = Ticks(fd.ftCreationTime);
        f.written = Ticks(fd.ftLastWriteTime);
        f.size = ((ULONGLONG)fd.nFileSizeHigh << 32) | fd.nFileSizeLow;
        out.push_back(f);
    } while (FindNextFileW(h, &fd));
    FindClose(h);
    std::sort(out.begin(), out.end(), [](const LogFile& a, const LogFile& b) { return a.written > b.written; });
    return out;
}

// Sessions as start times, oldest first; the one running at time t is the latest that had
// started by then (a crashing session's log stops at the crash, a little before the dump is
// written, so "the log's span holds the crash" would miss it; the start has no such race).
struct Sessions {
    std::vector<ULONGLONG> starts;
    void Add(ULONGLONG t) { if (std::find(starts.begin(), starts.end(), t) == starts.end()) starts.push_back(t); }
    void Sort() { std::sort(starts.begin(), starts.end()); }
    ULONGLONG At(ULONGLONG t) const {
        ULONGLONG s = 0;
        for (ULONGLONG x : starts) if (x <= t) s = x;
        return s;
    }
    ULONGLONG Newest() const { return starts.empty() ? 0 : starts.back(); }
    ULONGLONG After(ULONGLONG s) const {
        for (ULONGLONG x : starts) if (x > s) return x;
        return ~0ULL;
    }
};

struct Bundle {
    std::wstring staging;
    // system-info.txt: what the bundle holds first, then every file found, for a reader who
    // goes through it line by line.
    std::vector<std::wstring> info, detail;
    int files = 0, dumps = 0;
    std::wstring failed;
};

static void Info(Bundle& b, const std::wstring& s) { b.info.push_back(s); }
static void Detail(Bundle& b, const std::wstring& s) { b.detail.push_back(s); }

// Copies a file into the bundle under name. A file the game still writes is read shared.
static bool Take(Bundle& b, const std::wstring& from, const std::wstring& name) {
    std::wstring to = b.staging + L"\\" + name;
    bool ok = CopyFileW(from.c_str(), to.c_str(), FALSE) != 0;
    if (!ok) {
        std::string data;
        std::wstring err;
        ok = ReadAll(from, data) && WriteText(to, data, err);
    }
    Log((ok ? L"bundled " : L"bundle FAILED ") + from);
    if (ok) ++b.files;
    else b.failed += L"\n" + from;
    return ok;
}

static std::wstring RegText(HKEY root, const wchar_t* key, const wchar_t* value) {
    wchar_t buf[256] = L"";
    DWORD size = sizeof buf;
    if (RegGetValueW(root, key, value, RRF_RT_REG_SZ, nullptr, buf, &size) != ERROR_SUCCESS) return L"";
    return buf;
}

static std::wstring WerText(const std::wstring& exe) {
    HKEY k = nullptr;
    if (RegOpenKeyExW(WerRoot(), WerKey(exe).c_str(), 0, KEY_READ | KEY_WOW64_64KEY, &k) != ERROR_SUCCESS) return L"not set up";
    DWORD type = 0, flags = 0, size = sizeof type;
    RegGetValueW(k, nullptr, L"DumpType", RRF_RT_REG_DWORD, nullptr, &type, &size);
    size = sizeof flags;
    RegGetValueW(k, nullptr, L"CustomDumpFlags", RRF_RT_REG_DWORD, nullptr, &flags, &size);
    RegCloseKey(k);
    return L"on, DumpType " + std::to_wstring(type) + L", CustomDumpFlags 0x" + Hex(flags);
}

// The Script Extender's log folder: LogDirectory in ScriptExtenderSettings.json, or its
// default, "Script Extender Logs" in the game's per-user folder.
static std::wstring SeLogDir(const Paths& p) {
    std::string s;
    if (ReadAll(p.bin + L"\\ScriptExtenderSettings.json", s)) {
        JsonVal v = JsonGet(s, "LogDirectory");
        if (v.found && v.text.size() > 2 && v.text[0] == '"') {
            std::string raw = v.text.substr(1, v.text.size() - 2), dir;
            for (size_t i = 0; i < raw.size(); ++i) {
                if (raw[i] == '\\' && i + 1 < raw.size()) ++i;
                dir += raw[i];
            }
            if (!dir.empty()) return Widen(dir);
        }
    }
    return p.appData + L"\\Script Extender Logs";
}

// The read-only diagnostic: tools\diagnose.bat, built into this exe (build-setup.ps1),
// run as the PowerShell it carries after its three cmd lines, writing into the bundle.
static void RunDiagnostic(Bundle& b) {
    HRSRC r = FindResourceW(nullptr, MAKEINTRESOURCEW(101), MAKEINTRESOURCEW(10));  // 10: RT_RCDATA
    HGLOBAL g = r ? LoadResource(nullptr, r) : nullptr;
    const char* data = g ? (const char*)LockResource(g) : nullptr;
    if (!data) { Info(b, L"diagnostic: not built into this installer"); return; }
    std::string bat(data, SizeofResource(nullptr, r)), script;
    std::vector<std::string> lines = Lines(bat);
    for (size_t i = 3; i < lines.size(); ++i) script += lines[i] + "\r\n";
    std::wstring ps1 = WorkDir() + L"\\diagnostic.ps1", err;
    if (!WriteText(ps1, script, err)) { Info(b, L"diagnostic: could not be written: " + err); return; }
    std::wstring out = b.staging + L"\\diagnostic.txt";
    SetEnvironmentVariableW(L"BG3ACCESS_DIAGNOSTIC_OUT", out.c_str());
    std::wstring cmd = L"\"" + Env(L"SystemRoot") + L"\\System32\\WindowsPowerShell\\v1.0\\powershell.exe\" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"" + ps1 + L"\"";
    bool ok = RunHidden(cmd, L"", 120000, L"diagnostic", err);
    SetEnvironmentVariableW(L"BG3ACCESS_DIAGNOSTIC_OUT", nullptr);
    DeleteFileW(ps1.c_str());
    if (FileExists(out)) ++b.files;
    Info(b, std::wstring(L"diagnostic: ") + (FileExists(out) ? L"diagnostic.txt" : L"FAILED") + (ok ? L"" : L" (" + err + L")"));
}

static const ULONGLONG kTakeAtMost = 64ULL * 1024 * 1024;  // per file of the mod's state; its session logs always go
static const ULONGLONG kSecond = 10000000ULL;                // in FILETIME ticks

// Map data the mod keeps between sessions: large, and about the map, not about what went wrong.
static bool MapData(const std::wstring& name) {
    std::wstring n = Lower(name);
    for (const wchar_t* prefix : {L"rooms-", L"seen-", L"explored", L"handle-census-"})
        if (n.compare(0, wcslen(prefix), prefix) == 0) return true;
    return false;
}

// "log-<session>-<channel>-<part>.txt": the session number, or -1.
static int SessionOf(const std::wstring& name) {
    if (Lower(name).compare(0, 4, L"log-") != 0) return -1;
    size_t dash = name.find(L'-', 4);
    if (dash == std::wstring::npos || dash == 4) return -1;
    int n = 0;
    for (size_t i = 4; i < dash; ++i) {
        if (name[i] < L'0' || name[i] > L'9') return -1;
        n = n * 10 + (name[i] - L'0');
    }
    return n;
}

// A crash dump made smaller for sending. Windows' dump of the game holds, with the flags this
// installer sets (data segments among them), the data sections of every DLL loaded: on
// 2026-12-11 64 of 88 MB were graphics drivers' (nvwgf2umx 25 MB, nvngx_dlss 14 MB, Intel's
// 9 MB), data that does not compress and that no triage reads. Kept: everything outside a
// module (heap, stacks, thread blocks), the memory of the game's exes and of our own DLLs, the
// thread list, contexts, exception, module list and every other stream. That dump went from
// 88.5 MB to 27.5 MB, 1.6 MB zipped instead of 22.5 MB; Windows' dbghelp read every stream of
// it, and every kept range held the original's bytes.
//
// Ported from the KOTOR accessibility installer's MinidumpStripper. It relies on the layout
// Windows writes without full memory (checked on that dump): the memory blobs form the tail of
// the file, everything else lies before the first blob. So the front is copied as it is, the
// kept blobs follow, the shortened memory list goes last, and only the memory list's directory
// entry and each thread's stack position change. A full-memory dump (Memory64List) or anything
// unexpected leaves the dump whole: the caller then sends it as it is.
static const wchar_t* const kDumpKeepModules[] = {L"bg3.exe", L"bg3_dx11.exe", L"bg3scriptextender.dll", L"dwrite.dll", L"prism.dll"};

static bool StripDump(const std::string& in, std::string& out, std::wstring& why) {
    auto fits = [&](size_t at, size_t n) { return at <= in.size() && n <= in.size() - at; };
    auto u64 = [&](size_t at) { uint64_t v; memcpy(&v, in.data() + at, 8); return v; };
    if (!fits(0, 16) || U32(in, 0) != 0x504D444D) { why = L"not a minidump"; return false; }
    uint32_t streams = U32(in, 8), dir = U32(in, 12);
    if (!fits(dir, (size_t)streams * 12)) { why = L"stream directory out of range"; return false; }
    size_t memEntry = 0, memAt = 0, threadAt = 0, moduleAt = 0;
    for (uint32_t i = 0; i < streams; ++i) {
        size_t e = dir + (size_t)i * 12;
        uint32_t type = U32(in, e), rva = U32(in, e + 8);
        if (type == 9) { why = L"a full-memory dump (Memory64List)"; return false; }
        if (type == 5) memEntry = e, memAt = rva;
        else if (type == 3) threadAt = rva;
        else if (type == 4) moduleAt = rva;
    }
    if (!memEntry || !moduleAt || !fits(memAt, 4) || !fits(moduleAt, 4) || (threadAt && !fits(threadAt, 4))) {
        why = L"no memory or module list";
        return false;
    }

    struct Module { uint64_t from, to; bool keep; };
    std::vector<Module> modules;
    uint32_t moduleCount = U32(in, moduleAt);
    if (!fits(moduleAt + 4, (size_t)moduleCount * 108)) { why = L"module list out of range"; return false; }
    for (uint32_t m = 0; m < moduleCount; ++m) {
        size_t r = moduleAt + 4 + (size_t)m * 108;
        uint32_t nameAt = U32(in, r + 20);
        std::wstring name;
        if (fits(nameAt, 4) && fits(nameAt + 4, U32(in, nameAt)))
            name = Lower(FileName(std::wstring((const wchar_t*)(in.data() + nameAt + 4), U32(in, nameAt) / 2)));
        bool keep = false;
        for (const wchar_t* k : kDumpKeepModules) keep = keep || name == k;
        modules.push_back({u64(r), u64(r) + U32(in, r + 8), keep});
    }
    auto kept = [&](uint64_t address) {
        for (const Module& m : modules)
            if (address >= m.from && address < m.to) return m.keep;
        return true;  // heap, stack, thread block
    };

    struct Range { uint64_t start; uint32_t size, rva; };
    std::vector<Range> ranges;
    uint32_t rangeCount = U32(in, memAt);
    if (!fits(memAt + 4, (size_t)rangeCount * 16)) { why = L"memory list out of range"; return false; }
    uint32_t front = 0xFFFFFFFF;
    for (uint32_t r = 0; r < rangeCount; ++r) {
        size_t d = memAt + 4 + (size_t)r * 16;
        Range x{u64(d), U32(in, d + 8), U32(in, d + 12)};
        if (x.rva && !fits(x.rva, x.size)) { why = L"memory range out of range"; return false; }
        if (x.rva) front = (std::min)(front, x.rva);
        ranges.push_back(x);
    }
    uint32_t threads = threadAt ? U32(in, threadAt) : 0;
    if (threads && !fits(threadAt + 4, (size_t)threads * 48)) { why = L"thread list out of range"; return false; }
    for (uint32_t t = 0; t < threads; ++t) {
        uint32_t rva = U32(in, threadAt + 4 + (size_t)t * 48 + 36);
        if (rva) front = (std::min)(front, rva);  // a thread without a stack has none
    }
    if (front == 0xFFFFFFFF || front > in.size()) { why = L"no memory in the dump"; return false; }
    // The layout this relies on: every stream before the first memory blob.
    for (uint32_t i = 0; i < streams; ++i) {
        size_t e = dir + (size_t)i * 12;
        if (U32(in, e) != 5 && U32(in, e + 8) && (uint64_t)U32(in, e + 8) + U32(in, e + 4) > front) {
            why = L"a stream lies among the memory blobs";
            return false;
        }
    }

    out.assign(in, 0, front);
    std::vector<std::pair<uint32_t, uint32_t>> moved;  // old rva -> new rva
    auto place = [&](uint32_t rva, uint32_t size) -> uint32_t {
        for (const auto& m : moved) if (m.first == rva) return m.second;
        uint32_t now = (uint32_t)out.size();
        out.append(in, rva, size);
        moved.push_back({rva, now});
        return now;
    };
    std::string list(4, '\0');
    uint32_t keptCount = 0;
    for (const Range& x : ranges) {
        if (!x.rva || !x.size || !kept(x.start)) continue;
        uint32_t rva = place(x.rva, x.size);
        list.append((const char*)&x.start, 8);
        AddU32(list, x.size);
        AddU32(list, rva);
        ++keptCount;
    }
    for (uint32_t t = 0; t < threads; ++t) {
        size_t r = threadAt + 4 + (size_t)t * 48;
        uint32_t size = U32(in, r + 32), rva = U32(in, r + 36);
        if (rva && fits(rva, size)) PutU32(out, r + 36, place(rva, size));
    }
    PutU32(list, 0, keptCount);
    if ((uint64_t)out.size() + list.size() > 0xFFFFFFFFULL) { why = L"too large"; return false; }
    PutU32(out, memEntry + 4, (uint32_t)list.size());
    PutU32(out, memEntry + 8, (uint32_t)out.size());
    out += list;
    return true;
}

struct CollectJob { Paths p; std::wstring zip, err; Bundle b; };

// A time span [from, to): a session of the game, from its start to the next one's, and why
// it is in the bundle.
struct Span {
    ULONGLONG from = 0, to = 0;
    std::wstring why;
    bool Holds(ULONGLONG t) const { return from && t >= from && t < to; }
};

// How far back the bundle reaches, for a report sent days after the crash: the newest dumps
// of each kind, and the newest game sessions besides those the dumps crashed in.
static const size_t kDumpsPerKind = 3, kRecentSessions = 3;

// A dump into the bundle, made smaller where it can be (StripDump); otherwise as it is.
static bool TakeDump(Bundle& b, const LogFile& f, const std::wstring& name, std::wstring& note) {
    std::string in, out;
    std::wstring why, err;
    if (!ReadAll(f.path, in)) why = L"not read: " + ErrText(GetLastError());
    else if (!StripDump(in, out, why)) {}
    else if (out.size() >= in.size()) return Take(b, f.path, name);  // nothing of a driver in it: the dumps the game and the Script Extender write
    else if (WriteText(b.staging + L"\\" + name, out, err)) {
        note = L", made smaller from " + SizeText(in.size()) + L" to " + SizeText(out.size());
        Log(L"bundled " + f.path + note);
        ++b.files;
        return true;
    }
    if (!err.empty()) why = err;
    note = L", whole (" + why + L")";
    Log(L"dump not made smaller: " + f.path + L": " + why);
    return Take(b, f.path, name);
}

static bool CollectWork(void* arg) {
    auto* job = (CollectJob*)arg;
    const Paths& p = job->p;
    Bundle& b = job->b;
    SYSTEMTIME st;
    GetLocalTime(&st);
    wchar_t stamp[32];
    swprintf_s(stamp, L"%04d%02d%02d-%02d%02d%02d", st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond);
    b.staging = WorkDir() + L"\\logs-" + stamp;
    DeleteTree(b.staging);
    MakeDirs(b.staging);
    FILETIME nowFt;
    GetSystemTimeAsFileTime(&nowFt);

    Info(b, L"BG3 Access log bundle");
    Info(b, L"Captured: " + UtcText(Ticks(nowFt)) + L" (local " + std::wstring(stamp) + L")");
    Info(b, std::wstring(L"Installer: ") + kSetupVersion);
    const wchar_t* nt = L"SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion";
    wchar_t lang[LOCALE_NAME_MAX_LENGTH] = L"";
    LCIDToLocaleName(MAKELCID(GetUserDefaultUILanguage(), SORT_DEFAULT), lang, LOCALE_NAME_MAX_LENGTH, 0);
    Info(b, L"Windows: " + RegText(HKEY_LOCAL_MACHINE, nt, L"ProductName") + L" " + RegText(HKEY_LOCAL_MACHINE, nt, L"DisplayVersion") +
                L", build " + RegText(HKEY_LOCAL_MACHINE, nt, L"CurrentBuild") + L", language " + lang);
    Info(b, L"Game folder: " + p.game);
    Info(b, L"Player data: " + p.appData);
    std::string rec;
    if (ReadAll(p.record, rec)) {
        for (const std::string& l : Lines(rec))
            if (StartsWith(l, "version=") || StartsWith(l, "setup=") || StartsWith(l, "source=")) Info(b, L"install.txt " + Widen(l));
    } else {
        Info(b, L"install.txt: none (not installed by this installer)");
    }
    for (const wchar_t* exe : kGameExes) {
        ExeStamp s = ReadStamp(p.bin + L"\\" + exe);
        Info(b, std::wstring(exe) + L": " + (s.ok ? L"build " + Hex(s.ts) + L", " + std::to_wstring(s.size) + L" bytes" : L"missing") +
                    L"; Windows crash dumps " + WerText(exe));
    }
    std::string seSettings;
    std::wstring runtime = L"missing";
    if (ReadAll(p.bin + L"\\ScriptExtenderSettings.json", seSettings)) {
        JsonVal v = JsonGet(seSettings, "LogRuntime");
        runtime = v.found ? L"LogRuntime " + Widen(v.text) : L"no LogRuntime (the runtime log is off)";
    }
    Info(b, L"ScriptExtenderSettings.json: " + runtime);
    // The policy entry, and whether the game saved settings at all: no config.lsf means the
    // first start (licence, gamma) was never finished.
    std::string config;
    std::wstring policy = L"no config.lsf: the first start was never finished";
    if (ReadAll(p.profile + L"\\config.lsf", config)) {
        std::wstring err;
        int state = ModPolicy(config, false, err);
        policy = state == 1 ? L"accepted" : state == 0 ? L"not accepted" : L"config.lsf not understood: " + err;
    }
    Info(b, L"Larian's mod policy: " + policy);

    // Crash dumps: every one found is listed, the newest of each kind is taken.
    std::wstring werDir = Env(L"LOCALAPPDATA") + L"\\CrashDumps";
    struct DumpKind { const wchar_t* what; std::vector<LogFile> files; };
    std::vector<DumpKind> kinds = {
        {L"the game's crash handler", FilesIn(p.bin, L"CrashDump*.dmp")},
        {L"the Script Extender", FilesIn(Env(L"TEMP"), L"OsiExtMiniDump.dmp")},
        {L"Windows", {}},
    };
    for (const wchar_t* exe : kGameExes)
        for (const LogFile& f : FilesIn(werDir, (std::wstring(exe) + L".*.dmp").c_str())) kinds[2].files.push_back(f);
    std::sort(kinds[2].files.begin(), kinds[2].files.end(), [](const LogFile& a, const LogFile& c) { return a.written > c.written; });
    struct Crash { ULONGLONG when; std::wstring name; };
    std::vector<Crash> crashes;
    Info(b, L"");
    Info(b, L"Crash dumps in the bundle (the newest " + std::to_wstring(kDumpsPerKind) + L" of each kind):");
    Detail(b, L"Crash dumps found, newest first:");
    for (DumpKind& k : kinds) {
        Detail(b, std::wstring(L"  from ") + k.what + L": " + std::to_wstring(k.files.size()));
        for (size_t i = 0; i < k.files.size(); ++i) {
            const LogFile& f = k.files[i];
            std::wstring note;
            bool take = i < kDumpsPerKind && !g_cancel && TakeDump(b, f, L"dump-" + f.name, note);
            if (take) {
                ++b.dumps;
                crashes.push_back({f.written, L"dump-" + f.name});
                Info(b, std::wstring(L"  from ") + k.what + L": dump-" + f.name + L", written " + UtcText(f.written) + L", " +
                            SizeText(f.size) + note);
            }
            Detail(b, L"    " + UtcText(f.written) + L"  " + SizeText(f.size) + L"  " + f.path + (take ? L"  [in the bundle]" : L""));
        }
    }
    if (crashes.empty()) Info(b, L"  none found");

    // The game's sessions, from the Script Extender's logs: each starts with an Extender
    // Runtime log (or, with the runtime log off, any log); a session's files are those
    // started before the next one. Taken: the session each dump in the bundle crashed in, and
    // the newest sessions (a crash is followed by a new start, and a report may come days
    // after the trouble).
    std::wstring seDir = SeLogDir(p);
    std::vector<LogFile> seLogs = FilesIn(seDir, L"*.log");
    Sessions se;
    for (const LogFile& f : seLogs)
        if (Lower(f.name).compare(0, 16, L"extender runtime") == 0) se.Add(f.created);
    if (se.starts.empty()) for (const LogFile& f : seLogs) se.Add(f.created);
    se.Sort();
    std::vector<Span> spans;
    auto addSpan = [&](ULONGLONG from, const std::wstring& why) {
        if (!from) return;
        for (Span& s : spans)
            if (s.from == from) { s.why += L", " + why; return; }
        spans.push_back({from, se.After(from), why});
    };
    // A dump belongs to the session started last before it, if that session's runtime log was
    // still being written then (a crash stops the log a moment before the dump is written);
    // otherwise the session that crashed left no log (the runtime log was off then).
    auto sessionOf = [&](ULONGLONG when) -> ULONGLONG {
        ULONGLONG s = se.At(when);
        for (const LogFile& f : seLogs)
            if (f.created == s && when > f.written + 15 * 60 * kSecond) return 0;
        return s;
    };
    for (const Crash& c : crashes) addSpan(sessionOf(c.when), L"crashed: " + c.name);
    for (size_t i = 0; i < kRecentSessions && i < se.starts.size(); ++i)
        addSpan(se.starts[se.starts.size() - 1 - i], i == 0 ? L"the newest" : L"recent");
    std::sort(spans.begin(), spans.end(), [](const Span& x, const Span& y) { return x.from > y.from; });
    auto chosen = [&](ULONGLONG t) {
        for (const Span& s : spans) if (s.Holds(t)) return true;
        return false;
    };

    // The mod's numbered session logs: one game session holds several (the client's and the
    // server's Lua, and one more for every save loaded). Those that started within the chosen
    // game sessions are taken; without the Script Extender's logs, the two that started last
    // before each crash and the newest few.
    std::vector<LogFile> mod = FilesIn(p.loose, L"*");
    std::vector<std::pair<ULONGLONG, int>> modStarts;  // first file's start, session
    for (const LogFile& f : mod) {
        int n = SessionOf(f.name);
        if (n < 0) continue;
        bool known = false;
        for (auto& s : modStarts)
            if (s.second == n) { s.first = (std::min)(s.first, f.created); known = true; }
        if (!known) modStarts.push_back({f.created, n});
    }
    std::sort(modStarts.begin(), modStarts.end());
    std::vector<int> modTaken;
    for (size_t i = 0; i < modStarts.size(); ++i) {
        bool take = chosen(modStarts[i].first);
        if (spans.empty()) {
            take = i + 2 * kRecentSessions >= modStarts.size();
            for (const Crash& c : crashes) {
                size_t lastBefore = modStarts.size();
                for (size_t j = 0; j < modStarts.size(); ++j)
                    if (modStarts[j].first <= c.when) lastBefore = j;
                if (lastBefore < modStarts.size() && i <= lastBefore && i + 2 > lastBefore) take = true;
            }
        }
        if (take) modTaken.push_back(modStarts[i].second);
    }

    Info(b, L"");
    Info(b, L"Game sessions in the bundle, newest first (the Script Extender's log of each, and the mod's logs that started in it):");
    for (const Span& s : spans) Info(b, L"  started " + UtcText(s.from) + L": " + s.why);
    for (const Crash& c : crashes)
        if (!sessionOf(c.when)) Info(b, L"  " + c.name + L": no Script Extender log of that session");
    if (spans.empty()) Info(b, L"  none: no Script Extender log in " + seDir + L" (is LogRuntime on?)");
    Detail(b, L"");
    Detail(b, L"Script Extender logs found in " + seDir + L": " + std::to_wstring(seLogs.size()) + L" files, " +
                  std::to_wstring(se.starts.size()) + L" sessions, newest first:");
    for (const LogFile& f : seLogs) {
        bool take = chosen(f.created);
        std::wstring why;
        // The runtime log only: the Osiris story trace (EnableLogging, on developers' machines)
        // runs to 200 MB a session and would make the zip too large to send.
        if (take && Lower(f.name).compare(0, 16, L"extender runtime") != 0) why = L"left out, not the runtime log";
        else if (take && (g_cancel || !Take(b, f.path, L"se-" + f.name))) why = L"could not be read";
        if (take && why.empty()) Info(b, L"  se-" + f.name + L", " + SizeText(f.size));
        Detail(b, L"    started " + UtcText(f.created) + L", last written " + UtcText(f.written) + L"  " + SizeText(f.size) + L"  " +
                      f.name + (take && why.empty() ? L"  [in the bundle]" : why.empty() ? L"" : L"  [" + why + L"]"));
    }

    // The mod's folder: those session logs, and everything else but Lua and map data.
    Info(b, L"");
    std::wstring taken;
    for (int n : modTaken) taken += L" " + std::to_wstring(n);
    Info(b, L"The mod's folder " + p.loose + L": " + std::to_wstring(modStarts.size()) + L" logged sessions; in the bundle:" +
                (taken.empty() ? L" none" : taken));
    Detail(b, L"");
    Detail(b, L"The mod's logged sessions, first file's start:");
    for (const auto& s : modStarts) {
        bool in = std::find(modTaken.begin(), modTaken.end(), s.second) != modTaken.end();
        Detail(b, L"    " + std::to_wstring(s.second) + L"  " + UtcText(s.first) + (in ? L"  [in the bundle]" : L""));
    }
    std::vector<std::wstring> left;
    for (const LogFile& f : mod) {
        std::wstring low = Lower(f.name);
        int n = SessionOf(f.name);
        if (low.size() > 4 && low.compare(low.size() - 4, 4, L".lua") == 0) continue;  // the mod itself
        if (n >= 0 && std::find(modTaken.begin(), modTaken.end(), n) == modTaken.end()) continue;  // listed above
        std::wstring why;
        if (MapData(f.name)) why = L"map data";
        else if (n < 0 && f.size > kTakeAtMost) why = L"larger than " + SizeText(kTakeAtMost);
        else if (g_cancel) why = L"cancelled";
        else if (!Take(b, f.path, L"mod-" + f.name)) why = L"could not be read";
        if (!why.empty()) left.push_back(L"    " + f.name + L" (" + SizeText(f.size) + L"): " + why);
    }
    Info(b, L"  left out: " + (left.empty() ? std::wstring(L"nothing") : std::to_wstring(left.size()) + L" files, listed at the end"));
    if (!left.empty()) {
        Detail(b, L"");
        Detail(b, L"Left out of the mod's folder:");
        for (const std::wstring& l : left) Detail(b, l);
    }

    // The game's settings the mod touches, and the installer's logs.
    Take(b, p.settings, L"game-modsettings.lsx");
    if (FileExists(p.inputs)) Take(b, p.inputs, L"game-inputconfig_p1.json");
    for (const wchar_t* f : {L"ScriptExtenderSettings.json", L"ScriptExtenderUpdaterConfig.json"})
        if (FileExists(p.bin + L"\\" + f)) Take(b, p.bin + L"\\" + f, std::wstring(L"game-bin-") + f);
    std::wstring lastRun = Env(L"TEMP") + L"\\BG3Access-setup.log";
    if (FileExists(lastRun)) Take(b, lastRun, L"setup-previous-run.log");

    Info(b, L"");
    if (!g_cancel) RunDiagnostic(b);
    if (!b.failed.empty()) Info(b, L"Could not be read:" + b.failed);
    std::string text;
    for (const std::wstring& l : b.info) text += Narrow(l) + "\r\n";
    text += "\r\nDetails\r\n";
    for (const std::wstring& l : b.detail) text += Narrow(l) + "\r\n";
    WriteText(b.staging + L"\\system-info.txt", text, job->err);
    text.clear();
    for (const std::wstring& l : g_log) text += Narrow(l) + "\r\n";
    WriteText(b.staging + L"\\setup-this-run.log", text, job->err);
    if (g_cancel) { job->err = T(L"отменено", L"cancelled"); DeleteTree(b.staging); return false; }

    // Windows' own tar.exe writes the zip (-a: the format from the name).
    std::vector<std::wstring> names;
    ListFiles(b.staging, L"", names);
    std::wstring tar = L"\"" + Env(L"SystemRoot") + L"\\System32\\tar.exe\" -a -c -f \"" + job->zip + L"\" -C \"" + b.staging + L"\"";
    std::wstring cmd = tar;
    for (const std::wstring& n : names) cmd += L" \"" + n + L"\"";
    if (cmd.size() > 30000) cmd = tar + L" .";
    DeleteFileW(job->zip.c_str());
    bool ok = RunHidden(cmd, L"", 600000, L"tar.exe", job->err) && FileExists(job->zip);
    DeleteTree(b.staging);
    return ok;
}

// Downloads, or the desktop when Windows names no Downloads folder; /collectto:<folder> in tests.
static std::wstring BundleFolder() {
    if (!g_collectArg.empty()) return g_collectArg;
    PWSTR path = nullptr;
    std::wstring dir;
    if (SUCCEEDED(SHGetKnownFolderPath(FOLDERID_Downloads, 0, nullptr, &path)) && path) dir = path;
    CoTaskMemFree(path);
    if (dir.empty() || !DirExists(dir)) dir = DesktopFolder();
    return dir;
}

static std::wstring Collect(const Paths& p) {
    CollectJob job;
    job.p = p;
    SYSTEMTIME st;
    GetLocalTime(&st);
    wchar_t name[64];
    swprintf_s(name, L"BG3Access-logs-%04d%02d%02d-%02d%02d%02d.zip", st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond);
    std::wstring dir = BundleFolder();
    MakeDirs(dir);
    job.zip = dir + L"\\" + name;
    Log(L"collect: game " + p.game + L" -> " + job.zip);
    bool ok = RunBusy(T(L"Собираю журналы и дампы...", L"Collecting the logs and crash dumps..."), CollectWork, &job);
    if (!ok) {
        Log(L"collect FAILED: " + job.err);
        return T(L"Не удалось собрать журналы: ", L"Could not collect the logs: ") + (job.err.empty() ? T(L"отменено", L"cancelled") : job.err);
    }
    LARGE_INTEGER size{};
    WIN32_FILE_ATTRIBUTE_DATA fa;
    if (GetFileAttributesExW(job.zip.c_str(), GetFileExInfoStandard, &fa)) {
        size.LowPart = fa.nFileSizeLow;
        size.HighPart = (LONG)fa.nFileSizeHigh;
    }
    Log(L"collect: " + std::to_wstring(job.b.files) + L" files, " + std::to_wstring(job.b.dumps) + L" dumps, " +
        SizeText((ULONGLONG)size.QuadPart));
    if (!g_auto) ShellRunUnelevated(L"explorer.exe", L"/select,\"" + job.zip + L"\"");
    return T(L"Журналы собраны в один файл:\n", L"The logs are collected in one file:\n") + job.zip + L"\n\n" +
           std::to_wstring(job.b.files) + T(L" файлов, из них дампов при вылете: ", L" files, crash dumps among them: ") +
           std::to_wstring(job.b.dumps) + L", " + SizeText((ULONGLONG)size.QuadPart) + L"." +
           (job.b.failed.empty() ? L"" : T(L" Некоторые файлы не прочитались, это записано в system-info.txt.",
                                            L" Some files could not be read; system-info.txt names them.")) +
           T(L"\n\nПриложите этот файл к сообщению об ошибке на GitHub. Установщик ничего никуда не отправляет. В файле есть пути к папкам, а в них ваше имя пользователя Windows.",
             L"\n\nAttach this file to your bug report on GitHub. The installer sends nothing anywhere. The file holds folder paths, and with them your Windows user name.");
}

// ---------------------------------------------------------------- self-update

// The installer keeps itself current before it installs: the mod is always the newest (it is
// downloaded), but what the installer does with it (the key file, the mod policy, the crash
// dumps) is only as new as the exe the player happens to have. Modelled on the KOTOR
// accessibility installer's SelfUpdater.
//
// The release zip carries setup.txt (tools\package-release.ps1, from the BG3Access-Setup.exe
// built in the same run and published beside the zip):
//   version=1.4
//   sha256=<64 hex>
//   size=<bytes>
// When that version is newer than this exe, the exe of the same release is downloaded, and
// runs only when its SHA-256 and size match and its own version resource is newer than ours.
// The running exe is renamed to <name>.old (Windows allows renaming a running exe, not
// overwriting it), the new one takes its name, and it is started with this run's arguments
// and the package already downloaded (/source, /from), plus /updated:<our version>; it deletes
// the .old file once we have exited. Where the swap cannot be made (a read-only folder, an
// antivirus lock) the downloaded copy is started instead and says that the file the player
// started is still the old one.
//
// It never blocks: offline, no setup.txt (a release from before this), a bad hash, a "no":
// all of them go on with the exe that runs. It never goes back to an older version, and it
// does not run with /auto (nobody to ask) or /uninstall (removing must not need a download),
// except in tests with /setupsource:<exe> (a local exe instead of the download).

#pragma comment(lib, "version.lib")

static const wchar_t kAsideSuffix[] = L".old";

// The version in an exe's version resource ("1.4.0.0"), or "".
static std::wstring ExeVersion(const std::wstring& path) {
    DWORD handle = 0, n = GetFileVersionInfoSizeW(path.c_str(), &handle);
    if (!n) return L"";
    std::vector<BYTE> buf(n);
    VS_FIXEDFILEINFO* fi = nullptr;
    UINT len = 0;
    if (!GetFileVersionInfoW(path.c_str(), 0, n, buf.data()) || !VerQueryValueW(buf.data(), L"\\", (void**)&fi, &len) || !fi)
        return L"";
    return std::to_wstring(HIWORD(fi->dwFileVersionMS)) + L"." + std::to_wstring(LOWORD(fi->dwFileVersionMS)) + L"." +
           std::to_wstring(HIWORD(fi->dwFileVersionLS)) + L"." + std::to_wstring(LOWORD(fi->dwFileVersionLS));
}

static std::wstring RunningExe() {
    wchar_t buf[MAX_PATH * 2];
    DWORD n = GetModuleFileNameW(nullptr, buf, MAX_PATH * 2);
    return n && n < MAX_PATH * 2 ? std::wstring(buf, n) : L"";
}

// Housekeeping on every run: the .old exe a swap left beside us (waiting up to five seconds
// for the old run to exit when we were just started by it), and downloaded installers.
static void SelfUpdateCleanUp() {
    std::wstring aside = RunningExe() + kAsideSuffix;
    for (int i = 0; FileExists(aside); ++i) {
        if (DeleteFileW(aside.c_str())) { Log(L"self-update: removed " + aside); break; }
        if (g_updatedFrom.empty() || i >= 20) { Log(L"self-update: " + aside + L" still in use, left for the next run"); break; }
        Sleep(250);
    }
    for (const LogFile& f : FilesIn(WorkDir(), L"BG3Access-Setup-*.exe"))
        if (Lower(f.path) != Lower(RunningExe())) DeleteFileW(f.path.c_str());
}

struct SetupInfo { std::wstring version; std::string sha; unsigned long long size = 0; };

static SetupInfo ReadSetupInfo(const Package& pkg) {
    SetupInfo s;
    std::string text;
    if (!ReadAll(pkg.dir + L"\\setup.txt", text)) return s;
    if (text.size() >= 3 && (unsigned char)text[0] == 0xEF) text = text.substr(3);  // a byte-order mark
    for (std::string line : Lines(text)) {
        while (!line.empty() && (line.back() == ' ' || line.back() == '\t')) line.pop_back();
        if (StartsWith(line, "version=")) s.version = Widen(line.substr(8));
        else if (StartsWith(line, "sha256=")) s.sha = LowerAscii(line.substr(7));
        else if (StartsWith(line, "size=")) s.size = _strtoui64(line.c_str() + 5, nullptr, 10);
    }
    return s;
}

struct SetupFetch { std::wstring url, path, err; };

static bool SetupFetchWork(void* arg) {
    auto* job = (SetupFetch*)arg;
    std::string data;
    if (!HttpGetRetry(job->url, data, job->err)) return false;
    return WriteText(job->path, data, job->err);
}

// Starts exe with this run's arguments (not /updated, /source, /from) and the ones given.
static bool StartWith(const std::wstring& exe, const std::wstring& extra) {
    std::wstring cmd = L"\"" + exe + L"\"";
    int argc = 0;
    wchar_t** argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    for (int i = 1; i < argc; ++i) {
        std::wstring a = argv[i], low = Lower(a);
        if (low.compare(0, 9, L"/updated:") == 0 || low.compare(0, 8, L"/source:") == 0 || low.compare(0, 6, L"/from:") == 0) continue;
        cmd += L" \"" + a + L"\"";
    }
    LocalFree(argv);
    cmd += L" " + extra;
    STARTUPINFOW si = {sizeof si};
    PROCESS_INFORMATION pi = {};
    bool ok = CreateProcessW(nullptr, &cmd[0], nullptr, nullptr, FALSE, 0, nullptr, nullptr, &si, &pi) != 0;
    Log(L"self-update: started " + cmd + (ok ? L"" : L" FAILED " + ErrText(GetLastError())));
    if (ok) { CloseHandle(pi.hThread); CloseHandle(pi.hProcess); }
    return ok;
}

// True when a newer installer took over: the caller ends this run without a word.
static bool SelfUpdate(const Package& pkg) {
    if (!g_updatedFrom.empty() || g_noSelfUpdate || g_uninstall || g_collect) return false;
    if (g_auto && g_setupSourceArg.empty()) return false;
    SetupInfo info = ReadSetupInfo(pkg);
    if (info.version.empty()) { Log(L"self-update: the release has no setup.txt"); return false; }
    if (CompareVersions(info.version, kSetupVersion) <= 0) { Log(L"self-update: installer " + std::wstring(kSetupVersion) + L" is current"); return false; }
    if (info.sha.size() != 64) { Log(L"self-update: setup.txt has no usable sha256, not updating"); return false; }
    if (g_setupSourceArg.empty() && pkg.tag.empty()) { Log(L"self-update: no release to download it from"); return false; }
    int r = Ask(T(L"Вышла новая версия установщика: ", L"A newer installer is out: ") + info.version +
                    T(L" (у вас ", L" (this one is ") + kSetupVersion +
                    T(L"). Сначала обновить установщик? Он скачается, заменит этот файл и продолжит сам.",
                      L"). Update the installer first? It downloads, replaces this file and goes on by itself."),
                MB_YESNO | MB_ICONQUESTION, IDYES);
    if (r != IDYES) { Log(L"self-update: declined"); return false; }

    SetupFetch job;
    job.path = WorkDir() + L"\\BG3Access-Setup-" + info.version + L".exe";
    if (!g_setupSourceArg.empty()) {
        if (!CopyFileW(g_setupSourceArg.c_str(), job.path.c_str(), FALSE)) job.err = ErrText(GetLastError());
    } else {
        job.url = L"https://github.com/" + g_repo + L"/releases/download/" + pkg.tag + L"/BG3Access-Setup.exe";
        RunBusy(T(L"Скачиваю новую версию установщика...", L"Downloading the new installer..."), SetupFetchWork, &job);
    }
    std::wstring problem;
    std::string have = FileSha256(job.path);
    WIN32_FILE_ATTRIBUTE_DATA fa = {};
    unsigned long long size = GetFileAttributesExW(job.path.c_str(), GetFileExInfoStandard, &fa)
                                  ? ((unsigned long long)fa.nFileSizeHigh << 32) | fa.nFileSizeLow : 0;
    std::wstring fileVersion = ExeVersion(job.path);
    if (!FileExists(job.path)) problem = job.err.empty() ? T(L"отменено", L"cancelled") : job.err;
    else if (have != info.sha) problem = L"sha256 " + Widen(have) + L", setup.txt says " + Widen(info.sha);
    else if (info.size && size != info.size) problem = L"size " + std::to_wstring(size) + L", setup.txt says " + std::to_wstring(info.size);
    else if (CompareVersions(fileVersion, kSetupVersion) <= 0) problem = L"its version resource says " + fileVersion;
    if (!problem.empty()) {
        Log(L"self-update FAILED: " + problem);
        DeleteFileW(job.path.c_str());
        Tell(T(L"Не удалось обновить установщик (", L"Could not update the installer (") + problem +
             T(L"). Продолжаю с этой версией.", L"). Going on with this version."), MB_ICONWARNING);
        return false;
    }
    Log(L"self-update: " + job.path + L" verified, version " + fileVersion);

    // The new exe into our place; where that cannot be done, the downloaded copy runs.
    std::wstring self = RunningExe(), aside = self + kAsideSuffix, target = job.path;
    DeleteFileW(aside.c_str());
    if (!self.empty() && MoveFileExW(self.c_str(), aside.c_str(), MOVEFILE_REPLACE_EXISTING)) {
        if (MoveFileExW(job.path.c_str(), self.c_str(), MOVEFILE_COPY_ALLOWED | MOVEFILE_REPLACE_EXISTING | MOVEFILE_WRITE_THROUGH)) {
            target = self;
            Log(L"self-update: replaced " + self + L", the old one is " + aside + L" until the new one removes it");
        } else {
            Log(L"self-update: could not move the new installer into place: " + ErrText(GetLastError()));
            DeleteFileW(self.c_str());  // a copy across drives that died halfway
            MoveFileExW(aside.c_str(), self.c_str(), MOVEFILE_REPLACE_EXISTING);
        }
    } else {
        Log(L"self-update: could not move the running installer aside: " + ErrText(GetLastError()));
    }
    std::wstring extra = L"\"/updated:" + std::wstring(kSetupVersion) + L"\"";
    // The release already here goes along: a local one as it was given, a downloaded one as
    // its unpacked folder (named BG3Access-<version>) with the address it came from.
    if (!g_source.empty()) extra += L" \"/source:" + g_source + L"\"";
    else if (!pkg.dir.empty()) extra += L" \"/source:" + pkg.dir + L"\" \"/from:" + pkg.source + L"\"";
    return StartWith(target, extra);
}

// The line the updated installer adds to its last message.
static std::wstring SelfUpdateNotice() {
    if (g_updatedFrom.empty()) return L"";
    bool staged = Lower(Parent(RunningExe())) == Lower(WorkDir());
    return T(L"Установщик обновился с версии ", L"The installer updated itself from version ") + g_updatedFrom +
           T(L" до ", L" to ") + kSetupVersion + L"." +
           (staged ? T(L" Файл, который вы запускали, заменить не удалось: в следующий раз скачайте BG3Access-Setup.exe заново.",
                       L" The file you started could not be replaced: next time, download BG3Access-Setup.exe again.")
                   : L"") +
           L"\n\n";
}

static std::wstring Run(std::wstring root) {
    if (root.empty()) {
        if (g_auto) return T(L"Игра не найдена.", L"Game not found.");
        Tell(T(L"Baldur's Gate 3 не найдена автоматически.\n\nСейчас откроется окно выбора папки. Выберите папку, в которую установлена игра: в ней есть папки bin и Data.",
               L"Baldur's Gate 3 was not found automatically.\n\nA folder window opens now. Choose the folder the game is installed in: it holds the bin and Data folders."));
        for (;;) {
            std::wstring pick;
            if (!PickFolder(pick)) return T(L"Отменено.", L"Cancelled.");
            Log(L"picked: " + pick);
            if (GameRoot(pick, root)) break;
            int r = Ask(T(L"В этой папке нет игры:\n", L"This folder holds no game:\n") + pick +
                            T(L"\n\nНужна папка, внутри которой есть bin\\bg3.exe. Выбрать ещё раз?", L"\n\nThe right folder holds bin\\bg3.exe. Choose again?"),
                        MB_RETRYCANCEL | MB_ICONWARNING, IDCANCEL);
            if (r != IDRETRY) return T(L"Отменено.", L"Cancelled.");
        }
    }
    if (g_collect) return Collect(MakePaths(root));  // the game may run: its logs are read as they stand
    for (;;) {
        std::wstring running = GameRunning();
        if (running.empty()) break;
        Log(L"game running: " + running);
        int r = Ask(T(L"Baldur's Gate 3 сейчас запущена (", L"Baldur's Gate 3 is running (") + running +
                        T(L"). Закройте игру и нажмите «Повторить».", L"). Close it and press Retry."),
                    MB_RETRYCANCEL | MB_ICONWARNING, IDCANCEL);
        if (r != IDRETRY) return T(L"Отменено: игра запущена.", L"Cancelled: the game is running.");
    }
    Paths p = MakePaths(root);
    Log(L"game " + p.game + L" | appdata " + p.appData);
    Record rec = ReadRecord(p);
    bool installed = rec.ok || (FileExists(p.bin + L"\\BG3ScriptExtender.dll") && FileExists(p.appData + L"\\Mods\\BG3Access.pak"));
    std::wstring have = rec.ok ? rec.version : L"";
    if (installed && g_uninstall) return Uninstall(p);
    if (installed && g_trials) return TrialsSetup(p);
    if (!installed && g_uninstall) return T(L"Мод не установлен, удалять нечего.", L"The mod is not installed.");
    // The player profile: the game makes it at its first start, and the mod is switched on there.
    if (!FileExists(p.settings)) {
        Log(L"no " + p.settings);
        return T(L"Игра ещё ни разу не запускалась на этом компьютере, поэтому мод пока некуда включить. Ничего не изменено.\n\nЗапустите Baldur's Gate 3 один раз, дождитесь главного меню, выйдите из игры и запустите установщик ещё раз.",
                 L"The game has never been started on this computer, so there is nowhere to switch the mod on yet. Nothing changed.\n\nStart Baldur's Gate 3 once, wait for the main menu, quit, and run the installer again.");
    }

    Package pkg;
    std::wstring err;
    bool got = GetPackage(pkg, err);
    if (!got) Log(L"package FAILED: " + err);
    if (got && SelfUpdate(pkg)) { g_handedOver = true; return L""; }
    if (installed) {
        std::wstring title = std::wstring(kMod) + T(L" уже установлен", L" is already installed") +
                             (have.empty() ? L"" : T(L", версия ", L", version ") + have) + L".";
        std::wstring text;
        std::vector<Choice> choices;
        enum { kUpdate = 201, kRemove = 202, kCollect = 203, kTrials = 204 };
        if (got) {
            int cmp = have.empty() ? -1 : CompareVersions(have, pkg.version);
            if (cmp < 0) {
                text = T(L"Доступна новая версия ", L"A new version is available: ") + pkg.version + L".";
                choices.push_back({kUpdate, T(L"Обновить до версии ", L"Update to version ") + pkg.version});
            } else {
                text = T(L"У вас последняя версия.", L"You have the newest version.");
                choices.push_back({kUpdate, T(L"Переустановить версию ", L"Reinstall version ") + pkg.version});
            }
        } else {
            text = T(L"Не удалось проверить обновления: ", L"Could not check for updates: ") + err;
        }
        choices.push_back({kTrials, T(L"Испытания Trials of Tav\nУстановить скачанные с Nexus Mods моды испытаний и создать ярлыки, которые включают и выключают их",
                                      L"Trials of Tav\nInstall the Trials mods downloaded from Nexus Mods and make shortcuts that switch them on and off")});
        choices.push_back({kRemove, T(L"Удалить мод\nУбрать мод из игры и вернуть её настройки",
                                      L"Remove the mod\nTake the mod out of the game and put its settings back")});
        choices.push_back({kCollect, T(L"Собрать журналы для сообщения об ошибке\nЖурналы игры, Script Extender и мода и дампы при вылете в один zip-файл в папке «Загрузки»",
                                       L"Collect logs for a bug report\nThe game's, the Script Extender's and the mod's logs and crash dumps in one zip in Downloads")});
        int r = Choose(title, text, choices, got ? kUpdate : IDCANCEL);
        if (r == kRemove) return Uninstall(p);
        if (r == kCollect) return Collect(p);
        if (r == kTrials) return TrialsSetup(p);
        if (r != kUpdate) return T(L"Без изменений.", L"Nothing changed.");
    } else if (!got) {
        return T(L"Не удалось скачать мод: ", L"Could not download the mod: ") + err +
               T(L"\nПроверьте подключение к интернету и запустите установщик ещё раз.", L"\nCheck the internet connection and run the installer again.");
    }
    bool ok = false;
    std::wstring report = Install(p, pkg, ok);
    if (ok) {
        std::string text;
        for (const std::wstring& l : g_log) text += Narrow(l) + "\r\n";
        WriteText(p.loose + L"\\setup.log", text, err);
    }
    return report;
}

static void WriteLog() {
    std::string text;
    for (const std::wstring& l : g_log) text += Narrow(l) + "\r\n";
    std::wstring err, temp = Env(L"TEMP");
    if (!temp.empty()) WriteText(temp + L"\\BG3Access-setup.log", text, err);
}

int WINAPI wWinMain(HINSTANCE, HINSTANCE, LPWSTR, int) {
    g_ru = PRIMARYLANGID(GetUserDefaultUILanguage()) == LANG_RUSSIAN;
    bool check = false, findOnly = false;
    int argc = 0;
    wchar_t** argv = CommandLineToArgvW(GetCommandLineW(), &argc);
    for (int i = 1; i < argc; ++i) {
        std::wstring a = argv[i];
        if (_wcsicmp(a.c_str(), L"/auto") == 0) g_auto = true;
        else if (_wcsicmp(a.c_str(), L"/uninstall") == 0) g_uninstall = true;
        else if (_wcsicmp(a.c_str(), L"/check") == 0) check = true;
        else if (_wcsicmp(a.c_str(), L"/find") == 0) findOnly = true;
        else if (_wcsicmp(a.c_str(), L"/en") == 0) g_ru = false;
        else if (_wcsnicmp(a.c_str(), L"/game:", 6) == 0) g_gameArg = a.substr(6);
        else if (_wcsnicmp(a.c_str(), L"/appdata:", 9) == 0) g_appDataArg = a.substr(9);
        else if (_wcsnicmp(a.c_str(), L"/source:", 8) == 0) g_source = a.substr(8);
        else if (_wcsnicmp(a.c_str(), L"/repo:", 6) == 0) g_repo = a.substr(6);
        else if (_wcsnicmp(a.c_str(), L"/steam:", 7) == 0) g_steamArg = a.substr(7);
        else if (_wcsnicmp(a.c_str(), L"/desktop:", 9) == 0) g_desktopArg = a.substr(9);
        else if (_wcsnicmp(a.c_str(), L"/wer:", 5) == 0) g_werArg = a.substr(5);
        else if (_wcsicmp(a.c_str(), L"/collect") == 0) g_collect = true;
        else if (_wcsicmp(a.c_str(), L"/noselfupdate") == 0) g_noSelfUpdate = true;
        else if (_wcsnicmp(a.c_str(), L"/updated:", 9) == 0) g_updatedFrom = a.substr(9);
        else if (_wcsnicmp(a.c_str(), L"/setupsource:", 13) == 0) g_setupSourceArg = a.substr(13);
        else if (_wcsnicmp(a.c_str(), L"/from:", 6) == 0) g_fromArg = a.substr(6);
        else if (_wcsnicmp(a.c_str(), L"/collectto:", 11) == 0) g_collect = true, g_collectArg = a.substr(11);
        else if (_wcsnicmp(a.c_str(), L"/modset:", 8) == 0) g_modset = Lower(a.substr(8));
        else if (_wcsnicmp(a.c_str(), L"/downloads:", 11) == 0) g_downloadsArg = a.substr(11);
        else if (_wcsicmp(a.c_str(), L"/trials") == 0) g_trials = true;
        else if (_wcsnicmp(a.c_str(), L"/archivers:", 11) == 0) g_archiversArg = a.substr(11);
    }
    LocalFree(argv);
    CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);
#ifdef MODSET_ONLY
    // BG3Access-ModSet.exe, run by the Trials shortcuts: it only switches the set, with the
    // player's own rights (the mod list lives in their profile).
    if (g_modset != L"on" && g_modset != L"off") {
        Tell(T(L"Эта программа включает и выключает набор испытаний Trials of Tav. Открывайте её ярлыками «",
               L"This program switches the Trials of Tav set on and off. Open it with the shortcuts \"") +
             SetShortcutName(true) + T(L"» и «", L"\" and \"") + SetShortcutName(false) + T(L"» на рабочем столе.", L"\" on the desktop."));
        CoUninitialize();
        return 1;
    }
    {
        Log(L"BG3 Access mod set switch " + std::wstring(kSetupVersion) + L": " + g_modset);
        bool ok = false;
        std::wstring text = ModSetSwitch(MakePaths(L""), g_modset == L"on", ok);
        Tell(text, ok ? MB_ICONINFORMATION : MB_ICONWARNING);
        WriteLog();
        CoUninitialize();
        return ok ? 0 : 2;
    }
#endif
    SYSTEMTIME st;
    GetLocalTime(&st);
    wchar_t stamp[64];
    swprintf_s(stamp, L"%04d-%02d-%02d %02d:%02d:%02d", st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond);
    Log(std::wstring(L"BG3 Access setup ") + kSetupVersion + L" " + stamp + L" repo " + g_repo + (g_auto ? L" auto" : L"") +
        (g_uninstall ? L" uninstall" : L"") + (g_updatedFrom.empty() ? L"" : L" updated from " + g_updatedFrom));
    SelfUpdateCleanUp();

    if (check) {  // test: find, download and unpack the newest release
        FetchJob job;
        bool ok = FetchWork(&job);
        std::vector<std::wstring> files;
        ListFiles(job.pkg.dir, L"", files);
        Log(std::wstring(L"check ") + (ok ? L"ok" : L"FAILED " + job.err) + L", " + std::to_wstring(files.size()) + L" files in " + job.pkg.dir);
        WriteLog();
        return ok ? 0 : 1;
    }
    std::vector<std::wstring> found = FindGame();
    if (findOnly) { WriteLog(); CoUninitialize(); return found.empty() ? 1 : 0; }
    std::wstring root = found.empty() ? L"" : found[0];
    if (!g_auto && !g_uninstall && found.size() > 1) {
        std::vector<Choice> choices;
        for (size_t i = 0; i < found.size(); ++i) choices.push_back({(int)(100 + i), found[i]});
        int r = Choose(T(L"Найдено несколько копий игры. В какую установить мод?", L"Several copies of the game were found. Which one gets the mod?"),
                       L"", choices, 100);
        if (r < 100 || r >= 100 + (int)found.size()) root.clear(), found.clear();
        else root = found[r - 100];
        if (root.empty()) {
            Tell(T(L"Установка отменена. Ничего не изменено.", L"Setup cancelled. Nothing was changed."));
            WriteLog();
            CoUninitialize();
            return 1;
        }
    }
    std::wstring summary = Run(root);
    if (g_handedOver) {  // the newer installer goes on and has the last word
        WriteLog();
        CoUninitialize();
        return 0;
    }
    Tell(SelfUpdateNotice() + summary + T(L"\n\nЗапустите установщик ещё раз в любой момент, чтобы обновить или удалить мод или установить испытания Trials of Tav.",
                     L"\n\nRun this installer again any time to update or remove the mod, or to install the Trials of Tav set."));
    WriteLog();
    CoUninitialize();
    return 0;
}
