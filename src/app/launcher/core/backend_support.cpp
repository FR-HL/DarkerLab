#include "backend_support.h"
#include "updater.h"
#include "i18n.h"
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDateTime>
#include <QDir>
#include <QDirIterator>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QJsonParseError>
#include <QProcess>
#include <QRegularExpression>
#include <QSaveFile>
#include <QSettings>
#include <QSet>
#include <QStandardPaths>
#include <QStorageInfo>
#include <QThread>
#include <QUuid>
#include <algorithm>
#include <limits>
#include <type_traits>
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <iphlpapi.h>
#include <tlhelp32.h>
#include <shellapi.h>
#include <winsvc.h>
#pragma comment(lib, "Shell32.lib")
#pragma comment(lib, "Advapi32.lib")

namespace DarkerLab {
using namespace BackendSupport;
namespace {
struct Handle { HANDLE h=nullptr; explicit Handle(HANDLE v=nullptr):h(v){} ~Handle(){if(h&&h!=INVALID_HANDLE_VALUE) CloseHandle(h);} Handle(const Handle&)=delete; Handle& operator=(const Handle&)=delete; };
QString winError(const QString& text){return text+DarkerLab::tr("（系统错误代码 %1）", " (system error code %1)").arg(GetLastError());}
QString quoted(QString s){
    if(!s.contains(QRegularExpression(QStringLiteral(R"([\s"])")))&&!s.isEmpty()) return s;
    QString result=QStringLiteral("\""); int slashes=0;
    for(QChar c:s){if(c==u'\\'){++slashes;continue;} if(c==u'\"') result+=QString(slashes*2+1,u'\\'); else result+=QString(slashes,u'\\');slashes=0;result+=c;}
    return result+QString(slashes*2,u'\\')+u'\"';
}
QString commandLine(const QStringList& args){QStringList q;for(const auto& arg:args)q<<quoted(arg);return q.join(u' ');}
QString exePath(const QString& directory){return QDir(directory).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/DungeonCrawler.exe"));}
void killOwnedProcess(const ProcessInfo& p,const OperationContext& context){
    Handle h(OpenProcess(PROCESS_TERMINATE|PROCESS_QUERY_LIMITED_INFORMATION|SYNCHRONIZE,FALSE,p.pid));
    if(!h.h){if(GetLastError()!=ERROR_INVALID_PARAMETER)throw BackendError(winError(DarkerLab::tr("无法关闭上次运行的游戏进程（PID=%1）", "Could not stop copy process PID=%1").arg(p.pid)));return;}
    wchar_t buffer[32768];DWORD count=32768;
    if(!QueryFullProcessImageNameW(h.h,0,buffer,&count)||!samePath(QString::fromWCharArray(buffer,int(count)),p.image))throw BackendError(DarkerLab::tr("检测到进程路径变化，已安全取消关闭（PID=%1）", "Path changed before stopping the process; refused PID=%1").arg(p.pid));
    if(WaitForSingleObject(h.h,0)==WAIT_OBJECT_0)return;
    if(!TerminateProcess(h.h,0))throw BackendError(winError(DarkerLab::tr("停止副本进程失败 PID=%1", "Failed to stop copy process PID=%1").arg(p.pid)));
    if(WaitForSingleObject(h.h,15000)!=WAIT_OBJECT_0)throw BackendError(DarkerLab::tr("关闭上次运行的游戏进程超时（PID=%1）", "Timed out waiting for copy process to stop, PID=%1").arg(p.pid));
    if(context.log)context.log(DarkerLab::tr("已停止本软件进程 %1 PID=%2", "Stopped this app's process %1 PID=%2").arg(p.name).arg(p.pid));
}
}
void OperationContext::checkpoint()const{if(cancelled&&cancelled->load())throw BackendError(DarkerLab::tr("操作已取消", "Operation cancelled"));}
void OperationContext::sleep(int milliseconds)const{for(int left=milliseconds;left>0;left-=100){checkpoint();QThread::msleep(unsigned(std::min(left,100)));}checkpoint();}
namespace StartupPolicy {
int ue4ssDelayMilliseconds(int attempt){return attempt==1?10000:attempt==2?15000:20000;}
int extendPanelWait(int seconds,bool observedProgress){return observedProgress?std::min(MaximumPanelWaitSeconds,seconds+ProgressExtensionSeconds):seconds;}
bool isTrainingCopyPath(const QString& candidate,const QString& target,const QString& hash,const QStringList& hashes){if(candidate.trimmed().isEmpty())return false;if(samePath(candidate,target))return true;return !hash.isEmpty()&&hashes.contains(hash,Qt::CaseInsensitive);}
QString resolveFinalRuntimeProfileHash(const QString& version,const QString& source,const QString& training,const QString& iron){const auto result=!iron.isEmpty()?iron:!training.isEmpty()?training:source;if(version.trimmed().isEmpty()||result.trimmed().isEmpty())throw BackendError(DarkerLab::tr("版本配置不完整，缺少游戏版本或最终校验值", "Source profile is missing the game version or final output hash"));return result;}
}
namespace SourceLocator {
bool isGameDir(const QString& p){return !p.isEmpty()&&QFileInfo::exists(QDir(p).filePath(QStringLiteral("Tavern.exe")))&&QFileInfo::exists(exePath(p));}

namespace {
QString noacChild(const QString& directory){
    const auto entries=QDir(directory).entryInfoList(QDir::Dirs|QDir::NoDotAndDotDot,QDir::Name);
    for(const auto& entry:entries)if(entry.fileName().endsWith(QStringLiteral("-NoAC"),Qt::CaseInsensitive))return entry.absoluteFilePath();
    return {};
}
}
QString normalizeTrainingTargetPath(const QString& path,bool existingNoAcChild){
    const auto p=fullPath(path);if(p.isEmpty())return p;
    if(isGameDir(p))return p;
    if(QFileInfo(p).fileName().endsWith(QStringLiteral("-NoAC"),Qt::CaseInsensitive))return p;
    const auto child=noacChild(p);if(!child.isEmpty())return child;
    return existingNoAcChild?QString():p+QStringLiteral("-NoAC");
}
QString resolveTrainingTargetPath(const QString& path){
    const auto p=fullPath(path);if(p.isEmpty())return p;
    if(isGameDir(p))return p;
    const auto name=QFileInfo(p).fileName();
    if(name.endsWith(QStringLiteral("-NoAC"),Qt::CaseInsensitive))return p;
    const auto environment=fullPath(qEnvironmentVariable("DARKERLAB_GAME_PATH"));
    if(!environment.isEmpty()&&(isGameDir(environment)||QFileInfo(environment).fileName().endsWith(QStringLiteral("-NoAC"),Qt::CaseInsensitive)))return environment;
    const auto direct=noacChild(p);if(!direct.isEmpty())return direct;
    return {};
}
QString detect(const QString& root,const QString& target,const QJsonArray& registry,const OperationContext& context){
    QStringList candidates{root,QCoreApplication::applicationDirPath()};
    QSettings steam(QStringLiteral("HKEY_CURRENT_USER\\Software\\Valve\\Steam"),QSettings::NativeFormat);const auto home=steam.value(QStringLiteral("SteamPath")).toString();
    if(!home.isEmpty()){QStringList libraries{home};QFile vdf(QDir(home).filePath(QStringLiteral("steamapps/libraryfolders.vdf")));if(vdf.open(QIODevice::ReadOnly)){QRegularExpression re(QStringLiteral("\"path\"\\s*\"([^\"]+)\""));auto it=re.globalMatch(QString::fromUtf8(vdf.readAll()));while(it.hasNext())libraries<<it.next().captured(1).replace(QStringLiteral("\\\\"),QStringLiteral("\\"));}libraries.removeDuplicates();for(const auto& l:libraries){candidates<<QDir(l).filePath(QStringLiteral("steamapps/common/Dark and Darker"))<<QDir(l).filePath(QStringLiteral("steamapps/common/Dark and Darker Demo"));}}
    for(const auto& base:{qEnvironmentVariable("ProgramFiles"),qEnvironmentVariable("ProgramFiles(x86)")}){if(base.isEmpty())continue;QDirIterator it(QDir(base).filePath(QStringLiteral("IRONMACE")),{QStringLiteral("Tavern.exe")},QDir::Files,QDirIterator::Subdirectories);while(it.hasNext()){context.checkpoint();candidates<<QFileInfo(it.next()).absolutePath();}}
    candidates.removeDuplicates();const auto known=patchedHashes(registry);
    for(const auto& p:candidates){context.checkpoint();if(!isGameDir(p)||samePath(p,target))continue;const auto h=sha256(exePath(p),context);if(known.contains(h,Qt::CaseInsensitive))continue;if(!findProfile(registry,p,context).isEmpty())return fullPath(p);}return {};
}
}
namespace ConfigStore {
constexpr int CurrentSchema=2;
QJsonObject defaults(){return {{QStringLiteral("ConfigSchema"),CurrentSchema},{QStringLiteral("SourcePath"),QString()},{QStringLiteral("TargetPath"),QString()},{QStringLiteral("AutoDetectSteam"),true},{QStringLiteral("DarkMode"),true},{QStringLiteral("PaperSidebar"),true},{QStringLiteral("UpdateSource"),QStringLiteral("GitHub")},{QStringLiteral("PayloadFeedUrl"),QString()}};}
QJsonObject load(const QString& path){
    auto object=defaults();
    if(!QFileInfo::exists(path))return object;
    const auto loaded=readJson(path);
    const int schema=loaded.value(QStringLiteral("ConfigSchema")).toInt(0);
    if(schema>CurrentSchema)throw BackendError(DarkerLab::tr("配置文件来自更新版本的启动器，请使用新版启动器。", "The configuration belongs to a newer launcher version."));
    if(schema<CurrentSchema){
        for(const auto& key: {QStringLiteral("SourcePath"),QStringLiteral("TargetPath"),QStringLiteral("AutoDetectSteam"),QStringLiteral("DarkMode"),QStringLiteral("PaperSidebar"),QStringLiteral("Language"),QStringLiteral("TargetPathDefault")})
            if(loaded.contains(key))object.insert(key,loaded.value(key));
        return object;
    }
    for(auto it=loaded.begin();it!=loaded.end();++it)object.insert(it.key(),it.value());
    object.insert(QStringLiteral("ConfigSchema"),CurrentSchema);
    return object;
}
void save(const QString& path,const QJsonObject& object){
    // Do not replace an unreadable or malformed file with in-memory settings.
    if(QFileInfo::exists(path))readJson(path);
    const int schema=object.value(QStringLiteral("ConfigSchema")).toInt(0);
    if(schema>CurrentSchema)throw BackendError(DarkerLab::tr("不能覆盖更新版本的配置。", "A newer configuration cannot be overwritten."));
    auto normalized=object;normalized.insert(QStringLiteral("ConfigSchema"),CurrentSchema);
    writeJson(path,normalized);
}
}
namespace VcRuntimeChecker {
QStringList requiredFiles(){return {QStringLiteral("msvcp140.dll"),QStringLiteral("msvcp140_atomic_wait.dll"),QStringLiteral("msvcp140_codecvt_ids.dll"),QStringLiteral("vcruntime140.dll"),QStringLiteral("vcruntime140_1.dll")};}
Result check(const QString& game,const QString& system){Result r;QStringList dirs{system.isEmpty()?systemDirectory():system};if(!game.isEmpty())dirs<<QDir(game).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64"));for(const auto& file:requiredFiles()){bool found=false;for(const auto& dir:dirs)if(QFileInfo::exists(QDir(dir).filePath(file))){found=true;break;}if(!found)r.missing<<file;}r.ready=r.missing.isEmpty();r.detail=r.ready?DarkerLab::tr("游戏运行库完整", "Game runtime is complete"):DarkerLab::tr("缺少游戏运行库，请点击“安装修复”。", "Game runtime is missing; click Install/Repair.");return r;}
QString findInstaller(const QString& root){for(const auto& p:{QDir(root).filePath(QStringLiteral("VC_redist.x64.exe")),QDir(root).filePath(QStringLiteral("runtime/VC_redist.x64.exe")),QDir(QCoreApplication::applicationDirPath()).filePath(QStringLiteral("VC_redist.x64.exe"))})if(QFileInfo::exists(p))return p;return {};}
}
namespace Config {
QJsonObject readSoftware(const QString& root){return BackendSupport::readJson(QDir(root).filePath(QString::fromLatin1(SoftwareRelative)));}
QJsonObject readGame(const QString& root){return BackendSupport::readJson(QDir(root).filePath(QString::fromLatin1(GameRelative)));}
QJsonObject readRelease(const QString& root){auto merged=readSoftware(root);const auto game=readGame(root);for(auto it=game.begin();it!=game.end();++it)if(!merged.contains(it.key()))merged.insert(it.key(),it.value());return merged;}
AdaptProfile loadAdaptProfile(const QString& path){
    const auto root=BackendSupport::readJson(path);
    if(root.value(QStringLiteral("schema")).toInt()!=1)throw BackendError(DarkerLab::tr("适配 profile.json schema 必须为 1：","Adapt profile.json schema must be 1: ")+path);
    AdaptProfile profile;
    profile.build=root.value(QStringLiteral("build")).toString().trimmed();
    if(profile.build.isEmpty())throw BackendError(DarkerLab::tr("适配 profile.json 缺少 build：","Adapt profile.json is missing build: ")+path);
    const auto classes=root.value(QStringLiteral("classes")).toArray();
    if(classes.isEmpty())throw BackendError(DarkerLab::tr("适配 profile.json 缺少职业表：","Adapt profile.json is missing classes: ")+path);
    for(int index=0;index<classes.size();++index){
        const auto row=classes.at(index).toObject();
        const auto id=row.value(QStringLiteral("id")).toInt();
        const auto name=row.value(QStringLiteral("name")).toString().trimmed();
        const auto key=row.value(QStringLiteral("key")).toString().trimmed();
        if(id!=index+1||name.isEmpty()||key.isEmpty())
            throw BackendError(DarkerLab::tr("适配 profile.json 职业表无效（第 %1 项）：","Invalid class row in adapt profile.json (row %1): ").arg(index+1)+path);
        profile.classNames<<name;
        profile.classKeys<<key;
    }
    for(const auto& value:root.value(QStringLiteral("extraClasses")).toArray()){
        const auto row=value.toObject();
        const auto id=row.value(QStringLiteral("id")).toString().trimmed();
        const auto key=row.value(QStringLiteral("key")).toString().trimmed();
        if(id.isEmpty()||key.isEmpty()||key!=QStringLiteral("DesignDataPlayerCharacter:")+id)
            throw BackendError(DarkerLab::tr("适配 profile.json extraClasses 无效：","Invalid adapt profile.json extraClasses: ")+path);
        profile.extraClasses.append({id,key});
    }
    const auto defaults=root.value(QStringLiteral("defaults")).toObject();
    profile.defaultClassId=defaults.value(QStringLiteral("classId")).toInt();
    profile.defaultMap=defaults.value(QStringLiteral("map")).toString().trimmed();
    profile.defaultDifficulty=defaults.value(QStringLiteral("difficulty")).toString().trimmed();
    if(!profile.validClassId(profile.defaultClassId)||profile.defaultMap.isEmpty()||profile.defaultDifficulty.isEmpty())
        throw BackendError(DarkerLab::tr("适配 profile.json defaults 无效：","Invalid defaults in adapt profile.json: ")+path);
    if(profile.defaultDifficulty!=QStringLiteral("normal")&&profile.defaultDifficulty!=QStringLiteral("highroller"))
        throw BackendError(DarkerLab::tr("适配 profile.json default difficulty 无效：","Invalid default difficulty in adapt profile.json: ")+path);
    if(root.value(QStringLiteral("trainingHost")).toString().trimmed().isEmpty()||root.value(QStringLiteral("paths")).toObject().isEmpty()||root.value(QStringLiteral("bossNames")).toArray().isEmpty())
        throw BackendError(DarkerLab::tr("适配 profile.json 缺少 paths/bossNames/trainingHost：","Adapt profile.json is missing paths/bossNames/trainingHost: ")+path);
    return profile;
}
AdaptProfile readProfile(const QString& root){return loadAdaptProfile(QDir(root).filePath(QString::fromLatin1(ProfileRelative)));}
}
int AdaptProfile::classIdFromString(QString value) const {
    value=value.trimmed();
    const int colon=value.lastIndexOf(QChar(u':'));
    if(colon>=0)value=value.mid(colon+1);
    for(int index=0;index<classNames.size()&&index<classKeys.size();++index)
        if(value.compare(classNames.at(index),Qt::CaseSensitive)==0||value.compare(classKeys.at(index),Qt::CaseSensitive)==0)
            return index+1;
    return 0;
}
namespace BackendSupport {
QString fullPath(const QString& p){return QDir::cleanPath(QFileInfo(QDir::fromNativeSeparators(p)).absoluteFilePath());}
bool samePath(const QString& a,const QString& b){return !a.trimmed().isEmpty()&&!b.trimmed().isEmpty()&&fullPath(a).compare(fullPath(b),Qt::CaseInsensitive)==0;}
bool isUnder(const QString& p,const QString& root){return !root.isEmpty()&&fullPath(p).startsWith(fullPath(root)+u'/',Qt::CaseInsensitive);}
void rejectReparsePoints(const QString& path){QString p=fullPath(path);while(!p.isEmpty()){const auto native=QDir::toNativeSeparators(p);const DWORD attrs=GetFileAttributesW(reinterpret_cast<LPCWSTR>(native.utf16()));if(attrs!=INVALID_FILE_ATTRIBUTES&&(attrs&FILE_ATTRIBUTE_REPARSE_POINT))throw BackendError(DarkerLab::tr("安装位置包含系统链接，无法安全操作；请选择普通文件夹：", "The install location contains a system link and cannot be used safely; choose a normal folder: ")+p);const auto parent=QFileInfo(p).absolutePath();if(samePath(parent,p))break;p=parent;}}
QString sha256(const QString& path,const OperationContext& context){
    context.checkpoint();
    auto* digests=context.readOnlyDigests;
    const auto key=digests?fullPath(path):QString();
    if(digests){const auto found=digests->constFind(key);if(found!=digests->cend())return *found;}
    QFile f(path);if(!f.open(QIODevice::ReadOnly))throw BackendError(DarkerLab::tr("无法读取文件：", "Could not read file: ")+path+DarkerLab::tr("；", "; ")+f.errorString());
    QCryptographicHash h(QCryptographicHash::Sha256);QByteArray buffer(1024*1024,Qt::Uninitialized);
    while(true){context.checkpoint();const auto count=f.read(buffer.data(),buffer.size());if(count<0)throw BackendError(DarkerLab::tr("读取文件失败：", "Failed to read file: ")+path+DarkerLab::tr("；", "; ")+f.errorString());if(!count)break;h.addData(QByteArrayView(buffer.constData(),count));}
    const auto hash=QString::fromLatin1(h.result().toHex());
    if(digests)digests->insert(key,hash);
    return hash;
}
QString sha256(const QByteArray& data){return QString::fromLatin1(QCryptographicHash::hash(data,QCryptographicHash::Sha256).toHex());}
QByteArray readBytes(const QString& path){QFile f(path);if(!f.open(QIODevice::ReadOnly))throw BackendError(DarkerLab::tr("无法读取文件：", "Could not read file: ")+path+DarkerLab::tr("；", "; ")+f.errorString());const auto data=f.readAll();if(f.error()!=QFileDevice::NoError)throw BackendError(DarkerLab::tr("文件读取失败：", "File read failed: ")+path);return data;}
QJsonObject readJson(const QString& path){QJsonParseError error;const auto document=QJsonDocument::fromJson(readBytes(path),&error);if(error.error!=QJsonParseError::NoError||!document.isObject())throw BackendError(DarkerLab::tr("配置文件格式不正确：%1；%2", "Invalid configuration file: %1; %2").arg(path,error.errorString()));return document.object();}
void writeBytes(const QString& path,const QByteArray& bytes){rejectReparsePoints(path);if(!QDir().mkpath(QFileInfo(path).absolutePath()))throw BackendError(DarkerLab::tr("无法创建目录：", "Could not create directory: ")+QFileInfo(path).absolutePath());QSaveFile f(path);f.setDirectWriteFallback(false);if(!f.open(QIODevice::WriteOnly)||f.write(bytes)!=bytes.size()||!f.commit())throw BackendError(DarkerLab::tr("文件写入失败，请检查磁盘空间和权限：", "File write failed; check disk space and permissions: ")+path+DarkerLab::tr("；", "; ")+f.errorString());}
void writeJson(const QString& path,const QJsonObject& object){writeBytes(path,QJsonDocument(object).toJson(QJsonDocument::Compact));}
void copyFile(const QString& source,const QString& target,const OperationContext& context){if(samePath(source,target))return;rejectReparsePoints(source);rejectReparsePoints(target);QFile in(source);if(!in.open(QIODevice::ReadOnly))throw BackendError(DarkerLab::tr("无法读取复制源：", "Could not read the copy source: ")+source+DarkerLab::tr("；", "; ")+in.errorString());if(!QDir().mkpath(QFileInfo(target).absolutePath()))throw BackendError(DarkerLab::tr("无法创建目标目录：", "Could not create the target directory: ")+target);QSaveFile out(target);out.setDirectWriteFallback(false);if(!out.open(QIODevice::WriteOnly))throw BackendError(DarkerLab::tr("无法写入：", "Could not write: ")+target+DarkerLab::tr("；", "; ")+out.errorString());QByteArray buffer(1024*1024,Qt::Uninitialized);while(true){context.checkpoint();const auto n=in.read(buffer.data(),buffer.size());if(n<0)throw BackendError(DarkerLab::tr("复制源读取失败：", "Failed to read the copy source: ")+source);if(!n)break;if(out.write(buffer.constData(),n)!=n)throw BackendError(DarkerLab::tr("复制目标写入失败：", "Failed to write the copy target: ")+target);}context.checkpoint();if(!out.commit())throw BackendError(DarkerLab::tr("复制文件保存失败，请检查磁盘空间和权限：", "Failed to save the copied file; check disk space and permissions: ")+target+DarkerLab::tr("；", "; ")+out.errorString());}
qint64 directoryBytes(const QString& path,const OperationContext& context){qint64 total=0;if(path.isEmpty()||!QFileInfo(path).isDir())return total;rejectReparsePoints(path);QDirIterator it(path,QDir::Files|QDir::Dirs|QDir::NoDotAndDotDot|QDir::Hidden|QDir::System,QDirIterator::Subdirectories);while(it.hasNext()){context.checkpoint();it.next();const auto info=it.fileInfo();rejectReparsePoints(info.absoluteFilePath());if(info.isFile()){if(total>std::numeric_limits<qint64>::max()-info.size())throw BackendError(DarkerLab::tr("游戏目录太大，无法复制。", "The game folder is too large to copy."));total+=info.size();}}return total;}
void copyDirectory(const QString& source,const QString& target,const OperationContext& context){if(samePath(source,target)||isUnder(target,source)||isUnder(source,target))throw BackendError(DarkerLab::tr("原版目录和训练副本不能相同或互相包含。", "The original folder and training copy must not be the same or contain each other."));rejectReparsePoints(source);rejectReparsePoints(target);const auto total=directoryBytes(source,context);qint64 done=0;QDirIterator it(source,QDir::Files|QDir::Dirs|QDir::NoDotAndDotDot|QDir::Hidden|QDir::System,QDirIterator::Subdirectories);while(it.hasNext()){context.checkpoint();it.next();const auto info=it.fileInfo();rejectReparsePoints(info.absoluteFilePath());const auto relative=QDir(source).relativeFilePath(info.absoluteFilePath());const auto parts=relative.split(u'/');bool skip=false;for(const auto& part:parts)if(QStringList{QStringLiteral("Saved"),QStringLiteral("Logs"),QStringLiteral("CrashReports"),QStringLiteral(".git")}.contains(part,Qt::CaseInsensitive)){skip=true;break;}if(skip||relative.endsWith(QStringLiteral(".log"),Qt::CaseInsensitive)||relative.endsWith(QStringLiteral(".dmp"),Qt::CaseInsensitive)||info.fileName().compare(QStringLiteral("DarkerLab.Launcher.exe"),Qt::CaseInsensitive)==0)continue;const auto destination=QDir(target).filePath(relative);if(info.isDir()){if(!QDir().mkpath(destination))throw BackendError(DarkerLab::tr("无法创建副本目录：", "Could not create the copy directory: ")+destination);}else{copyFile(info.absoluteFilePath(),destination,context);done+=info.size();if(context.progress)context.progress(done,total);}}}
QString systemDirectory(){wchar_t text[MAX_PATH+1];const auto length=GetSystemDirectoryW(text,MAX_PATH);if(!length||length>=MAX_PATH)throw BackendError(winError(DarkerLab::tr("无法定位系统目录", "Could not locate the system directory")));return QDir::fromNativeSeparators(QString::fromWCharArray(text,int(length)));}
QString redact(const QString& s){static const QRegularExpression github(QStringLiteral(R"((?:https?://)?(?:[A-Za-z0-9.-]+\.)?(?:github\.com|githubusercontent\.com)[^\s"'<>]*)"),QRegularExpression::CaseInsensitiveOption);QString text=s;text.replace(github,DarkerLab::tr("[地址已隐藏]", "[address hidden]"));text.replace(QRegularExpression(QStringLiteral("(?i)(DARKERLAB_CONTROL_TOKEN[=: ]+)[a-f0-9]{32,}")),DarkerLab::tr("\\1[已隐藏]", "\\1[hidden]"));return text;}
QString tail(const QString& path,int lines){QFile f(path);if(!f.open(QIODevice::ReadOnly))return DarkerLab::tr("[缺失或不可读取] ", "[missing or unreadable] ")+path;if(f.size()>512*1024)f.seek(f.size()-512*1024);const auto all=QString::fromUtf8(f.readAll()).split(u'\n');return all.mid(std::max(qsizetype(0),all.size()-lines)).join(u'\n');}
QJsonArray profiles(const QString& root){const auto registry=Config::readGame(root);if(!registry.value(QStringLiteral("profiles")).isArray())throw BackendError(DarkerLab::tr("版本配置文件不完整", "The profile table is missing the profiles array"));return registry.value(QStringLiteral("profiles")).toArray();}
QString finalHash(const QJsonObject& p){return StartupPolicy::resolveFinalRuntimeProfileHash(p.value(QStringLiteral("gameVersion")).toString(),p.value(QStringLiteral("gameExeSha256")).toString(),p.value(QStringLiteral("trainingPatch")).toObject().value(QStringLiteral("afterSha256")).toString(),p.value(QStringLiteral("ironShieldPatch")).toObject().value(QStringLiteral("afterSha256")).toString());}
QStringList patchedHashes(const QJsonArray& ps){QStringList hashes;for(const auto& v:ps){const auto p=v.toObject();if(p.value(QStringLiteral("status")).toString()!=QStringLiteral("supported"))continue;for(const auto& key:{QStringLiteral("trainingPatch"),QStringLiteral("ironShieldPatch")}){const auto h=p.value(key).toObject().value(QStringLiteral("afterSha256")).toString();if(!h.isEmpty())hashes<<h;}const auto variant=p.value(QStringLiteral("runtimeVariant")).toString();if(variant==QStringLiteral("noac-training-copy")||variant==QStringLiteral("final-noac-output"))hashes<<p.value(QStringLiteral("gameExeSha256")).toString();}hashes.removeDuplicates();return hashes;}
QJsonObject findProfile(const QJsonArray& ps,const QString& dir,const OperationContext& context){const auto exe=exePath(dir);if(dir.isEmpty()||!QFileInfo::exists(exe))return {};const auto hash=sha256(exe,context);const auto bytes=QFileInfo(exe).size();QJsonObject match;QString version;for(const auto& v:ps){const auto p=v.toObject();if(p.value(QStringLiteral("status")).toString()!=QStringLiteral("supported"))continue;const auto expected=qint64(p.value(QStringLiteral("gameExeBytes")).toDouble());if(expected>0&&expected!=bytes)continue;bool matched=p.value(QStringLiteral("gameExeSha256")).toString().compare(hash,Qt::CaseInsensitive)==0;for(const auto& name:{QStringLiteral("trainingPatch"),QStringLiteral("ironShieldPatch")})matched=matched||p.value(name).toObject().value(QStringLiteral("afterSha256")).toString().compare(hash,Qt::CaseInsensitive)==0;for(const auto& file:p.value(QStringLiteral("integrityFiles")).toArray()){const auto f=file.toObject();if(f.value(QStringLiteral("path")).toString().endsWith(QStringLiteral("/DungeonCrawler.exe"),Qt::CaseInsensitive))matched=matched||f.value(QStringLiteral("sha256")).toString().compare(hash,Qt::CaseInsensitive)==0;}if(!matched)continue;const auto current=p.value(QStringLiteral("gameVersion")).toString();if(current.isEmpty()||(!version.isEmpty()&&current!=version))throw BackendError(DarkerLab::tr("游戏版本无法唯一确认，请点击“安装修复”：", "Could not uniquely identify the game version; click Install/Repair: ")+hash);version=current;if(match.isEmpty()||p.value(QStringLiteral("gameExeSha256")).toString().compare(hash,Qt::CaseInsensitive)==0)match=p;}return match;}
QStringList missingGameRuntime(const QString& target){QStringList missing;for(const auto& relative:{QStringLiteral("Engine/Binaries/Win64/EOSSDK-Win64-Shipping.dll"),QStringLiteral("Engine/Binaries/ThirdParty/DbgHelp/dbghelp.dll"),QStringLiteral("Engine/Binaries/ThirdParty/Ogg/Win64/VS2015/libogg_64.dll"),QStringLiteral("Engine/Binaries/ThirdParty/Vorbis/Win64/VS2015/libvorbis_64.dll"),QStringLiteral("Engine/Binaries/ThirdParty/Vorbis/Win64/VS2015/libvorbisfile_64.dll")})if(!QFileInfo::exists(QDir(target).filePath(relative)))missing<<relative;if(QDir(QDir(target).filePath(QStringLiteral("DungeonCrawler/Content/Paks"))).entryList({QStringLiteral("*.pak"),QStringLiteral("*.ucas")},QDir::Files).isEmpty())missing<<QStringLiteral("DungeonCrawler/Content/Paks/*.pak|*.ucas");return missing;}
QStringList startupFiles(const QString& root,const QString& group){
    if(group!=QStringLiteral("root")&&group!=QStringLiteral("game"))throw BackendError(DarkerLab::tr("未知的启动文件分组：", "Unknown startup file group: ")+group);
    const auto startup=Config::readSoftware(root).value(QStringLiteral("startup")).toObject();
    const auto values=startup.value(group).toArray();
    if(values.isEmpty())throw BackendError(DarkerLab::tr("software.json 缺少 startup.%1 清单", "software.json is missing startup.%1").arg(group));
    QStringList files;
    for(const auto& value:values){
        const auto relative=QDir::fromNativeSeparators(value.toString()).trimmed();
        if(relative.isEmpty()||QDir::isAbsolutePath(relative)||relative.contains(u':')||relative.startsWith(u'/')||relative.split(u'/').contains(QStringLiteral("..")))throw BackendError(DarkerLab::tr("启动文件路径不安全：", "Unsafe startup path: ")+relative);
        if(files.contains(relative,Qt::CaseInsensitive))throw BackendError(DarkerLab::tr("启动文件路径重复：", "Duplicate startup path: ")+relative);
        files<<relative;
    }
    return files;
}
QStringList missingRuntime(const QString& root){QStringList missing;for(const auto& relative:startupFiles(root,QStringLiteral("root")))if(!QFileInfo::exists(QDir(root).filePath(relative)))missing<<relative;return missing;}
bool isAdministrator(){SID_IDENTIFIER_AUTHORITY authority=SECURITY_NT_AUTHORITY;PSID sid=nullptr;BOOL member=FALSE;if(!AllocateAndInitializeSid(&authority,2,SECURITY_BUILTIN_DOMAIN_RID,DOMAIN_ALIAS_RID_ADMINS,0,0,0,0,0,0,&sid))return false;CheckTokenMembership(nullptr,sid,&member);FreeSid(sid);return member!=FALSE;}
ProcessResult runProcess(const QString& exe,const QStringList& args,const QString& directory,const OperationContext& context,int timeout){QProcess p;p.setWorkingDirectory(directory);p.setProcessChannelMode(QProcess::MergedChannels);p.start(exe,args);if(!p.waitForStarted(5000))throw BackendError(DarkerLab::tr("无法启动：%1；%2", "Could not start: %1; %2").arg(exe,p.errorString()));QElapsedTimer timer;timer.start();QString output;try{while(!p.waitForFinished(100)){context.checkpoint();output+=QString::fromLocal8Bit(p.readAll());if(timer.elapsed()>timeout)throw BackendError(DarkerLab::tr("进程执行超时：", "Process execution timed out: ")+exe);}output+=QString::fromLocal8Bit(p.readAll());if(p.exitStatus()!=QProcess::NormalExit)throw BackendError(DarkerLab::tr("进程异常退出：%1；%2", "Process exited abnormally: %1; %2").arg(exe,output));return {p.exitCode(),output};}catch(...){p.kill();p.waitForFinished(5000);throw;}}
int runElevated(const QString& exe,const QStringList& args,const QString& directory,const OperationContext& context,int timeout){const auto native=QDir::toNativeSeparators(exe);const auto params=commandLine(args);const auto cwd=QDir::toNativeSeparators(directory);SHELLEXECUTEINFOW info{};info.cbSize=sizeof(info);info.fMask=SEE_MASK_NOCLOSEPROCESS|SEE_MASK_NOASYNC;info.lpVerb=L"runas";info.lpFile=reinterpret_cast<LPCWSTR>(native.utf16());info.lpParameters=reinterpret_cast<LPCWSTR>(params.utf16());info.lpDirectory=reinterpret_cast<LPCWSTR>(cwd.utf16());info.nShow=SW_HIDE;if(!ShellExecuteExW(&info))throw BackendError(GetLastError()==ERROR_CANCELLED?DarkerLab::tr("用户取消了管理员权限请求", "User cancelled the administrator permission request"):winError(DarkerLab::tr("无法启动管理员辅助程序", "Could not start the administrator helper")));Handle process(info.hProcess);QElapsedTimer timer;timer.start();while(WaitForSingleObject(process.h,100)==WAIT_TIMEOUT){context.checkpoint();if(timer.elapsed()>timeout)throw BackendError(DarkerLab::tr("等待管理员辅助程序超时", "Timed out waiting for the administrator helper"));}DWORD code=0;if(!GetExitCodeProcess(process.h,&code))throw BackendError(winError(DarkerLab::tr("无法读取管理员程序退出码", "Could not read the administrator program exit code")));return int(code);}
QList<ProcessInfo> processes(){QList<ProcessInfo> list;Handle snap(CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS,0));if(snap.h==INVALID_HANDLE_VALUE)throw BackendError(winError(DarkerLab::tr("无法枚举进程", "Could not enumerate processes")));PROCESSENTRY32W entry{};entry.dwSize=sizeof(entry);if(!Process32FirstW(snap.h,&entry))return list;do{Handle p(OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION,FALSE,entry.th32ProcessID));if(!p.h)continue;wchar_t path[32768];DWORD size=32768;if(QueryFullProcessImageNameW(p.h,0,path,&size))list.append({entry.th32ProcessID,QDir::fromNativeSeparators(QString::fromWCharArray(path,int(size))),QString::fromWCharArray(entry.szExeFile)});}while(Process32NextW(snap.h,&entry));return list;}
bool processAlive(quint32 pid){if(!pid)return false;Handle h(OpenProcess(SYNCHRONIZE,FALSE,pid));return h.h&&WaitForSingleObject(h.h,0)==WAIT_TIMEOUT;}
quint32 launchProcess(const QString& exe,const QStringList& args,const QString& directory,const QProcessEnvironment& env,const QString& logFile){rejectReparsePoints(exe);QString command=quoted(QDir::toNativeSeparators(exe));if(!args.isEmpty())command+=u' '+commandLine(args);QStringList keys=env.keys();keys.sort(Qt::CaseInsensitive);QString block;for(const auto& key:keys)block+=key+u'='+env.value(key)+QChar(0);block+=QChar(0);STARTUPINFOW si{};si.cb=sizeof(si);Handle output;bool inherit=false;Handle input;if(!logFile.isEmpty()){QDir().mkpath(QFileInfo(logFile).absolutePath());SECURITY_ATTRIBUTES security{sizeof(security),nullptr,TRUE};const auto path=QDir::toNativeSeparators(logFile);output.h=CreateFileW(reinterpret_cast<LPCWSTR>(path.utf16()),FILE_APPEND_DATA,FILE_SHARE_READ|FILE_SHARE_WRITE,&security,OPEN_ALWAYS,FILE_ATTRIBUTE_NORMAL,nullptr);if(output.h==INVALID_HANDLE_VALUE)throw BackendError(winError(DarkerLab::tr("无法创建进程日志：", "Could not create the process log: ")+logFile));si.dwFlags=STARTF_USESTDHANDLES;si.hStdOutput=output.h;si.hStdError=output.h;input.h=CreateFileW(L"NUL",GENERIC_READ,FILE_SHARE_READ|FILE_SHARE_WRITE,&security,OPEN_EXISTING,FILE_ATTRIBUTE_NORMAL,nullptr);if(input.h==INVALID_HANDLE_VALUE)throw BackendError(winError(DarkerLab::tr("无法打开进程标准输入", "Could not open the process stdin")));si.hStdInput=input.h;inherit=true;}PROCESS_INFORMATION process{};auto nativeExe=QDir::toNativeSeparators(exe);auto cwd=QDir::toNativeSeparators(directory);if(!CreateProcessW(reinterpret_cast<LPCWSTR>(nativeExe.utf16()),reinterpret_cast<LPWSTR>(command.data()),nullptr,nullptr,inherit?TRUE:FALSE,CREATE_UNICODE_ENVIRONMENT|CREATE_NO_WINDOW,block.data(),reinterpret_cast<LPCWSTR>(cwd.utf16()),&si,&process))throw BackendError(winError(DarkerLab::tr("无法启动：", "Could not start: ")+exe));CloseHandle(process.hThread);CloseHandle(process.hProcess);return process.dwProcessId;}
void cleanupOwned(const QString& root,const QString& target,const OperationContext& context){const QStringList names{QStringLiteral("DungeonCrawler.exe"),QStringLiteral("Tavern.exe"),QStringLiteral("TavernDart.exe"),QStringLiteral("TavernWorker.exe")};OperationContext cleanup=context;cleanup.cancelled.reset();for(const auto& p:processes()){if(p.pid==GetCurrentProcessId())continue;if(names.contains(p.name,Qt::CaseInsensitive)&&isUnder(p.image,target))killOwnedProcess(p,cleanup);}}
void ensureWfp(const QString& root,const QString& target,const OperationContext& context){const auto helper=QDir(root).filePath(QStringLiteral("src/build/output/network-policy/network_policy.exe"));if(!QFileInfo::exists(helper)||!QFileInfo(target).isDir())throw BackendError(DarkerLab::tr("启动组件缺失，请点击“安装修复”；如果仍然失败，请使用完整发布包。", "A startup component is missing; click Install/Repair. If it still fails, use the complete release package."));auto expectedHelper=[&]{const auto path=QDir(root).filePath(QStringLiteral("manifest.json"));if(!QFileInfo::exists(path))return QString();const auto manifest=readJson(path);for(const auto& value:manifest.value(QStringLiteral("files")).toArray()){const auto file=value.toObject();const auto relative=file.value(QStringLiteral("path")).toString();if(relative.compare(QStringLiteral("src/build/output/network-policy/network_policy.exe"),Qt::CaseInsensitive)==0)return file.value(QStringLiteral("sha256")).toString().toLower();}return QString();};const auto expected=expectedHelper();if(!expected.isEmpty()&&sha256(helper,context).compare(expected,Qt::CaseInsensitive)!=0)throw BackendError(DarkerLab::tr("管理员辅助程序哈希不匹配，已拒绝提权", "The elevation helper hash does not match; refusing elevation"));const auto marker=QDir(target).filePath(QStringLiteral(".darkerlab-wfp-coverage"));const bool elevated=isAdministrator();const QStringList verify{QStringLiteral("--verify"),QStringLiteral("--game-root"),target};if(elevated){const auto result=runProcess(helper,verify,root,context);if(result.exitCode==0){writeBytes(marker,QDateTime::currentDateTimeUtc().toString(Qt::ISODate).toUtf8());if(context.log)context.log(DarkerLab::tr("网络规则检查通过：本副本程序已隔离", "Network rule check passed: this copy's programs are isolated"));return;}}else if(QFileInfo::exists(marker)){if(context.log)context.log(DarkerLab::tr("使用已记录的网络隔离覆盖，跳过重复管理员校验", "Using recorded network isolation coverage; skipping repeated administrator verification"));return;}const QStringList args{QStringLiteral("--install"),QStringLiteral("--game-root"),target};if(context.log)context.log(DarkerLab::tr("网络规则不完整，正在请求管理员权限修复", "Network rules are incomplete; requesting administrator permission to repair"));const int code=elevated?runProcess(helper,args,root,context).exitCode:runElevated(helper,args,root,context);if(code!=0)throw BackendError(DarkerLab::tr("网络规则设置失败，游戏没有启动。请重新打开启动器，并在 Windows 提示时允许管理员权限。", "Network rule setup failed and the game was not started. Reopen the launcher and allow administrator permission when Windows asks."));if(!elevated&&!expected.isEmpty()&&sha256(helper,context).compare(expected,Qt::CaseInsensitive)!=0)throw BackendError(DarkerLab::tr("管理员辅助程序在执行后发生变化，已拒绝继续", "The elevation helper changed after execution; refusing to continue"));const int verified=elevated?runProcess(helper,verify,root,context).exitCode:runElevated(helper,verify,root,context);if(verified!=0)throw BackendError(DarkerLab::tr("网络规则设置没有生效，游戏没有启动。请重新启动电脑后重试；如果仍然失败，请联系支持人员。", "Network rules did not take effect and the game was not started. Restart the computer and try again; if it still fails, contact support."));writeBytes(marker,QDateTime::currentDateTimeUtc().toString(Qt::ISODate).toUtf8());if(context.log)context.log(DarkerLab::tr("网络规则已设置并重新检查", "Network rules were applied and re-checked"));}
bool probeTrainingBridge(int timeout,quint32 expectedPid){const wchar_t* name=L"\\\\.\\pipe\\DarkerLabTrainingV2";if(!WaitNamedPipeW(name,DWORD(timeout)))return false;Handle pipe(CreateFileW(name,GENERIC_READ|GENERIC_WRITE,0,nullptr,OPEN_EXISTING,FILE_FLAG_OVERLAPPED,nullptr));if(pipe.h==INVALID_HANDLE_VALUE)return false;if(expectedPid){ULONG pid=0;if(!GetNamedPipeServerProcessId(pipe.h,&pid)||pid!=expectedPid)return false;}Handle event(CreateEventW(nullptr,TRUE,FALSE,nullptr));if(!event.h)return false;auto transfer=[&](bool writing,char* buffer,DWORD bytes,DWORD& transferred){ResetEvent(event.h);OVERLAPPED ov{};ov.hEvent=event.h;const BOOL ok=writing?WriteFile(pipe.h,buffer,bytes,&transferred,&ov):ReadFile(pipe.h,buffer,bytes,&transferred,&ov);if(ok)return true;if(GetLastError()!=ERROR_IO_PENDING)return false;if(WaitForSingleObject(event.h,DWORD(timeout))!=WAIT_OBJECT_0){CancelIoEx(pipe.h,&ov);GetOverlappedResult(pipe.h,&ov,&transferred,TRUE);return false;}return GetOverlappedResult(pipe.h,&ov,&transferred,FALSE)!=FALSE;};char ping[]="PING\n";DWORD size=0;if(!transfer(true,ping,5,size)||size!=5)return false;QByteArray response;QElapsedTimer timer;timer.start();while(timer.elapsed()<timeout&&response.size()<128){char buffer[128];if(!transfer(false,buffer,sizeof(buffer),size)||size==0)return false;response.append(buffer,size);if(response.contains('\n'))return response.trimmed()==QByteArrayLiteral("PONG");}return false;}
void ensureVcRuntime(const QString& root,const QString& target,const OperationContext& context){auto status=VcRuntimeChecker::check(target);if(status.ready)return;auto installer=VcRuntimeChecker::findInstaller(root);if(installer.isEmpty()){installer=QDir(QStandardPaths::writableLocation(QStandardPaths::TempLocation)).filePath(QStringLiteral("DarkerLab/update/VC_redist.x64.exe"));if(context.log)context.log(DarkerLab::tr("正在从微软官方源下载游戏运行库", "Downloading the game runtime from Microsoft's official source"));Updater::download(QUrl(QStringLiteral("https://aka.ms/vs/17/release/vc_redist.x64.exe")),installer,{},-1,context,300000);}Updater::verifyAuthenticode(installer,QStringLiteral("Microsoft"));const int code=runElevated(installer,{QStringLiteral("/install"),QStringLiteral("/quiet"),QStringLiteral("/norestart")},root,context,180000);if(code!=0&&code!=3010&&code!=1638)throw BackendError(DarkerLab::tr("游戏运行库安装失败，请重新启动电脑后重试；如果仍然失败，请联系支持人员。", "Game runtime installation failed. Restart the computer and try again; if it still fails, contact support."));status=VcRuntimeChecker::check(target);if(!status.ready)throw BackendError(DarkerLab::tr("游戏运行库安装后仍不完整，请重新启动电脑后重试；如果仍然失败，请联系支持人员。", "The game runtime is still incomplete. Restart the computer and try again; if it still fails, contact support."));if(context.log)context.log(DarkerLab::tr("游戏运行库安装完成并已重新检查", "Game runtime installed and re-checked"));}
QString diagnostic(const QString& root,const QString& target,const QString& reason,const QString& checks,const OperationContext& context){QString text=DarkerLab::tr("DarkerLab 启动修复日志\n时间：%1\n根目录：%2\n副本：%3\n原因：%4\n\n启动前静态检查（不代表运行态通过；运行态结果见失败阶段与下方日志）\n%5\n", "DarkerLab startup repair log\nTime: %1\nRoot: %2\nCopy: %3\nReason: %4\n\nPreflight static checks (not proof of runtime success; see the failed stage and logs below)\n%5\n").arg(QDateTime::currentDateTime().toString(Qt::ISODateWithMs),root,target,reason,checks);const auto exe=exePath(target);if(QFileInfo::exists(exe))text+=DarkerLab::tr("游戏SHA256：", "Game SHA256: ")+sha256(exe)+u'\n';const auto proxyOriginal=QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/dwmapi_orig.dll"));text+=QStringLiteral("dwmapi_orig.dll exists=%1 bytes=%2\n").arg(QFileInfo::exists(proxyOriginal)).arg(QFileInfo(proxyOriginal).size());QStringList paths{QDir(root).filePath(QStringLiteral("runtime/launcher.log")),QDir(root).filePath(QStringLiteral("runtime/server.log")),QDir(root).filePath(QStringLiteral("runtime/logs/offline-lobby.log")),QDir(root).filePath(QStringLiteral("runtime/ui.log")),QDir(root).filePath(QStringLiteral("runtime/gameinfo-fallback-status.txt")),QDir(root).filePath(QStringLiteral("runtime/ai-diagnostic.log")),QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss/UE4SS.log")),QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss-delay.log")),QDir(target).filePath(QStringLiteral("DungeonCrawler/Binaries/Win64/ue4ss/Mods/TrainingCamp/panel-native.log")),QDir(qEnvironmentVariable("LOCALAPPDATA")).filePath(QStringLiteral("DungeonCrawler/Saved/Logs/DungeonCrawler.log"))};{const QDir sessions(QDir(root).filePath(QStringLiteral("runtime/sessions")));const auto entries=sessions.entryInfoList(QDir::Dirs|QDir::NoDotAndDotDot,QDir::Time);if(!entries.isEmpty())paths<<QDir(entries.first().absoluteFilePath()).filePath(QStringLiteral("timeline.log"));}for(const auto& path:paths)text+=QStringLiteral("\n===== %1 =====\n%2\n").arg(path,tail(path,500));QDirIterator crashes(QDir(qEnvironmentVariable("LOCALAPPDATA")).filePath(QStringLiteral("DungeonCrawler/Saved/Crashes")),QDir::Dirs|QDir::NoDotAndDotDot);QString latest;QDateTime date;while(crashes.hasNext()){crashes.next();if(crashes.fileInfo().lastModified()>date){latest=crashes.filePath();date=crashes.fileInfo().lastModified();}}text+=DarkerLab::tr("\n最近崩溃目录：", "\nLatest crash directory: ")+(latest.isEmpty()?DarkerLab::tr("无（Crashes 目录为空或不存在）", "none (Crashes directory is empty or missing)"):latest+QStringLiteral(" (")+date.toString(Qt::ISODate)+u')');const auto path=QDir(root).filePath(QStringLiteral("runtime/DarkerLab.txt"));QDir().mkpath(QFileInfo(path).absolutePath());QFile snapshot(path);if(!snapshot.open(QIODevice::WriteOnly|QIODevice::Append))throw BackendError(DarkerLab::tr("无法写入统一日志：", "Could not write the unified log: ")+path);snapshot.write(QStringLiteral("\n\n===== 诊断快照 / DIAGNOSTIC SNAPSHOT =====\n").toUtf8()+redact(text).toUtf8()+QByteArrayLiteral("\n"));if(context.log)context.log(DarkerLab::tr("诊断快照已写入统一日志：", "Diagnostic snapshot written to the unified log: ")+path);return path;}
}
}
