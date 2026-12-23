#include "config_store_sqlite.h"
#include "backend_support.h"
#include "data_store.h"
#include "i18n.h"
#include <QDir>
#include <QFileInfo>
#include <QJsonValue>
#include <QVariant>
#include <memory>

namespace DarkerLab {
namespace ConfigStoreSqlite {
namespace {
constexpr int CurrentSchema = 2;

QJsonObject normalizeSchema(const QJsonObject& loaded) {
    const int schema = loaded.value(QStringLiteral("ConfigSchema")).toInt(0);
    if (schema > CurrentSchema)
        throw BackendError(DarkerLab::tr("配置来自更新版本的启动器，请使用新版启动器。", "The configuration belongs to a newer launcher version."));
    auto object = ConfigStore::defaults();
    if (schema < CurrentSchema) {
        for (const auto& key : {QStringLiteral("SourcePath"), QStringLiteral("TargetPath"), QStringLiteral("AutoDetectSteam"), QStringLiteral("DarkMode"), QStringLiteral("PaperSidebar"), QStringLiteral("Language"), QStringLiteral("TargetPathDefault")})
            if (loaded.contains(key)) object.insert(key, loaded.value(key));
        return object;
    }
    for (auto it = loaded.begin(); it != loaded.end(); ++it) object.insert(it.key(), it.value());
    object.insert(QStringLiteral("ConfigSchema"), CurrentSchema);
    return object;
}

std::unique_ptr<DataStore> openStore(const QString& root) {
    auto store = std::make_unique<DataStore>(root);
    QString error;
    if (!store->open(&error)) throw BackendError(error.isEmpty() ? QStringLiteral("无法打开设置数据库。") : error);
    return store;
}
}

QJsonObject normalizeVersion(QJsonObject config, const QString& version) {
    if (config.value(QStringLiteral("ConfigVersion")).toString() != version) {
        config.remove(QStringLiteral("TrainingPreset"));
        config.insert(QStringLiteral("ConfigVersion"), version);
    }
    return config;
}

QJsonObject load(const QString& root, const QString& version) {
    auto store = openStore(root);
    QString error;
    const auto stored = store->getSetting(QString::fromLatin1(SettingKey), {}, &error);
    if (!error.isEmpty()) throw BackendError(error);
    if (stored.isValid()) {
        const auto object = QJsonValue::fromVariant(stored).toObject();
        if (object.isEmpty())
            throw BackendError(DarkerLab::tr("SQLite 中的启动器配置已损坏。", "The launcher settings stored in SQLite are corrupt."));
        return normalizeVersion(normalizeSchema(object), version);
    }
    const auto legacy = QDir(root).filePath(QStringLiteral("config.json"));
    if (!QFileInfo::exists(legacy)) return normalizeVersion(ConfigStore::defaults(), version);
    const auto config = normalizeVersion(ConfigStore::load(legacy), version);
    if (!store->setSetting(QString::fromLatin1(SettingKey), config, &error))
        throw BackendError(error.isEmpty() ? QStringLiteral("无法保存迁移后的设置。") : error);
    return config;
}

void save(const QString& root, const QJsonObject& config) {
    if (config.value(QStringLiteral("ConfigSchema")).toInt(0) > CurrentSchema)
        throw BackendError(DarkerLab::tr("不能覆盖更新版本的配置。", "A newer configuration cannot be overwritten."));
    auto normalized = config;
    normalized.insert(QStringLiteral("ConfigSchema"), CurrentSchema);
    auto store = openStore(root);
    QString error;
    if (!store->setSetting(QString::fromLatin1(SettingKey), normalized, &error))
        throw BackendError(error.isEmpty() ? QStringLiteral("无法保存设置。") : error);
}
}
}
