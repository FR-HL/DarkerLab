#pragma once
#include "contracts.h"
#include "data_store.h"
#include "offline_resources.h"
#include "offline_training.h"
#include "updater.h"
#include "backend_support.h"
#include <QFutureWatcher>
#include <optional>
#include <QJsonArray>
#include <QElapsedTimer>
#include <QJsonValue>
#include <QTimer>
#include <functional>
#include <windows.h>
class BackendAdapter final {
public:
    BackendAdapter(const QString& root, HWND window);
    ~BackendAdapter();
    std::function<void(const QJsonObject&)> publish;
    std::function<void(const QString&)> windowAction;
    QJsonValue request(const QString& method, const QJsonObject& params);
    QJsonObject snapshot(bool compact = false) const;
    DarkerLab::OfflineImage imageResource(const QString& relative);
private:
    QObject context_;
    DarkerLab::LauncherBackend backend_;
    DarkerLab::TrainingBridge bridge_;
    DarkerLab::OfflineResources resources_;
    DarkerLab::OfflineTraining offline_;
    DarkerLab::DataStore dataStore_;
    DarkerLab::AdaptProfile profile_;
    QJsonArray loadouts_;
    QString root_, status_;
    HWND window_;
    bool consent_=false;
    QJsonArray checks_;
    QJsonObject catalog_, modelTexts_;
    quint64 catalogArchiveRevision_ = 0;
    enum class Task { None, Inspect, Prepare, Install, Scan, Launch, Stop };
    Task task_=Task::None;
    bool checksPassed_=false, rebuild_=false, initialized_=false;
    QString stage_, flowError_;
    bool launchReady() const;
    QJsonObject flow() const;
    void publishFlow();
    void beginFlow(Task task,const QString& stage);
    void finishFlow(const QString& error={});
    void operationFinished(bool ok,const QString& detail);
    bool sequenceActive_=false,connectWaitActive_=false;
    quint64 sequenceGeneration_=0,sequenceStep_=0,connectWaitToken_=0;
    QElapsedTimer startupTime_, commandTime_, sequenceWait_;
    QJsonObject startupPreset_;
    DarkerLab::TrainingStartup startup_;
    QStringList commands_;
    DarkerLab::TrainingReceipt receipt_;
    QString lastLoggedFailure_;
    bool waiting_=false, applyingStartup_=false;
    struct UpdateResult {
        std::optional<DarkerLab::UpdateInfo> launcher;
        std::optional<DarkerLab::PayloadFeedInfo> payload;
        QString status, error;
        bool appliedPayload=false, exit=false;
    };
    QFutureWatcher<UpdateResult> updateJob_;
    std::optional<DarkerLab::UpdateInfo> launcherUpdate_;
    std::optional<DarkerLab::PayloadFeedInfo> payloadUpdate_;
    std::shared_ptr<std::atomic_bool> updateCancellation_;
    bool restartRequired_=false;
    void update(bool apply);
    bool busy() const;
    void enqueue(QStringList commands);
    void advance();
    void stopSequence(const QString& error);
    void event(const QString& name, const QJsonValue& value);
    void requireConsent() const;
    void scan(bool force=false);
    QString image(const QString& id);
};
