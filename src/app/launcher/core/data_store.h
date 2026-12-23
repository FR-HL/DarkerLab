#pragma once
#include <QJsonArray>
#include <QJsonObject>
#include <QJsonValue>
#include <QVariant>
#include <QVariantMap>
#include <QSqlDatabase>
#include <functional>

class QThread;

namespace DarkerLab {

// Single SQLite connection owned by the thread that opens it. All access is
// expected from that thread; other threads receive an error instead of using
// the connection.
class DataStore final {
public:
    explicit DataStore(QString root);
    ~DataStore();
    DataStore(const DataStore&) = delete;
    DataStore& operator=(const DataStore&) = delete;

    bool open(QString* error = nullptr);
    void close();
    bool isOpen() const;
    QString path() const;
    int schemaVersion() const;

    // Runs body inside one transaction; rolls back on false return or exception.
    bool transaction(const std::function<bool()>& body, QString* error = nullptr);

    QVariant getSetting(const QString& key, const QVariant& fallback = {}, QString* error = nullptr) const;
    bool setSetting(const QString& key, const QVariant& value, QString* error = nullptr);
    QVariantMap settings(QString* error = nullptr) const;

    // External mod data namespace (mod_data table, schema v1+). Values are
    // compact JSON; namespace and key must be non-empty printable strings.
    QJsonValue modDataGet(const QString& namespaceId, const QString& key, const QJsonValue& fallback = QJsonValue(), QString* error = nullptr) const;
    bool modDataSet(const QString& namespaceId, const QString& key, const QJsonValue& value, QString* error = nullptr);
    bool modDataRemove(const QString& namespaceId, const QString& key, QString* error = nullptr);
    QJsonObject modDataList(const QString& namespaceId, QString* error = nullptr) const;
    QJsonObject modDataSnapshot(QString* error = nullptr) const;

    QJsonArray listCharacters(QString* error = nullptr) const;
    qint64 createCharacter(const QString& name, const QString& classId = {}, QString* error = nullptr);

    // Solo mode roster and container CRUD. Protocol character ids are derived
    // from the SQLite row id ("char-<hex>"), so no extra schema is required.
    QJsonArray soloCharacters(QString* error = nullptr) const;
    QJsonObject soloCharacter(qint64 id, QString* error = nullptr) const;
    qint64 selectedSoloCharacter(QString* error = nullptr) const;
    bool selectSoloCharacter(qint64 id, QString* error = nullptr);
    qint64 ensureDefaultSoloCharacter(const QString& name, int classId, int gender = 1, QString* error = nullptr);
    qint64 createSoloCharacter(const QString& name, int classId, int gender, QString* error = nullptr);
    bool deleteSoloCharacter(qint64 id, QString* error = nullptr);
    bool setSoloCharacterClass(qint64 id, int classId, QString* error = nullptr);
    QJsonArray containerItems(qint64 characterId, const QString& kind, QString* error = nullptr) const;
    qint64 addContainerItem(qint64 characterId, const QString& kind, const QString& itemId, int quantity, int slot, const QString& data = QStringLiteral("{}"), QString* error = nullptr);
    bool moveContainerItem(qint64 characterId, const QString& fromKind, const QString& toKind, const QString& itemId, int quantity, QString* error = nullptr);
    bool replaceContainerItems(qint64 characterId, const QString& kind, const QJsonArray& items, QString* error = nullptr);
    bool clearContainer(qint64 characterId, const QString& kind, QString* error = nullptr);
    bool recordSoloRun(qint64 characterId, const QString& runId, const QString& mapId, const QString& result,
                       int itemValue = 0, int adventurePoints = 0, int experience = 0, QString* error = nullptr);
    static QString protocolCharacterId(qint64 id);

    // Replaces every catalog_* table from one catalog JSON document inside a
    // single transaction. Non-catalog tables are left untouched, and a failed
    // import keeps the previously stored catalog. Repeated imports are idempotent.
    bool importCatalog(const QJsonObject& catalog, QString* error = nullptr);
    // Read-only catalog statistics: table row counts plus stored build/language.
    QJsonObject catalogCounts(QString* error = nullptr) const;

    static constexpr int LatestSchemaVersion = 2;

private:
    bool ensureReady(QString* error) const;
    bool applyPragmas(QString* error);
    bool migrate(QString* error);
    bool applySchemaV1(QString* error);
    bool applySchemaV2(QString* error);
    bool execSql(const QString& sql, QString* error);
    bool writeSchemaVersion(int version, QString* error);

    QString path_;
    QString connectionName_;
    QSqlDatabase database_;
    bool connectionAdded_ = false;
    bool open_ = false;
    bool inTransaction_ = false;
    int schemaVersion_ = 0;
    const QThread* ownerThread_ = nullptr;
};

}
