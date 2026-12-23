#pragma once
#include <string_view>
#include <cwchar>

namespace DarkerLab {
inline bool isDistributionName(std::wstring_view name) {
    constexpr std::wstring_view prefix = L"" DARKERLAB_PRODUCT_NAME L"v";
    constexpr std::wstring_view extension = L".exe";
    return name.size() > prefix.size() + extension.size() &&
        _wcsnicmp(name.data(), prefix.data(), prefix.size()) == 0 &&
        name[prefix.size()] >= L'0' && name[prefix.size()] <= L'9' &&
        _wcsnicmp(name.data() + name.size() - extension.size(), extension.data(), extension.size()) == 0;
}
}
