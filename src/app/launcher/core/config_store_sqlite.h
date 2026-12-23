#pragma once
#include <QJsonObject>
#include <QString>

namespace DarkerLab {
// Launcher settings live in root/darkerlab.db (settings key "launcher.config").
// A legacy config.json is imported once when the database has no settings yet
// and is never read or written again after that.
namespace ConfigStoreSqlite {
inline constexpr const char* SettingKey = "launcher.config";

QJsonObject load(const QString& root, const QString& version);
void save(const QString& root, const QJsonObject& config);
QJsonObject normalizeVersion(QJsonObject config, const QString& version);
}
}
