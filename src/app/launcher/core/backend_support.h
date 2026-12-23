#pragma once
#include <QByteArray>
#include <QJsonArray>
#include <QHash>
#include <QJsonObject>
#include <QProcessEnvironment>
#include <QStringList>
#include <atomic>
#include <functional>
#include <memory>
#include <stdexcept>

namespace DarkerLab {
struct BackendError : std::runtime_error {
    QString text;
    explicit BackendError(const QString& message) : std::runtime_error(message.toUtf8().constData()), text(message) {}
};
struct OperationContext {
    std::shared_ptr<std::atomic_bool> cancelled;
    std::function<void(const QString&)> log;
    std::function<void(qint64,qint64)> progress;
    std::function<void(const QString&)> stage;
    QHash<QString,QString>* readOnlyDigests=nullptr; // Scoped to one read-only preflight pass.
    void checkpoint() const;
    void sleep(int milliseconds) const;
};
namespace StartupPolicy {
inline constexpr int InitialPanelWaitSeconds=240, MaximumPanelWaitSeconds=480, MaximumTotalStartupSeconds=480, MaximumStartupAttempts=1, ProgressExtensionSeconds=15;
int ue4ssDelayMilliseconds(int attempt);
int extendPanelWait(int seconds, bool observedProgress);
bool isTrainingCopyPath(const QString& candidate, const QString& target, const QString& hash={}, const QStringList& patchedHashes={});
QString resolveFinalRuntimeProfileHash(const QString& version,const QString& sourceHash,const QString& trainingOutput={},const QString& ironOutput={});
}
namespace SourceLocator {
bool isGameDir(const QString& path);

QString normalizeTrainingTargetPath(const QString& path,bool existingNoAcChild=false);
QString resolveTrainingTargetPath(const QString& path);
QString detect(const QString& root,const QString& target,const QJsonArray& profiles,const OperationContext& context);
}
namespace ConfigStore {
QJsonObject defaults();
// Loading never writes. An existing invalid file is an error, not a missing config.
QJsonObject load(const QString& path);
void save(const QString& path,const QJsonObject& config);
}
namespace VcRuntimeChecker {
QStringList requiredFiles();
struct Result { bool ready=false; QStringList missing; QString detail; };
Result check(const QString& gameDirectory={},const QString& systemDirectory={});
QString findInstaller(const QString& root);
}
struct AdaptProfile {
    QString build;
    QStringList classNames;
    QStringList classKeys;
    QList<QPair<QString,QString>> extraClasses; // {id, "DesignDataPlayerCharacter:<id>"}
    int defaultClassId = 0;
    QString defaultMap;
    QString defaultDifficulty;
    bool validClassId(int classId) const { return classId >= 1 && classId <= classNames.size(); }
    QString className(int classId) const { return validClassId(classId) ? classNames.at(classId - 1) : classNames.value(defaultClassId - 1); }
    QString classKey(int classId) const { return validClassId(classId) ? classKeys.at(classId - 1) : classKeys.value(defaultClassId - 1); }
    QString classDesign(int classId) const { return QStringLiteral("DesignDataPlayerCharacter:") + classKey(classId); }
    int classIdFromString(QString value) const;
};
namespace Config {
inline constexpr const char* SoftwareRelative="src/build/config/software.json";
inline constexpr const char* GameRelative="src/mod/adapt/game.json";
inline constexpr const char* ProfileRelative="src/mod/adapt/profile.json";
QJsonObject readSoftware(const QString& root);
QJsonObject readGame(const QString& root);
QJsonObject readRelease(const QString& root);
AdaptProfile loadAdaptProfile(const QString& path);
AdaptProfile readProfile(const QString& root);
}
namespace BackendSupport {
QString fullPath(const QString& path);
bool samePath(const QString& a,const QString& b);
bool isUnder(const QString& path,const QString& root);
void rejectReparsePoints(const QString& path);
QString sha256(const QString& path,const OperationContext& context={});
QString sha256(const QByteArray& data);
QByteArray readBytes(const QString& path);
QJsonObject readJson(const QString& path);
void writeBytes(const QString& path,const QByteArray& bytes);
void writeJson(const QString& path,const QJsonObject& object);
void copyFile(const QString& source,const QString& target,const OperationContext& context={});
void copyDirectory(const QString& source,const QString& target,const OperationContext& context);
qint64 directoryBytes(const QString& path,const OperationContext& context);
QString systemDirectory();
QString redact(const QString& text);
QString tail(const QString& path,int lines=120);
QJsonArray profiles(const QString& root);
QJsonObject findProfile(const QJsonArray& profiles,const QString& directory,const OperationContext& context);
QString finalHash(const QJsonObject& profile);
QStringList patchedHashes(const QJsonArray& profiles);
QStringList missingGameRuntime(const QString& target);
QStringList startupFiles(const QString& root,const QString& group);
QStringList missingRuntime(const QString& root);
bool isAdministrator();
struct ProcessResult { int exitCode=-1; QString output; };
ProcessResult runProcess(const QString& exe,const QStringList& arguments,const QString& directory,const OperationContext& context,int timeoutMs=30000);
int runElevated(const QString& exe,const QStringList& arguments,const QString& directory,const OperationContext& context,int timeoutMs=180000);
struct ProcessInfo { quint32 pid=0; QString image; QString name; };
QList<ProcessInfo> processes();
bool processAlive(quint32 pid);
quint32 launchProcess(const QString& exe,const QStringList& arguments,const QString& directory,const QProcessEnvironment& environment,const QString& logFile={});
void cleanupOwned(const QString& root,const QString& target,const OperationContext& context);
bool probeTrainingBridge(int timeoutMs=300,quint32 expectedPid=0);
void ensureWfp(const QString& root,const QString& target,const OperationContext& context);
void ensureVcRuntime(const QString& root,const QString& target,const OperationContext& context);
QString diagnostic(const QString& root,const QString& target,const QString& reason,const QString& checks,const OperationContext& context);
}
}
