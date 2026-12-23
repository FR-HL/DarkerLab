#include "contracts.h"
#include "backend_support.h"
#include "config_store_sqlite.h"
#include "data_store.h"
#include "payload_store.h"
#include "updater.h"
#include "i18n.h"
#include "offline_training.h"
#include "solo_service.h"
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QFileSystemWatcher>
#include <QStandardPaths>
#include <windows.h>
#include <QFutureWatcher>
#include <QHash>
#include <QJsonDocument>
#include <QLockFile>
#include <QMutex>
#include <QMutexLocker>
#include <QProcessEnvironment>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSet>
#include <QStorageInfo>
#include <QTemporaryDir>
#include <QTimer>
#include <QUuid>
#include <QtConcurrent/QtConcurrentRun>
#include <algorithm>
#include <functional>
#include <mutex>
#include <optional>
#include <thread>

namespace DarkerLab {
using namespace BackendSupport;
QString findProjectRoot(const QString& workspace);
namespace {
constexpr qint64 ModDataMaxChangesBytes = 8 * 1024 * 1024;
constexpr qint64 ModDataMaxSnapshotBytes = 16 * 1024 * 1024;
QString modDataSnapshotPath(const QString& root){return QDir(root).filePath(QStringLiteral("runtime/mod-data-snapshot.json"));}
QString modDataChangesPath(const QString& root){return QDir(root).filePath(QStringLiteral("runtime/mod-data-changes.json"));}
QString registrySnapshotPath(const QString& root){return QDir(root).filePath(QStringLiteral("runtime/mod-registry.json"));}
QString registryStamp(const QString& workspace){
    const QFileInfo info(registrySnapshotPath(workspace));
    if(!info.exists())return {};
    return QString::number(info.size())+u':'+QString::number(info.lastModified().toMSecsSinceEpoch());
}
bool writeJsonAtomic(const QString& path,const QJsonObject& object,QString* error){
    if(!QDir().mkpath(QFileInfo(path).absolutePath())){
        if(error)*error=QStringLiteral("无法创建运行时目录：")+QFileInfo(path).absolutePath();
        return false;
    }
    QSaveFile file(path);
    file.setDirectWriteFallback(false);
    const auto bytes=QJsonDocument(object).toJson(QJsonDocument::Compact);
    if(!file.open(QIODevice::WriteOnly)||file.write(bytes)!=bytes.size()||!file.commit()){
        if(error)*error=file.errorString();
        return false;
    }
    return true;
}
bool readJsonObjectLimited(const QString& path,qint64 maxBytes,QJsonObject* result,bool* missing,QString* error){
    if(missing)*missing=false;
    const QFileInfo info(path);
    if(!info.exists()){if(missing)*missing=true;return true;}
    if(info.size()>maxBytes){if(error)*error=QStringLiteral("文件过大");return false;}
    QFile file(path);
    if(!file.open(QIODevice::ReadOnly)){if(error)*error=file.errorString();return false;}
    const auto bytes=file.readAll();
    if(file.error()!=QFileDevice::NoError){if(error)*error=file.errorString();return false;}
    QJsonParseError parseError{};
    const auto document=QJsonDocument::fromJson(bytes,&parseError);
    if(parseError.error!=QJsonParseError::NoError||!document.isObject()){
        if(error)*error=parseError.error!=QJsonParseError::NoError?parseError.errorString():QStringLiteral("不是 JSON 对象");
        return false;
    }
    if(result)*result=document.object();
    return true;
}
quint64 jsonRevision(const QJsonObject& object){
    const auto value=object.value(QStringLiteral("revision"));
    if(!value.isDouble())return 0;
    const double number=value.toDouble();
    if(number<0||number!=number)return 0;
    return static_cast<quint64>(number);
}
QString modsDisabledPath(const QString& root){return QDir(root).filePath(QStringLiteral("runtime/mods-disabled.json"));}
QString modAssetsRoot(const QString& root){return QDir(root).filePath(QStringLiteral("runtime/mod-assets"));}
QString fileStamp(const QString& path){
    const QFileInfo info(path);
    if(!info.exists())return QStringLiteral("-");
    return QString::number(info.size())+u':'+QString::number(info.lastModified().toMSecsSinceEpoch());
}
bool safeModRelative(const QString& rel,QString* normalized){
    if(rel.isEmpty()||rel.contains(QChar(0)))return false;
    auto value=rel;
    value.replace(u'\\',u'/');
    if(value.startsWith(u'/'))return false;
    if(value.size()>=2&&value.at(0).isLetter()&&value.at(1)==u':')return false;
    if(value.contains(u':'))return false;
    for(const auto& segment:value.split(u'/',Qt::KeepEmptyParts))if(segment==QStringLiteral(".."))return false;
    if(normalized)*normalized=value;
    return true;
}
bool safeModId(const QString& id){
    static const QRegularExpression pattern(QStringLiteral("^[a-z0-9][a-z0-9._-]*$"));
    return id.size()>=2&&id.size()<=48&&pattern.match(id).hasMatch();
}
QString modIconDataUri(const QString& modDir,const QString& assetsRelative){
    const QDir assets(QDir(modDir).filePath(assetsRelative));
    if(!assets.exists())return {};
    QString selected;
    const auto preferred=assets.filePath(QStringLiteral("icon.svg"));
    if(QFileInfo::exists(preferred))selected=preferred;
    if(selected.isEmpty()){
        QDirIterator it(assets.absolutePath(),{QStringLiteral("*.svg"),QStringLiteral("*.png")},QDir::Files,QDirIterator::Subdirectories);
        while(it.hasNext()){
            const auto candidate=it.next();
            if(selected.isEmpty()||QFileInfo(candidate).fileName().compare(QStringLiteral("icon"),Qt::CaseInsensitive)==0){selected=candidate;break;}
        }
    }
    if(selected.isEmpty())return {};
    const QFileInfo info(selected);
    if(info.size()<=0||info.size()>128*1024)return {};
    QFile file(selected);
    if(!file.open(QIODevice::ReadOnly))return {};
    const auto bytes=file.readAll();
    file.close();
    if(bytes.isEmpty())return {};
    const auto mime=info.suffix().compare(QStringLiteral("png"),Qt::CaseInsensitive)==0?QStringLiteral("image/png"):QStringLiteral("image/svg+xml");
    return QStringLiteral("data:")+mime+QStringLiteral(";base64,")+QString::fromLatin1(bytes.toBase64());
}
QString modsRootFor(const QString& workspace){
    const auto explicitMods=qEnvironmentVariable("DARKERLAB_MODS_ROOT");
    if(!explicitMods.isEmpty())return QDir(explicitMods).absolutePath();
    return QDir(workspace).filePath(QStringLiteral("mods"));
}
QSet<QString> readDisabledModIds(const QString& workspace){
    QSet<QString> ids;
    QJsonObject object;
    bool missing=false;
    QString error;
    if(!readJsonObjectLimited(modsDisabledPath(workspace),64*1024,&object,&missing,&error)||missing)return ids;
    if(object.value(QStringLiteral("schema")).toInt()!=1)return ids;
    const auto list=object.value(QStringLiteral("disabled"));
    if(!list.isArray())return ids;
    const auto array=list.toArray();
    if(array.size()>4096)return ids;
    for(const auto& value:array){
        if(!value.isString())continue;
        const auto id=value.toString();
        if(id.isEmpty()||id.size()>64||id.contains(u'/')||id.contains(u'\\')||id.contains(QChar(0)))continue;
        ids.insert(id);
    }
    return ids;
}
QString modulesSourceStamp(const QString& workspace){
    const auto projectRoot=findProjectRoot(workspace);
    QString stamp=fileStamp(QDir(projectRoot).filePath(QStringLiteral("src/mod/lua/training/main.lua")))+u'|'
        +fileStamp(QDir(projectRoot).filePath(QStringLiteral("src/mod/lua/solo/main.lua")))+u'|'
        +qEnvironmentVariable("DARKERLAB_MODS_ROOT")+u'|'+fileStamp(modsDisabledPath(workspace))+u'|'+registryStamp(workspace)+u'|';
    const QDir modsDir(modsRootFor(workspace));
    stamp+=fileStamp(modsDir.absolutePath())+u'|';
    if(!modsDir.exists())return stamp;
    for(const auto& entry:modsDir.entryInfoList(QDir::Dirs|QDir::NoDotAndDotDot,QDir::Name)){
        stamp+=entry.fileName()+u'@'+fileStamp(QDir(entry.absoluteFilePath()).filePath(QStringLiteral("manifest.json")))+u'@'+QString::number(entry.lastModified().toMSecsSinceEpoch());
        for(const auto& child:QDir(entry.absoluteFilePath()).entryInfoList(QDir::Files|QDir::Hidden|QDir::System,QDir::Name)){
            if(child.fileName().endsWith(QStringLiteral(".lua"),Qt::CaseInsensitive))
                stamp+=u'/'+child.fileName()+u'@'+fileStamp(child.absoluteFilePath());
        }
        stamp+=u';';
    }
    return stamp;
}
struct StagedModAssets {
    QString source, staged, error;
    int files=0;
    qint64 bytes=0;
    bool ok=false;
    QJsonObject toJson() const {
        QJsonObject out{{QStringLiteral("source"),source},{QStringLiteral("staged"),staged},{QStringLiteral("files"),files},{QStringLiteral("bytes"),bytes},{QStringLiteral("ok"),ok}};
        if(!error.isEmpty())out.insert(QStringLiteral("error"),error);
        return out;
    }
};
void removeStagedDirectory(const QString& workspace,const QString& modId){
    if(!safeModId(modId))return;
    const auto target=QDir(modAssetsRoot(workspace)).filePath(modId);
    if(QFileInfo::exists(target))QDir(target).removeRecursively();
}
bool copyModAssetsTree(const QDir& source,const QDir& target,int* files,qint64* bytes,QString* error){
    for(const auto& info:source.entryInfoList(QDir::AllEntries|QDir::NoDotAndDotDot|QDir::Hidden|QDir::System,QDir::Name)){
        if(info.isSymLink()){if(error)*error=QStringLiteral("symbolic link not allowed");return false;}
        const auto relative=source.relativeFilePath(info.absoluteFilePath());
        QString normalized;
        if(!safeModRelative(relative,&normalized)){if(error)*error=QStringLiteral("invalid asset file path");return false;}
        const auto destination=target.filePath(normalized);
        if(info.isDir()){
            if(!QDir().mkpath(destination)){if(error)*error=QStringLiteral("cannot create asset directory");return false;}
            if(!copyModAssetsTree(QDir(info.absoluteFilePath()),QDir(destination),files,bytes,error))return false;
        }else if(info.isFile()){
            if(!QDir().mkpath(QFileInfo(destination).absolutePath())){if(error)*error=QStringLiteral("cannot create asset directory");return false;}
            if(QFileInfo::exists(destination)&&!QFile::remove(destination)){if(error)*error=QStringLiteral("cannot replace staged asset");return false;}
            if(!QFile::copy(info.absoluteFilePath(),destination)){if(error)*error=QStringLiteral("cannot copy asset file");return false;}
            ++*files;
            *bytes+=info.size();
        }
    }
    return true;
}
StagedModAssets stageModAssets(const QString& workspace,const QString& modId,const QString& modDir,const QString& normalizedAssets,bool shouldStage){
    StagedModAssets result;
    if(!safeModId(modId)){result.error=QStringLiteral("invalid mod id");return result;}
    result.source=QDir::cleanPath(QDir(modDir).filePath(normalizedAssets));
    result.staged=QDir(modAssetsRoot(workspace)).filePath(modId);
    if(!shouldStage){
        removeStagedDirectory(workspace,modId);
        return result;
    }
    const QFileInfo sourceInfo(result.source);
    if(!sourceInfo.exists()||!sourceInfo.isDir()){
        removeStagedDirectory(workspace,modId);
        result.error=QStringLiteral("assets directory missing");
        return result;
    }
    if(QFileInfo::exists(result.staged)&&!QDir(result.staged).removeRecursively()){
        result.error=QStringLiteral("cannot clear staged assets");
        return result;
    }
    if(!QDir().mkpath(result.staged)){
        result.error=QStringLiteral("cannot create staged assets directory");
        return result;
    }
    QString copyError;
    if(!copyModAssetsTree(QDir(result.source),QDir(result.staged),&result.files,&result.bytes,&copyError)){
        QDir(result.staged).removeRecursively();
        result.files=0;
        result.bytes=0;
        result.error=copyError;
        return result;
    }
    result.ok=true;
    return result;
}
bool writeModDataSnapshot(const QString& root,DataStore& store,quint64 revision,QString* error){
    QString snapshotError;
    const auto data=store.modDataSnapshot(&snapshotError);
    if(!snapshotError.isEmpty()){if(error)*error=snapshotError;return false;}
    const QJsonObject snapshot{
        {QStringLiteral("schema"),1},
        {QStringLiteral("revision"),static_cast<qint64>(revision)},
        {QStringLiteral("data"),data},
    };
    return writeJsonAtomic(modDataSnapshotPath(root),snapshot,error);
}
bool applyModDataChanges(const QString& root,const QJsonObject& document,quint64* appliedRevision,int* appliedCount,QString* error){
    if(document.value(QStringLiteral("schema")).toInt()!=1){if(error)*error=QStringLiteral("变更文件 schema 必须为 1");return false;}
    const auto revisionValue=document.value(QStringLiteral("revision"));
    if(!revisionValue.isDouble()||revisionValue.toDouble()<0){if(error)*error=QStringLiteral("变更文件 revision 无效");return false;}
    const auto changesValue=document.value(QStringLiteral("changes"));
    if(!changesValue.isArray()){if(error)*error=QStringLiteral("变更文件缺少 changes 数组");return false;}
    const auto changes=changesValue.toArray();
    if(changes.size()>100000){if(error)*error=QStringLiteral("变更条目过多");return false;}
    DataStore store(root);
    QString openError;
    if(!store.open(&openError)){if(error)*error=openError;return false;}
    QString applyError;
    const bool ok=store.transaction([&]{
        for(const auto& entry:changes){
            if(!entry.isObject()){applyError=QStringLiteral("变更条目不是对象");return false;}
            const auto row=entry.toObject();
            const auto namespaceId=row.value(QStringLiteral("namespace")).toString();
            const auto key=row.value(QStringLiteral("key")).toString();
            const auto op=row.value(QStringLiteral("op")).toString();
            if(op==QStringLiteral("set")){
                if(!row.contains(QStringLiteral("value"))){applyError=QStringLiteral("set 缺少 value");return false;}
                if(!store.modDataSet(namespaceId,key,row.value(QStringLiteral("value")),&applyError))return false;
            }else if(op==QStringLiteral("remove")){
                if(!store.modDataRemove(namespaceId,key,&applyError))return false;
            }else{
                applyError=QStringLiteral("未知变更操作：")+op;
                return false;
            }
        }
        return true;
    },&applyError);
    if(!ok){if(error)*error=applyError.isEmpty()?QStringLiteral("合并模组数据失败"):applyError;return false;}
    const quint64 revision=static_cast<quint64>(revisionValue.toDouble());
    if(!writeModDataSnapshot(root,store,revision,error))return false;
    if(appliedRevision)*appliedRevision=revision;
    if(appliedCount)*appliedCount=int(changes.size());
    return true;
}
bool pollModDataChanges(const QString& root,quint64* lastRevision,QString* note){
    const auto path=modDataChangesPath(root);
    if(!QFileInfo::exists(path))return true;
    QJsonObject document;
    bool missing=false;
    QString error;
    if(!readJsonObjectLimited(path,ModDataMaxChangesBytes,&document,&missing,&error)){
        if(note)*note=QStringLiteral("[MODS] 忽略无效的 mod-data 变更文件：")+error;
        return false;
    }
    if(missing)return true;
    if(document.value(QStringLiteral("schema")).toInt()!=1){
        if(note)*note=QStringLiteral("[MODS] 忽略 mod-data 变更文件：schema 不支持");
        return false;
    }
    const auto revisionValue=document.value(QStringLiteral("revision"));
    if(!revisionValue.isDouble()||revisionValue.toDouble()<0){
        if(note)*note=QStringLiteral("[MODS] 忽略 mod-data 变更文件：revision 无效");
        return false;
    }
    const quint64 revision=jsonRevision(document);
    if(lastRevision&&revision<=*lastRevision)return true;
    quint64 applied=0;
    int count=0;
    if(!applyModDataChanges(root,document,&applied,&count,&error)){
        if(note)*note=QStringLiteral("[MODS] mod_data 合并失败：")+error;
        return false;
    }
    if(lastRevision)*lastRevision=applied;
    if(note&&count>0)*note=QStringLiteral("[MODS] mod_data 已合并 %1 项变更（revision %2）").arg(count).arg(applied);
    return true;
}
bool prepareModDataSync(const QString& root,quint64* revision,QString* note){
    quint64 snapshotRevision=0;
    QJsonObject snapshot;
    bool missing=false;
    QString error;
    if(readJsonObjectLimited(modDataSnapshotPath(root),ModDataMaxSnapshotBytes,&snapshot,&missing,&error)&&!missing&&snapshot.value(QStringLiteral("schema")).toInt()==1)
        snapshotRevision=jsonRevision(snapshot);
    quint64 stateRevision=snapshotRevision;
    int count=0;
    error.clear();
    QJsonObject changesDocument;
    bool changesMissing=false;
    QString changesError;
    if(readJsonObjectLimited(modDataChangesPath(root),ModDataMaxChangesBytes,&changesDocument,&changesMissing,&changesError)&&!changesMissing&&changesDocument.value(QStringLiteral("schema")).toInt()==1){
        const quint64 changesRevision=jsonRevision(changesDocument);
        if(changesRevision>snapshotRevision){
            quint64 applied=0;
            int appliedCount=0;
            if(!applyModDataChanges(root,changesDocument,&applied,&appliedCount,&error)){
                if(note)*note=QStringLiteral("[MODS] 启动前合并 mod_data 失败：")+error;
                return false;
            }
            stateRevision=applied;
            count=appliedCount;
        }
    }
    if(count==0){
        DataStore store(root);
        QString openError;
        if(!store.open(&openError)){
            if(note)*note=QStringLiteral("[MODS] 写入 mod_data 快照失败：")+openError;
            return false;
        }
        if(!writeModDataSnapshot(root,store,stateRevision,&error)){
            if(note)*note=QStringLiteral("[MODS] 写入 mod_data 快照失败：")+error;
            return false;
        }
    }
    if(revision)*revision=stateRevision;
    if(note&&count>0)*note=QStringLiteral("[MODS] 启动前已合并 %1 项 mod_data 变更（revision %2）").arg(count).arg(stateRevision);
    return true;
}
struct SoloServiceHolder {
    std::mutex mutex;
    std::shared_ptr<SoloService> service;
};
SoloServiceHolder& soloServiceHolder(){
    static SoloServiceHolder holder;
    return holder;
}
void stopSoloService(){
    std::shared_ptr<SoloService> previous;
    {
        std::lock_guard<std::mutex> lock(soloServiceHolder().mutex);
        previous.swap(soloServiceHolder().service);
    }
    if(previous)previous->stop();
}
bool startSoloService(const SoloService::Options& options, QString* error){
    stopSoloService();
    auto service=std::make_shared<SoloService>(options);
    if(!service->start(error))return false;
    std::lock_guard<std::mutex> lock(soloServiceHolder().mutex);
    soloServiceHolder().service=std::move(service);
    return true;
}
void configureModsTxt(const QString& target,const QString& activeMod){
    const auto modsPath=QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss/Mods/mods.txt"));
    QStringList lines;
    if(QFileInfo::exists(modsPath)){
        const auto existing=QString::fromUtf8(readBytes(modsPath)).split(QRegularExpression(QStringLiteral("[\\r\\n]+")),Qt::SkipEmptyParts);
        for(const auto& line:existing){
            const auto trimmed=line.trimmed();
            if(trimmed.startsWith(QStringLiteral("SoloMode"),Qt::CaseInsensitive)||
               trimmed.startsWith(QStringLiteral("TrainingCamp"),Qt::CaseInsensitive))continue;
            lines.append(line);
        }
    }
    lines.prepend(QStringLiteral("TrainingCamp : %1").arg(activeMod==QStringLiteral("TrainingCamp")?1:0));
    lines.prepend(QStringLiteral("SoloMode : %1").arg(activeMod==QStringLiteral("SoloMode")?1:0));
    writeBytes(modsPath,(lines.join(u'\n')+u'\n').toUtf8());
}
void deploySoloModule(const QString& root,const QString& target,const OperationContext& context){
    const auto luaSource=QDir(root).filePath(QStringLiteral("src/mod/lua"));
    const auto coreSource=QDir(luaSource).filePath(QStringLiteral("core"));
    const auto soloSource=QDir(luaSource).filePath(QStringLiteral("solo"));
    const auto adaptSource=QDir(root).filePath(QStringLiteral("src/mod/adapt"));
    const QStringList required{
        QDir(coreSource).filePath(QStringLiteral("runtime.lua")),
        QDir(coreSource).filePath(QStringLiteral("scheduler.lua")),
        QDir(coreSource).filePath(QStringLiteral("mods.lua")),
        QDir(coreSource).filePath(QStringLiteral("native_shape_memory.lua")),
        QDir(coreSource).filePath(QStringLiteral("native_druid_lifecycle.lua")),
        QDir(soloSource).filePath(QStringLiteral("main.lua")),
        QDir(adaptSource).filePath(QStringLiteral("maps.lua")),
        QDir(adaptSource).filePath(QStringLiteral("maps.json")),
        QDir(adaptSource).filePath(QStringLiteral("profile.json")),
        QDir(adaptSource).filePath(QStringLiteral("profile.lua")),
        QDir(adaptSource).filePath(QStringLiteral("protocol.lua"))};
    for(const auto& path:required)if(!QFileInfo(path).isFile())
        throw BackendError(DarkerLab::tr("单机模块源文件缺失：", "Solo module source file is missing: ")+path);
    const auto modRoot=QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss/Mods/SoloMode"));
    const auto scripts=QDir(modRoot).filePath(QStringLiteral("Scripts"));
    context.checkpoint();
    rejectReparsePoints(modRoot);
    if(QFileInfo::exists(scripts)&&!QDir(scripts).removeRecursively())
        throw BackendError(DarkerLab::tr("无法清理旧单机脚本目录：", "Could not clear the old solo script directory: ")+scripts);
    copyFile(QDir(coreSource).filePath(QStringLiteral("runtime.lua")),QDir(scripts).filePath(QStringLiteral("runtime.lua")),context);
    copyFile(QDir(coreSource).filePath(QStringLiteral("scheduler.lua")),QDir(scripts).filePath(QStringLiteral("scheduler.lua")),context);
    copyFile(QDir(coreSource).filePath(QStringLiteral("mods.lua")),QDir(scripts).filePath(QStringLiteral("mods.lua")),context);
    copyFile(QDir(coreSource).filePath(QStringLiteral("native_shape_memory.lua")),QDir(scripts).filePath(QStringLiteral("native_shape_memory.lua")),context);
    copyFile(QDir(coreSource).filePath(QStringLiteral("native_druid_lifecycle.lua")),QDir(scripts).filePath(QStringLiteral("native_druid_lifecycle.lua")),context);
    copyFile(QDir(soloSource).filePath(QStringLiteral("main.lua")),QDir(scripts).filePath(QStringLiteral("main.lua")),context);
    const QDir soloDir(soloSource);
    for(const auto& name:soloDir.entryList(QStringList{QStringLiteral("*.lua")},QDir::Files,QDir::Name)){
        if(name==QStringLiteral("main.lua"))continue;
        context.checkpoint();
        copyFile(soloDir.filePath(name),QDir(scripts).filePath(QStringLiteral("solo/")+name),context);
    }
    const auto adaptTarget=QDir(scripts).filePath(QStringLiteral("adapt"));
    for(const auto& name:QStringList{QStringLiteral("maps.lua"),QStringLiteral("maps.json"),QStringLiteral("profile.json"),QStringLiteral("profile.lua"),QStringLiteral("protocol.lua")})
        copyFile(QDir(adaptSource).filePath(name),QDir(adaptTarget).filePath(name),context);
    configureModsTxt(target,QStringLiteral("SoloMode"));
}
struct SoloAdaptProtocol {QString host=QStringLiteral("127.0.0.1");int tcpPort=29122;int httpPort=30000;int udpPort=29123;int protocolVersion=1;};
SoloAdaptProtocol readSoloAdaptProtocol(const QString& root){
    SoloAdaptProtocol out;
    QStringList candidates;
    const auto project=findProjectRoot(root);
    if(!project.isEmpty())candidates<<QDir(project).filePath(QStringLiteral("src/mod/adapt/protocol.lua"));
    candidates<<QDir(root).filePath(QStringLiteral("src/mod/adapt/protocol.lua"));
    for(const auto& path:candidates){
        QFile file(path);if(!file.open(QIODevice::ReadOnly))continue;
        const auto text=QString::fromUtf8(file.readAll());
        const auto number=[&](const QString& key,int fallback){
            const QRegularExpression match(QStringLiteral("\\b%1\\s*=\\s*(\\d+)").arg(QRegularExpression::escape(key)));
            const auto hit=match.match(text);return hit.hasMatch()?hit.captured(1).toInt():fallback;};
        const QRegularExpression hostMatch(QStringLiteral("\\bhost\\s*=\\s*'([^']+)'"));
        const auto hostHit=hostMatch.match(text);
        if(hostHit.hasMatch()&&!hostHit.captured(1).isEmpty())out.host=hostHit.captured(1);
        out.tcpPort=number(QStringLiteral("tcpPort"),out.tcpPort);
        out.httpPort=number(QStringLiteral("httpPort"),out.httpPort);
        out.udpPort=number(QStringLiteral("udpPort"),out.udpPort);
        out.protocolVersion=number(QStringLiteral("protocolVersion"),out.protocolVersion);
        break;
    }
    return out;
}
QString gameExe(const QString& target){return QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/DungeonCrawler.exe"));}
QString modDirectory(const QString& target){return QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss/Mods/TrainingCamp"));}
QString targetOf(const QJsonObject& config){return SourceLocator::resolveTrainingTargetPath(config.value(QStringLiteral("TargetPath")).toString());}
void validatePaths(const QString& root,const QString& target){if(target.trimmed().isEmpty())throw BackendError(DarkerLab::tr("请选择训练副本文件夹", "Training copy path must not be empty"));rejectReparsePoints(root);rejectReparsePoints(target);}
bool isIndependentCopyPath(const QString& root,const QString& source,const QString& target){
    return !samePath(source,target)&&!isUnder(target,source)&&!isUnder(source,target)&&!samePath(root,target)&&!isUnder(root,target);
}
quint32 runningGame(const QString& target){if(target.isEmpty())return 0;for(const auto& p:processes())if(p.name.compare(QStringLiteral("DungeonCrawler.exe"),Qt::CaseInsensitive)==0&&samePath(p.image,gameExe(target)))return p.pid;return 0;}
QString probeWriteAccess(const QString& directory){
    QFile probe(QDir(directory).filePath(QStringLiteral(".write-test-")+QUuid::createUuid().toString(QUuid::Id128)));
    if(!probe.open(QIODevice::WriteOnly|QIODevice::NewOnly))return probe.fileName()+u'：'+probe.errorString();
    const bool written=probe.write("ok",2)==2&&probe.flush();
    const auto writeError=written?QString():probe.errorString();
    probe.close();
    if(!probe.remove())return probe.fileName()+u'：'+probe.errorString();
    return written?QString():probe.fileName()+u'：'+writeError;
}
QString defaultTarget(const QString& root){if(SourceLocator::isGameDir(root)){if(QFileInfo(root).fileName().endsWith(QStringLiteral("-NoAC"),Qt::CaseInsensitive))return root;return root+QStringLiteral("-NoAC");}return {};}
QJsonObject resolveTarget(const QString& root,QJsonObject config,bool sourceSiblingTarget){
    auto target=config.value(QStringLiteral("TargetPath")).toString().trimmed();
    if(sourceSiblingTarget){
        const bool useDefault=config.value("TargetPathDefault").toBool(target.isEmpty());
        config.insert("TargetPathDefault",useDefault);
        if(useDefault){
            const auto source=config.value("SourcePath").toString().trimmed();
            target=source.isEmpty()?QString():fullPath(source)+QStringLiteral("-NoAC");
            config.insert("LatestSourcePath",source);
            config.insert("LatestTargetPath",target);
        }
    }else if(target.isEmpty())target=defaultTarget(root);
    if(!target.isEmpty())target=fullPath(target);
    config.insert("TargetPath",target);
    return config;
}
QString resolveWorkspace(QString supplied){const auto env=qEnvironmentVariable("DARKERLAB_ROOT");if(!env.isEmpty())return fullPath(env);if(!supplied.trimmed().isEmpty())return fullPath(supplied);auto path=QCoreApplication::applicationDirPath();const auto dirName=QFileInfo(path).fileName();if((dirName.compare(QStringLiteral("dist"),Qt::CaseInsensitive)==0||dirName.compare(QStringLiteral("release"),Qt::CaseInsensitive)==0)&&QFileInfo(QDir(QFileInfo(path).absolutePath()).filePath(QStringLiteral("src"))).isDir())return QFileInfo(path).absolutePath();for(int i=0;i<8;++i){if(QFileInfo(QDir(path).filePath(QStringLiteral("src/build/config/software.json"))).isFile())return fullPath(path);const auto parent=QFileInfo(path).absolutePath();if(samePath(parent,path))break;path=parent;}return fullPath(QCoreApplication::applicationDirPath());}
struct Package {QString directory;QJsonObject manifest;QString embeddedVersion;};
Package initializePackage(const QString& root,const OperationContext& context){
    PayloadStore::recoverPending(root,context);Package package;auto source=qEnvironmentVariable("DARKERLAB_PACKAGE_ROOT");if(source.isEmpty())source=root;source=fullPath(source);const auto archive=QDir(source).filePath(QStringLiteral("payload.zip"));
    if(QFileInfo::exists(archive)){const auto hash=sha256(archive,context);PayloadStore::pruneCaches(hash,context);const auto cache=PayloadStore::cacheRoot(hash);bool valid=false;if(QFileInfo::exists(QDir(cache).filePath(QStringLiteral("manifest.json")))){try{const auto manifest=PayloadStore::loadManifest(cache);PayloadStore::verifyCache(cache,manifest,context);valid=true;}catch(const BackendError& e){context.checkpoint();if(context.log)context.log(DarkerLab::tr("内嵌payload缓存需要修复：", "Embedded payload cache needs repair: ")+e.text);}}if(!valid){const auto stage=cache+QStringLiteral(".extract-")+QUuid::createUuid().toString(QUuid::Id128);PayloadStore::extractZipSafe(archive,stage,context);try{const auto manifest=PayloadStore::loadManifest(stage);if(manifest.isEmpty())throw BackendError(DarkerLab::tr("内嵌payload.zip缺少manifest.json", "Embedded payload.zip is missing manifest.json"));PayloadStore::verifyCache(stage,manifest,context);if(QFileInfo::exists(cache)&&!QDir(cache).removeRecursively())throw BackendError(DarkerLab::tr("无法清理损坏的内嵌payload缓存", "Could not clean the corrupted embedded payload cache"));if(!QDir().rename(stage,cache))throw BackendError(DarkerLab::tr("无法提交内嵌payload缓存", "Could not commit the embedded payload cache"));}catch(...){if(!QDir(stage).removeRecursively()&&context.log)context.log(DarkerLab::tr("解包暂存目录保留：", "Unpack staging directory kept: ")+stage);throw;}}source=cache;}
    package.directory=source;package.manifest=PayloadStore::loadManifest(source);package.embeddedVersion=package.manifest.value(QStringLiteral("payloadVersion")).toString();qInfo()<<"PKG init source="<<source<<"root="<<root<<"same="<<samePath(source,root)<<"manifestEmpty="<<package.manifest.isEmpty();if(!package.manifest.isEmpty()){QJsonObject previous;const auto state=QDir(root).filePath(QStringLiteral("payload-feed.json"));if(QFileInfo::exists(state))previous=readJson(state);if(!samePath(source,root)){PayloadStore::verifyCache(source,package.manifest,context);const auto applied=PayloadStore::tryAppliedCache(root,package.embeddedVersion,context);if(!applied.isEmpty()){package.directory=applied;package.manifest=PayloadStore::loadManifest(applied);}PayloadStore::applyRootTransaction(root,package.directory,package.manifest,previous,context);}else{const auto applied=PayloadStore::tryAppliedCache(root,package.embeddedVersion,context);if(!applied.isEmpty()){package.directory=applied;package.manifest=PayloadStore::loadManifest(applied);PayloadStore::applyRootTransaction(root,applied,package.manifest,previous,context);}}}return package;
}
QJsonObject detectSource(const QString& root,QJsonObject config,const QString& previousSource,const OperationContext& context){const auto target=targetOf(config);auto source=config.value(QStringLiteral("SourcePath")).toString().trimmed();const auto registry=profiles(root);if(!source.isEmpty()&&SourceLocator::isGameDir(source)){const auto hash=sha256(gameExe(source),context);if(StartupPolicy::isTrainingCopyPath(source,target,hash,patchedHashes(registry))){if(context.log)context.log(DarkerLab::tr("已忽略训练副本作为原版源：", "Ignored training copy as the original source: ")+source);source.clear();}}if(source.isEmpty()&&config.value(QStringLiteral("AutoDetectSteam")).toBool(true)){source=SourceLocator::detect(root,target,registry,context);if(source.isEmpty()&&!previousSource.isEmpty()&&SourceLocator::isGameDir(previousSource)&&!samePath(previousSource,target))source=previousSource;if(context.log)context.log(source.isEmpty()?DarkerLab::tr("没有发现完整原版游戏，请手动选择Steam游戏目录", "No complete original game found; select the Steam game directory manually"):DarkerLab::tr("已选择原版游戏：", "Original game selected: ")+source);}config.insert(QStringLiteral("SourcePath"),source);return config;}
QVariantList runChecks(const QString& root,const QJsonObject& config,const OperationContext& context){
    if(qEnvironmentVariableIsSet("DARKERLAB_SOLO_LAUNCH")){
        QVariantList solo;
        solo.append(QVariantMap{{"id",QStringLiteral("solo")},{"name",DarkerLab::tr("单机模式","Solo mode")},{"ok",true},{"detail",DarkerLab::tr("使用本地 C++ 单机服务直接启动，不准备训练副本。","Starts the local C++ solo service directly without preparing a training copy.")},{"neutral",false},{"programs",QStringList{}}});
        return solo;
    }
    QVariantList checks;const auto source=config.value("SourcePath").toString(),target=targetOf(config);
    auto add=[&](const char* id,const QString& name,bool ok,const QString& detail,bool neutral=false,const QStringList& programs={}){
        checks.append(QVariantMap{{"id",QString::fromLatin1(id)},{"name",name},{"ok",ok},{"detail",detail},{"neutral",neutral},{"programs",programs}});
    };
    const bool sourceOk=SourceLocator::isGameDir(source);add("source",DarkerLab::tr("原版游戏目录", "Original game folder"),sourceOk,sourceOk?source:DarkerLab::tr("请选择完整的《Dark and Darker》原版游戏目录（里面应有 Tavern.exe 和 DungeonCrawler.exe）。已有可用的训练副本不受影响。", "Select the complete original Dark and Darker game folder containing Tavern.exe and DungeonCrawler.exe. An existing valid training copy is unaffected."),!sourceOk);
    const bool targetSafe=isIndependentCopyPath(root,source,target);
    QFileInfo installFolder(target);
    if(!target.isEmpty()){
        while(!installFolder.exists()&&!samePath(installFolder.absolutePath(),installFolder.absoluteFilePath()))
            installFolder.setFile(installFolder.absolutePath());
    }
    try{const auto profile=findProfile(profiles(root),source,context);add("version",DarkerLab::tr("游戏版本支持", "Game version support"),!profile.isEmpty(),profile.isEmpty()?DarkerLab::tr("当前游戏版本暂时不受支持；只会影响新建或重建训练副本，已有副本仍可启动。", "This game version is not supported yet; it only affects creating or rebuilding a training copy. An existing copy can still start."):DarkerLab::tr("当前游戏版本已支持（%1）。", "This game version is supported (%1).").arg(profile.value(QStringLiteral("gameVersion")).toString()),profile.isEmpty());}catch(const BackendError& e){context.checkpoint();add("version",DarkerLab::tr("游戏版本支持", "Game version support"),false,DarkerLab::tr("无法读取游戏版本信息，请点击“重新检查”。", "Could not read the game version; check again."));if(context.log)context.log(DarkerLab::tr("游戏版本检查失败：", "Game version check failed: ")+e.text);}
    try{
        const QStorageInfo storage(installFolder.absoluteFilePath());
        const auto available=storage.bytesAvailable();
        const bool measured=!target.isEmpty()&&installFolder.isDir()&&storage.isValid()&&storage.isReady()&&available>=0;
        const bool reuse=measured&&targetSafe&&SourceLocator::isGameDir(target)&&!findProfile(profiles(root),target,context).isEmpty()&&missingGameRuntime(target).isEmpty();
        const bool pending=measured&&targetSafe&&!reuse&&!sourceOk;
        const auto required=measured&&targetSafe&&!reuse&&sourceOk?directoryBytes(source,context):0;
        const auto space=[](qint64 bytes){return QString::number(double(bytes)/1073741824.0,'f',1);};
        QString detail;
        if(target.isEmpty())detail=DarkerLab::tr("请先选择副本目录。", "Choose a copy folder first.");
        else if(!measured)detail=DarkerLab::tr("无法读取空间，请检查磁盘。", "Cannot read free space. Check the drive.");
        else if(!targetSafe)detail=DarkerLab::tr("可用 %1 GB；请另选副本目录。", "%1 GB free; choose a different copy folder.").arg(space(available));
        else if(reuse)detail=DarkerLab::tr("可用 %1 GB；无需复制。", "%1 GB free; no copy needed.").arg(space(available));
        else if(pending)detail=DarkerLab::tr("可用 %1 GB；选好原版后估算。", "%1 GB free; select the original to estimate.").arg(space(available));
        else detail=DarkerLab::tr("可用 %1 GB；复制约需 %2 GB。", "%1 GB free; copy needs about %2 GB.").arg(space(available),space(required));
        if(measured&&available<required)detail+=DarkerLab::tr(" 请腾出空间或换盘。", " Free up space or change drives.");
        add("space",DarkerLab::tr("磁盘空间", "Disk space"),measured&&targetSafe&&!pending&&available>=required,detail,pending);
    }catch(const BackendError& e){
        context.checkpoint();add("space",DarkerLab::tr("磁盘空间", "Disk space"),false,DarkerLab::tr("无法估算空间，详情见运行日志。", "Could not estimate space. See Logs."));
        if(context.log)context.log(DarkerLab::tr("磁盘空间检查失败：", "Disk space check failed: ")+e.text);
    }
    const auto serviceName=DarkerLab::tr("游戏启动器", "Game launcher");
    const auto tavern=QDir(target).filePath(QStringLiteral("Tavern.exe"));
    const bool tavernReady=QFileInfo::exists(tavern);
    add("localService",serviceName,tavernReady,tavernReady?DarkerLab::tr("Tavern 启动器存在；训练不再启动本地服务。", "The Tavern launcher is present; training no longer starts a local service."):DarkerLab::tr("训练副本缺少 Tavern 启动器，请安装修复。", "The training copy is missing Tavern.exe; install or repair."));
    const auto connectionName=DarkerLab::tr("训练连接", "Training connection");
    add("connection",connectionName,true,DarkerLab::tr("训练命令由 Tavern 启动的游戏通过命名管道提供。", "Training commands are served by the Tavern-launched game over the named pipe."));
    QString failure;const bool copyOk=PayloadStore::verifyStartup(root,target,&failure,context);QString lineage;try{const auto sourceProfile=findProfile(profiles(root),source,context);if(copyOk&&!sourceProfile.isEmpty()){const bool latest=sha256(gameExe(target),context).compare(finalHash(sourceProfile),Qt::CaseInsensitive)==0;lineage=latest?DarkerLab::tr("；副本来自当前原版", "; copy is from the current original"):DarkerLab::tr("；副本来自旧版原版，仍可正常启动；仅用户重建才更新", "; copy is from an older original and still starts normally; it only updates when the user rebuilds");}}catch(const BackendError& e){context.checkpoint();if(context.log)context.log(DarkerLab::tr("副本来源检查失败：", "Copy origin check failed: ")+e.text);}add("copy",DarkerLab::tr("训练副本", "Training copy"),copyOk,failure+lineage);
    auto missing=missingRuntime(root);for(const auto& relative:startupFiles(root,QStringLiteral("game"))){const auto path=QDir(target).filePath(relative);if(!QFileInfo::exists(path)||QFileInfo(path).size()<=0)missing<<relative;}const auto vc=VcRuntimeChecker::check(target);if(!vc.ready)missing<<vc.detail;if(!missing.isEmpty()&&context.log)context.log(DarkerLab::tr("游戏组件缺失：", "Missing game components: ")+missing.join(DarkerLab::tr("；", "; ")));add("components",DarkerLab::tr("游戏组件", "Game components"),missing.isEmpty(),missing.isEmpty()?DarkerLab::tr("游戏启动文件、训练组件和运行库存在；实际运行文件由训练副本检查核对。", "Game launch files, training components and runtime are present; see the Training copy check for content verification."):DarkerLab::tr("缺少游戏组件，请点击\"安装修复\"。", "Game components are missing; click Install/Repair."));
    const bool admin=isAdministrator();add("permission",DarkerLab::tr("系统权限", "System permissions"),admin,admin?DarkerLab::tr("已获得管理员权限，可以安装和启动训练。", "Administrator permission is available; training can be installed and started."):DarkerLab::tr("当前没有管理员权限；需要时 Windows 会弹出确认窗口，点“是”即可。", "Administrator permission is not active; when needed, Windows will ask for confirmation. Click Yes."),!admin);
    const auto writeAccess=DarkerLab::tr("文件夹写入权限", "Folder write permission");
    if(target.isEmpty()){
        add("writable",writeAccess,false,DarkerLab::tr("请先选择副本目录。", "Choose a copy folder first."));
    }else if(!targetSafe){
        add("writable",writeAccess,false,DarkerLab::tr("请选择独立的副本目录。", "Choose a separate copy folder."));
    }else if(!installFolder.isDir()){
        if(context.log)context.log(DarkerLab::tr("安装位置不是可用的目录：", "No usable directory at the install location: ")+installFolder.absoluteFilePath());
        add("writable",writeAccess,false,DarkerLab::tr("目录不可用，请更换。", "Folder unavailable. Choose another."));
    }else{
        const bool exists=samePath(target,installFolder.absoluteFilePath());
        QString error,userError;
        try{
            rejectReparsePoints(root);rejectReparsePoints(target);
        }catch(const BackendError& e){
            error=e.text;userError=DarkerLab::tr("路径含系统链接，请换用普通目录。", "Path uses a system link. Choose a normal folder.");
        }
        if(error.isEmpty()){
            if(exists)error=probeWriteAccess(target);
            else{
                QTemporaryDir probe(QDir(installFolder.absoluteFilePath()).filePath(QStringLiteral(".write-test-XXXXXX")));
                if(!probe.isValid())error=installFolder.absoluteFilePath()+u'：'+probe.errorString();
                else{
                    error=probeWriteAccess(probe.path());
                    if(!probe.remove()&&error.isEmpty())error=DarkerLab::tr("无法清理写入测试目录：", "Could not remove the write test folder: ")+probe.path();
                }
            }
        }
        if(!error.isEmpty()){
            if(context.log)context.log(DarkerLab::tr("文件夹写入检查失败：", "Folder write check failed: ")+error);
            add("writable",writeAccess,false,userError.isEmpty()?DarkerLab::tr("试写失败，请检查权限或换目录。", "Write test failed. Check permissions or change folders."):userError);
        }else add("writable",writeAccess,true,exists?DarkerLab::tr("副本目录试写通过。", "Copy folder write test passed."):DarkerLab::tr("上级目录可创建、写入。", "Parent folder allows creation and writing."));
    }
    return checks;
}
QString formatChecks(const QVariantList& list){QStringList lines;for(const auto& v:list){const auto r=v.toMap();const bool neutral=r.value(QStringLiteral("neutral")).toBool();const QString state=neutral?DarkerLab::tr("提示", "INFO"):(r.value(QStringLiteral("ok")).toBool()?DarkerLab::tr("通过", "PASS"):DarkerLab::tr("失败", "FAIL"));lines<<DarkerLab::tr("[%1] %2：%3", "[%1] %2: %3").arg(state,r.value(QStringLiteral("name")).toString(),r.value(QStringLiteral("detail")).toString());}return lines.join(u'\n');}
class SessionTimeline : public QObject {
public:
    SessionTimeline(const QString& root,const QString& target,const QString& output={},bool startAtEnd=false):QObject(nullptr){
        if(output.isEmpty()){
            dir=QDir(root).filePath(QStringLiteral("runtime/sessions/")+QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss")));
            outputFile=QDir(dir).filePath(QStringLiteral("timeline.log"));
        }else{
            outputFile=QFileInfo(output).absoluteFilePath();
            dir=QFileInfo(outputFile).absolutePath();
            if(startAtEnd&&QFileInfo::exists(outputFile))QFile::remove(outputFile);
        }
        QDir().mkpath(dir);
        QFile header(outputFile);
        if(header.open(QIODevice::WriteOnly|QIODevice::Append))header.write(QStringLiteral("DarkerLab 统一日志 / unified log\n启动时间 / started: %1\n\n").arg(QDateTime::currentDateTime().toString(Qt::ISODateWithMs)).toUtf8());
        sources={{QStringLiteral("launcher"),QDir(root).filePath(QStringLiteral("runtime/launcher.log"))},
                 {QStringLiteral("ui"),QDir(root).filePath(QStringLiteral("runtime/ui.log"))},
                 {QStringLiteral("server"),QDir(root).filePath(QStringLiteral("runtime/server.log"))},
                 {QStringLiteral("lobby"),QDir(root).filePath(QStringLiteral("runtime/logs/offline-lobby.log"))},
                 {QStringLiteral("tavern"),QDir(root).filePath(QStringLiteral("runtime/tavern.log"))},
                 {QStringLiteral("ue4ss"),QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss/UE4SS.log"))},
                 {QStringLiteral("panel"),QDir(modDirectory(target)).filePath(QStringLiteral("panel-native.log"))},
                 {QStringLiteral("delay"),QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss-delay.log"))},
                 {QStringLiteral("native-init"),QDir(root).filePath(QStringLiteral("runtime/native-initialize-v3.log"))},
                 {QStringLiteral("native-class"),QDir(root).filePath(QStringLiteral("runtime/native-class-binding.log"))},
                 {QStringLiteral("gameinfo"),QDir(root).filePath(QStringLiteral("runtime/gameinfo-fallback-status.txt"))},
                 {QStringLiteral("ai"),QDir(root).filePath(QStringLiteral("runtime/ai-diagnostic.log"))},
                 {QStringLiteral("engine"),QDir(qEnvironmentVariable("LOCALAPPDATA")).filePath(QStringLiteral("DungeonCrawler/Saved/Logs/DungeonCrawler.log"))}};
        for(const auto& source:sources)offsets.insert(source.second,startAtEnd?QFileInfo(source.second).size():0);
        QObject::connect(&watcher_,&QFileSystemWatcher::fileChanged,this,[this](const QString&){pump();syncWatch();});
        QObject::connect(&watcher_,&QFileSystemWatcher::directoryChanged,this,[this](const QString&){pump();syncWatch();});
        syncWatch();pump();
    }
    void syncWatch(){
        QStringList files,dirs;
        for(const auto& source:sources){
            const QFileInfo info(source.second);
            const QString file=info.absoluteFilePath(),dir=info.absolutePath();
            if(info.exists()&&!watcher_.files().contains(file))files<<file;
            if(QDir(dir).exists()&&!watcher_.directories().contains(dir))dirs<<dir;
        }
        if(!files.isEmpty())watcher_.addPaths(files);
        if(!dirs.isEmpty())watcher_.addPaths(dirs);
    }
    void pump(){
        QMutexLocker locker(&mutex);
        QFile out(outputFile);
        if(!out.open(QIODevice::WriteOnly|QIODevice::Append))return;
        for(const auto& source:sources){
            QFile input(source.second);
            if(!input.open(QIODevice::ReadOnly))continue;
            if(input.size()<offsets.value(source.second))offsets[source.second]=0;
            const qint64 offset=offsets.value(source.second);
            if(input.size()<=offset)continue;
            input.seek(offset);
            while(!input.atEnd()){
                const auto line=input.readLine().trimmed();
                if(!line.isEmpty())out.write(QStringLiteral("[%1] %2\n").arg(source.first,QString::fromUtf8(line)).toUtf8());
            }
            offsets[source.second]=input.pos();
        }
    }
    QString dir;
private:
    QVector<QPair<QString,QString>> sources;
    QHash<QString,qint64> offsets;
    QMutex mutex;
    QString outputFile;
    QFileSystemWatcher watcher_;
};
void pruneSessions(const QString& root){
    QDir dir(QDir(root).filePath(QStringLiteral("runtime/sessions")));
    const auto entries=dir.entryInfoList(QDir::Dirs|QDir::NoDotAndDotDot,QDir::Name);
    for(qsizetype index=0;index+10<entries.size();++index)QDir(entries.at(index).absoluteFilePath()).removeRecursively();
}
void archiveLogs(const QString& root,const QString& target,const OperationContext& context,const QString& sessionDir){for(const auto& path:{QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss/UE4SS.log")),QDir(modDirectory(target)).filePath(QStringLiteral("panel-native.log"))}){if(!QFileInfo::exists(path))continue;copyFile(path,QDir(sessionDir).filePath(QFileInfo(path).fileName()),context);writeBytes(path,{});}const auto proxyLog=QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss-delay.log"));if(QFileInfo::exists(proxyLog)){copyFile(proxyLog,QDir(sessionDir).filePath(QStringLiteral("ue4ss-delay.log")),context);QFile::remove(proxyLog);}if(!QDir().mkpath(QDir(root).filePath(QStringLiteral("user")))||!QDir().mkpath(QDir(root).filePath(QStringLiteral("runtime"))))throw BackendError(DarkerLab::tr("无法创建用户数据或运行日志目录", "Could not create the user data or runtime log directory"));}
QString progressStamp(const QString& target){QString stamp;for(const auto& path:{QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss/UE4SS.log")),QDir(modDirectory(target)).filePath(QStringLiteral("panel-native.log"))}){const QFileInfo f(path);stamp+=QString::number(f.size())+u':'+QString::number(f.lastModified().toMSecsSinceEpoch())+u'|';}return stamp;}
void installAll(const QString& root,const QJsonObject& config,const Package& package,bool rebuild,const OperationContext& context){
    const auto target=targetOf(config),source=config.value("SourcePath").toString();
    validatePaths(root,target);
    if(!source.isEmpty())rejectReparsePoints(source);
    if(samePath(source,target)||isUnder(target,source)||isUnder(source,target)||samePath(root,target)||isUnder(root,target))
        throw BackendError(DarkerLab::tr("请选择不与原版或工作区重叠的独立训练副本目录。", "Choose a standalone training copy folder that does not overlap the original or contain the workspace."));
    const auto receipt=QDir(target).filePath(QStringLiteral(".darkerlab-copy-prepared"));
    const bool populated=QFileInfo(target).isDir()&&!QDir(target).entryList(QDir::AllEntries|QDir::Hidden|QDir::System|QDir::NoDotAndDotDot).isEmpty();
    const bool recognized=populated&&SourceLocator::isGameDir(target)&&(QFileInfo(receipt).isFile()||patchedHashes(profiles(root)).contains(sha256(gameExe(target),context),Qt::CaseInsensitive));
    if((QFileInfo::exists(target)&&!QFileInfo(target).isDir())||(populated&&!recognized))
        throw BackendError(DarkerLab::tr("目标已存在且无法识别为训练副本；请选择空目录。", "The existing target is not a recognized training copy; choose an empty folder."));
    QLockFile lock(QDir(root).filePath(QStringLiteral("runtime/launcher-operation.lock")));
    QDir().mkpath(QDir(root).filePath(QStringLiteral("runtime")));
    if(!lock.tryLock(0))throw BackendError(DarkerLab::tr("另一个启动器正在安装或启动，请等待该操作完成", "Another launcher is installing or starting; wait for that operation to finish"));
    cleanupOwned(root,target,context);
    if(rebuild){
        if(context.log)context.log(DarkerLab::tr("全量重建：清除旧运行状态和全部 DarkerLab 网络规则；安装完成后重置用户配置", "Full rebuild: clearing old runtime state and all DarkerLab network rules; user settings reset after installation"));
        QDir(QDir(root).filePath(QStringLiteral("runtime/offline"))).removeRecursively();
        QFile::remove(QDir(root).filePath(QStringLiteral("runtime/config.json")));
        const auto helper=QDir(root).filePath(QStringLiteral("src/build/output/network-policy/network_policy.exe"));
        if(!QFileInfo::exists(helper))throw BackendError(DarkerLab::tr("网络策略组件缺失，无法执行全量重建；请使用完整发布包。", "The network policy helper is missing; use the complete release package for a full rebuild."));
        const QStringList remove{QStringLiteral("--remove")};
        const int code=isAdministrator()?runProcess(helper,remove,root,context).exitCode:runElevated(helper,remove,root,context);
        if(code!=0)throw BackendError(DarkerLab::tr("全量重建前清除网络规则失败；已停止，不保留半清理状态。", "Failed to clear network rules before the full rebuild; stopped without keeping a half-cleared state."));
        PayloadStore::applyRootTransaction(root,package.directory,package.manifest,QJsonObject{},context);
    }
    if(context.stage)context.stage(QStringLiteral("copy"));
    PayloadStore::prepareCopy(root,source,target,rebuild,context);
    if(!QFileInfo::exists(receipt))writeBytes(receipt,QByteArrayLiteral("DarkerLab prepared this standalone copy.\n"));
    if(context.stage)context.stage(QStringLiteral("components"));
    PayloadStore::installRuntime(root,target,package.directory,package.manifest,context);
    ensureVcRuntime(root,target,context);ensureWfp(root,target,context);
    if(context.stage)context.stage(QStringLiteral("verify"));
    QString failure;
    if(!PayloadStore::verifyStartup(root,target,&failure,context))throw BackendError(DarkerLab::tr("安装后启动关键文件检查失败：", "Post-install startup-critical check failed: ")+failure);
}
struct Session {quint32 game=0,server=0;};
Session startSession(const QString& root,const QJsonObject& config,const Package& package,const QVariantList& checks,const OperationContext& context,SessionTimeline* timeline){pruneSessions(root);
    if(context.stage)context.stage(QStringLiteral("game"));
    const auto target=targetOf(config);validatePaths(root,target);
    QDir().mkpath(QDir(root).filePath(QStringLiteral("runtime")));QLockFile lock(QDir(root).filePath(QStringLiteral("runtime/launcher-operation.lock")));if(!lock.tryLock(0))throw BackendError(DarkerLab::tr("另一个启动器正在安装或启动", "Another launcher is installing or starting"));
    const bool soloRequested=qEnvironmentVariableIsSet("DARKERLAB_SOLO_LAUNCH")||config.value(QStringLiteral("soloMode")).toBool();
    if(soloRequested&&!QFileInfo::exists(QDir(root).filePath(QStringLiteral("runtime/offline/data.zip")))){
        if(context.log)context.log(DarkerLab::tr("单机模式：首次启动，安装随包运行资源", "Solo mode: first start, installing bundled runtime resources"));
        PayloadStore::installRuntime(root,target,package.directory,package.manifest,context);
    }
    ensureVcRuntime(root,target,context);ensureWfp(root,target,context);QElapsedTimer total;total.start();QString stage;
    auto budget=[&]{context.checkpoint();if(total.elapsed()>StartupPolicy::MaximumTotalStartupSeconds*1000)throw BackendError(DarkerLab::tr("本次启动达到8分钟总时限，已停止本轮启动", "This startup reached the 8-minute total limit and was stopped"));};
    for(int attempt=1;attempt<=StartupPolicy::MaximumStartupAttempts;++attempt){Session session;try{budget();stage=DarkerLab::tr("清理旧的游戏进程", "Cleaning up old processes of this app");cleanupOwned(root,target,context);context.sleep(300);const auto proxyOriginal=QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/dwmapi_orig.dll"));copyFile(QDir(systemDirectory()).filePath(QStringLiteral("dwmapi.dll")),proxyOriginal,context);if(!QFileInfo::exists(proxyOriginal)||QFileInfo(proxyOriginal).size()<=0)throw BackendError(DarkerLab::tr("游戏启动组件未能写入游戏目录，请重新安装/修复：", "dwmapi_orig.dll was not copied into the game Win64 directory: ")+proxyOriginal);archiveLogs(root,target,context,timeline->dir);
        auto env=QProcessEnvironment::systemEnvironment();
        env.insert(QStringLiteral("DARKERLAB_ROOT"),root);env.insert(QStringLiteral("DARKERLAB_GAME_PATH"),target);
        const bool solo=qEnvironmentVariableIsSet("DARKERLAB_SOLO_LAUNCH")||config.value(QStringLiteral("soloMode")).toBool();
        if(!solo){OfflineTraining::prepareStartup(root,config,env,context);configureModsTxt(target,QStringLiteral("TrainingCamp"));}
    QString soloSession,soloBuild,soloRuntime,soloHost=QStringLiteral("127.0.0.1");
    int soloTcpPort=29122,soloHttpPort=30000,soloUdpPort=29123;
    SoloAdaptProtocol adaptProtocol;
    if(solo){
        deploySoloModule(findProjectRoot(root),target,context);
            soloSession=QStringLiteral("solo-")+QDateTime::currentDateTime().toString(QStringLiteral("HHmmss"));
            soloBuild=findProfile(profiles(root),target,context).value(QStringLiteral("gameVersion")).toString();
            if(soloBuild.isEmpty())
                throw BackendError(DarkerLab::tr("无法识别当前游戏版本，单机本地服务未启动","Could not identify the current game version; solo local service was not started"));
            soloRuntime=QDir(root).filePath(QStringLiteral("runtime/solo"));
            QDir().mkpath(soloRuntime);
            QFile::remove(QDir(soloRuntime).filePath(QStringLiteral("status.txt")));
            QFile::remove(QDir(soloRuntime).filePath(QStringLiteral("command.txt")));
            SoloService::Options soloOptions;
            soloOptions.hallRoot=root;
            soloOptions.dataRoot=root;
            soloOptions.runtimeDir=soloRuntime;
        soloOptions.session=soloSession;
        soloOptions.gameBuild=soloBuild;
        adaptProtocol=readSoloAdaptProtocol(root);
        soloHost=adaptProtocol.host;
        soloTcpPort=adaptProtocol.tcpPort;
        soloHttpPort=adaptProtocol.httpPort;
        soloUdpPort=adaptProtocol.udpPort;
        soloOptions.tcpPort=soloTcpPort;
        soloOptions.httpPort=soloHttpPort;
        soloOptions.mapsPath=QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss/Mods/SoloMode/Scripts/adapt/maps.json"));
        const int udpPort=qEnvironmentVariableIntValue("DARKERLAB_GAME_UDP_PORT");
        soloOptions.gameUdpPort=udpPort>0?udpPort:soloUdpPort;
            soloOptions.testHandoff=qEnvironmentVariable("DARKERLAB_TEST_HANDOFF")=="1";
            QString soloError;
            if(!startSoloService(soloOptions,&soloError))
                throw BackendError(DarkerLab::tr("单机本地服务启动失败：","Solo local service failed to start: ")+soloError);
            env.insert(QStringLiteral("DARKERLAB_ROOT"),root);
            env.insert(QStringLiteral("DARKERLAB_MOD_NAME"),QStringLiteral("SoloMode"));
            env.insert(QStringLiteral("DARKERLAB_SOLO_RUNTIME"),soloRuntime);
            env.insert(QStringLiteral("DARKERLAB_GAME_PATH"),target);
            env.insert(QStringLiteral("DARKERLAB_NETWORK_ISOLATION"),QStringLiteral("1"));
            env.insert(QStringLiteral("DARKERLAB_SESSION"),soloSession);
            env.insert(QStringLiteral("NO_PROXY"),QStringLiteral("127.0.0.1,localhost,::1"));
            env.insert(QStringLiteral("DARKERLAB_PORTABLE_EDITION"),QStringLiteral("1"));
            env.remove(QStringLiteral("DARKERLAB_162_DIRECT"));
            if(context.log)context.log(DarkerLab::tr("单机模式：统一模块已部署，C++ 本地登录/大厅服务已就绪（TCP %1 / HTTP %2），session=%3","Solo mode: unified module deployed and C++ local login/lobby service ready (TCP %1 / HTTP %2), session=%3").arg(soloTcpPort).arg(soloHttpPort).arg(soloSession));
        }
        env.remove(QStringLiteral("DARKERLAB_STARTUP_REQUEST"));
        if(context.stage)context.stage(QStringLiteral("game"));
        stage=DarkerLab::tr("启动游戏服务", "Starting the Tavern service");const auto service=runProcess(QDir(systemDirectory()).filePath(QStringLiteral("sc.exe")),{QStringLiteral("start"),QStringLiteral("TavernWorker_1_1")},root,context,15000);if(context.log)context.log(service.exitCode==0?DarkerLab::tr("TavernWorker_1_1服务已启动", "TavernWorker_1_1 service started"):DarkerLab::tr("Tavern服务启动返回：", "Tavern service start returned: ")+service.output.trimmed());const auto profile=findProfile(profiles(root),target,context);                    env.insert(QStringLiteral("DARKERLAB_GAME_BUILD"),solo?soloBuild:profile.value(QStringLiteral("gameVersion")).toString());env.insert(QStringLiteral("DARKERLAB_SOLO_PROTOCOL_VERSION"),QString::number(adaptProtocol.protocolVersion));env.insert(QStringLiteral("DARKERLAB_UE4SS_DELAY_MS"),QString::number(StartupPolicy::ue4ssDelayMilliseconds(attempt)));for(const auto& key:{QStringLiteral("HTTP_PROXY"),QStringLiteral("HTTPS_PROXY"),QStringLiteral("ALL_PROXY")})env.insert(key,QStringLiteral("http://127.0.0.1:1"));env.insert(QStringLiteral("NO_PROXY"),QStringLiteral("127.0.0.1,localhost,::1"));        QStringList tavernArgs{QStringLiteral("-steam=1"),QStringLiteral("-taverntype=steam"),QStringLiteral("-tavernapp=dad")};
        if(solo){
            const int requestedResX=qEnvironmentVariableIntValue("DARKERLAB_SOLO_RES_X");
            const int requestedResY=qEnvironmentVariableIntValue("DARKERLAB_SOLO_RES_Y");
            const int width=requestedResX>=640&&requestedResX<=3840?requestedResX:1280;
            const int height=requestedResY>=480&&requestedResY<=2160?requestedResY:720;
            tavernArgs<<QStringLiteral("-server=%1:%2").arg(soloHost).arg(soloHttpPort)<<QStringLiteral("-windowed")
                <<QStringLiteral("-ResX=%1").arg(width)<<QStringLiteral("-ResY=%1").arg(height);
        }
        stage=DarkerLab::tr("启动游戏服务与游戏", "Starting Tavern and the game");auto tavern=launchProcess(QDir(target).filePath(QStringLiteral("Tavern.exe")),tavernArgs,target,env,QDir(root).filePath(QStringLiteral("runtime/tavern.log")));if(context.log)context.log(DarkerLab::tr("阶段5/7：Tavern PID=%1，UE4SS延迟%2毫秒", "Stage 5/7: Tavern PID=%1, UE4SS delay %2 ms").arg(tavern).arg(StartupPolicy::ue4ssDelayMilliseconds(attempt)));stage=DarkerLab::tr("等待游戏启动", "Waiting for this copy's DungeonCrawler");QElapsedTimer gameWait;gameWait.start();while(gameWait.elapsed()<120000){budget();session.game=runningGame(target);if(session.game)break;if(!processAlive(tavern))throw BackendError(DarkerLab::tr("游戏服务已退出，游戏没有启动：\n", "Tavern exited and DungeonCrawler did not start:\n")+tail(QDir(root).filePath(QStringLiteral("runtime/tavern.log")),40));timeline->pump();context.sleep(250);}        if(!session.game)throw BackendError(DarkerLab::tr("游戏服务仍在运行，但120秒内没有发现游戏进程", "Tavern is still running, but this copy's DungeonCrawler.exe was not found within 120 seconds"));
        if(solo){
            const auto stopPid=[](quint32 pid){if(!pid)return;HANDLE h=OpenProcess(PROCESS_TERMINATE|SYNCHRONIZE,FALSE,pid);if(!h)return;TerminateProcess(h,0);WaitForSingleObject(h,10000);CloseHandle(h);};
            const auto statusFile=QDir(soloRuntime).filePath(QStringLiteral("status.txt"));
            const auto loginReady=[&](){QFile file(statusFile);if(!file.open(QIODevice::ReadOnly))return false;const auto text=file.readAll();return text.contains("phase=charselect")||text.contains("phase=lobby");};
            const auto waitLogin=[&](int seconds){QElapsedTimer timer;timer.start();while(timer.elapsed()<seconds*1000){budget();if(!processAlive(session.game))return false;if(loginReady())return true;context.sleep(1000);}return loginReady();};
            if(context.log)context.log(DarkerLab::tr("单机模式：游戏已启动 PID=%1，等待登录推进","Solo mode: game started PID=%1, waiting for login to advance").arg(session.game));
            for(int retry=1;retry<=2&&!waitLogin(80);++retry){
                if(context.log)context.log(DarkerLab::tr("单机模式：登录停在登录界面，重启游戏服务重试（第 %1 次）","Solo mode: login stalled, restarting the game service (retry %1)").arg(retry));
                stopPid(session.game);stopPid(tavern);context.sleep(1500);
                tavern=launchProcess(QDir(target).filePath(QStringLiteral("Tavern.exe")),tavernArgs,target,env,QDir(root).filePath(QStringLiteral("runtime/tavern.log")));
                QElapsedTimer relaunchWait;relaunchWait.start();session.game=0;
                while(relaunchWait.elapsed()<120000){budget();session.game=runningGame(target);if(session.game)break;if(!processAlive(tavern))break;context.sleep(300);}
                if(!session.game)break;
            }
            if(!session.game||!processAlive(session.game))throw BackendError(DarkerLab::tr("单机模式：游戏进程没有启动","Solo mode: the game process did not start"));
            if(!waitLogin(40))throw BackendError(DarkerLab::tr("单机模式：登录停在 Login_P，自动重启游戏服务后仍未推进","Solo mode: login stayed on Login_P and did not advance after restarting the game service"));
            if(context.log)context.log(DarkerLab::tr("单机模式：登录已推进到角色选择/大厅","Solo mode: login advanced to character select or lobby"));
            return session;
        }
        if(context.stage)context.stage(QStringLiteral("connect"));
        const auto proxyLog=QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss-delay.log"));QElapsedTimer proxyWait;proxyWait.start();while(QFileInfo(proxyLog).size()<=0){if(!processAlive(session.game))break;if(proxyWait.elapsed()>=20000)throw BackendError(DarkerLab::tr("游戏启动组件没有加载；请重新安装修复，并检查杀毒软件是否拦截", "The DWMAPI proxy did not load (ue4ss-delay.log is missing); check dwmapi_orig.dll in the game Win64 directory and antivirus blocking"));budget();context.sleep(200);}stage=DarkerLab::tr("等待训练面板", "Waiting for the training command bridge");if(context.log)context.log(DarkerLab::tr("阶段7/7：已发现游戏PID=%1，等待真实训练管道PING/PONG", "Stage 7/7: game PID=%1 found, waiting for real training pipe PING/PONG").arg(session.game));QElapsedTimer panel;panel.start();int seconds=StartupPolicy::InitialPanelWaitSeconds;auto stamp=progressStamp(target);qint64 nextLog=10000,nextStamp=2000;while(panel.elapsed()<seconds*1000){budget();if(!processAlive(session.game)){const auto ue4ssLog=QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss/UE4SS.log"));const auto delayLog=QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss-delay.log"));if(QFileInfo(ue4ssLog).size()<=0&&QFileInfo(delayLog).size()<=0)throw BackendError(DarkerLab::tr("游戏启动组件没有加载，训练面板无法启动。\n请使用最新启动器点击“安装修复”，并检查杀毒软件是否拦截 dwmapi.dll、dwmapi_orig.dll 或 ue4ss 文件。\n游戏进程：%1", "The game launch component did not load, so the training panel cannot start.\nUse the latest launcher, click Install/Repair, and check whether antivirus software blocked dwmapi.dll, dwmapi_orig.dll or ue4ss files.\nGame process: %1").arg(session.game));throw BackendError(DarkerLab::tr("游戏在训练面板启动前退出；PID=%1\n%2", "DungeonCrawler exited before the TrainingCamp panel started; PID=%1\n%2").arg(session.game).arg(tail(ue4ssLog,80)));}if(probeTrainingBridge(200,session.game)){if(context.log)context.log(DarkerLab::tr("游戏及真实训练命令桥已就绪 PID=%1", "Game and real training command bridge ready, PID=%1").arg(session.game));return session;}if(panel.elapsed()>=nextStamp){const auto current=progressStamp(target);if(current!=stamp){seconds=StartupPolicy::extendPanelWait(seconds,true);stamp=current;}nextStamp=panel.elapsed()+2000;const auto text=tail(QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss/UE4SS.log")),120);if(text.contains(QStringLiteral("Fatal Error"),Qt::CaseInsensitive)&&(text.contains(QStringLiteral("Post-initialization"),Qt::CaseInsensitive)||text.contains(QStringLiteral("InitGameState"),Qt::CaseInsensitive)))throw BackendError(DarkerLab::tr("游戏加载组件在训练面板初始化前发生严重错误：\n", "UE4SS hit a Fatal Error before the TrainingCamp panel initialized:\n")+text);}if(panel.elapsed()>=nextLog){if(context.log)context.log(DarkerLab::tr("训练管道尚未响应，已等%1/%2秒（启动总时限480秒）", "Training pipe not responding yet; waited %1/%2 seconds (480-second total startup limit)").arg(panel.elapsed()/1000).arg(seconds));nextLog=panel.elapsed()+10000;}timeline->pump();context.sleep(250);}throw BackendError(DarkerLab::tr("游戏没有响应训练面板；请查看运行日志或重新启动", "Training command bridge wait timed out: no PING/PONG response from this game PID"));
    }catch(const BackendError& e){OperationContext cleanup=context;cleanup.cancelled.reset();stopSoloService();try{cleanupOwned(root,target,cleanup);}catch(const BackendError& cleanupError){throw BackendError(e.text+DarkerLab::tr("\n清理失败：", "\nCleanup failed: ")+cleanupError.text);}QString message=DarkerLab::tr("启动失败阶段：%1\n%2", "Startup failed at stage: %1\n%2").arg(stage,e.text);try{const auto snapshot=diagnostic(root,target,message,formatChecks(checks),cleanup);if(context.log)context.log(DarkerLab::tr("启动失败诊断快照：", "Startup failure diagnostic snapshot: ")+snapshot);}catch(const BackendError& diagnosticError){if(context.log)context.log(DarkerLab::tr("修复日志写入失败：", "Failed to write the repair log: ")+diagnosticError.text);}context.checkpoint();if(attempt<StartupPolicy::MaximumStartupAttempts&&false&&total.elapsed()<StartupPolicy::MaximumTotalStartupSeconds*1000-2500){if(context.log)context.log(DarkerLab::tr("第%1次启动失败，恢复本副本运行文件后重试", "Startup attempt %1 failed; restoring this copy's runtime files and retrying").arg(attempt));PayloadStore::installRuntime(root,target,package.directory,package.manifest,context);context.sleep(2500);continue;}throw BackendError(message);}}throw BackendError(DarkerLab::tr("启动未返回有效游戏会话", "Startup did not return a valid game session"));
}
}

QString findProjectRoot(const QString& workspace){
    QStringList candidates{qEnvironmentVariable("DARKERLAB_WORKSPACE"),workspace,qEnvironmentVariable("DARKERLAB_PACKAGE_ROOT"),QCoreApplication::applicationDirPath()};
    for(auto candidate:candidates){
        if(candidate.isEmpty())continue;
        QDir dir(candidate);
        for(int depth=0;depth<6;depth++){
            if(QFileInfo::exists(dir.filePath(QStringLiteral("src/build/build.ps1")))||
               (QFileInfo::exists(dir.filePath(QStringLiteral("src/mod/lua/solo/main.lua")))&&QFileInfo::exists(dir.filePath(QStringLiteral("src/mod/adapt/game.json")))))
                return dir.absolutePath();
            if(!dir.cdUp())break;
        }
    }
    return workspace;
}
QJsonArray readWorkspaceModules(const QString& workspace){
    QJsonArray out;
    const auto projectRoot=findProjectRoot(workspace);
    auto actualRoot=[&](const QString& relative)->QString{
        for(const auto& base:{projectRoot,workspace}){
            if(!base.isEmpty()&&QFileInfo::exists(QDir(base).filePath(relative+QStringLiteral("/main.lua"))))return QDir(base).filePath(relative);
        }
        return QString();
    };
    const auto trainingRoot=actualRoot(QStringLiteral("src/mod/lua/training"));
    if(!trainingRoot.isEmpty())
        out.append(QJsonObject{{QStringLiteral("id"),QStringLiteral("training")},{QStringLiteral("name"),QStringLiteral("训练营")},{QStringLiteral("root"),QDir(projectRoot).relativeFilePath(trainingRoot)},{QStringLiteral("optional"),false},{QStringLiteral("available"),true}});
    const auto soloRoot=actualRoot(QStringLiteral("src/mod/lua/solo"));
    if(!soloRoot.isEmpty())
        out.append(QJsonObject{{QStringLiteral("id"),QStringLiteral("solo")},{QStringLiteral("name"),QStringLiteral("单机模式")},{QStringLiteral("root"),QDir(projectRoot).relativeFilePath(soloRoot)},{QStringLiteral("optional"),true},{QStringLiteral("available"),true}});
    QHash<QString,QJsonArray> registryItems,registrySystems;
    {
        QJsonObject registry;
        bool missing=false;
        QString registryError;
        if(readJsonObjectLimited(registrySnapshotPath(workspace),ModDataMaxSnapshotBytes,&registry,&missing,&registryError)&&!missing&&registry.value(QStringLiteral("schema")).toInt(1)==1){
            const auto items=registry.value(QStringLiteral("items")).toObject();
            for(auto it=items.begin();it!=items.end();++it){
                auto item=it.value().toObject();
                if(item.value(QStringLiteral("id")).toString().isEmpty())item.insert(QStringLiteral("id"),it.key());
                auto mod=item.value(QStringLiteral("mod")).toString();
                if(mod.isEmpty())mod=item.value(QStringLiteral("modId")).toString();
                if(mod.isEmpty())continue;
                auto rows=registryItems.value(mod);
                rows.append(item);
                registryItems.insert(mod,rows);
            }
            const auto systems=registry.value(QStringLiteral("systems")).toObject();
            for(auto it=systems.begin();it!=systems.end();++it){
                auto system=it.value().toObject();
                if(system.value(QStringLiteral("name")).toString().isEmpty())system.insert(QStringLiteral("name"),it.key());
                auto mod=system.value(QStringLiteral("mod")).toString();
                if(mod.isEmpty())mod=system.value(QStringLiteral("modId")).toString();
                if(mod.isEmpty())continue;
                auto rows=registrySystems.value(mod);
                rows.append(system);
                registrySystems.insert(mod,rows);
            }
        }
    }
    const auto disabledMods=readDisabledModIds(workspace);
    const QDir modsDir(modsRootFor(workspace));
    QSet<QString> seenMods;
    QSet<QString> stagedIds;
    if(modsDir.exists()){
        for(const auto& entry:modsDir.entryInfoList(QDir::Dirs|QDir::NoDotAndDotDot,QDir::Name)){
            const auto manifestPath=QDir(entry.absoluteFilePath()).filePath(QStringLiteral("manifest.json"));
            if(!QFileInfo::exists(manifestPath))continue;
            const auto fallbackId=entry.fileName();
            if(seenMods.contains(fallbackId))continue;
            seenMods.insert(fallbackId);
            QJsonObject manifest;
            bool parsed=false;
            try{
                QJsonParseError parseError{};
                const auto doc=QJsonDocument::fromJson(BackendSupport::readBytes(manifestPath),&parseError);
                parsed=parseError.error==QJsonParseError::NoError&&doc.isObject();
                if(parsed)manifest=doc.object();
            }catch(const BackendError&){}
            const auto id=manifest.value(QStringLiteral("id")).toString(fallbackId);
            const auto manifestEnabled=manifest.value(QStringLiteral("enabled")).toBool(true);
            const auto runtimeDisabled=disabledMods.contains(id)||disabledMods.contains(fallbackId);
            const auto enabled=manifestEnabled&&!runtimeDisabled;
            const auto entryRelative=manifest.value(QStringLiteral("entry")).toString(QStringLiteral("main.lua"));
            QString normalizedEntry;
            const bool entryOk=safeModRelative(entryRelative,&normalizedEntry)&&QFileInfo(QDir(entry.absoluteFilePath()).filePath(normalizedEntry)).isFile();
            const bool apiOk=manifest.value(QStringLiteral("schema")).toInt(1)==1&&manifest.value(QStringLiteral("apiVersion")).toInt(1)==1;
            bool available=enabled&&parsed&&apiOk&&entryOk;
            QString status;
            if(!parsed)status=QStringLiteral("manifest.json 无效");
            else if(!apiOk)status=QStringLiteral("接口版本不兼容");
            else if(!entryOk)status=QStringLiteral("缺少入口脚本");
            else if(!enabled)status=QStringLiteral("已停用");
            else status=QStringLiteral("已安装");
            const auto name=manifest.value(QStringLiteral("name")).toString(entry.fileName());
            const auto version=manifest.value(QStringLiteral("version")).toString();
            QJsonObject assetsInfo;
            QString assetsRelative=QStringLiteral("assets");
            bool assetsPathOk=true;
            if(manifest.contains(QStringLiteral("assets"))){
                if(manifest.value(QStringLiteral("assets")).isString())assetsRelative=manifest.value(QStringLiteral("assets")).toString();
                else assetsPathOk=false;
            }
            QString normalizedAssets;
            const bool assetsSafe=!manifest.contains(QStringLiteral("assets"))||assetsPathOk;
            if(!assetsSafe||!safeModRelative(assetsRelative,&normalizedAssets)){
                assetsInfo=QJsonObject{{QStringLiteral("source"),QString()},{QStringLiteral("staged"),QString()},{QStringLiteral("files"),0},{QStringLiteral("bytes"),0},{QStringLiteral("ok"),false},{QStringLiteral("error"),QStringLiteral("invalid assets path")}};
            }else if(!safeModId(id)){
                assetsInfo=QJsonObject{{QStringLiteral("source"),QDir::cleanPath(QDir(entry.absoluteFilePath()).filePath(normalizedAssets))},{QStringLiteral("staged"),QString()},{QStringLiteral("files"),0},{QStringLiteral("bytes"),0},{QStringLiteral("ok"),false},{QStringLiteral("error"),QStringLiteral("invalid mod id")}};
            }else{
                if(available)stagedIds.insert(id);
                assetsInfo=stageModAssets(workspace,id,entry.absoluteFilePath(),normalizedAssets,available).toJson();
            }
            QJsonObject moduleEntry{
                {QStringLiteral("id"),QStringLiteral("external:")+id},
                {QStringLiteral("modId"),id},
                {QStringLiteral("kind"),QStringLiteral("external")},
                {QStringLiteral("name"),name},
                {QStringLiteral("moduleVersion"),version},
                {QStringLiteral("status"),status},
                {QStringLiteral("manifestEnabled"),manifestEnabled},
                {QStringLiteral("runtimeDisabled"),runtimeDisabled},
                {QStringLiteral("enabled"),enabled},
                {QStringLiteral("available"),available},
                {QStringLiteral("optional"),true},
                {QStringLiteral("root"),entry.absoluteFilePath()},
                {QStringLiteral("assets"),assetsInfo},
                {QStringLiteral("items"),registryItems.value(id)},
                {QStringLiteral("systems"),registrySystems.value(id)}};
            const auto iconData=modIconDataUri(entry.absoluteFilePath(),normalizedAssets);
            if(!iconData.isEmpty())moduleEntry.insert(QStringLiteral("iconDataUri"),iconData);
            if(manifest.value(QStringLiteral("description")).isString())moduleEntry.insert(QStringLiteral("description"),manifest.value(QStringLiteral("description")));
            if(manifest.value(QStringLiteral("author")).isString())moduleEntry.insert(QStringLiteral("author"),manifest.value(QStringLiteral("author")));
            out.append(moduleEntry);
        }
    }
    const QDir stagedRoot(modAssetsRoot(workspace));
    if(stagedRoot.exists()){
        for(const auto& entry:stagedRoot.entryInfoList(QDir::Dirs|QDir::NoDotAndDotDot|QDir::NoSymLinks,QDir::Name)){
            if(!stagedIds.contains(entry.fileName()))QDir(entry.absoluteFilePath()).removeRecursively();
        }
    }
    return out;
}

class LauncherBackend::Impl {
public:
    struct Result {QString status,error,errorTitle,packageDirectory,embeddedVersion;QJsonObject config,manifest;QVariantList checks;std::optional<UpdateInfo> update;std::optional<PayloadFeedInfo> feed;quint32 game=0,server=0;bool updateRunning=false,running=false,exitForUpdate=false;};
    LauncherBackend* q;QString workspace,currentVersion,previousSource,packageDirectory,embeddedVersion;QJsonObject settings,manifest;QVariantList checks;bool busy=false,running=false;quint32 gamePid=0,serverPid=0;QDateTime lastCrashDump;std::optional<UpdateInfo> update;std::optional<PayloadFeedInfo> feed;QFutureWatcher<Result>* watcher;std::shared_ptr<SessionTimeline> timeline;std::shared_ptr<SessionTimeline> unified;QFileSystemWatcher* modWatcher=nullptr;QFileSystemWatcher* crashWatcher=nullptr;std::thread gameWatchThread;HANDLE gameWatchStop=nullptr;quint64 gameWatchGeneration=0;std::shared_ptr<std::atomic_bool> cancellation;bool initialized=false,stopRequested=false;
    bool sourceSiblingTarget=false;QJsonArray modules;QString modulesStampValue;
    explicit Impl(LauncherBackend* owner,const QString& root,bool sibling):q(owner),workspace(resolveWorkspace(root)),currentVersion(Updater::currentVersion(workspace)),watcher(new QFutureWatcher<Result>(owner)),sourceSiblingTarget(sibling){
        // The host needs a snapshot before connecting signals. initialize() retries and reports any read failure.
        try{settings=ConfigStoreSqlite::load(workspace,currentVersion);}catch(const BackendError&){settings=ConfigStore::defaults();}
        settings=ConfigStoreSqlite::normalizeVersion(settings,currentVersion);
        settings=resolveTarget(workspace,settings,sibling);
        modulesStampValue=modulesSourceStamp(workspace);
        modules=readWorkspaceModules(workspace);
        bool soloAvailable=false;
        for(const auto& value:modules){const auto module=value.toObject();if(module.value(QStringLiteral("id")).toString()==QStringLiteral("solo")&&module.value(QStringLiteral("available")).toBool())soloAvailable=true;}
        if(!soloAvailable)settings.remove(QStringLiteral("soloMode"));
        QObject::connect(watcher,&QFutureWatcher<Result>::finished,q,[this]{finish();});
        unified=std::make_shared<SessionTimeline>(workspace,targetOf(settings),QDir(workspace).filePath(QStringLiteral("runtime/DarkerLab.txt")),true);
        crashWatcher=new QFileSystemWatcher(q);
        const auto crashChanged=[this]{if(!running||busy)return;const auto dump=latestCrashDump();if(dump.exists()&&(!lastCrashDump.isValid()||dump.lastModified()>lastCrashDump)){lastCrashDump=dump.lastModified();log(DarkerLab::tr("检测到游戏崩溃转储：","Detected a game crash dump: ")+dump.fileName());stop(true);}};
        QObject::connect(crashWatcher,&QFileSystemWatcher::fileChanged,q,[crashChanged](const QString&){crashChanged();});
        QObject::connect(crashWatcher,&QFileSystemWatcher::directoryChanged,q,[crashChanged](const QString&){crashChanged();});
    }
    ~Impl(){QObject::disconnect(watcher,nullptr,q,nullptr);if(gameWatchStop)SetEvent(gameWatchStop);if(gameWatchThread.joinable())gameWatchThread.join();if(gameWatchStop)CloseHandle(gameWatchStop);if(cancellation)cancellation->store(true);watcher->future().waitForFinished();}
    std::shared_ptr<quint64> modDataRevision=std::make_shared<quint64>(0);
    bool refreshModules(bool force=false){
        const auto stamp=modulesSourceStamp(workspace);
        if(!force&&stamp==modulesStampValue)return false;
        modulesStampValue=stamp;
        const auto next=readWorkspaceModules(workspace);
        if(next==modules)return false;
        modules=next;
        return true;
    }
    void syncModWatcher(){
        if(!modWatcher)return;
        const auto watch=[&](const QString& path,bool directory=false){
            if(path.isEmpty())return;
            const QFileInfo info(path);
            const auto list=directory?modWatcher->directories():modWatcher->files();
            if((directory?info.isDir():info.exists())&&!list.contains(path))modWatcher->addPath(path);
        };
        watch(modDataChangesPath(workspace));
        watch(modsDisabledPath(workspace));
        watch(registrySnapshotPath(workspace));
        const auto projectRoot=findProjectRoot(workspace);
        watch(QDir(projectRoot).filePath(QStringLiteral("src/mod/lua/training/main.lua")));
        watch(QDir(projectRoot).filePath(QStringLiteral("src/mod/lua/solo/main.lua")));
        const QDir modsDir(modsRootFor(workspace));
        watch(modsDir.absolutePath(),true);
        if(modsDir.exists())for(const auto& entry:modsDir.entryInfoList(QDir::Dirs|QDir::NoDotAndDotDot,QDir::Name))watch(entry.absoluteFilePath(),true);
    }
    void handleModWatch(){
        QString note;
        pollModDataChanges(workspace,modDataRevision.get(),&note);
        if(!note.isEmpty())log(note);
        if(refreshModules(false))emit q->configChanged(settings);
        syncModWatcher();
    }
    void installModDataHooks(){
        QObject::connect(q,&LauncherBackend::busyChanged,q,[this](bool active){
            if(!active)return;
            QString note;
            if(!prepareModDataSync(workspace,modDataRevision.get(),&note)&&note.isEmpty())
                note=QStringLiteral("[MODS] mod_data 快照准备失败");
            if(!note.isEmpty())log(note);
        });
        modWatcher=new QFileSystemWatcher(q);
        QObject::connect(modWatcher,&QFileSystemWatcher::fileChanged,q,[this](const QString&){handleModWatch();});
        QObject::connect(modWatcher,&QFileSystemWatcher::directoryChanged,q,[this](const QString&){handleModWatch();});
        QObject::connect(q,&LauncherBackend::operationFinished,q,[this](bool,const QString&){
            if(running)return;
            handleModWatch();
        });
        syncModWatcher();
    }
    void watchCrashDir(){
        if(!crashWatcher)return;
        const QDir dir(QDir(targetOf(settings)).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss")));
        if(dir.exists()&&!crashWatcher->directories().contains(dir.absolutePath()))crashWatcher->addPath(dir.absolutePath());
    }
    void startGameWatch(quint32 pid){
        if(gameWatchThread.joinable()){if(gameWatchStop)SetEvent(gameWatchStop);gameWatchThread.join();if(gameWatchStop)ResetEvent(gameWatchStop);}
        if(!pid)return;
        HANDLE process=OpenProcess(SYNCHRONIZE,FALSE,pid);if(!process)return;
        if(!gameWatchStop)gameWatchStop=CreateEventW(nullptr,TRUE,FALSE,nullptr);
        const auto generation=++gameWatchGeneration;
        gameWatchThread=std::thread([this,process,generation]{
            HANDLE handles[2]={process,gameWatchStop};
            const DWORD result=WaitForMultipleObjects(gameWatchStop?2:1,handles,FALSE,INFINITE);
            CloseHandle(process);
            if(result!=WAIT_OBJECT_0)return;
            QMetaObject::invokeMethod(q,[this,generation]{
                if(generation!=gameWatchGeneration||!running||busy)return;
                const auto dump=latestCrashDump();
                if(dump.exists()&&(!lastCrashDump.isValid()||dump.lastModified()>lastCrashDump)){lastCrashDump=dump.lastModified();log(DarkerLab::tr("检测到游戏崩溃转储：","Detected a game crash dump: ")+dump.fileName());}
                stop(true);
            },Qt::QueuedConnection);
        });
    }
    QFileInfo latestCrashDump() const {
        const auto dir=QDir(targetOf(settings)).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss"));
        const auto dumps=QDir(dir).entryInfoList({QStringLiteral("crash_*.dmp")},QDir::Files,QDir::Time);
        return dumps.isEmpty()?QFileInfo():dumps.first();
    }
    void log(const QString& message){const auto text=redact(message);emit q->logLine(text);QFile file(QDir(workspace).filePath(QStringLiteral("runtime/launcher.log")));if(QDir().mkpath(QFileInfo(file.fileName()).absolutePath())&&file.open(QIODevice::WriteOnly|QIODevice::Append))file.write(QStringLiteral("[%1] %2\n").arg(QDateTime::currentDateTime().toString(Qt::ISODateWithMs),text).toUtf8());}
    OperationContext context(){OperationContext c;c.cancelled=cancellation;auto* owner=q;c.log=[this,owner](const QString& line){QMetaObject::invokeMethod(owner,[this,owner,line]{if(owner->impl_==this)log(line);},Qt::QueuedConnection);};c.progress=[this,owner](qint64 current,qint64 total){QMetaObject::invokeMethod(owner,[this,owner,current,total]{if(owner->impl_==this)emit owner->progressChanged(current,total);},Qt::QueuedConnection);};c.stage=[this,owner](const QString& stage){QMetaObject::invokeMethod(owner,[this,owner,stage]{if(owner->impl_==this)emit owner->operationStageChanged(stage);},Qt::QueuedConnection);};return c;}
    void begin(const QString& status,std::function<Result(const OperationContext&)> work){if(busy){log(DarkerLab::tr("已有后台操作进行中，请等待完成或取消", "A background operation is already running; wait for it to finish or cancel it"));return;}busy=true;cancellation=std::make_shared<std::atomic_bool>(false);emit q->busyChanged(true);emit q->statusChanged(status);emit q->progressChanged(0,0);const auto c=context();watcher->setFuture(QtConcurrent::run([work=std::move(work),c]{try{return work(c);}catch(const BackendError& e){Result r;r.error=e.text;return r;}catch(const std::exception& e){Result r;r.error=QString::fromUtf8(e.what());return r;}catch(...){Result r;r.error=DarkerLab::tr("后台操作发生未知原生异常", "Unknown native exception in background operation");return r;}}));}
    void finish(){
        const auto result=watcher->result();
        if(!result.error.isEmpty()&&packageDirectory.isEmpty())initialized=false;
        if(!result.config.isEmpty()){settings=result.config;emit q->configChanged(settings);}
        if(!result.packageDirectory.isEmpty())packageDirectory=result.packageDirectory;
        if(!result.manifest.isEmpty())manifest=result.manifest;
        if(!result.embeddedVersion.isEmpty())embeddedVersion=result.embeddedVersion;
        if(!result.checks.isEmpty()){checks=result.checks;emit q->checksChanged(checks);log(DarkerLab::tr("启动前检查：\n", "Preflight checks:\n")+formatChecks(result.checks));}
        if(result.update){update=result.update;if(update->hasUpdate)emit q->updateAvailable(update->version,update->notes);}
        if(result.feed){feed=result.feed;if(feed->hasUpdate)emit q->updateAvailable(feed->version,DarkerLab::tr("启动器运行文件有更新；安装或修复时才会应用", "A launcher runtime update is available; it is applied only during install or repair"));}
        if(result.updateRunning){gamePid=result.game;serverPid=result.server;if(running!=result.running){running=result.running;if(running)lastCrashDump=latestCrashDump().lastModified();emit q->runningChanged(running);}if(running){watchCrashDir();startGameWatch(gamePid);}else ++gameWatchGeneration;}
        busy=false;emit q->busyChanged(false);emit q->progressChanged(0,0);
        if(!result.error.isEmpty()){
            log(result.error);emit q->statusChanged(result.error==DarkerLab::tr("操作已取消", "Operation cancelled")?DarkerLab::tr("已取消", "Cancelled"):DarkerLab::tr("操作失败", "Operation failed"));
            emit q->errorOccurred(result.errorTitle.isEmpty()?DarkerLab::tr("操作失败", "Operation failed"):result.errorTitle,redact(result.error));
        }else{emit q->statusChanged(result.status.isEmpty()?DarkerLab::tr("就绪", "Ready"):result.status);if(!result.status.isEmpty())log(result.status);}
        emit q->operationFinished(result.error.isEmpty(),result.error.isEmpty()?result.status:redact(result.error));
        if(result.exitForUpdate)QCoreApplication::quit();else if(stopRequested){stopRequested=false;QTimer::singleShot(0,q,[this]{stop();});}
    }
    Package package()const{return {packageDirectory,manifest,embeddedVersion};}
    void stop(bool unexpected=false){if(busy){stopRequested=true;if(cancellation)cancellation->store(true);log(DarkerLab::tr("正在取消当前操作；完成清理后会自动停止本副本", "Cancelling the current operation; this copy will stop after cleanup"));return;}const auto root=workspace,target=targetOf(settings);const auto currentChecks=checks;const auto currentTimeline=timeline;begin(unexpected?DarkerLab::tr("游戏异常退出，正在收集诊断…", "The game exited unexpectedly; collecting diagnostics…"):DarkerLab::tr("正在停止本副本…", "Stopping this copy…"),[root,target,currentChecks,currentTimeline,unexpected](const OperationContext& c){stopSoloService();if(currentTimeline)currentTimeline->pump();cleanupOwned(root,target,c);if(currentTimeline)currentTimeline->pump();Result r;r.updateRunning=true;r.running=false;if(unexpected){QString path;try{path=diagnostic(root,target,DarkerLab::tr("游戏进程异常退出；启动器未收到停止指令", "The game process exited unexpectedly without a stop request from the launcher"),formatChecks(currentChecks),c);}catch(const BackendError& e){r.errorTitle=DarkerLab::tr("游戏异常退出", "Game exited unexpectedly");r.error=DarkerLab::tr("游戏异常退出；诊断日志生成失败：", "The game exited unexpectedly; diagnostic log creation failed: ")+e.text;r.status=DarkerLab::tr("游戏异常退出；诊断日志生成失败", "Game exited unexpectedly; diagnostic log creation failed");return r;}r.errorTitle=DarkerLab::tr("游戏异常退出", "Game exited unexpectedly");if(c.log)c.log(DarkerLab::tr("异常退出诊断快照：", "Unexpected-exit diagnostic snapshot: ")+path);r.error=DarkerLab::tr("游戏进程没有收到停止指令就退出了。", "The game process exited without a stop request.");r.status=DarkerLab::tr("游戏异常退出", "Game exited unexpectedly");}else r.status=DarkerLab::tr("已停止游戏和 Tavern", "Game and local service stopped");return r;});}
};
LauncherBackend::LauncherBackend(const QString& workspace,QObject* parent,bool sibling):QObject(parent),impl_(new Impl(this,workspace,sibling)){impl_->installModDataHooks();}
LauncherBackend::~LauncherBackend(){auto* implementation=impl_;impl_=nullptr;delete implementation;}
QString LauncherBackend::unifiedLogPath()const{return QDir(impl_->workspace).filePath(QStringLiteral("runtime/DarkerLab.txt"));}
QJsonObject LauncherBackend::config()const{impl_->refreshModules(false);auto object=impl_->settings;object.insert(QStringLiteral("Modules"),impl_->modules);return object;}
QString LauncherBackend::version()const{return impl_->currentVersion;}
bool LauncherBackend::isBusy()const{return impl_->busy;}
bool LauncherBackend::isRunning()const{return impl_->running;}
void LauncherBackend::saveConfig(const QJsonObject& values){
    auto* d=impl_;
    if(d->busy){emit errorOccurred(DarkerLab::tr("设置未保存", "Settings not saved"),DarkerLab::tr("后台操作进行中，请完成后再修改路径或更新源", "A background operation is running; finish it before changing paths or the update source"));return;}
    try{
        auto merged=ConfigStoreSqlite::load(d->workspace,d->currentVersion);
        const auto old=d->settings.value("SourcePath").toString();
        if(merged.value("SourcePath").toString().isEmpty()&&merged.value("AutoDetectSteam").toBool())merged.insert("SourcePath",old);
        for(auto it=values.begin();it!=values.end();++it)merged.insert(it.key(),it.value());
        const auto source=merged.value("SourcePath").toString().trimmed();
        const bool rememberSource=values.contains("SourcePath")&&source.isEmpty()&&!old.isEmpty();
        if(!source.isEmpty())merged.insert("SourcePath",fullPath(source));
        merged=ConfigStoreSqlite::normalizeVersion(merged,d->currentVersion);
        merged=resolveTarget(d->workspace,merged,d->sourceSiblingTarget);
        ConfigStoreSqlite::save(d->workspace,merged);
        if(rememberSource)d->previousSource=old;
        d->settings=merged;emit configChanged(merged);
    }catch(const BackendError& e){emit errorOccurred(DarkerLab::tr("保存设置失败", "Failed to save settings"),e.text);}
}
void LauncherBackend::initialize(){
    auto* d=impl_;if(d->initialized||d->busy)return;d->initialized=true;
    const auto root=d->workspace;const auto sibling=d->sourceSiblingTarget;
    d->begin(DarkerLab::tr("正在准备运行文件和配置…", "Preparing runtime files and configuration…"),[root,sibling,version=d->currentVersion](const OperationContext& c){
        QElapsedTimer timer;timer.start();
        auto config=ConfigStoreSqlite::load(root,version);
        c.stage(QStringLiteral("check"));Impl::Result r;const auto package=initializePackage(root,c);r.packageDirectory=package.directory;r.manifest=package.manifest;r.embeddedVersion=package.embeddedVersion;
        config=resolveTarget(root,config,sibling);
        QHash<QString,QString> digests;auto preflight=c;preflight.readOnlyDigests=&digests;
        r.config=resolveTarget(root,detectSource(root,config,{},preflight),sibling);r.checks=runChecks(root,r.config,preflight);
        if(c.log)c.log(DarkerLab::tr("运行文件准备和启动前检查：%1 ms", "Runtime setup and open preflight: %1 ms").arg(timer.elapsed()));
        r.game=runningGame(targetOf(r.config));r.updateRunning=true;r.running=r.game!=0;r.status=DarkerLab::tr("初始化和启动前检查完成；未安装或启动游戏，未停止任何现有进程", "Initialization and preflight checks complete; no game was installed or launched and no existing process was stopped");return r;
    });
}
void LauncherBackend::check(){
    auto* d=impl_;const auto root=d->workspace,previous=d->previousSource;const auto sibling=d->sourceSiblingTarget;
    d->begin(DarkerLab::tr("正在做启动前检查…", "Running preflight checks…"),[root,previous,sibling,version=d->currentVersion](const OperationContext& c){
        c.stage(QStringLiteral("check"));Impl::Result r;QHash<QString,QString> digests;auto preflight=c;preflight.readOnlyDigests=&digests;
        const auto config=resolveTarget(root,ConfigStoreSqlite::load(root,version),sibling);
        r.config=resolveTarget(root,detectSource(root,config,previous,preflight),sibling);
        ConfigStoreSqlite::save(root,r.config);r.checks=runChecks(root,r.config,preflight);
        int failed=0;for(const auto& v:r.checks){const auto row=v.toMap();if(!row.value("ok").toBool()&&!row.value("neutral").toBool())++failed;}
        r.game=runningGame(targetOf(r.config));r.updateRunning=true;r.running=r.game!=0;r.status=failed?DarkerLab::tr("检查完成：%1项需要处理", "Checks complete: %1 item(s) need attention").arg(failed):DarkerLab::tr("启动前检查完成", "Preflight checks complete");return r;
    });
}
void LauncherBackend::install(bool rebuild){
    auto* d=impl_;const auto root=d->workspace;const auto config=d->settings;
    d->begin(rebuild?DarkerLab::tr("正在重建训练副本…", "Rebuilding the training copy…"):DarkerLab::tr("正在安装/修复训练副本…", "Installing/repairing the training copy…"),[root,config,rebuild,version=d->currentVersion](const OperationContext& c){
        if(rebuild)ConfigStoreSqlite::load(root,version);
        if(runningGame(targetOf(config)))throw BackendError(DarkerLab::tr("请先停止训练营，再安装修复。", "Stop the training camp before installing or repairing it."));
        const auto package=initializePackage(root,c);
        installAll(root,config,package,rebuild,c);Impl::Result r;
        r.packageDirectory=package.directory;r.manifest=package.manifest;r.embeddedVersion=package.embeddedVersion;
        QJsonObject effective=config;
        if(rebuild){
            effective=ConfigStoreSqlite::normalizeVersion(ConfigStore::defaults(),version);
            for(const auto& key:{QStringLiteral("SourcePath"),QStringLiteral("TargetPath"),QStringLiteral("LatestSourcePath"),QStringLiteral("LatestTargetPath"),QStringLiteral("TargetPathDefault"),QStringLiteral("AutoDetectSteam")})
                if(config.contains(key))effective.insert(key,config.value(key));
            ConfigStoreSqlite::save(root,effective);
        }
        r.config=effective;r.checks=runChecks(root,effective,c);r.updateRunning=true;r.running=false;r.status=DarkerLab::tr("安装/修复完成", "Install/repair complete");return r;
    });
}
void LauncherBackend::start(){auto* d=impl_;if(d->running){d->log(DarkerLab::tr("本副本已经运行", "This copy is already running"));return;}const auto root=d->workspace;const auto config=d->settings;const auto package=d->package();const auto checks=d->checks;const auto timeline=std::make_shared<SessionTimeline>(root,targetOf(config));d->timeline=timeline;d->begin(DarkerLab::tr("正在启动本副本…", "Starting this copy…"),[root,config,package,checks,timeline](const OperationContext& c){const auto session=startSession(root,config,package,checks,c,timeline.get());Impl::Result r;r.game=session.game;r.server=session.server;r.running=true;r.updateRunning=true;r.status=DarkerLab::tr("游戏和训练面板已就绪", "Game and training panel ready");return r;});}
void LauncherBackend::stop(){impl_->stop();}
void LauncherBackend::cancel(){if(impl_->cancellation&&impl_->busy){impl_->cancellation->store(true);impl_->log(DarkerLab::tr("正在取消操作并恢复文件…", "Cancelling the operation and restoring files…"));}}
}
