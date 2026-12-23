#pragma once

#include <QString>

namespace DarkerLab {

enum class UiLanguage { Chinese, English };

inline UiLanguage currentLanguage = UiLanguage::Chinese;
inline UiLanguage uiLanguage() { return currentLanguage; }
inline void setUiLanguage(UiLanguage language) { currentLanguage = language; }
inline QString tr(const char* chinese, const char* english) {
    return QString::fromUtf8(currentLanguage == UiLanguage::English ? english : chinese);
}

}  // namespace DarkerLab
