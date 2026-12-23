#pragma once
#include "backend_support.h"

namespace DarkerLab {
namespace PayloadStore {

QString resolveUnder(const QString& root,const QString& relative);
QString resolveGame(const QString& target,const QString& relative);
bool isGamePath(const QString& relative);
void validateManifest(const QJsonObject& manifest);
void extractZipSafe(const QString& archive,const QString& destination,const OperationContext& context={});
QString cacheRoot(const QString& payloadHash);
void pruneCaches(const QString& keepHash,const OperationContext& context={});
bool matches(const QString& path,const QJsonObject& metadata,const OperationContext& context={});
QJsonObject loadManifest(const QString& packageRoot);
void verifyCache(const QString& packageRoot,const QJsonObject& manifest,const OperationContext& context);
void applyRootTransaction(const QString& root,const QString& packageRoot,const QJsonObject& manifest,const QJsonObject& previousState={},const OperationContext& context={});
void recoverPending(const QString& root,const OperationContext& context={});
QString tryAppliedCache(const QString& root,const QString& embeddedVersion,const OperationContext& context={});
QByteArray generateProfileFile(const QJsonObject& profile,const QString& relative);
void installRuntime(const QString& root,const QString& target,const QString& packageRoot,const QJsonObject& manifest,const OperationContext& context);
bool verifyStartup(const QString& root,const QString& target,QString* failure,const OperationContext& context={});
void prepareCopy(const QString& root,const QString& source,const QString& target,bool rebuild,const OperationContext& context);
}
}
