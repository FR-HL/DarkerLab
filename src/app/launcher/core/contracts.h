#pragma once
#include <QObject>
#include <QMap>
#include <QString>
#include <QStringList>
#include <QJsonObject>
#include <QVariantList>

namespace DarkerLab {
using TrainingState = QMap<QString, QString>;

struct TrainingReceipt {
    enum class Outcome { Pending, Rejected, Succeeded };
    quint32 pid = 0;
    qint64 id = 0;
    Outcome outcome(const TrainingState& state) const;
    Outcome effectOutcome(const TrainingState& state) const;
};

class TrainingStartup {
public:
    enum class Action { Wait, OpenRoom, SwitchClass, ApplyPreset, SessionLost };
    bool started() const { return pid_ != 0; }
    Action observe(const TrainingState& state, int requestedClass);
private:
    enum class Phase { Initial, OpeningRoom, SwitchingClass };
    Phase phase_ = Phase::Initial;
    quint32 pid_ = 0;
};

class TrainingBridge : public QObject {
    Q_OBJECT
public:
    explicit TrainingBridge(QObject* parent = nullptr);
    ~TrainingBridge() override;
    bool isConnected() const;
    int pendingCommands() const;
    TrainingState state() const;
    void start();
    void stop();
public slots:
    void send(const QString& command);
    void requestModel(const QString& name);
signals:
    void connectionChanged(bool connected);
    void stateReceived(const DarkerLab::TrainingState& state);
    void modelReceived(const QString& name, const QString& text);
    void modelUnavailable(const QString& name);
    void commandAccepted(quint32 pid, qint64 id);
    void commandFailed(const QString& message);
    void panelToggleRequested();
private:
    class Impl;
    Impl* impl_;
};

class LauncherBackend : public QObject {
    Q_OBJECT
public:
    explicit LauncherBackend(const QString& workspace, QObject* parent = nullptr, bool sourceSiblingTarget = false);
    ~LauncherBackend() override;
    QString unifiedLogPath() const;
    QJsonObject config() const;
    QString version() const;
    bool isBusy() const;
    bool isRunning() const;
    void saveConfig(const QJsonObject& values);
public slots:
    void initialize();
    void check();
    void install(bool rebuild = false);
    void start();
    void stop();
    void cancel();
signals:
    void logLine(const QString& message);
    void statusChanged(const QString& message);
    void checksChanged(const QVariantList& checks);
    void busyChanged(bool busy);
    void runningChanged(bool running);
    void progressChanged(qint64 current, qint64 total);
    void operationStageChanged(const QString& stage);
    void operationFinished(bool ok, const QString& detail);
    void errorOccurred(const QString& title, const QString& detail);
    void configChanged(const QJsonObject& config);
    void updateAvailable(const QString& version, const QString& notes);
private:
    class Impl;
    Impl* impl_;
};

// Backend contracts are UI-agnostic; hosts own presentation and workspace resolution.
// Check rows use id (locale-independent), name, ok, detail and neutral; some include programs.
// Settings JSON preserves existing PascalCase keys in config.json.
// Training protocol stays DarkerLabTrainingV2, CMD base64, SUBSCRIBE/STATE, MODEL.
// The native SFX host passes --workspace and --distribution-exe to the launcher.
}
Q_DECLARE_METATYPE(DarkerLab::TrainingState)
