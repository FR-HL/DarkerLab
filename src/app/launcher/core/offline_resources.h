#pragma once
#include <QByteArray>
#include <QHash>
#include <QJsonObject>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVector>
#include <memory>

namespace DarkerLab {
struct OfflineImage {
    QByteArray bytes;
    const char* mimeType = nullptr;
};

// Own one instance on the launcher thread. Startup validation uses a separate
// instance on its worker thread, so ZIP reads never share a device across threads.
class OfflineResources final {
public:
    explicit OfflineResources(const QString& root);
    ~OfflineResources();
    quint64 archiveRevision(); // Zero means the archive is unavailable.
    QByteArray catalogBytes(const QString& language, quint64* revision = nullptr);
    QString imageRelative(const QString& id, const QJsonObject& liveIcons, quint64 catalogRevision = 0);
    OfflineImage image(const QString& relative);
private:
    struct Impl;
    std::unique_ptr<Impl> impl_;
};

class TrainingModels final {
public:
    void setPack(const QStringList& entries,const QByteArray& monsterManifest);
    void setItemIcons(const QJsonObject& itemIcons);
    QString imageRelative(const QString& id) const;
private:
    QSet<QString> files_;
    QHash<QString,QString> itemIcons_;
    QHash<QString,QString> monsterAliases_;
    mutable QHash<QString,QString> monsterResolved_;
    QHash<QString,QString> portraitFiles_;
};
}
