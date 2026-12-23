#pragma once
#include <windows.h>
#include <cwchar>
#include <string>
#include <vector>

inline std::wstring DarkerLabRootW() {
    wchar_t value[32768] = {};
    DWORD length = GetEnvironmentVariableW(L"DARKERLAB_ROOT", value, 32768);
    if (length > 0 && length < 32768) {
        std::wstring result(value, length);
        for (wchar_t& c : result) if (c == L'\\') c = L'/';
        while (result.size() > 1 && result.back() == L'/') result.pop_back();
        return result;
    }
    return L".";
}

inline std::wstring DarkerLabGameRootW() {
    wchar_t game[32768] = {};
    DWORD gameLength = GetEnvironmentVariableW(L"DARKERLAB_GAME_PATH", game, 32768);
    if (gameLength > 0 && gameLength < 32768) {
        std::wstring root(game, gameLength);
        for (wchar_t& c : root) if (c == L'\\') c = L'/';
        while (root.size() > 1 && root.back() == L'/') root.pop_back();
        return root;
    }
    wchar_t exe[32768] = {};
    GetModuleFileNameW(nullptr, exe, 32768);
    std::wstring path(exe);
    for (wchar_t& c : path) if (c == L'\\') c = L'/';
    auto pos = path.find(L"/DungeonCrawler/Binaries/Win64/");
    if (pos != std::wstring::npos) return path.substr(0, pos);
    return DarkerLabRootW();
}

inline std::wstring DarkerLabWin64W() {
    return DarkerLabGameRootW() + L"/DungeonCrawler/Binaries/Win64";
}

inline const std::wstring& DarkerLabWin64ExeW() {
    static const std::wstring value = DarkerLabWin64W() + L"/DungeonCrawler.exe";
    return value;
}

inline std::wstring DarkerLabModW() {
    return DarkerLabWin64W() + L"/ue4ss/Mods/TrainingCamp/";
}

inline std::string DarkerLabOutA() {
    const std::wstring value = DarkerLabRootW() + L"/runtime/";
    int length = WideCharToMultiByte(CP_UTF8, 0, value.data(), int(value.size()), nullptr, 0, nullptr, nullptr);
    std::string result(size_t(length), '\0');
    if (length > 0) WideCharToMultiByte(CP_UTF8, 0, value.data(), int(value.size()), &result[0], length, nullptr, nullptr);
    return result;
}
