#pragma once
#include "backend_support.h"
#include <QUrl>

namespace DarkerLab {
struct UpdateInfo {
    QString version, notes, sha256;
    QUrl downloadUrl;
    qint64 size=0;
    bool hasUpdate=false;
};
struct PayloadFeedInfo {
    QString version, payloadHash;
    QJsonObject manifest;
    QUrl fileBase;
    bool hasUpdate=false;
};
namespace Updater {
QString currentVersion(const QString& root={});
int compareVersions(const QString& left,const QString& right);
bool isTrustedUrl(const QUrl& url);
QByteArray fetch(const QUrl& url,const OperationContext& context={},int timeoutMs=30000,qint64 maximumBytes=16*1024*1024);
void download(const QUrl& url,const QString& target,const QString& expectedSha256={},qint64 expectedBytes=-1,const OperationContext& context={},int timeoutMs=600000);
void verifySignature(const QString& publicKeyPem,const QByteArray& data,const QString& signatureBase64);
void verifyAuthenticode(const QString& path,const QString& requiredPublisher={});
UpdateInfo check(const QJsonObject& config,const QString& version,const OperationContext& context);
QString downloadUpdate(const UpdateInfo& info,const QString& version,const OperationContext& context);
QString distributionExecutable();
void launchInstaller(const QString& downloaded,const QString& distribution,const QString& workspace);
QString pinnedPublicKey();
PayloadFeedInfo checkPayload(const QJsonObject& config,const QString& root,const QString& embeddedVersion,const QString& launcherVersion,const OperationContext& context);
QString applyPayload(const PayloadFeedInfo& info,const QString& root,const QString& previousCache,const OperationContext& context);
}
}
