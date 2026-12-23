// UE4SS load-timing proxy. The game imports dwmapi.dll before its UObject CDOs
// exist; loading UE4SS at process attach makes UE4SS post-initialization fail.
// Forward DWM calls to the system copy (dwmapi_orig.dll, installed beside the
// game) and load UE4SS only after the engine log reports that initialization
// finished. A visible window can appear tens of seconds before the GameMode
// CDOs exist, which made the old window/delay heuristic fail on slow machines.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <cstdio>
#include <cstdlib>
#include <string>
#include <algorithm>

static void logLine(const wchar_t* message) {
    wchar_t path[32768] = {};
    GetModuleFileNameW(nullptr, path, 32768);
    wchar_t* slash = wcsrchr(path, L'\\');
    if (slash) *slash = 0;
    wcscat_s(path, L"\\ue4ss-delay.log");
    FILE* file = nullptr;
    _wfopen_s(&file, path, L"a");
    if (file) { fwprintf(file, L"%ls\n", message); fclose(file); }
}

static std::wstring engineLogPath() {
    wchar_t base[32768] = {};
    DWORD length = GetEnvironmentVariableW(L"LOCALAPPDATA", base, 32768);
    if (length == 0 || length >= 32768) return {};
    std::wstring path = base;
    path += L"\\DungeonCrawler\\Saved\\Logs\\DungeonCrawler.log";
    return path;
}

static ULONGLONG fileSize(const std::wstring& path) {
    WIN32_FILE_ATTRIBUTE_DATA data = {};
    if (!GetFileAttributesExW(path.c_str(), GetFileExInfoStandard, &data)) return 0;
    return (ULONGLONG(data.nFileSizeHigh) << 32) | data.nFileSizeLow;
}

static bool engineReady(const std::wstring& path, ULONGLONG& offset) {
    HANDLE file = CreateFileW(path.c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                              nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file == INVALID_HANDLE_VALUE) return false;
    LARGE_INTEGER size = {};
    bool ready = false;
    if (GetFileSizeEx(file, &size)) {
        const ULONGLONG total = ULONGLONG(size.QuadPart);
        if (total < offset) offset = 0;
        if (total > offset) {
            LARGE_INTEGER position = {};
            position.QuadPart = LONGLONG(offset);
            if (SetFilePointerEx(file, position, nullptr, FILE_BEGIN)) {
                const DWORD want = DWORD(std::min<ULONGLONG>(total - offset, 1024 * 1024));
                std::string text(want, '\0');
                DWORD read = 0;
                if (ReadFile(file, &text[0], want, &read, nullptr) && read > 0) {
                    text.resize(read);
                    if (text.find("Engine Initialization) Total time:") != std::string::npos ||
                        text.find("LogLoad: Game class is '") != std::string::npos) ready = true;
                    offset += read;
                }
            }
        }
    }
    CloseHandle(file);
    return ready;
}

static DWORD WINAPI waitThenLoad(LPVOID) {
    const auto path = engineLogPath();
    ULONGLONG offset = path.empty() ? 0 : fileSize(path);
    const ULONGLONG started = GetTickCount64();
    bool ready = false;
    while (GetTickCount64() - started < 180000) {
        if (!path.empty() && engineReady(path, offset)) { ready = true; break; }
        Sleep(250);
    }
    wchar_t marker[160] = {};
    swprintf_s(marker, L"engine=%s elapsed=%llu offset=%llu", ready ? L"ready" : L"timeout",
               GetTickCount64() - started, offset);
    logLine(marker);
    if (ready) Sleep(1000);
    wchar_t pathBuffer[32768] = {};
    GetModuleFileNameW(nullptr, pathBuffer, 32768);
    wchar_t* slash = wcsrchr(pathBuffer, L'\\');
    if (slash) *slash = 0;
    wchar_t dll[32768] = {};
    swprintf_s(dll, L"%s\\ue4ss\\UE4SS.dll", pathBuffer);
    HMODULE module = LoadLibraryW(dll);
    if (!module) {
        swprintf_s(dll, L"%s\\UE4SS.dll", pathBuffer);
        module = LoadLibraryW(dll);
    }
    wchar_t message[256] = {};
    swprintf_s(message, L"UE4SS load=%p err=%lu", (void*)module, module ? 0ul : GetLastError());
    logLine(message);
    return 0;
}

BOOL WINAPI DllMain(HINSTANCE instance, DWORD reason, LPVOID) {
    if (reason == DLL_PROCESS_ATTACH) {
        DisableThreadLibraryCalls(instance);
        logLine(L"delay proxy attach");
        HANDLE thread = CreateThread(nullptr, 0, waitThenLoad, nullptr, 0, nullptr);
        if (thread) CloseHandle(thread);
    }
    return TRUE;
}
