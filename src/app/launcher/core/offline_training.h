#pragma once
#include <QObject>
#include <QJsonObject>
#include <QProcess>
#include <QTimer>
#include "backend_support.h"

class QTemporaryDir;

namespace DarkerLab {
class OfflineResources;
class OfflineTraining final : public QObject {
    Q_OBJECT
public:
    explicit OfflineTraining(const QString& root, OfflineResources& resources, QObject* parent = nullptr);
    ~OfflineTraining() override;
    void scan(const QJsonObject& config, const QString& language, bool force = false);
    void cancel();
    bool isBusy() const;
    bool catalogMatches(const QString& language) const;
    quint64 catalogArchiveRevision() const { return catalogScanRoot_.isEmpty() ? catalogRevision_ : 0; }
    static QString cachePath(const QString& root, const QString& language);
    static std::unique_ptr<QTemporaryDir> prepareStartup(const QString& root, const QJsonObject& config, QProcessEnvironment& environment, const OperationContext& context);
    static QStringList startupCommands(const QJsonObject& preset, bool includeAbilities = true);
signals:
    void catalogReady(const QJsonObject& catalog);
    void scanFailed(const QString& detail);
    void statusChanged(const QString& message);
    void busyChanged(bool busy);
    void progressChanged(qint64 current, qint64 total);
private:
    void consumeStderr(bool flush = false);
    void loadCatalog(const QJsonObject& config, const QString& language);
    void finishScan(const QString& error = {});
    void commitScan();
    OfflineResources& resources_;
    QString root_;
    QJsonObject catalog_;
    std::unique_ptr<QTemporaryDir> stage_;
    QString scanLanguage_, scanBuild_, scanRoot_, scanExe_, scanInputs_, stopReason_;
    quint64 scanArchiveRevision_ = 0;
    QString catalogScanRoot_; // Set only after an explicit scan commits.
    quint64 catalogRevision_ = 0;
    QProcess process_;
    QTimer timeout_;
    QByteArray errors_, stderrBuffer_;
    bool superseded_ = false;
};
}
