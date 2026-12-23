#include "data_store.h"
#include <QDir>
#include <QFileInfo>
#include <QDateTime>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonParseError>
#include <QJsonValue>
#include <QMap>
#include <QPair>
#include <QSet>
#include <QSqlError>
#include <QSqlQuery>
#include <QThread>
#include <QTimeZone>
#include <QVector>
#include <exception>
#include <utility>

namespace DarkerLab {
namespace {
QString encodeSetting(const QVariant& value) {
    QJsonArray wrapper;
    wrapper.append(QJsonValue::fromVariant(value));
    return QString::fromUtf8(QJsonDocument(wrapper).toJson(QJsonDocument::Compact));
}

QVariant decodeSetting(const QString& text) {
    const auto document = QJsonDocument::fromJson(text.toUtf8());
    if(!document.isArray()) return text;
    const auto wrapper = document.array();
    return wrapper.isEmpty() ? QVariant() : wrapper.at(0).toVariant();
}

bool validSoloName(const QString& name) {
    if(name.isEmpty() || name.size() < 2 || name.size() > 24) return false;
    for(const QChar ch : name) {
        if(ch.unicode() < 0x20 || ch.unicode() == 0x7f || ch == u'<' || ch == u'>') return false;
    }
    return true;
}

qint64 createdSeconds(const QString& text) {
    auto parsed = QDateTime::fromString(text, QStringLiteral("yyyy-MM-dd HH:mm:ss"));
    if(!parsed.isValid()) parsed = QDateTime::fromString(text, Qt::ISODate);
    if(!parsed.isValid()) return QDateTime::currentSecsSinceEpoch();
    parsed.setTimeZone(QTimeZone::UTC);
    return parsed.toSecsSinceEpoch();
}

int soloGender(const QString& progressData) {
    const auto doc = QJsonDocument::fromJson(progressData.toUtf8());
    if(doc.isObject()) {
        const int gender = doc.object().value(QStringLiteral("gender")).toInt(1);
        if(gender == 1 || gender == 2) return gender;
    }
    return 1;
}

QString compactObject(const QJsonObject& object) {
    return QString::fromUtf8(QJsonDocument(object).toJson(QJsonDocument::Compact));
}

// SQLite treats a null QString as SQL NULL, which violates the NOT NULL
// text columns; keep absent text as a non-null empty string instead.
QString nonNull(const QString& text) {
    if(!text.isNull()) return text;
    QString value = QStringLiteral("x");
    value.chop(1);
    return value;
}

QString scalarText(const QJsonValue& value) {
    if(value.isString()) return value.toString();
    if(value.isBool()) return value.toBool() ? QStringLiteral("true") : QStringLiteral("false");
    if(value.isDouble()) {
        const double number = value.toDouble();
        if(number == double(qint64(number))) return QString::number(qint64(number));
        return QString::number(number);
    }
    return {};
}

QString tagText(const QJsonValue& value) {
    if(value.isObject()) return value.toObject().value(QStringLiteral("TagName")).toString();
    if(value.isString()) return value.toString();
    return {};
}

// Extracts the trailing object id from a UE reference such as
// "/Game/.../Id_ItemProperty_Primary_X.Id_ItemProperty_Primary_X".
QString referenceId(const QJsonValue& value) {
    QString text = value.toString().trimmed();
    if(text.isEmpty()) return {};
    const int slash = text.lastIndexOf(u'/');
    if(slash >= 0) text = text.mid(slash + 1);
    const int dot = text.indexOf(u'.');
    if(dot > 0) text = text.left(dot);
    while(!text.isEmpty() && (text.endsWith(u'\'') || text.endsWith(u'"'))) text.chop(1);
    return text.trimmed();
}

QStringList splitTsv(const QString& text) {
    QStringList rows;
    for(auto line : text.split(u'\n')) {
        if(line.endsWith(u'\r')) line.chop(1);
        rows.append(line);
    }
    return rows;
}
}

namespace {
bool validModDataPart(const QString& value, int maxLength) {
    if(value.isEmpty() || value.size() > maxLength || value.trimmed().isEmpty()) return false;
    for(const QChar ch : value) {
        const ushort code = ch.unicode();
        if(code < 0x20 || code == 0x7f) return false;
    }
    return true;
}

QString encodeModDataValue(const QJsonValue& value) {
    QJsonArray wrapper;
    wrapper.append(value);
    return QString::fromUtf8(QJsonDocument(wrapper).toJson(QJsonDocument::Compact));
}

QJsonValue decodeModDataValue(const QString& text, bool* ok = nullptr) {
    if(ok) *ok = false;
    QJsonParseError parseError{};
    const auto document = QJsonDocument::fromJson(text.toUtf8(), &parseError);
    if(parseError.error != QJsonParseError::NoError || !document.isArray()) return {};
    const auto wrapper = document.array();
    if(wrapper.isEmpty()) return {};
    if(ok) *ok = true;
    return wrapper.at(0);
}
}

QString DataStore::protocolCharacterId(qint64 id) {
    return QStringLiteral("char-%1").arg(id, 8, 16, QChar(u'0'));
}

DataStore::DataStore(QString root)
    : path_(QDir(root).absoluteFilePath(QStringLiteral("darkerlab.db"))),
      connectionName_(QStringLiteral("darkerlab_%1").arg(reinterpret_cast<quintptr>(this), 0, 16)) {}

DataStore::~DataStore() { close(); }

bool DataStore::isOpen() const { return open_ && database_.isOpen(); }

QString DataStore::path() const { return path_; }

int DataStore::schemaVersion() const { return open_ ? schemaVersion_ : 0; }

bool DataStore::open(QString* error) {
    if(open_) return true;
    const auto* thread = QThread::currentThread();
    if(ownerThread_ && ownerThread_ != thread) {
        if(error) *error = QStringLiteral("数据库连接只能在创建线程中打开。");
        return false;
    }
    if(!QSqlDatabase::isDriverAvailable(QStringLiteral("QSQLITE"))) {
        if(error) *error = QStringLiteral("缺少 Qt SQLite 驱动（QSQLITE）。");
        return false;
    }
    QDir().mkpath(QFileInfo(path_).absolutePath());
    database_ = QSqlDatabase::addDatabase(QStringLiteral("QSQLITE"), connectionName_);
    connectionAdded_ = true;
    database_.setDatabaseName(path_);
    if(!database_.open()) {
        const auto detail = database_.lastError().text();
        database_.close();
        database_ = QSqlDatabase();
        QSqlDatabase::removeDatabase(connectionName_);
        connectionAdded_ = false;
        if(error) *error = QStringLiteral("无法打开数据库：%1").arg(detail);
        return false;
    }
    QString failure;
    if(!applyPragmas(&failure) || !migrate(&failure)) {
        database_.close();
        database_ = QSqlDatabase();
        QSqlDatabase::removeDatabase(connectionName_);
        connectionAdded_ = false;
        if(error) *error = failure;
        return false;
    }
    ownerThread_ = thread;
    open_ = true;
    return true;
}

void DataStore::close() {
    if(inTransaction_) {
        database_.rollback();
        inTransaction_ = false;
    }
    if(database_.isValid()) {
        if(database_.isOpen()) database_.close();
        database_ = QSqlDatabase();
    }
    if(connectionAdded_) {
        QSqlDatabase::removeDatabase(connectionName_);
        connectionAdded_ = false;
    }
    open_ = false;
    schemaVersion_ = 0;
    ownerThread_ = nullptr;
}

bool DataStore::ensureReady(QString* error) const {
    if(!isOpen()) {
        if(error) *error = QStringLiteral("数据库未打开。");
        return false;
    }
    if(ownerThread_ && ownerThread_ != QThread::currentThread()) {
        if(error) *error = QStringLiteral("数据库连接只能在拥有线程中使用。");
        return false;
    }
    return true;
}

bool DataStore::execSql(const QString& sql, QString* error) {
    QSqlQuery query(database_);
    if(query.exec(sql)) return true;
    if(error) *error = QStringLiteral("SQLite 执行失败：%1").arg(query.lastError().text());
    return false;
}

bool DataStore::applyPragmas(QString* error) {
    {
        QSqlQuery query(database_);
        if(!query.exec(QStringLiteral("PRAGMA journal_mode=WAL")) || !query.next() ||
           query.value(0).toString().compare(QStringLiteral("wal"), Qt::CaseInsensitive) != 0) {
            if(error) *error = QStringLiteral("无法启用 SQLite WAL 模式：%1").arg(query.lastError().text());
            return false;
        }
    }
    if(!execSql(QStringLiteral("PRAGMA foreign_keys=ON"), error)) return false;
    {
        QSqlQuery query(database_);
        if(!query.exec(QStringLiteral("PRAGMA foreign_keys")) || !query.next() || query.value(0).toInt() != 1) {
            if(error) *error = QStringLiteral("无法启用 SQLite 外键约束。");
            return false;
        }
    }
    if(!execSql(QStringLiteral("PRAGMA busy_timeout=5000"), error)) return false;
    {
        QSqlQuery query(database_);
        if(!query.exec(QStringLiteral("PRAGMA busy_timeout")) || !query.next() || query.value(0).toInt() < 5000) {
            if(error) *error = QStringLiteral("无法设置 SQLite busy_timeout。");
            return false;
        }
    }
    return true;
}

bool DataStore::migrate(QString* error) {
    if(!execSql(QStringLiteral("CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value TEXT NOT NULL)"), error))
        return false;
    int current = 0;
    {
        QSqlQuery query(database_);
        if(!query.exec(QStringLiteral("SELECT value FROM meta WHERE key='schema_version'"))) {
            if(error) *error = QStringLiteral("读取 schema_version 失败：%1").arg(query.lastError().text());
            return false;
        }
        if(query.next()) {
            bool ok = false;
            current = query.value(0).toString().toInt(&ok);
            if(!ok || current < 0) {
                if(error) *error = QStringLiteral("数据库 schema_version 无效。");
                return false;
            }
        }
    }
    if(current > LatestSchemaVersion) {
        if(error) *error = QStringLiteral("数据库 schema_version %1 高于当前支持版本 %2。")
            .arg(current).arg(LatestSchemaVersion);
        return false;
    }
    for(int version = current + 1; version <= LatestSchemaVersion; ++version) {
        if(!database_.transaction()) {
            if(error) *error = QStringLiteral("无法开始迁移事务：%1").arg(database_.lastError().text());
            return false;
        }
        QString failure;
        bool ok = false;
        if(version == 1) ok = applySchemaV1(&failure);
        else if(version == 2) ok = applySchemaV2(&failure);
        else failure = QStringLiteral("缺少 schema 迁移脚本：%1").arg(version);
        if(ok) ok = writeSchemaVersion(version, &failure);
        if(!ok) {
            database_.rollback();
            if(error) *error = failure;
            return false;
        }
        if(!database_.commit()) {
            const auto detail = database_.lastError().text();
            database_.rollback();
            if(error) *error = QStringLiteral("提交迁移事务失败：%1").arg(detail);
            return false;
        }
        current = version;
    }
    schemaVersion_ = current;
    return true;
}

bool DataStore::applySchemaV1(QString* error) {
    static const QStringList statements{
        QStringLiteral("CREATE TABLE IF NOT EXISTS settings(key TEXT PRIMARY KEY, value TEXT NOT NULL, updated_at TEXT NOT NULL DEFAULT (datetime('now')))"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS characters(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE, class_id TEXT NOT NULL DEFAULT '', created_at TEXT NOT NULL DEFAULT (datetime('now')), updated_at TEXT NOT NULL DEFAULT (datetime('now')))"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS character_progress(character_id INTEGER PRIMARY KEY REFERENCES characters(id) ON DELETE CASCADE, level INTEGER NOT NULL DEFAULT 1, experience INTEGER NOT NULL DEFAULT 0, data TEXT NOT NULL DEFAULT '{}')"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS containers(id INTEGER PRIMARY KEY AUTOINCREMENT, character_id INTEGER NOT NULL REFERENCES characters(id) ON DELETE CASCADE, kind TEXT NOT NULL, capacity INTEGER NOT NULL DEFAULT 0, updated_at TEXT NOT NULL DEFAULT (datetime('now')))"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS items(id INTEGER PRIMARY KEY AUTOINCREMENT, container_id INTEGER NOT NULL REFERENCES containers(id) ON DELETE CASCADE, item_id TEXT NOT NULL, quantity INTEGER NOT NULL DEFAULT 1, slot INTEGER, durability INTEGER, data TEXT NOT NULL DEFAULT '{}')"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS item_attributes(item_id INTEGER NOT NULL REFERENCES items(id) ON DELETE CASCADE, key TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY(item_id, key))"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS runs(id INTEGER PRIMARY KEY AUTOINCREMENT, character_id INTEGER REFERENCES characters(id) ON DELETE SET NULL, map_id TEXT NOT NULL DEFAULT '', result TEXT NOT NULL DEFAULT '', started_at TEXT NOT NULL DEFAULT (datetime('now')), ended_at TEXT, data TEXT NOT NULL DEFAULT '{}')"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS loadouts(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, class_id TEXT NOT NULL DEFAULT '', created_at TEXT NOT NULL DEFAULT (datetime('now')), updated_at TEXT NOT NULL DEFAULT (datetime('now')))"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS loadout_slots(loadout_id INTEGER NOT NULL REFERENCES loadouts(id) ON DELETE CASCADE, slot TEXT NOT NULL, item_id TEXT NOT NULL, PRIMARY KEY(loadout_id, slot))"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS loadout_abilities(loadout_id INTEGER NOT NULL REFERENCES loadouts(id) ON DELETE CASCADE, ability_id TEXT NOT NULL, position INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(loadout_id, ability_id))"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS training_presets(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE, data TEXT NOT NULL DEFAULT '{}', created_at TEXT NOT NULL DEFAULT (datetime('now')), updated_at TEXT NOT NULL DEFAULT (datetime('now')))"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS catalog_items(id TEXT PRIMARY KEY, name TEXT NOT NULL DEFAULT '', data TEXT NOT NULL DEFAULT '{}')"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS catalog_item_properties(item_id TEXT NOT NULL REFERENCES catalog_items(id) ON DELETE CASCADE, key TEXT NOT NULL, value TEXT NOT NULL, PRIMARY KEY(item_id, key))"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS catalog_classes(id TEXT PRIMARY KEY, name TEXT NOT NULL DEFAULT '', data TEXT NOT NULL DEFAULT '{}')"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS catalog_abilities(id TEXT PRIMARY KEY, name TEXT NOT NULL DEFAULT '', data TEXT NOT NULL DEFAULT '{}')"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS catalog_monsters(id TEXT PRIMARY KEY, name TEXT NOT NULL DEFAULT '', data TEXT NOT NULL DEFAULT '{}')"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS catalog_modules(id TEXT PRIMARY KEY, name TEXT NOT NULL DEFAULT '', data TEXT NOT NULL DEFAULT '{}')"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS catalog_maps(id TEXT PRIMARY KEY, name TEXT NOT NULL DEFAULT '', data TEXT NOT NULL DEFAULT '{}')"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS catalog_spawners(id TEXT PRIMARY KEY, map_id TEXT NOT NULL DEFAULT '', data TEXT NOT NULL DEFAULT '{}')"),
        QStringLiteral("CREATE TABLE IF NOT EXISTS mod_data(namespace TEXT NOT NULL, key TEXT NOT NULL, value TEXT NOT NULL, updated_at TEXT NOT NULL DEFAULT (datetime('now')), PRIMARY KEY(namespace, key))"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_containers_character ON containers(character_id)"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_items_container ON items(container_id)"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_runs_character ON runs(character_id)"),
        QStringLiteral("CREATE INDEX IF NOT EXISTS idx_catalog_spawners_map ON catalog_spawners(map_id)")
    };
    for(const auto& statement : statements)
        if(!execSql(statement, error)) return false;
    return true;
}

bool DataStore::applySchemaV2(QString* error) {
    static const QStringList statements{
        QStringLiteral("ALTER TABLE runs ADD COLUMN run_id TEXT NOT NULL DEFAULT ''"),
        QStringLiteral("ALTER TABLE runs ADD COLUMN item_value INTEGER NOT NULL DEFAULT 0"),
        QStringLiteral("ALTER TABLE runs ADD COLUMN adventure_points INTEGER NOT NULL DEFAULT 0"),
        QStringLiteral("ALTER TABLE runs ADD COLUMN experience INTEGER NOT NULL DEFAULT 0"),
        QStringLiteral("CREATE UNIQUE INDEX IF NOT EXISTS idx_runs_run ON runs(run_id) WHERE run_id <> ''")
    };
    for(const auto& statement : statements)
        if(!execSql(statement, error)) return false;
    return true;
}

bool DataStore::writeSchemaVersion(int version, QString* error) {
    QSqlQuery query(database_);
    query.prepare(QStringLiteral("INSERT INTO meta(key, value) VALUES('schema_version', ?) ON CONFLICT(key) DO UPDATE SET value=excluded.value"));
    query.addBindValue(QString::number(version));
    if(query.exec()) return true;
    if(error) *error = QStringLiteral("写入 schema_version 失败：%1").arg(query.lastError().text());
    return false;
}

bool DataStore::transaction(const std::function<bool()>& body, QString* error) {
    if(!ensureReady(error)) return false;
    if(inTransaction_) {
        if(error) *error = QStringLiteral("不支持嵌套事务。");
        return false;
    }
    if(!database_.transaction()) {
        if(error) *error = QStringLiteral("无法开始事务：%1").arg(database_.lastError().text());
        return false;
    }
    inTransaction_ = true;
    bool ok = false;
    QString failure;
    try {
        ok = body();
    } catch(const std::exception& exception) {
        failure = QString::fromUtf8(exception.what());
        ok = false;
    } catch(...) {
        failure = QStringLiteral("事务执行出现未知异常。");
        ok = false;
    }
    if(!ok) {
        database_.rollback();
        inTransaction_ = false;
        if(error && error->isEmpty()) *error = failure.isEmpty() ? QStringLiteral("事务已回滚。") : failure;
        return false;
    }
    if(!database_.commit()) {
        const auto detail = database_.lastError().text();
        database_.rollback();
        inTransaction_ = false;
        if(error) *error = QStringLiteral("提交事务失败：%1").arg(detail);
        return false;
    }
    inTransaction_ = false;
    return true;
}

QVariant DataStore::getSetting(const QString& key, const QVariant& fallback, QString* error) const {
    if(!ensureReady(error)) return fallback;
    QSqlQuery query(database_);
    query.prepare(QStringLiteral("SELECT value FROM settings WHERE key=?"));
    query.addBindValue(key);
    if(!query.exec()) {
        if(error) *error = QStringLiteral("读取设置失败：%1").arg(query.lastError().text());
        return fallback;
    }
    if(!query.next()) return fallback;
    return decodeSetting(query.value(0).toString());
}

bool DataStore::setSetting(const QString& key, const QVariant& value, QString* error) {
    if(!ensureReady(error)) return false;
    if(key.isEmpty()) {
        if(error) *error = QStringLiteral("设置项名称不能为空。");
        return false;
    }
    QSqlQuery query(database_);
    query.prepare(QStringLiteral("INSERT INTO settings(key, value, updated_at) VALUES(?, ?, datetime('now')) "
                                 "ON CONFLICT(key) DO UPDATE SET value=excluded.value, updated_at=excluded.updated_at"));
    query.addBindValue(key);
    query.addBindValue(encodeSetting(value));
    if(query.exec()) return true;
    if(error) *error = QStringLiteral("保存设置失败：%1").arg(query.lastError().text());
    return false;
}

QJsonValue DataStore::modDataGet(const QString& namespaceId, const QString& key, const QJsonValue& fallback, QString* error) const {
    if(!validModDataPart(namespaceId, 128) || !validModDataPart(key, 256)) {
        if(error) *error = QStringLiteral("模组数据命名空间或键无效。");
        return fallback;
    }
    if(!ensureReady(error)) return fallback;
    QSqlQuery query(database_);
    query.prepare(QStringLiteral("SELECT value FROM mod_data WHERE namespace=? AND key=?"));
    query.addBindValue(namespaceId);
    query.addBindValue(key);
    if(!query.exec()) {
        if(error) *error = QStringLiteral("读取模组数据失败：%1").arg(query.lastError().text());
        return fallback;
    }
    if(!query.next()) return fallback;
    bool ok = false;
    const auto value = decodeModDataValue(query.value(0).toString(), &ok);
    if(!ok) {
        if(error) *error = QStringLiteral("模组数据 JSON 已损坏：%1/%2").arg(namespaceId, key);
        return fallback;
    }
    return value;
}

bool DataStore::modDataSet(const QString& namespaceId, const QString& key, const QJsonValue& value, QString* error) {
    if(!validModDataPart(namespaceId, 128) || !validModDataPart(key, 256)) {
        if(error) *error = QStringLiteral("模组数据命名空间或键无效。");
        return false;
    }
    if(value.isUndefined()) {
        if(error) *error = QStringLiteral("模组数据值不能为空（undefined）。");
        return false;
    }
    if(!ensureReady(error)) return false;
    QSqlQuery query(database_);
    query.prepare(QStringLiteral("INSERT INTO mod_data(namespace, key, value, updated_at) VALUES(?, ?, ?, datetime('now')) "
                                 "ON CONFLICT(namespace, key) DO UPDATE SET value=excluded.value, updated_at=excluded.updated_at"));
    query.addBindValue(namespaceId);
    query.addBindValue(key);
    query.addBindValue(encodeModDataValue(value));
    if(query.exec()) return true;
    if(error) *error = QStringLiteral("保存模组数据失败：%1").arg(query.lastError().text());
    return false;
}

bool DataStore::modDataRemove(const QString& namespaceId, const QString& key, QString* error) {
    if(!validModDataPart(namespaceId, 128) || !validModDataPart(key, 256)) {
        if(error) *error = QStringLiteral("模组数据命名空间或键无效。");
        return false;
    }
    if(!ensureReady(error)) return false;
    QSqlQuery query(database_);
    query.prepare(QStringLiteral("DELETE FROM mod_data WHERE namespace=? AND key=?"));
    query.addBindValue(namespaceId);
    query.addBindValue(key);
    if(query.exec()) return true;
    if(error) *error = QStringLiteral("删除模组数据失败：%1").arg(query.lastError().text());
    return false;
}

QJsonObject DataStore::modDataList(const QString& namespaceId, QString* error) const {
    QJsonObject result;
    if(!validModDataPart(namespaceId, 128)) {
        if(error) *error = QStringLiteral("模组数据命名空间无效。");
        return result;
    }
    if(!ensureReady(error)) return result;
    QSqlQuery query(database_);
    query.prepare(QStringLiteral("SELECT key, value FROM mod_data WHERE namespace=? ORDER BY key"));
    query.addBindValue(namespaceId);
    if(!query.exec()) {
        if(error) *error = QStringLiteral("读取模组数据失败：%1").arg(query.lastError().text());
        return result;
    }
    while(query.next()) {
        bool ok = false;
        const auto value = decodeModDataValue(query.value(1).toString(), &ok);
        if(!ok) {
            if(error && error->isEmpty()) *error = QStringLiteral("模组数据 JSON 已损坏：%1/%2").arg(namespaceId, query.value(0).toString());
            continue;
        }
        result.insert(query.value(0).toString(), value);
    }
    return result;
}

QJsonObject DataStore::modDataSnapshot(QString* error) const {
    QJsonObject result;
    if(!ensureReady(error)) return result;
    QSqlQuery query(database_);
    if(!query.exec(QStringLiteral("SELECT namespace, key, value FROM mod_data ORDER BY namespace, key"))) {
        if(error) *error = QStringLiteral("读取模组数据失败：%1").arg(query.lastError().text());
        return result;
    }
    while(query.next()) {
        const auto namespaceId = query.value(0).toString();
        const auto key = query.value(1).toString();
        bool ok = false;
        const auto value = decodeModDataValue(query.value(2).toString(), &ok);
        if(!ok) {
            if(error && error->isEmpty()) *error = QStringLiteral("模组数据 JSON 已损坏：%1/%2").arg(namespaceId, key);
            continue;
        }
        auto namespaceObject = result.value(namespaceId).toObject();
        namespaceObject.insert(key, value);
        result.insert(namespaceId, namespaceObject);
    }
    return result;
}

QVariantMap DataStore::settings(QString* error) const {
    QVariantMap result;
    if(!ensureReady(error)) return result;
    QSqlQuery query(database_);
    if(!query.exec(QStringLiteral("SELECT key, value FROM settings"))) {
        if(error) *error = QStringLiteral("读取设置失败：%1").arg(query.lastError().text());
        return result;
    }
    while(query.next()) result.insert(query.value(0).toString(), decodeSetting(query.value(1).toString()));
    return result;
}

QJsonArray DataStore::listCharacters(QString* error) const {
    QJsonArray result;
    if(!ensureReady(error)) return result;
    QSqlQuery query(database_);
    if(!query.exec(QStringLiteral("SELECT c.id, c.name, c.class_id, c.created_at, c.updated_at, "
                                  "COALESCE(p.level, 1), COALESCE(p.experience, 0) "
                                  "FROM characters c LEFT JOIN character_progress p ON p.character_id=c.id ORDER BY c.id"))) {
        if(error) *error = QStringLiteral("读取角色列表失败：%1").arg(query.lastError().text());
        return result;
    }
    while(query.next()) {
        QJsonObject row;
        row.insert(QStringLiteral("id"), query.value(0).toLongLong());
        row.insert(QStringLiteral("name"), query.value(1).toString());
        row.insert(QStringLiteral("classId"), query.value(2).toString());
        row.insert(QStringLiteral("createdAt"), query.value(3).toString());
        row.insert(QStringLiteral("updatedAt"), query.value(4).toString());
        row.insert(QStringLiteral("level"), query.value(5).toInt());
        row.insert(QStringLiteral("experience"), query.value(6).toLongLong());
        result.append(row);
    }
    return result;
}

qint64 DataStore::createCharacter(const QString& name, const QString& classId, QString* error) {
    const auto trimmed = name.trimmed();
    if(trimmed.isEmpty() || trimmed.size() > 64) {
        if(error) *error = QStringLiteral("角色名称无效。");
        return 0;
    }
    if(!ensureReady(error)) return 0;
    qint64 id = 0;
    const bool ok = transaction([&]() {
        QSqlQuery query(database_);
        query.prepare(QStringLiteral("INSERT INTO characters(name, class_id) VALUES(?, ?)"));
        query.addBindValue(trimmed);
        query.addBindValue(classId);
        if(!query.exec()) {
            if(error) *error = QStringLiteral("创建角色失败：%1").arg(query.lastError().text());
            return false;
        }
        id = query.lastInsertId().toLongLong();
        QSqlQuery progress(database_);
        progress.prepare(QStringLiteral("INSERT INTO character_progress(character_id) VALUES(?)"));
        progress.addBindValue(id);
        if(!progress.exec()) {
            if(error) *error = QStringLiteral("初始化角色进度失败：%1").arg(progress.lastError().text());
            return false;
        }
        return true;
    }, error);
    return ok ? id : 0;
}

QJsonArray DataStore::soloCharacters(QString* error) const {
    QJsonArray result;
    if(!ensureReady(error)) return result;
    const auto selectedValue = getSetting(QStringLiteral("solo.selectedCharacterId"), 0);
    const qint64 selectedId = selectedValue.toLongLong();
    QSqlQuery query(database_);
    if(!query.exec(QStringLiteral("SELECT c.id, c.name, c.class_id, c.created_at, "
                                  "COALESCE(p.level, 1), COALESCE(p.experience, 0), COALESCE(p.data, '{}') "
                                  "FROM characters c LEFT JOIN character_progress p ON p.character_id=c.id ORDER BY c.id"))) {
        if(error) *error = QStringLiteral("读取角色列表失败：%1").arg(query.lastError().text());
        return result;
    }
    while(query.next()) {
        const qint64 id = query.value(0).toLongLong();
        const int classId = query.value(2).toString().toInt();
        QJsonObject row;
        row.insert(QStringLiteral("id"), id);
        row.insert(QStringLiteral("characterId"), protocolCharacterId(id));
        row.insert(QStringLiteral("name"), query.value(1).toString());
        row.insert(QStringLiteral("classId"), classId > 0 ? classId : 1);
        row.insert(QStringLiteral("gender"), soloGender(query.value(6).toString()));
        row.insert(QStringLiteral("level"), query.value(4).toInt());
        row.insert(QStringLiteral("experience"), query.value(5).toLongLong());
        row.insert(QStringLiteral("createdAt"), createdSeconds(query.value(3).toString()));
        row.insert(QStringLiteral("selected"), id == selectedId);
        result.append(row);
    }
    return result;
}

QJsonObject DataStore::soloCharacter(qint64 id, QString* error) const {
    if(!ensureReady(error)) return {};
    const auto selectedValue = getSetting(QStringLiteral("solo.selectedCharacterId"), 0);
    QSqlQuery query(database_);
    query.prepare(QStringLiteral("SELECT c.id, c.name, c.class_id, c.created_at, "
                                 "COALESCE(p.level, 1), COALESCE(p.experience, 0), COALESCE(p.data, '{}') "
                                 "FROM characters c LEFT JOIN character_progress p ON p.character_id=c.id WHERE c.id=?"));
    query.addBindValue(id);
    if(!query.exec()) {
        if(error) *error = QStringLiteral("读取角色失败：%1").arg(query.lastError().text());
        return {};
    }
    if(!query.next()) return {};
    const int classId = query.value(2).toString().toInt();
    QJsonObject row;
    row.insert(QStringLiteral("id"), query.value(0).toLongLong());
    row.insert(QStringLiteral("characterId"), protocolCharacterId(id));
    row.insert(QStringLiteral("name"), query.value(1).toString());
    row.insert(QStringLiteral("classId"), classId > 0 ? classId : 1);
    row.insert(QStringLiteral("gender"), soloGender(query.value(6).toString()));
    row.insert(QStringLiteral("level"), query.value(4).toInt());
    row.insert(QStringLiteral("experience"), query.value(5).toLongLong());
    row.insert(QStringLiteral("createdAt"), createdSeconds(query.value(3).toString()));
    row.insert(QStringLiteral("selected"), selectedValue.toLongLong() == id);
    return row;
}

qint64 DataStore::selectedSoloCharacter(QString* error) const {
    if(!ensureReady(error)) return 0;
    const qint64 selected = getSetting(QStringLiteral("solo.selectedCharacterId"), 0).toLongLong();
    if(selected <= 0) return 0;
    QSqlQuery query(database_);
    query.prepare(QStringLiteral("SELECT id FROM characters WHERE id=?"));
    query.addBindValue(selected);
    if(!query.exec() || !query.next()) return 0;
    return selected;
}

bool DataStore::selectSoloCharacter(qint64 id, QString* error) {
    if(!ensureReady(error)) return false;
    QSqlQuery query(database_);
    query.prepare(QStringLiteral("SELECT id FROM characters WHERE id=?"));
    query.addBindValue(id);
    if(!query.exec() || !query.next()) {
        if(error) *error = QStringLiteral("角色不存在。");
        return false;
    }
    return setSetting(QStringLiteral("solo.selectedCharacterId"), id, error);
}

qint64 DataStore::createSoloCharacter(const QString& rawName, int classId, int gender, QString* error) {
    const QString name = rawName.trimmed();
    if(!validSoloName(name)) {
        if(error) *error = QStringLiteral("角色名称需要2至24个字符。");
        return 0;
    }
    if(classId < 1 || classId > 10) {
        if(error) *error = QStringLiteral("职业无效。");
        return 0;
    }
    if(gender != 1 && gender != 2) {
        if(error) *error = QStringLiteral("性别无效。");
        return 0;
    }
    if(!ensureReady(error)) return 0;
    qint64 id = 0;
    QString failure;
    const bool ok = transaction([&]() {
        QSqlQuery count(database_);
        if(!count.exec(QStringLiteral("SELECT COUNT(*) FROM characters")) || !count.next()) {
            failure = QStringLiteral("读取角色数量失败：%1").arg(count.lastError().text());
            return false;
        }
        if(count.value(0).toInt() >= 12) {
            failure = QStringLiteral("角色栏位已满。");
            return false;
        }
        QSqlQuery duplicate(database_);
        duplicate.prepare(QStringLiteral("SELECT id FROM characters WHERE lower(name)=lower(?) LIMIT 1"));
        duplicate.addBindValue(name);
        if(!duplicate.exec()) {
            failure = QStringLiteral("检查角色名称失败：%1").arg(duplicate.lastError().text());
            return false;
        }
        if(duplicate.next()) {
            failure = QStringLiteral("角色名称已存在。");
            return false;
        }
        QSqlQuery insert(database_);
        insert.prepare(QStringLiteral("INSERT INTO characters(name, class_id) VALUES(?, ?)"));
        insert.addBindValue(name);
        insert.addBindValue(QString::number(classId));
        if(!insert.exec()) {
            failure = QStringLiteral("创建角色失败：%1").arg(insert.lastError().text());
            return false;
        }
        id = insert.lastInsertId().toLongLong();
        QJsonObject progress;
        progress.insert(QStringLiteral("gender"), gender);
        QSqlQuery data(database_);
        data.prepare(QStringLiteral("INSERT INTO character_progress(character_id, data) VALUES(?, ?)"));
        data.addBindValue(id);
        data.addBindValue(QString::fromUtf8(QJsonDocument(progress).toJson(QJsonDocument::Compact)));
        if(!data.exec()) {
            failure = QStringLiteral("初始化角色进度失败：%1").arg(data.lastError().text());
            return false;
        }
        QSqlQuery setting(database_);
        setting.prepare(QStringLiteral("INSERT INTO settings(key, value, updated_at) VALUES('solo.selectedCharacterId', ?, datetime('now')) "
                                       "ON CONFLICT(key) DO UPDATE SET value=excluded.value, updated_at=excluded.updated_at"));
        setting.addBindValue(encodeSetting(id));
        if(!setting.exec()) {
            failure = QStringLiteral("保存选中角色失败：%1").arg(setting.lastError().text());
            return false;
        }
        return true;
    }, &failure);
    if(!ok) {
        if(error) *error = failure.isEmpty() ? QStringLiteral("创建角色失败。") : failure;
        return 0;
    }
    return id;
}

qint64 DataStore::ensureDefaultSoloCharacter(const QString& name, int classId, int gender, QString* error) {
    if(!ensureReady(error)) return 0;
    QSqlQuery count(database_);
    if(!count.exec(QStringLiteral("SELECT COUNT(*) FROM characters")) || !count.next()) {
        if(error) *error = QStringLiteral("读取角色数量失败：%1").arg(count.lastError().text());
        return 0;
    }
    if(count.value(0).toInt() > 0) {
        const qint64 selected = selectedSoloCharacter();
        if(selected > 0) return selected;
        QSqlQuery first(database_);
        if(!first.exec(QStringLiteral("SELECT id FROM characters ORDER BY id LIMIT 1")) || !first.next()) {
            if(error) *error = QStringLiteral("读取角色列表失败：%1").arg(first.lastError().text());
            return 0;
        }
        const qint64 firstId = first.value(0).toLongLong();
        if(!selectSoloCharacter(firstId, error)) return 0;
        return firstId;
    }
    return createSoloCharacter(name, classId, gender, error);
}

bool DataStore::deleteSoloCharacter(qint64 id, QString* error) {
    if(!ensureReady(error)) return false;
    QString failure;
    const bool ok = transaction([&]() {
        QSqlQuery existing(database_);
        existing.prepare(QStringLiteral("SELECT id FROM characters WHERE id=?"));
        existing.addBindValue(id);
        if(!existing.exec()) {
            failure = QStringLiteral("读取角色失败：%1").arg(existing.lastError().text());
            return false;
        }
        if(!existing.next()) {
            failure = QStringLiteral("角色不存在。");
            return false;
        }
        const qint64 selected = getSetting(QStringLiteral("solo.selectedCharacterId"), 0).toLongLong();
        QSqlQuery remove(database_);
        remove.prepare(QStringLiteral("DELETE FROM characters WHERE id=?"));
        remove.addBindValue(id);
        if(!remove.exec()) {
            failure = QStringLiteral("删除角色失败：%1").arg(remove.lastError().text());
            return false;
        }
        if(selected == id) {
            QSqlQuery next(database_);
            qint64 nextId = 0;
            if(next.exec(QStringLiteral("SELECT id FROM characters ORDER BY id LIMIT 1")) && next.next())
                nextId = next.value(0).toLongLong();
            QSqlQuery update(database_);
            update.prepare(QStringLiteral("INSERT INTO settings(key, value, updated_at) VALUES('solo.selectedCharacterId', ?, datetime('now')) "
                                          "ON CONFLICT(key) DO UPDATE SET value=excluded.value, updated_at=excluded.updated_at"));
            update.addBindValue(encodeSetting(nextId));
            if(!update.exec()) {
                failure = QStringLiteral("更新选中角色失败：%1").arg(update.lastError().text());
                return false;
            }
        }
        return true;
    }, &failure);
    if(!ok) {
        if(error) *error = failure.isEmpty() ? QStringLiteral("删除角色失败。") : failure;
        return false;
    }
    return true;
}

bool DataStore::setSoloCharacterClass(qint64 id, int classId, QString* error) {
    if(!ensureReady(error)) return false;
    if(classId < 1 || classId > 10) {
        if(error) *error = QStringLiteral("职业无效。");
        return false;
    }
    QSqlQuery query(database_);
    query.prepare(QStringLiteral("UPDATE characters SET class_id=?, updated_at=datetime('now') WHERE id=?"));
    query.addBindValue(QString::number(classId));
    query.addBindValue(id);
    if(!query.exec()) {
        if(error) *error = QStringLiteral("更新职业失败：%1").arg(query.lastError().text());
        return false;
    }
    if(query.numRowsAffected() <= 0) {
        if(error) *error = QStringLiteral("角色不存在。");
        return false;
    }
    return true;
}

QJsonArray DataStore::containerItems(qint64 characterId, const QString& kind, QString* error) const {
    QJsonArray result;
    if(!ensureReady(error)) return result;
    QSqlQuery query(database_);
    query.prepare(QStringLiteral("SELECT i.id, i.item_id, i.quantity, i.slot, i.data FROM items i "
                                 "JOIN containers c ON c.id=i.container_id "
                                 "WHERE c.character_id=? AND c.kind=? ORDER BY COALESCE(i.slot, 0), i.id"));
    query.addBindValue(characterId);
    query.addBindValue(kind);
    if(!query.exec()) {
        if(error) *error = QStringLiteral("读取物品失败：%1").arg(query.lastError().text());
        return result;
    }
    while(query.next()) {
        QJsonObject row;
        row.insert(QStringLiteral("id"), query.value(0).toLongLong());
        row.insert(QStringLiteral("itemId"), query.value(1).toString());
        row.insert(QStringLiteral("quantity"), query.value(2).toInt());
        row.insert(QStringLiteral("slot"), query.value(3).isNull() ? -1 : query.value(3).toInt());
        row.insert(QStringLiteral("data"), query.value(4).toString());
        result.append(row);
    }
    return result;
}

bool DataStore::moveContainerItem(qint64 characterId, const QString& fromKind, const QString& toKind, const QString& itemId, int quantity, QString* error) {
    if(!ensureReady(error)) return false;
    const QString sourceKind = fromKind.trimmed();
    const QString targetKind = toKind.trimmed();
    const QString cleanItemId = itemId.trimmed();
    constexpr int kMaxStack = 999999;
    constexpr int kMaxRows = 512;
    constexpr qint64 kUniqueBase = 9000000000000LL;
    constexpr qint64 kMaxSafeInteger = 9007199254740991LL;
    if(sourceKind.isEmpty() || targetKind.isEmpty() || cleanItemId.isEmpty()) {
        if(error) *error = QStringLiteral("物品或容器类型为空。");
        return false;
    }
    if(sourceKind == targetKind) {
        if(error) *error = QStringLiteral("来源容器与目标容器相同。");
        return false;
    }
    if(quantity <= 0) {
        if(error) *error = QStringLiteral("移动数量必须大于 0。");
        return false;
    }
    if(quantity > kMaxStack) {
        if(error) *error = QStringLiteral("移动数量超出堆叠上限。");
        return false;
    }
    QString failure;
    const bool ok = transaction([&]() {
        struct SourceRow {
            qint64 id = 0;
            int quantity = 0;
            QString data;
        };
        QSqlQuery sourceContainer(database_);
        sourceContainer.prepare(QStringLiteral("SELECT id FROM containers WHERE character_id=? AND kind=? ORDER BY id LIMIT 1"));
        sourceContainer.addBindValue(characterId);
        sourceContainer.addBindValue(sourceKind);
        if(!sourceContainer.exec()) {
            failure = QStringLiteral("读取来源容器失败：%1").arg(sourceContainer.lastError().text());
            return false;
        }
        if(!sourceContainer.next()) {
            failure = QStringLiteral("来源容器不存在。");
            return false;
        }
        const qint64 sourceContainerId = sourceContainer.value(0).toLongLong();

        QSqlQuery sourceQuery(database_);
        sourceQuery.prepare(QStringLiteral(
            "SELECT i.id, i.quantity, i.data FROM items i JOIN containers c ON c.id=i.container_id "
            "WHERE c.character_id=? AND c.kind=? AND i.item_id=? ORDER BY COALESCE(i.slot, 0), i.id"));
        sourceQuery.addBindValue(characterId);
        sourceQuery.addBindValue(sourceKind);
        sourceQuery.addBindValue(cleanItemId);
        if(!sourceQuery.exec()) {
            failure = QStringLiteral("读取来源物品失败：%1").arg(sourceQuery.lastError().text());
            return false;
        }
        QVector<SourceRow> sourceRows;
        qint64 available = 0;
        while(sourceQuery.next()) {
            SourceRow row;
            row.id = sourceQuery.value(0).toLongLong();
            row.quantity = qMax(1, sourceQuery.value(1).toInt());
            row.data = sourceQuery.value(2).toString();
            if(row.data.isEmpty()) row.data = QStringLiteral("{}");
            available += row.quantity;
            sourceRows.append(row);
        }
        if(available < quantity) {
            failure = QStringLiteral("物品数量不足。");
            return false;
        }

        QSqlQuery targetContainer(database_);
        targetContainer.prepare(QStringLiteral("SELECT id FROM containers WHERE character_id=? AND kind=? ORDER BY id LIMIT 1"));
        targetContainer.addBindValue(characterId);
        targetContainer.addBindValue(targetKind);
        if(!targetContainer.exec()) {
            failure = QStringLiteral("读取目标容器失败：%1").arg(targetContainer.lastError().text());
            return false;
        }
        qint64 targetContainerId = 0;
        if(targetContainer.next()) {
            targetContainerId = targetContainer.value(0).toLongLong();
        } else {
            QSqlQuery create(database_);
            create.prepare(QStringLiteral("INSERT INTO containers(character_id, kind) VALUES(?, ?)"));
            create.addBindValue(characterId);
            create.addBindValue(targetKind);
            if(!create.exec()) {
                failure = QStringLiteral("创建目标容器失败：%1").arg(create.lastError().text());
                return false;
            }
            targetContainerId = create.lastInsertId().toLongLong();
        }

        const auto parseObject = [](const QString& text, QJsonObject* object) -> bool {
            const auto document = QJsonDocument::fromJson(text.toUtf8());
            if(!document.isObject()) return false;
            *object = document.object();
            return true;
        };
        const auto uniqueIdOf = [](const QJsonObject& object) -> qint64 {
            const QJsonValue value = object.value(QStringLiteral("itemUniqueId"));
            if(value.isDouble()) {
                const double number = value.toDouble();
                if(number > 0 && number <= double(9007199254740991LL)) return qint64(number);
            } else if(value.isString()) {
                bool ok = false;
                const qint64 parsed = value.toString().toLongLong(&ok);
                if(ok && parsed > 0 && parsed <= 9007199254740991LL) return parsed;
            }
            return 0;
        };
        const auto assignUnique = [&](const QString& data, qint64 unique) -> QString {
            QJsonObject object;
            if(!parseObject(data, &object)) return data;
            object.insert(QStringLiteral("itemUniqueId"), double(unique));
            return compactObject(object);
        };

        QSet<qint64> usedUnique;
        {
            QSqlQuery query(database_);
            if(!query.exec(QStringLiteral("SELECT data FROM items"))) {
                failure = QStringLiteral("读取物品唯一标识失败：%1").arg(query.lastError().text());
                return false;
            }
            while(query.next()) {
                QJsonObject object;
                if(parseObject(query.value(0).toString(), &object)) {
                    const qint64 unique = uniqueIdOf(object);
                    if(unique > 0) usedUnique.insert(unique);
                }
            }
        }
        QSet<qint64> targetUniques;
        {
            QSqlQuery query(database_);
            query.prepare(QStringLiteral("SELECT data FROM items WHERE container_id=?"));
            query.addBindValue(targetContainerId);
            if(!query.exec()) {
                failure = QStringLiteral("读取目标容器物品失败：%1").arg(query.lastError().text());
                return false;
            }
            while(query.next()) {
                QJsonObject object;
                if(parseObject(query.value(0).toString(), &object)) {
                    const qint64 unique = uniqueIdOf(object);
                    if(unique > 0) targetUniques.insert(unique);
                }
            }
        }
        int targetRowCount = 0;
        {
            QSqlQuery query(database_);
            query.prepare(QStringLiteral("SELECT COUNT(*) FROM items WHERE container_id=?"));
            query.addBindValue(targetContainerId);
            if(!query.exec() || !query.next()) {
                failure = QStringLiteral("读取目标容器计数失败：%1").arg(query.lastError().text());
                return false;
            }
            targetRowCount = query.value(0).toInt();
        }
        qint64 nextUniqueCandidate = kUniqueBase;
        for(const qint64 unique : usedUnique) {
            if(unique >= kUniqueBase && unique < kMaxSafeInteger && unique + 1 > nextUniqueCandidate) nextUniqueCandidate = unique + 1;
        }
        if(nextUniqueCandidate > kMaxSafeInteger) nextUniqueCandidate = kUniqueBase;
        const auto allocateUnique = [&]() -> qint64 {
            qint64 candidate = nextUniqueCandidate;
            while(usedUnique.contains(candidate)) {
                ++candidate;
                if(candidate > kMaxSafeInteger) candidate = kUniqueBase;
            }
            usedUnique.insert(candidate);
            nextUniqueCandidate = candidate + 1;
            return candidate;
        };

        int remaining = quantity;
        for(const auto& row : sourceRows) {
            if(remaining <= 0) break;
            const int take = qMin(remaining, row.quantity);
            const bool split = take < row.quantity;
            QJsonObject object;
            const bool hasObject = parseObject(row.data, &object);
            const qint64 originalUnique = hasObject ? uniqueIdOf(object) : 0;
            QString movedData = row.data;
            if(originalUnique > 0) {
                if(split || targetUniques.contains(originalUnique)) {
                    const qint64 fresh = allocateUnique();
                    movedData = assignUnique(row.data, fresh);
                    targetUniques.insert(fresh);
                } else {
                    targetUniques.insert(originalUnique);
                }
            }

            bool merged = false;
            QSqlQuery merge(database_);
            merge.prepare(QStringLiteral("SELECT id, quantity FROM items WHERE container_id=? AND item_id=? AND data=? ORDER BY id LIMIT 1"));
            merge.addBindValue(targetContainerId);
            merge.addBindValue(cleanItemId);
            merge.addBindValue(movedData);
            if(!merge.exec()) {
                failure = QStringLiteral("读取目标物品失败：%1").arg(merge.lastError().text());
                return false;
            }
            if(merge.next()) {
                const qint64 mergeId = merge.value(0).toLongLong();
                const int mergeQuantity = qMax(1, merge.value(1).toInt());
                if(mergeQuantity + take <= kMaxStack) {
                    QSqlQuery update(database_);
                    update.prepare(QStringLiteral("UPDATE items SET quantity=? WHERE id=?"));
                    update.addBindValue(mergeQuantity + take);
                    update.addBindValue(mergeId);
                    if(!update.exec()) {
                        failure = QStringLiteral("更新目标物品失败：%1").arg(update.lastError().text());
                        return false;
                    }
                    merged = true;
                }
            }
            if(merged) {
                if(split) {
                    QSqlQuery reduce(database_);
                    reduce.prepare(QStringLiteral("UPDATE items SET quantity=? WHERE id=?"));
                    reduce.addBindValue(row.quantity - take);
                    reduce.addBindValue(row.id);
                    if(!reduce.exec()) {
                        failure = QStringLiteral("更新来源物品失败：%1").arg(reduce.lastError().text());
                        return false;
                    }
                } else {
                    QSqlQuery remove(database_);
                    remove.prepare(QStringLiteral("DELETE FROM items WHERE id=?"));
                    remove.addBindValue(row.id);
                    if(!remove.exec()) {
                        failure = QStringLiteral("移除来源物品失败：%1").arg(remove.lastError().text());
                        return false;
                    }
                }
            } else {
                if(targetRowCount >= kMaxRows) {
                    failure = QStringLiteral("目标容器已满。");
                    return false;
                }
                if(split) {
                    QSqlQuery insert(database_);
                    insert.prepare(QStringLiteral("INSERT INTO items(container_id, item_id, quantity, slot, data) VALUES(?, ?, ?, NULL, ?)"));
                    insert.addBindValue(targetContainerId);
                    insert.addBindValue(cleanItemId);
                    insert.addBindValue(take);
                    insert.addBindValue(movedData);
                    if(!insert.exec()) {
                        failure = QStringLiteral("写入目标物品失败：%1").arg(insert.lastError().text());
                        return false;
                    }
                    QSqlQuery reduce(database_);
                    reduce.prepare(QStringLiteral("UPDATE items SET quantity=? WHERE id=?"));
                    reduce.addBindValue(row.quantity - take);
                    reduce.addBindValue(row.id);
                    if(!reduce.exec()) {
                        failure = QStringLiteral("更新来源物品失败：%1").arg(reduce.lastError().text());
                        return false;
                    }
                } else {
                    QSqlQuery move(database_);
                    move.prepare(QStringLiteral("UPDATE items SET container_id=?, quantity=?, slot=NULL, data=? WHERE id=?"));
                    move.addBindValue(targetContainerId);
                    move.addBindValue(row.quantity);
                    move.addBindValue(movedData);
                    move.addBindValue(row.id);
                    if(!move.exec()) {
                        failure = QStringLiteral("移动物品失败：%1").arg(move.lastError().text());
                        return false;
                    }
                }
                ++targetRowCount;
            }
            remaining -= take;
        }

        QSqlQuery touch(database_);
        touch.prepare(QStringLiteral("UPDATE containers SET updated_at=datetime('now') WHERE id=? OR id=? OR (character_id=? AND kind=?) OR (character_id=? AND kind=?)"));
        touch.addBindValue(targetContainerId);
        touch.addBindValue(sourceContainerId);
        touch.addBindValue(characterId);
        touch.addBindValue(sourceKind);
        touch.addBindValue(characterId);
        touch.addBindValue(targetKind);
        if(!touch.exec()) {
            failure = QStringLiteral("更新容器时间失败：%1").arg(touch.lastError().text());
            return false;
        }
        return true;
    }, &failure);
    if(!ok) {
        if(error && error->isEmpty()) *error = failure.isEmpty() ? QStringLiteral("移动物品失败。") : failure;
        return false;
    }
    return true;
}

qint64 DataStore::addContainerItem(qint64 characterId, const QString& kind, const QString& itemId, int quantity, int slot, const QString& data, QString* error) {
    if(!ensureReady(error)) return 0;
    if(kind.trimmed().isEmpty() || itemId.trimmed().isEmpty()) {
        if(error) *error = QStringLiteral("物品或容器类型为空。");
        return 0;
    }
    qint64 id = 0;
    QString failure;
    const bool ok = transaction([&]() {
        QSqlQuery container(database_);
        container.prepare(QStringLiteral("SELECT id FROM containers WHERE character_id=? AND kind=? ORDER BY id LIMIT 1"));
        container.addBindValue(characterId);
        container.addBindValue(kind);
        if(!container.exec()) {
            failure = QStringLiteral("读取容器失败：%1").arg(container.lastError().text());
            return false;
        }
        qint64 containerId = 0;
        if(container.next()) {
            containerId = container.value(0).toLongLong();
        } else {
            QSqlQuery create(database_);
            create.prepare(QStringLiteral("INSERT INTO containers(character_id, kind) VALUES(?, ?)"));
            create.addBindValue(characterId);
            create.addBindValue(kind);
            if(!create.exec()) {
                failure = QStringLiteral("创建容器失败：%1").arg(create.lastError().text());
                return false;
            }
            containerId = create.lastInsertId().toLongLong();
        }
        QSqlQuery insert(database_);
        insert.prepare(QStringLiteral("INSERT INTO items(container_id, item_id, quantity, slot, data) VALUES(?, ?, ?, ?, ?)"));
        insert.addBindValue(containerId);
        insert.addBindValue(itemId);
        insert.addBindValue(quantity);
        insert.addBindValue(slot >= 0 ? QVariant(slot) : QVariant());
        insert.addBindValue(data.isEmpty() ? QStringLiteral("{}") : data);
        if(!insert.exec()) {
            failure = QStringLiteral("写入物品失败：%1").arg(insert.lastError().text());
            return false;
        }
        id = insert.lastInsertId().toLongLong();
        return true;
    }, &failure);
    if(!ok) {
        if(error) *error = failure.isEmpty() ? QStringLiteral("写入物品失败。") : failure;
        return 0;
    }
    return id;
}

bool DataStore::importCatalog(const QJsonObject& catalog, QString* error) {
    if(!ensureReady(error)) return false;
    QString failure;
    const bool ok = transaction([&]() {
        static const QStringList tables{
            QStringLiteral("catalog_item_properties"), QStringLiteral("catalog_items"),
            QStringLiteral("catalog_classes"), QStringLiteral("catalog_abilities"),
            QStringLiteral("catalog_monsters"), QStringLiteral("catalog_modules"),
            QStringLiteral("catalog_maps"), QStringLiteral("catalog_spawners")
        };
        for(const auto& table : tables) {
            if(!execSql(QStringLiteral("DELETE FROM %1").arg(table), &failure)) return false;
        }
        {
            QSqlQuery meta(database_);
            if(!meta.exec(QStringLiteral("DELETE FROM meta WHERE key IN ('catalog_build','catalog_language','catalog_fingerprint','catalog_imported_at')"))) {
                failure = QStringLiteral("清理目录元数据失败：%1").arg(meta.lastError().text());
                return false;
            }
            meta.prepare(QStringLiteral("INSERT INTO meta(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value=excluded.value"));
            const QPair<QString, QString> metadata[] = {
                {QStringLiteral("catalog_build"), catalog.value(QStringLiteral("build")).toString()},
                {QStringLiteral("catalog_language"), catalog.value(QStringLiteral("language")).toString()},
                {QStringLiteral("catalog_fingerprint"), catalog.value(QStringLiteral("fingerprint")).toString()},
                {QStringLiteral("catalog_imported_at"), QDateTime::currentDateTimeUtc().toString(Qt::ISODate)}
            };
            for(const auto& entry : metadata) {
                if(entry.second.isEmpty()) continue;
                meta.bindValue(0, nonNull(entry.first));
                meta.bindValue(1, nonNull(entry.second));
                if(!meta.exec()) {
                    failure = QStringLiteral("写入目录元数据失败：%1").arg(meta.lastError().text());
                    return false;
                }
            }
        }

        const auto models = catalog.value(QStringLiteral("models")).toObject();
        const auto items = catalog.value(QStringLiteral("items")).toObject();
        const auto propertyPools = catalog.value(QStringLiteral("propertyPools")).toObject();
        const auto propertyTypes = catalog.value(QStringLiteral("propertyTypes")).toObject();
        const auto requirements = catalog.value(QStringLiteral("requirements")).toObject();

        QSqlQuery itemInsert(database_);
        if(!itemInsert.prepare(QStringLiteral("INSERT INTO catalog_items(id, name, data) VALUES(?, ?, ?)"))) {
            failure = QStringLiteral("准备物品写入失败：%1").arg(itemInsert.lastError().text());
            return false;
        }
        for(auto it = items.begin(); it != items.end(); ++it) {
            const QString id = it.key().trimmed();
            if(id.isEmpty() || !it.value().isObject()) continue;
            const auto object = it.value().toObject();
            QString name = object.value(QStringLiteral("Name")).toString();
            if(name.isEmpty()) name = object.value(QStringLiteral("name")).toString();
            itemInsert.bindValue(0, nonNull(id));
            itemInsert.bindValue(1, nonNull(name));
            itemInsert.bindValue(2, compactObject(object));
            if(!itemInsert.exec()) {
                failure = QStringLiteral("写入物品失败（%1）：%2").arg(id, itemInsert.lastError().text());
                return false;
            }
        }

        QSqlQuery propInsert(database_);
        if(!propInsert.prepare(QStringLiteral("INSERT INTO catalog_item_properties(item_id, key, value) VALUES(?, ?, ?)"))) {
            failure = QStringLiteral("准备物品属性写入失败：%1").arg(propInsert.lastError().text());
            return false;
        }
        const auto writeProperty = [&](const QString& itemId, const QString& key, const QString& value) {
            propInsert.bindValue(0, nonNull(itemId));
            propInsert.bindValue(1, nonNull(key));
            propInsert.bindValue(2, nonNull(value));
            if(propInsert.exec()) return true;
            failure = QStringLiteral("写入物品属性失败（%1/%2）：%3").arg(itemId, key, propInsert.lastError().text());
            return false;
        };
        for(auto it = items.begin(); it != items.end(); ++it) {
            if(!it.value().isObject()) continue;
            const QString id = it.key().trimmed();
            if(id.isEmpty()) continue;
            const auto object = it.value().toObject();
            const QPair<QString, QJsonValue> scalars[] = {
                {QStringLiteral("itemType"), object.value(QStringLiteral("ItemType"))},
                {QStringLiteral("slotType"), object.value(QStringLiteral("SlotType"))},
                {QStringLiteral("armorType"), object.value(QStringLiteral("ArmorType"))},
                {QStringLiteral("rarityType"), object.value(QStringLiteral("RarityType"))},
                {QStringLiteral("maxCount"), object.value(QStringLiteral("MaxCount"))},
                {QStringLiteral("canDrop"), object.value(QStringLiteral("CanDrop"))},
                {QStringLiteral("gearScore"), object.value(QStringLiteral("GearScore"))},
                {QStringLiteral("expPoint"), object.value(QStringLiteral("ExpPoint"))},
                {QStringLiteral("inventoryWidth"), object.value(QStringLiteral("InventoryWidth"))},
                {QStringLiteral("inventoryHeight"), object.value(QStringLiteral("InventoryHeight"))},
                {QStringLiteral("wearingDelayTime"), object.value(QStringLiteral("WearingDelayTime"))}
            };
            for(const auto& entry : scalars) {
                const QString text = entry.second.isObject() ? tagText(entry.second) : scalarText(entry.second);
                if(text.isEmpty()) continue;
                if(!writeProperty(id, entry.first, text)) return false;
            }

            QStringList pools;
            const auto addPool = [&](const QJsonValue& reference) {
                const QString poolId = referenceId(reference);
                if(!poolId.isEmpty() && !pools.contains(poolId)) pools.append(poolId);
            };
            addPool(object.value(QStringLiteral("PrimaryProperty")));
            addPool(object.value(QStringLiteral("PrimaryPropertyDataAsset")));
            for(const auto& secondary : object.value(QStringLiteral("SecondaryProperties")).toArray()) addPool(secondary);
            for(const auto& poolId : pools) {
                const auto poolValue = propertyPools.value(poolId);
                if(!poolValue.isObject()) continue;
                const auto entries = poolValue.toObject().value(QStringLiteral("ItemPropertyItemArray")).toArray();
                QJsonArray properties;
                for(int index = 0; index < entries.size(); ++index) {
                    const auto entry = entries.at(index).toObject();
                    QJsonObject property;
                    const QString typeId = referenceId(entry.value(QStringLiteral("PropertyTypeId")));
                    if(!typeId.isEmpty()) property.insert(QStringLiteral("propertyTypeId"), typeId);
                    const QPair<QString, QString> fields[] = {
                        {QStringLiteral("minValue"), QStringLiteral("MinValue")},
                        {QStringLiteral("maxValue"), QStringLiteral("MaxValue")},
                        {QStringLiteral("enchantMinValue"), QStringLiteral("EnchantMinValue")},
                        {QStringLiteral("enchantMaxValue"), QStringLiteral("EnchantMaxValue")},
                        {QStringLiteral("propertyRate"), QStringLiteral("PropertyRate")}
                    };
                    for(const auto& field : fields) {
                        const auto fieldValue = entry.value(field.second);
                        if(!fieldValue.isUndefined() && !fieldValue.isNull()) property.insert(field.first, fieldValue);
                    }
                    const auto typeValue = propertyTypes.value(typeId);
                    if(typeValue.isObject()) {
                        const auto type = typeValue.toObject();
                        QJsonObject summary;
                        const auto groupId = scalarText(type.value(QStringLiteral("PropertyTypeGroupId")));
                        if(!groupId.isEmpty()) summary.insert(QStringLiteral("groupId"), groupId);
                        const auto tag = tagText(type.value(QStringLiteral("PropertyType")));
                        if(!tag.isEmpty()) summary.insert(QStringLiteral("tag"), tag);
                        const auto effectType = tagText(type.value(QStringLiteral("EffectType")));
                        if(!effectType.isEmpty()) summary.insert(QStringLiteral("effectType"), effectType);
                        const auto valueRatio = scalarText(type.value(QStringLiteral("ValueRatio")));
                        if(!valueRatio.isEmpty()) summary.insert(QStringLiteral("valueRatio"), valueRatio);
                        if(!summary.isEmpty()) property.insert(QStringLiteral("propertyType"), summary);
                    }
                    if(!property.isEmpty()) properties.append(property);
                }
                QJsonObject value{{QStringLiteral("poolId"), poolId}};
                if(!properties.isEmpty()) value.insert(QStringLiteral("properties"), properties);
                if(!writeProperty(id, QStringLiteral("pool:%1").arg(poolId), compactObject(value))) return false;
            }

            const QString requirementId = referenceId(object.value(QStringLiteral("Requirement")));
            if(!requirementId.isEmpty()) {
                const auto requirementValue = requirements.value(requirementId);
                if(requirementValue.isObject()) {
                    const auto requirement = requirementValue.toObject();
                    if(!requirement.isEmpty()) {
                        QJsonObject value{{QStringLiteral("id"), requirementId}, {QStringLiteral("data"), requirement}};
                        if(!writeProperty(id, QStringLiteral("requirement"), compactObject(value))) return false;
                    }
                }
            }
        }

        QMap<QString, QString> classNames;
        const auto classRows = splitTsv(models.value(QStringLiteral("panel-classes.tsv")).toString());
        bool firstLine = true;
        for(const auto& line : classRows) {
            if(line.trimmed().isEmpty()) continue;
            if(firstLine && line.startsWith(QStringLiteral("DARKERLAB_CLASSES_V2"))) { firstLine = false; continue; }
            firstLine = false;
            const auto parts = line.split(u'\t');
            if(parts.size() < 2 || parts[0].trimmed().isEmpty()) continue;
            classNames.insert(parts[0].trimmed(), parts[1]);
        }
        const auto profiles = catalog.value(QStringLiteral("classProfiles")).toObject().value(QStringLiteral("classes")).toObject();
        for(auto it = profiles.begin(); it != profiles.end(); ++it) {
            const QString id = it.key().trimmed();
            if(id.isEmpty()) continue;
            QString name = it.value().toObject().value(QStringLiteral("name")).toString();
            if(name.isEmpty()) name = classNames.value(id);
            classNames.insert(id, name);
        }
        const auto defaults = catalog.value(QStringLiteral("classDefaults")).toObject();
        for(auto it = defaults.begin(); it != defaults.end(); ++it) {
            const QString id = it.key().trimmed();
            if(id.isEmpty()) continue;
            if(!classNames.contains(id)) classNames.insert(id, QString());
        }
        QSqlQuery classInsert(database_);
        if(!classInsert.prepare(QStringLiteral("INSERT INTO catalog_classes(id, name, data) VALUES(?, ?, ?)"))) {
            failure = QStringLiteral("准备职业写入失败：%1").arg(classInsert.lastError().text());
            return false;
        }
        for(auto it = classNames.cbegin(); it != classNames.cend(); ++it) {
            QJsonObject data{{QStringLiteral("id"), it.key()}};
            if(!it.value().isEmpty()) data.insert(QStringLiteral("name"), it.value());
            if(profiles.contains(it.key()) && profiles.value(it.key()).isObject())
                data.insert(QStringLiteral("profile"), profiles.value(it.key()));
            if(defaults.contains(it.key()) && defaults.value(it.key()).isObject())
                data.insert(QStringLiteral("defaults"), defaults.value(it.key()));
            classInsert.bindValue(0, nonNull(it.key()));
            classInsert.bindValue(1, nonNull(it.value()));
            classInsert.bindValue(2, compactObject(data));
            if(!classInsert.exec()) {
                failure = QStringLiteral("写入职业失败（%1）：%2").arg(it.key(), classInsert.lastError().text());
                return false;
            }
        }

        struct AbilityEntry {
            QString name;
            QString kind;
            QString tier;
            QString description;
            QStringList classes;
            bool usable = true;
            bool hasRow = false;
        };
        QMap<QString, AbilityEntry> abilities;
        const auto abilityRows = splitTsv(models.value(QStringLiteral("panel-abilities-all.tsv")).toString());
        for(const auto& line : abilityRows) {
            const auto trimmed = line.trimmed();
            if(trimmed.isEmpty() || trimmed.startsWith(u'#') || trimmed.startsWith(QStringLiteral("class="))) continue;
            const auto parts = line.split(u'\t');
            if(parts.size() < 5) continue;
            const QString id = parts[4].trimmed();
            if(id.isEmpty()) continue;
            auto& entry = abilities[id];
            if(!entry.hasRow) {
                entry.kind = parts[0].trimmed();
                entry.name = parts[3];
                entry.usable = parts[1].trimmed() != QStringLiteral("0");
                if(parts.size() > 5) entry.tier = parts[5].trimmed();
                entry.hasRow = true;
            }
            const QString classId = parts[2].trimmed();
            if(!classId.isEmpty() && !entry.classes.contains(classId)) entry.classes.append(classId);
        }
        const auto descriptions = catalog.value(QStringLiteral("abilityDescriptions")).toObject();
        for(auto it = descriptions.begin(); it != descriptions.end(); ++it) {
            const QString id = it.key().trimmed();
            if(id.isEmpty()) continue;
            auto& entry = abilities[id];
            const QString text = it.value().toString();
            if(!text.isEmpty()) entry.description = text;
        }
        QSqlQuery abilityInsert(database_);
        if(!abilityInsert.prepare(QStringLiteral("INSERT INTO catalog_abilities(id, name, data) VALUES(?, ?, ?)"))) {
            failure = QStringLiteral("准备技能写入失败：%1").arg(abilityInsert.lastError().text());
            return false;
        }
        for(auto it = abilities.cbegin(); it != abilities.cend(); ++it) {
            const auto& entry = it.value();
            QJsonObject data{{QStringLiteral("id"), it.key()}};
            if(!entry.name.isEmpty()) data.insert(QStringLiteral("name"), entry.name);
            if(!entry.kind.isEmpty()) data.insert(QStringLiteral("kind"), entry.kind);
            if(!entry.description.isEmpty()) data.insert(QStringLiteral("description"), entry.description);
            if(!entry.tier.isEmpty()) data.insert(QStringLiteral("tier"), entry.tier);
            if(entry.hasRow) data.insert(QStringLiteral("usable"), entry.usable);
            if(!entry.classes.isEmpty()) data.insert(QStringLiteral("classes"), QJsonArray::fromStringList(entry.classes));
            abilityInsert.bindValue(0, nonNull(it.key()));
            abilityInsert.bindValue(1, nonNull(entry.name));
            abilityInsert.bindValue(2, compactObject(data));
            if(!abilityInsert.exec()) {
                failure = QStringLiteral("写入技能失败（%1）：%2").arg(it.key(), abilityInsert.lastError().text());
                return false;
            }
        }

        QSqlQuery monsterInsert(database_);
        if(!monsterInsert.prepare(QStringLiteral("INSERT INTO catalog_monsters(id, name, data) VALUES(?, ?, ?)"))) {
            failure = QStringLiteral("准备怪物写入失败：%1").arg(monsterInsert.lastError().text());
            return false;
        }
        const auto monsterRows = splitTsv(models.value(QStringLiteral("panel-monsters.tsv")).toString());
        firstLine = true;
        for(const auto& line : monsterRows) {
            if(line.trimmed().isEmpty()) continue;
            if(firstLine && line.startsWith(QStringLiteral("DARKERLAB_MONSTERS_V2"))) { firstLine = false; continue; }
            firstLine = false;
            const auto parts = line.split(u'\t');
            if(parts.isEmpty()) continue;
            const QString id = parts[0].trimmed();
            if(id.isEmpty()) continue;
            const QString name = parts.size() > 1 ? parts[1] : QString();
            QJsonObject data{{QStringLiteral("id"), id}};
            if(!name.isEmpty()) data.insert(QStringLiteral("name"), name);
            if(parts.size() > 2 && !parts[2].isEmpty()) data.insert(QStringLiteral("kind"), parts[2]);
            if(parts.size() > 3 && !parts[3].isEmpty()) data.insert(QStringLiteral("grade"), parts[3]);
            if(parts.size() > 4 && !parts[4].isEmpty()) data.insert(QStringLiteral("hasRoom"), parts[4].trimmed() == QStringLiteral("1"));
            if(parts.size() > 5 && !parts[5].isEmpty()) data.insert(QStringLiteral("room"), parts[5]);
            if(parts.size() > 6 && !parts[6].isEmpty()) data.insert(QStringLiteral("enabled"), parts[6].trimmed() == QStringLiteral("1"));
            monsterInsert.bindValue(0, nonNull(id));
            monsterInsert.bindValue(1, nonNull(name));
            monsterInsert.bindValue(2, compactObject(data));
            if(!monsterInsert.exec()) {
                failure = QStringLiteral("写入怪物失败（%1）：%2").arg(id, monsterInsert.lastError().text());
                return false;
            }
        }

        QSqlQuery moduleInsert(database_);
        if(!moduleInsert.prepare(QStringLiteral("INSERT INTO catalog_modules(id, name, data) VALUES(?, ?, ?)"))) {
            failure = QStringLiteral("准备模块写入失败：%1").arg(moduleInsert.lastError().text());
            return false;
        }
        const auto moduleRows = splitTsv(models.value(QStringLiteral("panel-boss-rooms.tsv")).toString());
        firstLine = true;
        for(const auto& line : moduleRows) {
            if(line.trimmed().isEmpty()) continue;
            if(firstLine && line.startsWith(QStringLiteral("DARKERLAB_ROOMS_V2"))) { firstLine = false; continue; }
            firstLine = false;
            const auto parts = line.split(u'\t');
            if(parts.isEmpty()) continue;
            const QString id = parts[0].trimmed();
            if(id.isEmpty()) continue;
            const QString name = parts.size() > 1 ? parts[1] : QString();
            QJsonObject data{{QStringLiteral("id"), id}};
            if(!name.isEmpty()) data.insert(QStringLiteral("name"), name);
            moduleInsert.bindValue(0, nonNull(id));
            moduleInsert.bindValue(1, nonNull(name));
            moduleInsert.bindValue(2, compactObject(data));
            if(!moduleInsert.exec()) {
                failure = QStringLiteral("写入模块失败（%1）：%2").arg(id, moduleInsert.lastError().text());
                return false;
            }
        }

        QSqlQuery mapInsert(database_);
        if(!mapInsert.prepare(QStringLiteral("INSERT OR REPLACE INTO catalog_maps(id, name, data) VALUES(?, ?, ?)"))) {
            failure = QStringLiteral("准备地图写入失败：%1").arg(mapInsert.lastError().text());
            return false;
        }
        const auto writeMap = [&](const QString& id, const QString& name, const QJsonObject& data) {
            mapInsert.bindValue(0, nonNull(id));
            mapInsert.bindValue(1, nonNull(name));
            mapInsert.bindValue(2, compactObject(data));
            if(mapInsert.exec()) return true;
            failure = QStringLiteral("写入地图失败（%1）：%2").arg(id, mapInsert.lastError().text());
            return false;
        };
        const auto maps = catalog.value(QStringLiteral("maps"));
        if(maps.isObject()) {
            const auto mapObject = maps.toObject();
            for(auto it = mapObject.begin(); it != mapObject.end(); ++it) {
                const QString id = it.key().trimmed();
                if(id.isEmpty()) continue;
                if(it.value().isObject()) {
                    auto data = it.value().toObject();
                    QString name = data.value(QStringLiteral("name")).toString();
                    if(name.isEmpty()) name = data.value(QStringLiteral("Name")).toString();
                    data.insert(QStringLiteral("id"), id);
                    if(!writeMap(id, name, data)) return false;
                } else if(it.value().isString()) {
                    const QString name = it.value().toString();
                    QJsonObject data{{QStringLiteral("id"), id}};
                    if(!name.isEmpty()) data.insert(QStringLiteral("name"), name);
                    if(!writeMap(id, name, data)) return false;
                }
            }
        } else if(maps.isArray()) {
            for(const auto& value : maps.toArray()) {
                if(!value.isObject()) continue;
                auto data = value.toObject();
                QString id = data.value(QStringLiteral("id")).toString();
                if(id.isEmpty()) id = data.value(QStringLiteral("Id")).toString();
                id = id.trimmed();
                if(id.isEmpty()) continue;
                QString name = data.value(QStringLiteral("name")).toString();
                if(name.isEmpty()) name = data.value(QStringLiteral("Name")).toString();
                data.insert(QStringLiteral("id"), id);
                if(!writeMap(id, name, data)) return false;
            }
        }
        const auto mapModelRows = splitTsv(models.value(QStringLiteral("panel-maps.tsv")).toString());
        firstLine = true;
        for(const auto& line : mapModelRows) {
            if(line.trimmed().isEmpty()) continue;
            if(firstLine && line.startsWith(QStringLiteral("DARKERLAB_MAPS"))) { firstLine = false; continue; }
            firstLine = false;
            const auto parts = line.split(u'\t');
            if(parts.isEmpty()) continue;
            const QString id = parts[0].trimmed();
            if(id.isEmpty()) continue;
            const QString name = parts.size() > 1 ? parts[1] : QString();
            QJsonObject data{{QStringLiteral("id"), id}};
            if(!name.isEmpty()) data.insert(QStringLiteral("name"), name);
            if(!writeMap(id, name, data)) return false;
        }

        QSqlQuery spawnerInsert(database_);
        if(!spawnerInsert.prepare(QStringLiteral("INSERT OR REPLACE INTO catalog_spawners(id, map_id, data) VALUES(?, ?, ?)"))) {
            failure = QStringLiteral("准备刷怪点写入失败：%1").arg(spawnerInsert.lastError().text());
            return false;
        }
        const auto writeSpawner = [&](const QString& id, const QString& mapId, const QJsonObject& data) {
            spawnerInsert.bindValue(0, nonNull(id));
            spawnerInsert.bindValue(1, nonNull(mapId));
            spawnerInsert.bindValue(2, compactObject(data));
            if(spawnerInsert.exec()) return true;
            failure = QStringLiteral("写入刷怪点失败（%1）：%2").arg(id, spawnerInsert.lastError().text());
            return false;
        };
        const auto spawners = catalog.value(QStringLiteral("spawners"));
        if(spawners.isObject()) {
            const auto spawnerObject = spawners.toObject();
            for(auto it = spawnerObject.begin(); it != spawnerObject.end(); ++it) {
                const QString id = it.key().trimmed();
                if(id.isEmpty() || !it.value().isObject()) continue;
                auto data = it.value().toObject();
                QString mapId = data.value(QStringLiteral("mapId")).toString();
                if(mapId.isEmpty()) mapId = data.value(QStringLiteral("map_id")).toString();
                if(mapId.isEmpty()) mapId = data.value(QStringLiteral("map")).toString();
                data.insert(QStringLiteral("id"), id);
                if(mapId.isEmpty()) mapId = data.value(QStringLiteral("mapId")).toString();
                if(mapId.isEmpty()) mapId = data.value(QStringLiteral("map")).toString();
                if(!writeSpawner(id, mapId, data)) return false;
            }
        } else if(spawners.isArray()) {
            for(const auto& value : spawners.toArray()) {
                if(!value.isObject()) continue;
                auto data = value.toObject();
                QString id = data.value(QStringLiteral("id")).toString().trimmed();
                if(id.isEmpty()) id = data.value(QStringLiteral("Id")).toString().trimmed();
                if(id.isEmpty()) continue;
                QString mapId = data.value(QStringLiteral("mapId")).toString();
                if(mapId.isEmpty()) mapId = data.value(QStringLiteral("map_id")).toString();
                if(mapId.isEmpty()) mapId = data.value(QStringLiteral("map")).toString();
                data.insert(QStringLiteral("id"), id);
                if(!writeSpawner(id, mapId, data)) return false;
            }
        }
        const auto spawnerModelRows = splitTsv(models.value(QStringLiteral("panel-spawners.tsv")).toString());
        firstLine = true;
        for(const auto& line : spawnerModelRows) {
            if(line.trimmed().isEmpty()) continue;
            if(firstLine && line.startsWith(QStringLiteral("DARKERLAB_SPAWNERS"))) { firstLine = false; continue; }
            firstLine = false;
            const auto parts = line.split(u'\t');
            if(parts.isEmpty()) continue;
            const QString id = parts[0].trimmed();
            if(id.isEmpty()) continue;
            QString mapId;
            if(parts.size() > 1) mapId = parts[1].trimmed();
            QJsonObject data{{QStringLiteral("id"), id}};
            if(!mapId.isEmpty()) data.insert(QStringLiteral("mapId"), mapId);
            for(int index = 2; index < parts.size(); ++index) {
                if(!parts[index].isEmpty()) data.insert(QStringLiteral("column%1").arg(index), parts[index]);
            }
            if(!writeSpawner(id, mapId, data)) return false;
        }
        return true;
    }, &failure);
    if(!ok) {
        if(error) *error = failure.isEmpty() ? QStringLiteral("导入游戏目录失败。") : failure;
        return false;
    }
    return true;
}

QJsonObject DataStore::catalogCounts(QString* error) const {
    QJsonObject result;
    if(!ensureReady(error)) return result;
    static const QStringList tables{
        QStringLiteral("catalog_items"), QStringLiteral("catalog_item_properties"),
        QStringLiteral("catalog_classes"), QStringLiteral("catalog_abilities"),
        QStringLiteral("catalog_monsters"), QStringLiteral("catalog_modules"),
        QStringLiteral("catalog_maps"), QStringLiteral("catalog_spawners")
    };
    QJsonObject tableCounts;
    for(const auto& table : tables) {
        QSqlQuery query(database_);
        if(!query.exec(QStringLiteral("SELECT COUNT(*) FROM %1").arg(table)) || !query.next()) {
            if(error) *error = QStringLiteral("读取目录统计失败（%1）：%2").arg(table, query.lastError().text());
            return {};
        }
        tableCounts.insert(table, query.value(0).toLongLong());
    }
    QJsonObject metadata;
    {
        QSqlQuery query(database_);
        if(!query.exec(QStringLiteral("SELECT key, value FROM meta WHERE key IN ('catalog_build','catalog_language','catalog_fingerprint','catalog_imported_at')"))) {
            if(error) *error = QStringLiteral("读取目录元数据失败：%1").arg(query.lastError().text());
            return {};
        }
        while(query.next()) metadata.insert(query.value(0).toString(), query.value(1).toString());
    }
    result.insert(QStringLiteral("ok"), true);
    result.insert(QStringLiteral("build"), metadata.value(QStringLiteral("catalog_build")).toString());
    result.insert(QStringLiteral("language"), metadata.value(QStringLiteral("catalog_language")).toString());
    result.insert(QStringLiteral("fingerprint"), metadata.value(QStringLiteral("catalog_fingerprint")).toString());
    result.insert(QStringLiteral("importedAt"), metadata.value(QStringLiteral("catalog_imported_at")).toString());
    result.insert(QStringLiteral("tables"), tableCounts);
    return result;
}

bool DataStore::recordSoloRun(qint64 characterId, const QString& runId, const QString& mapId, const QString& result,
                              int itemValue, int adventurePoints, int experience, QString* error) {
    if(!ensureReady(error)) return false;
    if(runId.isEmpty() || mapId.isEmpty() || result.isEmpty()) {
        if(error) *error = QStringLiteral("地牢记录参数不完整。");
        return false;
    }
    QSqlQuery query(database_);
    query.prepare(QStringLiteral(
        "INSERT INTO runs(character_id, run_id, map_id, result, ended_at, item_value, adventure_points, experience) "
        "VALUES(?, ?, ?, ?, datetime('now'), ?, ?, ?) "
        "ON CONFLICT(run_id) WHERE run_id <> '' DO UPDATE SET "
        "character_id=excluded.character_id, map_id=excluded.map_id, result=excluded.result, "
        "ended_at=excluded.ended_at, item_value=excluded.item_value, "
        "adventure_points=excluded.adventure_points, experience=excluded.experience"));
    query.addBindValue(characterId > 0 ? QVariant(characterId) : QVariant(QVariant::LongLong));
    query.addBindValue(runId);
    query.addBindValue(mapId);
    query.addBindValue(result);
    query.addBindValue(itemValue);
    query.addBindValue(adventurePoints);
    query.addBindValue(experience);
    if(!query.exec()) {
        if(error) *error = QStringLiteral("写入地牢记录失败：%1").arg(query.lastError().text());
        return false;
    }
    if(result == QStringLiteral("extracted") && experience > 0 && characterId > 0) {
        QSqlQuery current(database_);
        current.prepare(QStringLiteral("SELECT level, experience FROM character_progress WHERE character_id=?"));
        current.addBindValue(characterId);
        int level = 1;
        qint64 total = 0;
        if(current.exec() && current.next()) {
            level = qBound(1, current.value(0).toInt(), 100);
            total = current.value(1).toLongLong();
        }
        total += experience;
        while(level < 100) {
            const qint64 step = level <= 5 ? 50 : (level <= 15 ? 75 : 100);
            const qint64 start = [](int value) {
                qint64 sum = 0;
                for(int index = 1; index < value && index < 100; ++index)
                    sum += index <= 5 ? 50 : (index <= 15 ? 75 : 100);
                return sum;
            }(level);
            if(total < start + step) break;
            ++level;
        }
        QSqlQuery update(database_);
        update.prepare(QStringLiteral("UPDATE character_progress SET level=?, experience=? WHERE character_id=?"));
        update.addBindValue(level);
        update.addBindValue(total);
        update.addBindValue(characterId);
        if(!update.exec()) {
            if(error) *error = QStringLiteral("更新角色经验失败：%1").arg(update.lastError().text());
            return false;
        }
    }
    return true;
}

bool DataStore::replaceContainerItems(qint64 characterId, const QString& kind, const QJsonArray& items, QString* error) {
    if(!ensureReady(error)) return false;
    if(kind.trimmed().isEmpty()) {
        if(error) *error = QStringLiteral("容器类型为空。");
        return false;
    }
    if(items.size() > 512) {
        if(error) *error = QStringLiteral("物品数量超出上限。");
        return false;
    }
    QString failure;
    const bool ok = transaction([&]() {
        QSqlQuery containers(database_);
        containers.prepare(QStringLiteral("SELECT id FROM containers WHERE character_id=? AND kind=? ORDER BY id"));
        containers.addBindValue(characterId);
        containers.addBindValue(kind);
        if(!containers.exec()) {
            failure = QStringLiteral("读取容器失败：%1").arg(containers.lastError().text());
            return false;
        }
        QVector<qint64> containerIds;
        while(containers.next()) containerIds.append(containers.value(0).toLongLong());
        qint64 containerId = 0;
        if(!containerIds.isEmpty()) {
            containerId = containerIds.first();
            QSqlQuery clear(database_);
            clear.prepare(QStringLiteral("DELETE FROM items WHERE container_id IN (SELECT id FROM containers WHERE character_id=? AND kind=?)"));
            clear.addBindValue(characterId);
            clear.addBindValue(kind);
            if(!clear.exec()) {
                failure = QStringLiteral("清空容器失败：%1").arg(clear.lastError().text());
                return false;
            }
            if(containerIds.size() > 1) {
                QSqlQuery extra(database_);
                extra.prepare(QStringLiteral("DELETE FROM containers WHERE character_id=? AND kind=? AND id<>?"));
                extra.addBindValue(characterId);
                extra.addBindValue(kind);
                extra.addBindValue(containerId);
                if(!extra.exec()) {
                    failure = QStringLiteral("清理重复容器失败：%1").arg(extra.lastError().text());
                    return false;
                }
            }
        }
        if(items.isEmpty()) return true;
        if(containerId <= 0) {
            QSqlQuery create(database_);
            create.prepare(QStringLiteral("INSERT INTO containers(character_id, kind) VALUES(?, ?)"));
            create.addBindValue(characterId);
            create.addBindValue(kind);
            if(!create.exec()) {
                failure = QStringLiteral("创建容器失败：%1").arg(create.lastError().text());
                return false;
            }
            containerId = create.lastInsertId().toLongLong();
        }
        QSqlQuery update(database_);
        update.prepare(QStringLiteral("UPDATE containers SET updated_at=datetime('now') WHERE id=?"));
        update.addBindValue(containerId);
        if(!update.exec()) {
            failure = QStringLiteral("更新容器失败：%1").arg(update.lastError().text());
            return false;
        }
        for(const auto& value : items) {
            const auto object = value.toObject();
            const QString itemId = object.value(QStringLiteral("itemId")).toString().trimmed();
            if(itemId.isEmpty()) {
                failure = QStringLiteral("物品 ID 为空。");
                return false;
            }
            const int quantity = qMax(1, object.value(QStringLiteral("quantity")).toInt(1));
            const QJsonValue slotValue = object.value(QStringLiteral("slot"));
            const bool slotOk = slotValue.isDouble();
            const int slot = slotValue.toInt(-1);
            const QString data = object.value(QStringLiteral("data")).toString(QStringLiteral("{}"));
            QSqlQuery insert(database_);
            insert.prepare(QStringLiteral("INSERT INTO items(container_id, item_id, quantity, slot, data) VALUES(?, ?, ?, ?, ?)"));
            insert.addBindValue(containerId);
            insert.addBindValue(itemId);
            insert.addBindValue(quantity);
            insert.addBindValue(slotOk && slot >= 0 ? QVariant(slot) : QVariant());
            insert.addBindValue(data.isEmpty() ? QStringLiteral("{}") : data);
            if(!insert.exec()) {
                failure = QStringLiteral("写入物品失败：%1").arg(insert.lastError().text());
                return false;
            }
        }
        return true;
    }, &failure);
    if(!ok) {
        if(error) *error = failure.isEmpty() ? QStringLiteral("替换容器物品失败。") : failure;
        return false;
    }
    return true;
}

bool DataStore::clearContainer(qint64 characterId, const QString& kind, QString* error) {
    if(!ensureReady(error)) return false;
    QSqlQuery query(database_);
    query.prepare(QStringLiteral("DELETE FROM items WHERE container_id IN (SELECT id FROM containers WHERE character_id=? AND kind=?)"));
    query.addBindValue(characterId);
    query.addBindValue(kind);
    if(!query.exec()) {
        if(error) *error = QStringLiteral("清空容器失败：%1").arg(query.lastError().text());
        return false;
    }
    return true;
}

}
