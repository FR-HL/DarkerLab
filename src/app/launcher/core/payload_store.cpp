#include "payload_store.h"
#include "updater.h"
#include "i18n.h"
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QFile>
#include <QHash>
#include <QFileInfo>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QMap>
#include <QSet>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QUuid>
#include <QtCore/private/qzipreader_p.h>
#include <algorithm>
#include <cmath>

namespace DarkerLab::PayloadStore {
using namespace BackendSupport;
namespace {
QString normalize(QString path){return QDir::fromNativeSeparators(path);}
const QString trainingBase=QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss/Mods/TrainingCamp/");
QString gameRelativePath(const QString& value){return normalize(value);}
QString stamp(){return QDateTime::currentDateTime().toString(QStringLiteral("yyyyMMdd-HHmmss-zzz"))+u'-'+QUuid::createUuid().toString(QUuid::Id128);}
bool validHash(const QString& hash){static const QRegularExpression re(QStringLiteral("^[0-9a-fA-F]{64}$"));return re.match(hash).hasMatch();}
QString canonicalRelative(const QString& value){
    const auto path=normalize(value);if(path.isEmpty()||QDir::isAbsolutePath(path)||path.contains(u':')||path.startsWith(u'/'))throw BackendError(DarkerLab::tr("payload路径不能是空值、绝对路径或设备路径：", "payload path must not be empty, absolute or a device path: ")+value);
    const auto parts=path.split(u'/');static const QRegularExpression reserved(QStringLiteral("^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\\.|$)"),QRegularExpression::CaseInsensitiveOption);
    for(const auto& part:parts){if(part.isEmpty()||part==QStringLiteral(".")||part==QStringLiteral("..")||part.endsWith(u' ')||part.endsWith(u'.')||reserved.match(part).hasMatch())throw BackendError(DarkerLab::tr("payload路径含不安全段：", "payload path contains an unsafe segment: ")+value);for(const auto c:part)if(c.unicode()<32||QStringLiteral("<>\"|?*").contains(c))throw BackendError(DarkerLab::tr("payload路径含非法字符：", "payload path contains invalid characters: ")+value);}return path;
}
void allowManagedRoot(const QString& path){const auto p=canonicalRelative(path);if(!p.startsWith(QStringLiteral("src/"),Qt::CaseInsensitive)&&!p.startsWith(QStringLiteral("runtime/offline/"),Qt::CaseInsensitive)&&p.compare(QStringLiteral("runtime/VC_redist.x64.exe"),Qt::CaseInsensitive)!=0)throw BackendError(DarkerLab::tr("安装文件位于不允许写入的位置，已拒绝：", "payload refuses to overwrite user data or non-runtime files: ")+p);}
struct Transaction {
    struct Entry {QString path,backup;bool existed=false;};
    QString directory;QList<Entry> entries;QSet<QString> recorded;bool committed=false;OperationContext context;
    Transaction(const QString& root,const QString& group,const OperationContext& c):directory(QDir(root).filePath(QStringLiteral("backup/")+group+u'-'+stamp())),context(c){}
    void journal(){QJsonArray files;for(const auto& entry:entries)files.append(QJsonObject{{QStringLiteral("path"),entry.path},{QStringLiteral("backup"),entry.backup},{QStringLiteral("existed"),entry.existed}});writeJson(QDir(directory).filePath(QStringLiteral("transaction.json")),{{QStringLiteral("files"),files}});}
    void capture(const QString& path){const auto key=fullPath(path).toLower();if(recorded.contains(key))return;rejectReparsePoints(path);Entry e{path,QDir(directory).filePath(QStringLiteral("files/%1").arg(entries.size())),QFileInfo::exists(path)};if(e.existed){if(!QFileInfo(path).isFile())throw BackendError(DarkerLab::tr("事务目标不是文件：", "Transaction target is not a file: ")+path);copyFile(path,e.backup,context);if(sha256(path,context)!=sha256(e.backup,context))throw BackendError(DarkerLab::tr("备份校验失败：", "Backup verification failed: ")+path);}entries.append(e);recorded.insert(key);journal();}
    void put(const QString& source,const QString& target){capture(target);copyFile(source,target,context);}
    void bytes(const QString& target,const QByteArray& data){capture(target);writeBytes(target,data);}
    void remove(const QString& target){if(!QFileInfo::exists(target))return;capture(target);if(!QFile::remove(target))throw BackendError(DarkerLab::tr("无法清理旧运行文件：", "Could not clean up the old runtime file: ")+target);}
    QString rollback(){QStringList failures;for(auto it=entries.crbegin();it!=entries.crend();++it){try{if(it->existed)copyFile(it->backup,it->path);else if(QFileInfo::exists(it->path)&&!QFile::remove(it->path))failures<<it->path;}catch(const BackendError& e){failures<<e.text;}}return failures.join(u'\n');}
    void commit(){writeBytes(QDir(directory).filePath(QStringLiteral("committed")),QDateTime::currentDateTimeUtc().toString(Qt::ISODate).toUtf8());committed=true;}
};
void rollbackAndThrow(Transaction& tx,const QString& reason){const auto failure=tx.rollback();throw BackendError(reason+(failure.isEmpty()?DarkerLab::tr("\n已还原原文件。", "\nOriginal files restored."):DarkerLab::tr("\n部分文件还原失败；备份保留在 %1\n%2", "\nFailed to restore some files; backups kept in %1\n%2").arg(tx.directory,failure)));}
QString inputFor(const QString& package,const QString& relative){const auto relativePath=gameRelativePath(relative);auto path=resolveUnder(package,relative);if(QFileInfo::exists(path))return path;path=resolveUnder(package,relativePath);if(QFileInfo::exists(path))return path;const QString prefix=QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss/Mods/TrainingCamp/scripts/");if(relativePath.startsWith(prefix,Qt::CaseInsensitive)){const auto name=relativePath.mid(prefix.size());for(const auto& folder:{QStringLiteral("core/"),QStringLiteral("training/")}){path=resolveUnder(package,QStringLiteral("src/mod/lua/")+folder+name);if(QFileInfo::exists(path))return path;}}if(relativePath.endsWith(QStringLiteral("/dwmapi.dll"),Qt::CaseInsensitive)){path=resolveUnder(package,QStringLiteral("src/build/output/native/dwmapi.dll"));if(QFileInfo::exists(path))return path;}for(const auto& entry:QDir(QDir(package).filePath(QStringLiteral("src/build/cache/package-inputs/game"))).entryList(QDir::Dirs|QDir::NoDotAndDotDot,QDir::Name)){if(!entry.endsWith(QStringLiteral("-NoAC"),Qt::CaseInsensitive))continue;path=resolveUnder(package,QStringLiteral("src/build/cache/package-inputs/game/")+entry+u'/'+relativePath);if(QFileInfo::exists(path))return path;}return resolveUnder(package,relativePath);}
QByteArray generated(const QString& root,QJsonObject profile,const QString& relative){const auto normalized=QString(relative).replace(QLatin1Char('\\'),QLatin1Char('/'));if(normalized.endsWith(QStringLiteral("/build_profile.lua"),Qt::CaseInsensitive)){const auto components=Config::readSoftware(root).value(QStringLiteral("components")).toObject();const auto gui=components.value(QStringLiteral("gui")).toObject().value(QStringLiteral("dll")).toString();const auto core=components.value(QStringLiteral("core")).toObject().value(QStringLiteral("dll")).toString();if(!QRegularExpression(QStringLiteral("^[A-Za-z0-9_.-]+$")).match(gui).hasMatch()||!QRegularExpression(QStringLiteral("^[A-Za-z0-9_.-]+$")).match(core).hasMatch())throw BackendError(DarkerLab::tr("profile缺少有效的gui/core组件名", "profile is missing a valid gui/core component name"));return QStringLiteral("-- GENERATED from src/build/config/software.json by build.ps1.\n-- Do not hand-edit this file.\nreturn {\n  gui = \"%1\",\n  core = \"%2\",\n}\n").arg(gui,core).toUtf8();}return generateProfileFile(profile,normalized);}
QJsonObject runtimeProfile(const QJsonArray& profiles,const QJsonObject& selected){const auto expected=finalHash(selected);QJsonObject final;for(const auto& value:profiles){const auto p=value.toObject();if(p.value(QStringLiteral("status")).toString()==QStringLiteral("supported")&&p.value(QStringLiteral("gameVersion")).toString()==selected.value(QStringLiteral("gameVersion")).toString()&&p.value(QStringLiteral("gameExeSha256")).toString().compare(expected,Qt::CaseInsensitive)==0){if(!final.isEmpty())throw BackendError(DarkerLab::tr("最终运行profile不唯一：", "Final runtime profile is not unique: ")+expected);final=p;}}if(final.isEmpty())throw BackendError(DarkerLab::tr("补丁输出没有已登记的最终运行profile：", "Patch output has no registered final runtime profile: ")+expected);return final;}
void applyPatch(const QString& root,const QString& target,const QString& gameExe,const QJsonObject& rule,Transaction& tx,const OperationContext& context){
    if(rule.isEmpty())return;const auto relative=gameExe;if(relative.isEmpty()||!relative.endsWith(QStringLiteral("/DungeonCrawler.exe"),Qt::CaseInsensitive))throw BackendError(DarkerLab::tr("补丁目标不是固定NoAC主程序", "Patch target is not the fixed NoAC main executable"));const auto path=resolveGame(target,relative);const auto beforeHash=rule.value(QStringLiteral("beforeSha256")).toString().toLower();const auto afterHash=rule.value(QStringLiteral("afterSha256")).toString().toLower();if(!validHash(beforeHash)||!validHash(afterHash)||beforeHash==afterHash)throw BackendError(DarkerLab::tr("补丁输入/输出哈希无效", "Patch input/output hashes are invalid"));const auto hash=sha256(path,context);if(hash==afterHash)return;if(hash!=beforeHash)throw BackendError(DarkerLab::tr("未知NoAC主程序哈希，拒绝补丁：", "Unknown NoAC main executable hash; patch refused: ")+hash);
    auto hex=[](QString s){s.remove(u' ');if(s.isEmpty()||s.size()%2||!QRegularExpression(QStringLiteral("^[0-9a-fA-F]+$")).match(s).hasMatch())throw BackendError(DarkerLab::tr("补丁字节无效", "Patch bytes are invalid"));return QByteArray::fromHex(s.toLatin1());};const auto before=hex(rule.value(QStringLiteral("beforeBytes")).toString());const auto after=hex(rule.value(QStringLiteral("afterBytes")).toString());if(before.size()!=after.size())throw BackendError(DarkerLab::tr("补丁字节长度不匹配", "Patch byte lengths do not match"));bool ok=false;const auto offset=rule.value(QStringLiteral("fileOffset")).toString().toLongLong(&ok,16);if(!ok||offset<0||offset>QFileInfo(path).size()-before.size())throw BackendError(DarkerLab::tr("补丁偏移越界", "Patch offset is out of bounds"));QFile source(path);if(!source.open(QIODevice::ReadOnly)||!source.seek(offset)||source.read(before.size())!=before)throw BackendError(DarkerLab::tr("补丁原始字节不匹配", "Patch original bytes do not match"));source.close();
    tx.capture(path);const auto staged=QDir(tx.directory).filePath(QStringLiteral("patch-%1.exe").arg(afterHash));copyFile(path,staged,context);QFile output(staged);if(!output.open(QIODevice::ReadWrite)||!output.seek(offset)||output.write(after)!=after.size()||!output.flush())throw BackendError(DarkerLab::tr("补丁暂存写入失败", "Failed to write the patch staging file"));output.close();if(sha256(staged,context)!=afterHash||sha256(path,context)!=beforeHash)throw BackendError(DarkerLab::tr("补丁输出哈希失败或目标被并发修改；原文件未覆盖", "Patch output hash failed or the target was modified concurrently; the original file was not overwritten"));copyFile(staged,path,context);if(sha256(path,context)!=afterHash)throw BackendError(DarkerLab::tr("补丁写入后哈希验证失败", "Hash verification failed after writing the patch"));Q_UNUSED(root);
}
QStringList obsoleteTrainingFiles(const QString& target,const QSet<QString>& expected,const OperationContext& context){
    QStringList obsolete;
    for(const auto& sub:{QStringLiteral("scripts/"),QStringLiteral("dlls/")}){
        const auto directory=resolveGame(target,(trainingBase+sub).chopped(1));
        QDirIterator it(directory,QDir::Files|QDir::Hidden|QDir::System,QDirIterator::Subdirectories);
        while(it.hasNext()){
            context.checkpoint();
            const auto path=it.next();
            const auto relative=trainingBase+sub+QDir(directory).relativeFilePath(path);
            if(!expected.contains(relative.toLower()))obsolete<<relative;
        }
    }
    return obsolete;
}
void pruneRuntime(const QString& target,const QJsonObject& manifest,Transaction& tx,const OperationContext& context){
    QSet<QString> expected;
    for(const auto& file:manifest.value(QStringLiteral("files")).toArray())expected.insert(gameRelativePath(file.toObject().value(QStringLiteral("path")).toString()).toLower());
    for(const auto& relative:obsoleteTrainingFiles(target,expected,context)){
        tx.remove(resolveGame(target,relative));
        if(context.log)context.log(DarkerLab::tr("已备份并清理旧训练文件：", "Backed up and cleaned up old training file: ")+relative);
    }
}
}
QString resolveUnder(const QString& root,const QString& relative){const auto normalized=canonicalRelative(relative);const auto full=fullPath(QDir(root).filePath(normalized));if(!isUnder(full,root))throw BackendError(DarkerLab::tr("payload路径越过根目录：", "payload path escapes the root directory: ")+relative);rejectReparsePoints(full);return full;}
QString resolveGame(const QString& target,const QString& relative){const auto path=gameRelativePath(relative);if(!isGamePath(path))throw BackendError(DarkerLab::tr("游戏文件路径不属于游戏目录：", "Game file path is not a game-relative path: ")+relative);return resolveUnder(target,path);}
bool isGamePath(const QString& relative){const auto path=gameRelativePath(relative);return path.compare(QStringLiteral("steam_appid.txt"),Qt::CaseInsensitive)==0||path.startsWith(QStringLiteral("DungeonCrawler/"),Qt::CaseInsensitive)||path.startsWith(QStringLiteral("Engine/"),Qt::CaseInsensitive)||path.compare(QStringLiteral("Tavern.exe"),Qt::CaseInsensitive)==0;}
QHash<QString,QString> profileHashes(const QJsonObject& profile){QHash<QString,QString> result;for(const auto& value:profile.value(QStringLiteral("integrityFiles")).toArray()){const auto file=value.toObject();const auto path=gameRelativePath(file.value(QStringLiteral("path")).toString()).toLower();const auto hash=file.value(QStringLiteral("sha256")).toString().toLower();if(!path.isEmpty()&&validHash(hash))result.insert(path,hash);}return result;}
void validateManifest(const QJsonObject& manifest){const auto values=manifest.value(QStringLiteral("files"));if(!values.isArray()||values.toArray().isEmpty())throw BackendError(DarkerLab::tr("payload清单缺少有效files数组", "payload manifest is missing a valid files array"));QSet<QString> paths;for(const auto& value:values.toArray()){if(!value.isObject())throw BackendError(DarkerLab::tr("payload文件项无效", "payload file entry is invalid"));const auto f=value.toObject();const auto path=canonicalRelative(f.value(QStringLiteral("path")).toString());const auto key=path.toLower();if(paths.contains(key))throw BackendError(DarkerLab::tr("payload清单有重复路径：", "payload manifest has a duplicate path: ")+path);paths.insert(key);if(!isGamePath(path))allowManagedRoot(path);const auto bytes=f.value(QStringLiteral("bytes"));const double size=bytes.toDouble(-1);if(!bytes.isDouble()||size<0||std::floor(size)!=size||size>9007199254740991.0||!validHash(f.value(QStringLiteral("sha256")).toString()))throw BackendError(DarkerLab::tr("payload文件元数据无效：", "payload file metadata is invalid: ")+path);qint64 position=0;const auto chunks=f.value(QStringLiteral("chunks")).toArray();for(const auto& c:chunks){const auto chunk=c.toObject();const auto offset=chunk.value(QStringLiteral("offset")).toDouble(-1),length=chunk.value(QStringLiteral("bytes")).toDouble(-1);if(offset!=double(position)||length<=0||length>64*1024*1024||std::floor(length)!=length||!validHash(chunk.value(QStringLiteral("sha256")).toString()))throw BackendError(DarkerLab::tr("payload文件块不连续或无效：", "payload file chunks are discontinuous or invalid: ")+path);position+=qint64(length);if(position>qint64(size))throw BackendError(DarkerLab::tr("payload文件块越界：", "payload file chunk is out of bounds: ")+path);}if(!chunks.isEmpty()&&position!=qint64(size))throw BackendError(DarkerLab::tr("payload文件块总大小不匹配：", "payload file chunk total size does not match: ")+path);}for(const auto& value:manifest.value(QStringLiteral("deleted")).toArray()){const auto path=canonicalRelative(value.toString());if(!isGamePath(path))allowManagedRoot(path);if(paths.contains(path.toLower()))throw BackendError(DarkerLab::tr("payload同一路径同时添加和删除：", "payload path is both added and deleted: ")+path);}}
void extractZipSafe(const QString& archive,const QString& destination,const OperationContext& context){if(QFileInfo::exists(destination))throw BackendError(DarkerLab::tr("ZIP解包目录必须不存在：", "ZIP extraction directory must not exist: ")+destination);rejectReparsePoints(destination);QZipReader reader(archive);if(!reader.isReadable())throw BackendError(DarkerLab::tr("ZIP文件不可读取：", "ZIP file is not readable: ")+archive);const auto entries=reader.fileInfoList();if(reader.status()!=QZipReader::NoError||entries.isEmpty())throw BackendError(DarkerLab::tr("ZIP目录损坏或为空", "ZIP directory is corrupted or empty"));QSet<QString> seen,files;qint64 total=0;for(const auto& entry:entries){context.checkpoint();auto name=normalize(entry.filePath);if(entry.isDir&&name.endsWith(u'/'))name.chop(1);const auto safe=canonicalRelative(name);if(entry.isSymLink||(!entry.isDir&&!entry.isFile)||entry.size<0||entry.size>1024ll*1024*1024||seen.contains(safe.toLower()))throw BackendError(DarkerLab::tr("ZIP含链接、重复路径或过大文件：", "ZIP contains links, duplicate paths or oversized files: ")+name);seen.insert(safe.toLower());if(entry.isFile)files.insert(safe.toLower());total+=entry.size;if(total>8ll*1024*1024*1024)throw BackendError(DarkerLab::tr("ZIP展开总大小超过限制", "ZIP expanded size exceeds the limit"));resolveUnder(destination,safe);}for(const auto& path:seen){auto parent=QFileInfo(path).path();while(parent!=QStringLiteral(".")){if(files.contains(parent))throw BackendError(DarkerLab::tr("ZIP文件与目录路径冲突：", "ZIP file and directory paths conflict: ")+path);parent=QFileInfo(parent).path();}}if(!QDir().mkpath(destination))throw BackendError(DarkerLab::tr("无法创建ZIP解包目录", "Could not create the ZIP extraction directory"));try{qint64 done=0;for(const auto& entry:entries){context.checkpoint();auto name=normalize(entry.filePath);if(entry.isDir&&name.endsWith(u'/'))name.chop(1);const auto target=resolveUnder(destination,name);if(entry.isDir){if(!QDir().mkpath(target))throw BackendError(DarkerLab::tr("无法创建ZIP子目录", "Could not create the ZIP subdirectory"));continue;}const auto data=reader.fileData(entry.filePath);if(reader.status()!=QZipReader::NoError||data.size()!=entry.size)throw BackendError(DarkerLab::tr("ZIP数据损坏：", "ZIP data is corrupted: ")+name);writeBytes(target,data);done+=data.size();if(context.progress)context.progress(done,total);}}catch(...){if(!QDir(destination).removeRecursively()&&context.log)context.log(DarkerLab::tr("无法清理解包暂存目录：", "Could not clean the extraction staging directory: ")+destination);throw;}}
QString cacheRoot(const QString& hash){if(!validHash(hash))throw BackendError(DarkerLab::tr("payload缓存哈希无效", "payload cache hash is invalid"));auto base=qEnvironmentVariable("DARKERLAB_PAYLOAD_CACHE_ROOT");if(base.isEmpty())base=QDir(qEnvironmentVariable("LOCALAPPDATA",QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation))).filePath(QStringLiteral("DarkerLab"));return resolveUnder(base,QStringLiteral("payload-")+hash.toLower());}
void pruneCaches(const QString& keepHash,const OperationContext& context){
    auto base=qEnvironmentVariable("DARKERLAB_PAYLOAD_CACHE_ROOT");
    if(base.isEmpty())base=QDir(qEnvironmentVariable("LOCALAPPDATA",QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation))).filePath(QStringLiteral("DarkerLab"));
    QDir root(base);
    if(!root.exists())return;
    const auto keep=QStringLiteral("payload-")+keepHash.toLower();
    const auto entries=root.entryInfoList(QStringList{QStringLiteral("payload-*")},QDir::Dirs|QDir::NoDotAndDotDot);
    const auto now=QDateTime::currentDateTime();
    for(const auto& entry:entries){
        if(entry.fileName().compare(keep,Qt::CaseInsensitive)==0||entry.fileName().contains(QStringLiteral(".staging-")))continue;
        context.checkpoint();
        if(!QDir(entry.absoluteFilePath()).removeRecursively()&&context.log)context.log(DarkerLab::tr("无法清理旧payload缓存：", "Could not remove an old payload cache: ")+entry.absoluteFilePath());
    }
    for(const auto& entry:root.entryInfoList(QStringList{QStringLiteral("payload-*.staging-*")},QDir::Dirs|QDir::NoDotAndDotDot))
        if(entry.lastModified().secsTo(now)>3600)QDir(entry.absoluteFilePath()).removeRecursively();
}
bool matches(const QString& path,const QJsonObject& f,const OperationContext& context){return QFileInfo(path).isFile()&&QFileInfo(path).size()==qint64(f.value(QStringLiteral("bytes")).toDouble(-1))&&sha256(path,context).compare(f.value(QStringLiteral("sha256")).toString(),Qt::CaseInsensitive)==0;}
QJsonObject loadManifest(const QString& package){const auto path=QDir(package).filePath(QStringLiteral("manifest.json"));if(!QFileInfo::exists(path))return {};auto object=readJson(path);validateManifest(object);return object;}
void verifyCache(const QString& root,const QJsonObject& manifest,const OperationContext& context){validateManifest(manifest);auto files=manifest.value(QStringLiteral("gameFiles")).toArray();if(files.isEmpty()){for(const auto& value:manifest.value(QStringLiteral("files")).toArray()){const auto path=value.toObject().value(QStringLiteral("path")).toString();if(isGamePath(path)||path.compare(QStringLiteral("steam_appid.txt"),Qt::CaseInsensitive)==0)files.append(value);}}for(const auto& file:files){context.checkpoint();const auto f=file.toObject();const auto p=f.value(QStringLiteral("path")).toString();if(!matches(resolveUnder(root,p),f,context))throw BackendError(DarkerLab::tr("游戏覆盖文件大小或SHA256不符：", "Game overlay file size or SHA256 mismatch: ")+p);}}
void applyRootTransaction(const QString& root,const QString& package,const QJsonObject& manifest,const QJsonObject& previous,const OperationContext& context){validateManifest(manifest);Transaction tx(root,QStringLiteral("payload-feed"),context);const auto pending=QDir(root).filePath(QStringLiteral("payload-feed.pending"));tx.capture(pending);tx.bytes(pending,tx.directory.toUtf8());try{QSet<QString> next;for(const auto& value:manifest.value(QStringLiteral("files")).toArray()){context.checkpoint();const auto f=value.toObject();const auto path=f.value(QStringLiteral("path")).toString();next.insert(path.toLower());if(isGamePath(path))continue;const auto source=resolveUnder(package,path),target=resolveUnder(root,path);if(matches(target,f,context))continue;tx.put(source,target);if(!matches(target,f,context))throw BackendError(DarkerLab::tr("payload根目录应用校验失败：", "payload root application verification failed: ")+path);}QSet<QString> deleted;for(const auto& v:manifest.value(QStringLiteral("deleted")).toArray())deleted.insert(v.toString());for(const auto& v:previous.value(QStringLiteral("files")).toArray()){const auto path=v.toObject().value(QStringLiteral("path")).toString();if(!next.contains(path.toLower()))deleted.insert(path);}for(const auto& path:deleted){context.checkpoint();if(isGamePath(path))continue;allowManagedRoot(path);tx.remove(resolveUnder(root,path));}tx.bytes(QDir(root).filePath(QStringLiteral("manifest.json")),QJsonDocument(manifest).toJson(QJsonDocument::Compact));QJsonArray files;for(const auto& v:manifest.value(QStringLiteral("files")).toArray()){const auto f=v.toObject();files.append(QJsonObject{{QStringLiteral("path"),f.value(QStringLiteral("path"))},{QStringLiteral("sha256"),f.value(QStringLiteral("sha256"))}});}const auto hash=manifest.value(QStringLiteral("payloadHash")).toString().isEmpty()?sha256(QJsonDocument(manifest).toJson(QJsonDocument::Compact)):manifest.value(QStringLiteral("payloadHash")).toString();tx.bytes(QDir(root).filePath(QStringLiteral("payload-feed.json")),QJsonDocument(QJsonObject{{QStringLiteral("payloadVersion"),manifest.value(QStringLiteral("payloadVersion"))},{QStringLiteral("payloadHash"),hash},{QStringLiteral("files"),files}}).toJson(QJsonDocument::Compact));tx.remove(pending);tx.commit();}catch(const BackendError& e){rollbackAndThrow(tx,e.text);}catch(const std::exception& e){rollbackAndThrow(tx,QString::fromUtf8(e.what()));}}
void recoverPending(const QString& root,const OperationContext& context){
    const auto pending=QDir(root).filePath(QStringLiteral("payload-feed.pending"));
    if(!QFileInfo::exists(pending))return;
    const auto backup=QString::fromUtf8(readBytes(pending)).trimmed();
    const auto backupRoot=QDir(root).filePath(QStringLiteral("backup"));
    if(!isUnder(backup,backupRoot)||!QFileInfo(backup).fileName().startsWith(QStringLiteral("payload-feed-")))throw BackendError(DarkerLab::tr("payload事务标记无效，原文件和备份保持不变", "payload transaction marker is invalid; original files and backups are unchanged"));
    rejectReparsePoints(backup);
    const auto journal=readJson(QDir(backup).filePath(QStringLiteral("transaction.json"))).value(QStringLiteral("files")).toArray();
    if(journal.isEmpty())throw BackendError(DarkerLab::tr("未完成payload事务缺少恢复清单：", "Unfinished payload transaction is missing its recovery journal: ")+backup);
    for(qsizetype index=journal.size();index>0;--index){
        context.checkpoint();const auto entry=journal.at(index-1).toObject();const auto target=entry.value(QStringLiteral("path")).toString();const auto saved=entry.value(QStringLiteral("backup")).toString();
        if(!isUnder(target,root)||!isUnder(saved,backup))throw BackendError(DarkerLab::tr("payload恢复清单包含越界路径", "payload recovery journal contains an out-of-bounds path"));
        const auto relative=QDir(root).relativeFilePath(target);
        const QStringList metadata{QStringLiteral("manifest.json"),QStringLiteral("payload-feed.json"),QStringLiteral("payload-feed.pending")};
        if(!metadata.contains(relative,Qt::CaseInsensitive))allowManagedRoot(relative);
        if(entry.value(QStringLiteral("existed")).toBool())copyFile(saved,target,context);
        else if(QFileInfo::exists(target)&&!QFile::remove(target))throw BackendError(DarkerLab::tr("payload恢复无法删除新文件：", "payload recovery could not delete the new file: ")+target);
    }
    writeBytes(QDir(backup).filePath(QStringLiteral("rolled-back")),QDateTime::currentDateTimeUtc().toString(Qt::ISODate).toUtf8());
    if(QFileInfo::exists(pending)&&!QFile::remove(pending))throw BackendError(DarkerLab::tr("payload已还原，但无法清理事务标记", "payload restored, but the transaction marker could not be cleaned up"));
    if(context.log)context.log(DarkerLab::tr("已从持久事务日志恢复上次中断的payload更新", "Recovered the previously interrupted payload update from the persistent transaction log"));
}
QString tryAppliedCache(const QString& root,const QString& embeddedVersion,const OperationContext& context){if(QFileInfo::exists(QDir(root).filePath(QStringLiteral("payload-feed.pending"))))throw BackendError(DarkerLab::tr("检测到未完成payload事务；请重新检查更新以恢复，原备份保留在backup目录", "Unfinished payload transaction detected; check for updates again to recover; original backups are kept in the backup directory"));const auto path=QDir(root).filePath(QStringLiteral("payload-feed.json"));if(!QFileInfo::exists(path)){if(context.log)context.log(QStringLiteral("applied cache: no payload-feed.json"));return {};}const auto state=readJson(path);const auto hash=state.value(QStringLiteral("payloadHash")).toString();const auto version=state.value(QStringLiteral("payloadVersion")).toString();if(hash.isEmpty()||Updater::compareVersions(version,embeddedVersion)<=0){if(context.log)context.log(QStringLiteral("applied cache: feed %1 is not newer than embedded %2").arg(version,embeddedVersion));return {};}const auto cache=cacheRoot(hash);if(!QFileInfo::exists(QDir(cache).filePath(QStringLiteral("manifest.json")))){if(context.log)context.log(QStringLiteral("applied cache: missing ")+cache);return {};}const auto manifest=loadManifest(cache);if(manifest.value(QStringLiteral("payloadVersion")).toString()!=version)throw BackendError(DarkerLab::tr("缓存的运行包版本与更新记录不符。", "Cached runtime package version does not match the update record."));PayloadStore::verifyCache(cache,manifest,context);return cache;}
QByteArray generateProfileFile(const QJsonObject& profile,const QString& path){if(path.endsWith(QStringLiteral("/UE4SS_Signatures/StaticConstructObject.lua"),Qt::CaseInsensitive)){const auto signature=profile.value(QStringLiteral("ue4ss")).toObject().value(QStringLiteral("staticConstructObjectSignature")).toString();if(signature.isEmpty()||!QRegularExpression(QStringLiteral("^[0-9a-fA-F ]+$")).match(signature).hasMatch())throw BackendError(DarkerLab::tr("游戏加载组件配置不完整，请重新安装/修复。", "The game loader configuration is incomplete; reinstall/repair."));return QStringLiteral("function Register()\n    return \"%1\"\nend\n\nfunction OnMatchFound(matchAddress)\n    return matchAddress\nend\n").arg(signature).toUtf8();}if(path.endsWith(QStringLiteral("/steam_appid.txt"),Qt::CaseInsensitive)||path.compare(QStringLiteral("steam_appid.txt"),Qt::CaseInsensitive)==0){const auto app=profile.value(QStringLiteral("steamAppId")).toString();if(!QRegularExpression(QStringLiteral("^[0-9]+$")).match(app).hasMatch())throw BackendError(DarkerLab::tr("版本配置不完整，请使用完整发布包重新安装。", "The version configuration is incomplete; reinstall from the complete release package."));return app.toLatin1();}throw BackendError(DarkerLab::tr("版本配置缺少对应文件，请使用完整发布包：", "The version configuration is missing a required file; use the complete release package: ")+path);}
void installRuntime(const QString& root,const QString& target,const QString& package,const QJsonObject& supplied,const OperationContext& context){
    rejectReparsePoints(target);const auto registry=profiles(root);const auto selected=findProfile(registry,target,context);if(selected.isEmpty())throw BackendError(DarkerLab::tr("训练副本版本不受支持；请选择对应版本重新安装", "Training copy EXE has no matching adapted profile"));const auto final=runtimeProfile(registry,selected);const auto release=Config::readRelease(root);QSet<QString> generatedPaths;for(const auto& value:release.value(QStringLiteral("generatedFiles")).toArray())generatedPaths.insert(QString(value.toObject().value(QStringLiteral("path")).toString()).replace(QLatin1Char('\\'),QLatin1Char('/')).toLower());
    auto manifest=supplied;const auto sourceRoot=package.isEmpty()?root:package;
    if(manifest.isEmpty()){
        QJsonArray files;
        QSet<QString> listed;
        auto add=[&](const QString& path){
            const auto key=normalize(path).toLower();
            if(listed.contains(key))return;
            listed.insert(key);
            QJsonObject file{{QStringLiteral("path"),path}};
            if(generatedPaths.contains(key)){
                const auto bytes=generated(root,final,path);
                file.insert(QStringLiteral("bytes"),double(bytes.size()));
                file.insert(QStringLiteral("sha256"),sha256(bytes));
            }else{
                const auto input=inputFor(sourceRoot,path);
                if(!QFileInfo::exists(input))throw BackendError(DarkerLab::tr("开发运行输入缺失：", "Development runtime input is missing: ")+input);
                file.insert(QStringLiteral("bytes"),double(QFileInfo(input).size()));
                file.insert(QStringLiteral("sha256"),sha256(input,context));
            }
            files.append(file);
        };
        for(const auto& path:release.value(QStringLiteral("files")).toArray())add(path.toString());
        for(const auto& value:release.value(QStringLiteral("generatedFiles")).toArray())add(value.toObject().value(QStringLiteral("path")).toString());
        for(const auto& path:release.value(QStringLiteral("startup")).toObject().value(QStringLiteral("buildAddedFiles")).toArray())add(path.toString());
        for(const auto& path:release.value(QStringLiteral("directories")).toArray()){
            const auto directory=normalize(path.toString());
            const auto directoryPath=QDir(sourceRoot).filePath(directory);
            if(!QFileInfo(directoryPath).isDir())throw BackendError(DarkerLab::tr("开发运行目录缺失：", "Development runtime directory is missing: ")+directory);
            QDirIterator it(directoryPath,QDir::Files,QDirIterator::Subdirectories);
            while(it.hasNext()){it.next();add(directory+u'/'+QDir(directoryPath).relativeFilePath(it.filePath()));}
        }
        manifest={{QStringLiteral("payloadVersion"),release.value(QStringLiteral("version"))},{QStringLiteral("gameExe"),release.value(QStringLiteral("gameExe"))},{QStringLiteral("gameExeSha256"),finalHash(final)},{QStringLiteral("files"),files}};
    }
    validateManifest(manifest);QMap<QString,QJsonObject> packaged;for(const auto& value:manifest.value(QStringLiteral("files")).toArray()){const auto f=value.toObject();QString packagedPath=f.value(QStringLiteral("path")).toString();packagedPath.replace(QLatin1Char('\\'),QLatin1Char('/'));packaged.insert(packagedPath.toLower(),f);}for(const auto& value:final.value(QStringLiteral("integrityFiles")).toArray()){const auto f=value.toObject();const auto path=f.value(QStringLiteral("path")).toString();if(path.endsWith(QStringLiteral("/DungeonCrawler.exe"),Qt::CaseInsensitive))continue;QString actual;if(generatedPaths.contains(path.toLower()))actual=sha256(generated(root,final,path));else if(packaged.contains(path.toLower()))actual=packaged.value(path.toLower()).value(QStringLiteral("sha256")).toString();else throw BackendError(DarkerLab::tr("当前运行包未包含所选profile依赖，拒绝跨版本覆盖：", "Current runtime package does not contain the selected profile dependency; cross-version overwrite refused: ")+path);if(actual.compare(f.value(QStringLiteral("sha256")).toString(),Qt::CaseInsensitive)!=0)throw BackendError(DarkerLab::tr("运行包与所选profile不匹配：", "Runtime package does not match the selected profile: ")+path);}
    Transaction tx(root,QStringLiteral("runtime-install"),context);try{qint64 done=0;const auto expected=profileHashes(final);const auto gameFiles=manifest.value(QStringLiteral("gameFiles")).toArray();const auto files=gameFiles.isEmpty()?manifest.value(QStringLiteral("files")).toArray():gameFiles;for(const auto& value:files){context.checkpoint();const auto f=value.toObject();const auto path=f.value(QStringLiteral("path")).toString();const auto normalizedPath=QString(path).replace(QLatin1Char('\\'),QLatin1Char('/')).toLower();if(!isGamePath(path))continue;const auto output=resolveGame(target,path);const auto profileHash=expected.value(gameRelativePath(path).toLower());if(!profileHash.isEmpty()&&QFileInfo::exists(output)&&sha256(output,context).compare(profileHash,Qt::CaseInsensitive)==0){if(context.progress)context.progress(++done,files.size());continue;}if(!profileHash.isEmpty()&&!generatedPaths.contains(normalizedPath)&&profileHash.compare(f.value(QStringLiteral("sha256")).toString(),Qt::CaseInsensitive)!=0)throw BackendError(DarkerLab::tr("副本版本文件与当前安装包不一致，请使用对应版本安装包：", "The copy file does not match the current package; use the package for this version: ")+path);if(generatedPaths.contains(normalizedPath)){const auto bytes=generated(root,final,path);if(sha256(bytes).compare(f.value(QStringLiteral("sha256")).toString(),Qt::CaseInsensitive)!=0)throw BackendError(DarkerLab::tr("安装文件不完整，请点击“安装修复”：", "The installation files are incomplete; click Install/Repair: ")+path);tx.bytes(output,bytes);}else{const auto source=inputFor(sourceRoot,path);if(!matches(source,f,context))throw BackendError(DarkerLab::tr("运行文件已损坏，请点击“安装修复”：", "A runtime file is damaged; click Install/Repair: ")+path);if(!matches(output,f,context))tx.put(source,output);}if(!matches(output,f,context))throw BackendError(DarkerLab::tr("安装后的运行文件校验失败，请点击“安装修复”：", "Installed runtime file verification failed; click Install/Repair: ")+path);if(context.progress)context.progress(++done,files.size());}for(const auto& value:release.value(QStringLiteral("generatedFiles")).toArray()){const auto path=value.toObject().value(QStringLiteral("path")).toString();const auto bytes=generated(root,final,path);tx.bytes(resolveGame(target,path),bytes);}tx.put(QDir(systemDirectory()).filePath(QStringLiteral("dwmapi.dll")),resolveGame(target,QStringLiteral("DungeonCrawler/Binaries/Win64/dwmapi_orig.dll")));pruneRuntime(target,manifest,tx,context);applyPatch(root,target,release.value(QStringLiteral("gameExe")).toString(),selected.value(QStringLiteral("trainingPatch")).toObject(),tx,context);applyPatch(root,target,release.value(QStringLiteral("gameExe")).toString(),selected.value(QStringLiteral("ironShieldPatch")).toObject(),tx,context);tx.bytes(QDir(root).filePath(QStringLiteral("manifest.json")),QJsonDocument(manifest).toJson(QJsonDocument::Compact));QString failure;if(!verifyStartup(root,target,&failure,context))throw BackendError(failure);tx.commit();if(context.log)context.log(DarkerLab::tr("按源profile %1 → 最终profile %2 安装完成；备份：%3", "Installed from source profile %1 → final profile %2; backup: %3").arg(selected.value(QStringLiteral("id")).toString(),final.value(QStringLiteral("id")).toString(),tx.directory));}catch(const BackendError& e){rollbackAndThrow(tx,e.text);}catch(const std::exception& e){rollbackAndThrow(tx,QString::fromUtf8(e.what()));}
}
bool verifyStartup(const QString& root,const QString& target,QString* failure,const OperationContext& context){
    auto fail=[&](const QString& text){if(failure)*failure=text;return false;};
    try{
        context.checkpoint();
        if(!SourceLocator::isGameDir(target))return fail(DarkerLab::tr("训练副本缺少游戏启动文件，请安装/修复", "Copy is missing Tavern.exe or DungeonCrawler.exe"));
        rejectReparsePoints(target);
        const auto gameMissing=missingGameRuntime(target);
        if(!gameMissing.isEmpty())return fail(DarkerLab::tr("训练副本缺少游戏运行文件，请安装/修复：", "Copy runtime files missing: ")+gameMissing.join(DarkerLab::tr("、", ", ")));
        const auto rootRuntime=startupFiles(root,QStringLiteral("root"));
        for(const auto& relative:startupFiles(root,QStringLiteral("game"))){
            const QFileInfo file(resolveUnder(target,relative));
            if(!file.isFile()||file.size()<=0)return fail(DarkerLab::tr("启动关键文件缺失或损坏，请点击安装修复：", "A startup-critical file is missing or damaged; click Install/Repair: ")+relative);
        }
        const auto manifest=loadManifest(root);
        if(manifest.isEmpty())return fail(DarkerLab::tr("当前运行包清单缺失，请点击安装修复。", "Current runtime package manifest is missing; click Install/Repair."));
        const auto registry=profiles(root);
        const auto profile=findProfile(registry,target,context);
        if(profile.isEmpty())return fail(DarkerLab::tr("训练副本版本不受支持，请重新安装", "Copy EXE hash has no registered supported profile"));
        const auto exe=resolveUnder(target,Config::readGame(root).value(QStringLiteral("gameExe")).toString());
        if(sha256(exe,context).compare(finalHash(profile),Qt::CaseInsensitive)!=0)return fail(DarkerLab::tr("训练副本还没有正确安装，请点击安装/修复", "Game installation is incomplete; run Install/Repair"));
        const auto release=Config::readRelease(root);
        QSet<QString> generatedPaths, expected;
        QSet<QString> startupRoot;
        for(const auto& path:rootRuntime)startupRoot.insert(normalize(path).toLower());
        for(const auto& value:release.value(QStringLiteral("generatedFiles")).toArray())generatedPaths.insert(normalize(value.toObject().value(QStringLiteral("path")).toString()).toLower());
        const auto mismatch=[](const QString& path){return DarkerLab::tr("运行文件与当前包不一致，请点击安装修复：", "Runtime file does not match the current package; click Install/Repair: ")+path;};
        for(const auto& value:manifest.value(QStringLiteral("files")).toArray()){
            context.checkpoint();
            const auto file=value.toObject();
            const auto path=file.value(QStringLiteral("path")).toString();
            const auto relative=gameRelativePath(path);
            const auto key=relative.toLower();
            if(isGamePath(path)){
                expected.insert(key);
                const auto installed=resolveGame(target,path);
                if(key.compare(QStringLiteral("dungeoncrawler/binaries/win64/ue4ss/mods/mods.txt"),Qt::CaseInsensitive)==0){
                    if(!QFileInfo(installed).isFile()||QFileInfo(installed).size()<=0)return fail(mismatch(relative));
                }else if(generatedPaths.contains(key)){
                    const auto bytes=generated(root,profile,relative);
                    if(!matches(installed,{{QStringLiteral("bytes"),double(bytes.size())},{QStringLiteral("sha256"),sha256(bytes)}},context))return fail(mismatch(relative));
                }else if(!matches(installed,file,context))return fail(mismatch(relative));
            }else if(startupRoot.contains(key)||key.startsWith(QStringLiteral("src/build/output/native/"))){
                expected.insert(key);
                if(!matches(resolveUnder(root,path),file,context))return fail(mismatch(path));
            }
        }
        for(const auto& path:rootRuntime)if(!expected.contains(normalize(path).toLower()))return fail(mismatch(path));
        for(const auto& value:release.value(QStringLiteral("files")).toArray()){
            const auto path=value.toString();
            const auto key=gameRelativePath(path).toLower();
            if((isGamePath(path)||key.startsWith(QStringLiteral("src/build/output/native/")))&&!expected.contains(key))return fail(mismatch(path));
        }
        for(const auto& path:generatedPaths)if(!expected.contains(path))return fail(mismatch(path));
        const auto obsolete=obsoleteTrainingFiles(target,expected,context);
        if(!obsolete.isEmpty())return fail(DarkerLab::tr("训练副本残留旧文件，请点击安装修复：", "The training copy contains obsolete files; click Install/Repair: ")+obsolete.join(DarkerLab::tr("、", ", ")));
        if(failure)*failure=DarkerLab::tr("训练运行文件与当前包一致", "Training runtime files match the current package");
        return true;
    }catch(const BackendError& e){context.checkpoint();return fail(e.text);}
}
void prepareCopy(const QString& root,const QString& source,const QString& target,bool rebuild,const OperationContext& context){
    rejectReparsePoints(target);rejectReparsePoints(source);if(samePath(source,target)||isUnder(target,source)||isUnder(source,target))throw BackendError(DarkerLab::tr("不能覆盖原版：原版目录和训练副本不能相同或互相包含。", "The original cannot be overwritten: the original folder and training copy must not be the same or contain each other."));if(isUnder(root,target)||samePath(root,target))throw BackendError(DarkerLab::tr("训练副本不能包含启动器的工作文件夹，请选择其他位置。", "The training copy must not contain the launcher workspace; choose another location."));const auto registry=profiles(root);QString failure;if(!rebuild&&verifyStartup(root,target,&failure,context))return;const auto existing=findProfile(registry,target,context);if(!rebuild&&!existing.isEmpty()&&SourceLocator::isGameDir(target)&&missingGameRuntime(target).isEmpty())return;
    if(!SourceLocator::isGameDir(source))throw BackendError(DarkerLab::tr("请选择完整的原版游戏目录，里面应有 Tavern.exe 和 DungeonCrawler.exe", "Select the complete original game directory containing Tavern.exe and DungeonCrawler.exe"));const auto selected=findProfile(registry,source,context);if(selected.isEmpty()||patchedHashes(registry).contains(sha256(resolveUnder(source,Config::readGame(root).value(QStringLiteral("gameExe")).toString()),context),Qt::CaseInsensitive))throw BackendError(DarkerLab::tr("这个目录不能用作原版来源。请选择尚未打补丁的《Dark and Darker》原版目录，不要选择带 -NoAC 的训练副本；如果游戏刚更新，请先安装或适配对应版本。", "This folder cannot be used as the original game source. Choose an unmodified Dark and Darker installation, not a -NoAC training copy. If the game was just updated, install or adapt the matching version first."));const auto missing=missingGameRuntime(source);if(!missing.isEmpty())throw BackendError(DarkerLab::tr("原版运行文件不完整：", "Original runtime files are incomplete: ")+missing.join(DarkerLab::tr("、", ", ")));QString drive=QFileInfo(target).absolutePath();while(!QFileInfo::exists(drive)&&!samePath(QFileInfo(drive).absolutePath(),drive))drive=QFileInfo(drive).absolutePath();QStorageInfo storage(drive);const auto bytes=directoryBytes(source,context);if(!storage.isValid()||storage.bytesAvailable()<bytes)throw BackendError(DarkerLab::tr("目标磁盘空间不足，至少需要 %1 GB", "Insufficient disk space on the target; at least %1 GB required").arg(double(bytes)/1073741824.0,0,'f',1));const auto stage=target+QStringLiteral(".copy-stage-")+stamp();const auto old=target+QStringLiteral(".copy-backup-")+stamp();bool moved=false;try{copyDirectory(source,stage,context);if(!SourceLocator::isGameDir(stage)||!missingGameRuntime(stage).isEmpty()||findProfile(registry,stage,context).isEmpty())throw BackendError(DarkerLab::tr("复制完成后的游戏文件校验失败，请重新安装或修复", "Verification of the copied original runtime files or profile failed"));context.checkpoint();if(QFileInfo::exists(target)){if(!QDir().rename(target,old))throw BackendError(DarkerLab::tr("无法暂存旧副本：", "Could not stage the old copy: ")+target);moved=true;}if(!QDir().rename(stage,target))throw BackendError(DarkerLab::tr("无法提交新副本目录", "Could not commit the new copy directory"));if(moved&&!QDir(old).removeRecursively()&&context.log)context.log(DarkerLab::tr("旧副本备份仍保留：", "Old copy backup is still kept: ")+old);if(context.log)context.log(DarkerLab::tr("原版复制完成，原版文件未修改：", "Original copy complete; original files were not modified: ")+target);}catch(...){if(!QDir(stage).removeRecursively()&&context.log)context.log(DarkerLab::tr("复制暂存目录清理失败：", "Failed to clean the copy staging directory: ")+stage);if(moved&&!QFileInfo::exists(target)&&!QDir().rename(old,target))throw BackendError(DarkerLab::tr("复制提交失败且旧副本自动还原失败，原副本位于：", "Copy commit failed and the old copy could not be restored automatically; the original copy is at: ")+old);throw;}
}
}
