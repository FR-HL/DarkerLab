#include "backend_adapter.h"
#include "backend_support.h"
#include "i18n.h"
#include "payload_store.h"
#include <QtConcurrent/QtConcurrentRun>
#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QUrl>
#include <shellapi.h>
using namespace DarkerLab;
using namespace DarkerLab::BackendSupport;
namespace {
QJsonObject stateJson(const TrainingState& state) { QJsonObject out; for(auto it=state.cbegin();it!=state.cend();++it)out.insert(it.key(),it.value()); return out; }
QJsonArray readLoadouts(const QString& root){
    const auto document=BackendSupport::readJson(QDir(root).filePath(QStringLiteral("src/mod/adapt/loadouts.json")));
    const auto rows=document.value(QStringLiteral("loadouts")).toArray();
    if(document.value(QStringLiteral("schema")).toInt()!=1||rows.isEmpty())
        throw BackendError(QStringLiteral("适配 loadouts.json 无效"));
    for(const auto& value:rows){
        const auto row=value.toObject();
        for(const auto* key:{"nameZh","nameEn","classNameZh","classNameEn","classId","primary"})
            if(row.value(QLatin1String(key)).toString().trimmed().isEmpty())
                throw BackendError(QStringLiteral("适配 loadouts.json 缺少字段：")+QLatin1String(key));
        if(row.value(QStringLiteral("gear")).toArray().size()!=12)
            throw BackendError(QStringLiteral("适配 loadouts.json 装备槽必须为 12 个"));
    }
    return rows;
}
const QStringList models={"panel-monsters.tsv","panel-classes.tsv","panel-boss-rooms.tsv","panel-items.tsv","panel-property-pools.tsv","panel-abilities-all.tsv","panel-abilities.tsv","panel-ability-slots.tsv","panel-equipment.tsv"};
QString checkedText(const QJsonObject& params,const char* key,int max=65536) { const auto value=params.value(QLatin1String(key));if(!value.isString()||value.toString().size()>max)throw BackendError(QStringLiteral("请求参数无效：")+QLatin1String(key));return value.toString(); }
bool localDrive(const QString& root){
    if(root.size()!=3||!root[0].isLetter()||root[1]!=u':'||root[2]!=u'/')return false;
    const auto native=QDir::toNativeSeparators(root);
    const auto type=GetDriveTypeW(reinterpret_cast<LPCWSTR>(native.utf16()));
    return type==DRIVE_FIXED||type==DRIVE_REMOVABLE;
}
QJsonObject listDirectories(const QString& path,bool initial){
    QJsonArray entries;
    if(path.isEmpty()){
        for(const auto& drive:QDir::drives())if(localDrive(drive.absoluteFilePath()))
            entries.append(QJsonObject{{"name",QDir::toNativeSeparators(drive.absoluteFilePath())},{"path",drive.absoluteFilePath()}});
        return {{"path",""},{"parent",""},{"entries",entries}};
    }
    const auto normalized=QDir::fromNativeSeparators(path);
    if(!localDrive(normalized.left(3))||normalized.indexOf(u':',2)!=-1||normalized.contains(QChar(0))){
        if(initial)return listDirectories({},false);
        throw BackendError(DarkerLab::tr("只能浏览本机文件夹。","Only local folders can be browsed."));
    }
    QDir dir(QDir::cleanPath(normalized));
    if(initial)while(!dir.exists()&&!dir.isRoot())dir.setPath(QFileInfo(dir.absolutePath()).absolutePath());
    if(!dir.exists()||!dir.isReadable())throw BackendError(DarkerLab::tr("此文件夹不存在或无法读取。","This folder does not exist or cannot be read."));
    try{rejectReparsePoints(dir.absolutePath());}catch(const BackendError&){if(initial)return listDirectories({},false);throw;}
    for(const auto& child:dir.entryInfoList(QDir::Dirs|QDir::NoDotAndDotDot|QDir::NoSymLinks,QDir::Name|QDir::IgnoreCase))
        entries.append(QJsonObject{{"name",child.fileName()},{"path",child.absoluteFilePath()}});
    return {{"path",dir.absolutePath()},{"parent",dir.isRoot()?QString():QFileInfo(dir.absolutePath()).absolutePath()},{"entries",entries}};
}
}
BackendAdapter::BackendAdapter(const QString& root,HWND window):backend_(root,nullptr,true),resources_(root),offline_(root,resources_),dataStore_(root),profile_(Config::readProfile(root)),loadouts_(readLoadouts(root)),root_(root),window_(window) {
    {
        QString dbError;
        if(!dataStore_.open(&dbError)){
            const auto line=QStringLiteral("[%1] SQLite 数据库初始化失败：%2").arg(QDateTime::currentDateTime().toString(Qt::ISODateWithMs),redact(dbError));
            QFile log(QDir(root_).filePath("runtime/launcher.log"));
            if(log.open(QIODevice::WriteOnly|QIODevice::Append))log.write((line+u'\n').toUtf8());
        }
    }
    setUiLanguage(backend_.config().value("Language").toString()=="en"?UiLanguage::English:UiLanguage::Chinese);
    QObject::connect(&backend_,&LauncherBackend::logLine,&context_,[this](const QString& text){event("log",text);});
    QObject::connect(&backend_,&LauncherBackend::statusChanged,&context_,[this](const QString& text){status_=text;event("status",text);});
    QObject::connect(&backend_,&LauncherBackend::checksChanged,&context_,[this](const QVariantList& rows){checks_=QJsonArray::fromVariantList(rows);event("checks",checks_);});
    QObject::connect(&backend_,&LauncherBackend::busyChanged,&context_,[this]{event("busy",busy());});
    QObject::connect(&backend_,&LauncherBackend::operationStageChanged,&context_,[this](const QString& stage){
        if(task_!=Task::None){stage_=stage;publishFlow();}
    });
    QObject::connect(&backend_,&LauncherBackend::operationFinished,&context_,[this](bool ok,const QString& detail){operationFinished(ok,detail);});
    QObject::connect(&backend_,&LauncherBackend::runningChanged,&context_,[this](bool running){
        event("running",running);
        if(!running&&(waiting_||!commands_.isEmpty()||startup_.started()||sequenceActive_))
            stopSequence(tr("训练已停止；已发送操作的结果未知，未重发。","Training stopped; sent command outcomes are unknown and were not retried."));
        else if(sequenceActive_)advance();
    });
    QObject::connect(&backend_,&LauncherBackend::configChanged,&context_,[this](const QJsonObject& config){setUiLanguage(config.value("Language").toString()=="en"?UiLanguage::English:UiLanguage::Chinese);auto payload=config;if(!payload.contains(QStringLiteral("Modules")))payload.insert(QStringLiteral("Modules"),backend_.config().value(QStringLiteral("Modules")));event("config",payload);});
    QObject::connect(&backend_,&LauncherBackend::progressChanged,&context_,[this](qint64 current,qint64 total){event("progress",QJsonObject{{"current",double(current)},{"total",double(total)}});});
    QObject::connect(&backend_,&LauncherBackend::errorOccurred,&context_,[this](const QString& title,const QString& detail){
        if(!startupPreset_.isEmpty())stopSequence({});
        event("error",QJsonObject{{"title",title},{"detail",detail}});
    });
    QObject::connect(&backend_,&LauncherBackend::updateAvailable,&context_,[this](const QString& version,const QString& notes){event("update",QJsonObject{{"version",version},{"notes",notes}});});
    QObject::connect(&bridge_,&TrainingBridge::connectionChanged,&context_,[this](bool value){
        event("connection",value);
        if(value){if(sequenceActive_)advance();return;}
        modelTexts_={};
        // A whole-map reload recreates the pipe while the game process keeps
        // running; advance() owns the reconnect/timeout decision.
        if(backend_.isRunning())return;
        if(waiting_||!commands_.isEmpty()||startup_.started()||sequenceActive_)
            stopSequence(tr("游戏进程已结束；已发送操作的结果未知，未重发。","The game process ended; sent command outcomes are unknown and were not retried."));
    });
    QObject::connect(&bridge_,&TrainingBridge::stateReceived,&context_,[this](const TrainingState& state){
        auto out=stateJson(state);out.insert("pending_commands",bridge_.pendingCommands());event("state",out);
        if(sequenceActive_)advance();
        const auto status=state.value("command_status");
        if(status!="error"&&status!="failed")return;
        const auto id=state.value("command_id");
        const auto failure=state.value("bridge_pid")+u':'+id;
        if(id.toLongLong()<=0||failure==lastLoggedFailure_)return;
        lastLoggedFailure_=failure;
        const auto line=QStringLiteral("[%1] %2 [%3 #%4] %5").arg(QDateTime::currentDateTime().toString(Qt::ISODateWithMs),
            tr("训练失败","Training failed"),state.value("command_kind"),id,redact(state.value("command_error",state.value("raw_action"))));
        QFile log(backend_.unifiedLogPath());
        if(log.open(QIODevice::WriteOnly|QIODevice::Append))log.write((line+u'\n').toUtf8());
        event("log",line);
    });
    QObject::connect(&bridge_,&TrainingBridge::modelReceived,&context_,[this](const QString& name,const QString& text){
        if(modelTexts_.value(name).toString()==text)return;
        modelTexts_.insert(name,text);
        event("model",QJsonObject{{"name",name},{"text",text}});
    });
    QObject::connect(&bridge_,&TrainingBridge::modelUnavailable,&context_,[this](const QString& name){event("modelUnavailable",QJsonObject{{"name",name}});});
    QObject::connect(&bridge_,&TrainingBridge::commandAccepted,&context_,[this](quint32 pid,qint64 id){
        if(waiting_)receipt_={pid,id};
        if(sequenceActive_)advance();
    });
    QObject::connect(&bridge_,&TrainingBridge::commandFailed,&context_,[this](const QString& text){stopSequence(text);});
    QObject::connect(&bridge_,&TrainingBridge::panelToggleRequested,&context_,[this]{event("panelToggle",QJsonValue());});
    QObject::connect(&offline_,&OfflineTraining::catalogReady,&context_,[this](const QJsonObject& catalog){
        catalog_=catalog;catalogArchiveRevision_=offline_.catalogArchiveRevision();
        QElapsedTimer importTimer;importTimer.start();
        QString importError;
        const bool imported=dataStore_.importCatalog(catalog,&importError);
        const qint64 importMs=importTimer.elapsed();
        if(!imported||importMs>=500){
            const auto line=QStringLiteral("[%1] %2 (%3 ms)%4").arg(QDateTime::currentDateTime().toString(Qt::ISODateWithMs),
                imported?QStringLiteral("游戏目录已写入 SQLite"):tr("游戏目录写入 SQLite 失败","Failed to store catalog in SQLite"),
                QString::number(importMs),imported?QString():QStringLiteral(": ")+redact(importError));
            QFile log(QDir(root_).filePath("runtime/launcher.log"));
            if(log.open(QIODevice::WriteOnly|QIODevice::Append))log.write((line+u'\n').toUtf8());
            event("log",line);
        }
        event("catalog",catalog);
        if(task_==Task::Scan)finishFlow();else publishFlow();
    });
    QObject::connect(&offline_,&OfflineTraining::scanFailed,&context_,[this](const QString& text){
        const auto detail=redact(text);
        const auto title=stage_=="scan"?tr("本地资源扫描失败","Local resource scan failed"):tr("加载随包目录失败","Packaged catalog load failed");
        const auto line=title+QStringLiteral(": ")+detail;
        QFile log(QDir(root_).filePath("runtime/launcher.log"));
        if(log.open(QIODevice::WriteOnly|QIODevice::Append))log.write((line+u'\n').toUtf8());
        event("log",line);
        if(task_==Task::Scan)finishFlow(detail);else publishFlow();
        event("error",QJsonObject{{"title",title},{"detail",detail}});
    });
    QObject::connect(&offline_,&OfflineTraining::statusChanged,&context_,[this](const QString& text){event("status",text);});
    QObject::connect(&offline_,&OfflineTraining::progressChanged,&context_,[this](qint64 current,qint64 total){event("scanProgress",QJsonObject{{"current",double(current)},{"total",double(total)}});});
    QObject::connect(&offline_,&OfflineTraining::busyChanged,&context_,[this](bool busy){
        event("scanBusy",busy);
        if(!busy&&task_!=Task::Scan)publishFlow();
    });
    QObject::connect(&updateJob_,&QFutureWatcher<UpdateResult>::finished,&context_,[this]{
        const auto result=updateJob_.result();
        updateCancellation_.reset();event("busy",busy());
        if(!result.error.isEmpty()){event("error",QJsonObject{{"title","更新未完成"},{"detail",result.error}});return;}
        launcherUpdate_=result.launcher;payloadUpdate_=result.payload;restartRequired_|=result.appliedPayload;
        publishFlow();
        status_=result.status;event("status",status_);
        if(launcherUpdate_)event("update",QJsonObject{{"version",launcherUpdate_->version},{"notes",launcherUpdate_->notes}});
        else if(payloadUpdate_)event("update",QJsonObject{{"version",payloadUpdate_->version},{"notes","已验证签名的共享运行文件更新"}});
        else event("update",QJsonValue());
        if(result.exit)QCoreApplication::quit();
    });
}
BackendAdapter::~BackendAdapter(){
    QObject::disconnect(&updateJob_,nullptr,&context_,nullptr);
    if(updateCancellation_)updateCancellation_->store(true);
    updateJob_.waitForFinished();bridge_.stop();dataStore_.close();
}
void BackendAdapter::event(const QString& name,const QJsonValue& value){if(publish)publish({{"type","event"},{"name",name},{"data",value}});}
void BackendAdapter::requireConsent() const {if(!consent_)throw BackendError(QStringLiteral("请先阅读并确认免责声明。"));}
bool BackendAdapter::launchReady() const {
    if(!checksPassed_||restartRequired_)return false;
    const auto cfg=backend_.config();
    return !offline_.isBusy()&&offline_.catalogMatches(cfg.value("Language").toString("zh"))
        &&(catalogArchiveRevision_||samePath(catalog_.value("gameRoot").toString(),SourceLocator::resolveTrainingTargetPath(cfg.value("TargetPath").toString())));
}
QJsonObject BackendAdapter::flow() const {
    return {{"active",task_!=Task::None},{"checked",checksPassed_},{"ready",launchReady()},{"stage",stage_},{"error",flowError_}};
}
void BackendAdapter::publishFlow(){event("flow",flow());}
void BackendAdapter::beginFlow(Task task,const QString& stage){task_=task;stage_=stage;flowError_.clear();publishFlow();}
void BackendAdapter::finishFlow(const QString& error){task_=Task::None;flowError_=error;if(error.isEmpty())stage_.clear();publishFlow();}
void BackendAdapter::scan(bool force){
    if(force)beginFlow(Task::Scan,QStringLiteral("scan"));
    else {task_=Task::Scan;stage_.clear();flowError_.clear();}
    const auto cfg=backend_.config();
    offline_.scan(cfg,cfg.value("Language").toString("zh"),force);
    if(task_==Task::Scan&&!force)finishFlow();
}
void BackendAdapter::operationFinished(bool ok,const QString& detail){
    const auto task=task_;
    if(task==Task::None||task==Task::Scan)return;
    if(!ok){finishFlow(detail);return;}
    if(task==Task::Inspect)initialized_=true;
    if(task==Task::Launch||task==Task::Stop){finishFlow();return;}
    const auto cfg=backend_.config();
    const auto target=SourceLocator::resolveTrainingTargetPath(cfg.value("TargetPath").toString());
    QStringList failures;
    for(const auto& value:checks_){const auto row=value.toObject();if(!row.value("ok").toBool()&&!row.value("neutral").toBool())failures<<row.value("detail").toString();}
    checksPassed_=!target.isEmpty()&&!checks_.isEmpty()&&failures.isEmpty()
        &&QFileInfo::exists(QDir(target).filePath(QStringLiteral(".darkerlab-wfp-coverage")));
    if(task==Task::Prepare){
        if(backend_.isRunning()){finishFlow(tr("请先停止训练营。","Stop the training camp first."));return;}
        if(target.isEmpty()){finishFlow(tr("未找到原版；请在左侧选择原版游戏目录。","Original game not found. Choose its folder on the left."));return;}
        beginFlow(Task::Install,QStringLiteral("copy"));
        backend_.install(rebuild_);return;
    }
    if(task==Task::Install&&!checksPassed_){finishFlow(failures.isEmpty()?tr("安装后检查未通过。","Post-install checks did not pass."):failures.join(u'\n'));return;}
    scan();
}
bool BackendAdapter::busy() const{return backend_.isBusy()||updateJob_.isRunning();}
void BackendAdapter::update(bool apply){
    if(busy()||offline_.isBusy()||task_!=Task::None)throw BackendError("后台任务进行中。");
    if(apply&&backend_.isRunning())throw BackendError("请先停止游戏，再应用更新。");
    if(apply&&!launcherUpdate_&&!payloadUpdate_)throw BackendError("没有可应用的 WebView2 或共享运行文件更新。");
    const auto root=root_,version=backend_.version();
    const auto launcher=launcherUpdate_;
    const auto payload=payloadUpdate_;
    const auto config=backend_.config();
    OperationContext context;context.cancelled=updateCancellation_=std::make_shared<std::atomic_bool>(false);
    status_=apply?QStringLiteral("正在下载并验证更新…"):QStringLiteral("正在查询 WebView2 和共享运行文件更新…");
    event("status",status_);event("busy",true);
    updateJob_.setFuture(QtConcurrent::run([root,version,launcher,payload,config,context,apply]{
        UpdateResult result;
        try{
            if(apply){
                if(launcher){
                    const auto target=Updater::distributionExecutable();
                    const auto download=Updater::downloadUpdate(*launcher,version,context);
                    context.checkpoint();Updater::launchInstaller(download,target,root);
                    result.exit=true;result.status="更新程序已启动。";
                }else{
                    const auto previous=PayloadStore::tryAppliedCache(root,version,context);
                    Updater::applyPayload(*payload,root,previous,context);
                    result.appliedPayload=true;result.status="共享运行文件已更新；重新打开启动器后运行安装修复。";
                }
                return result;
            }
            QStringList errors;bool checked=false;
            try{
                auto candidate=Updater::check(config,version,context);checked=true;
                if(candidate.hasUpdate&&candidate.downloadUrl.fileName()==QString::fromUtf8(DARKERLAB_PRODUCT_NAME)+QStringLiteral("v")+candidate.version+QStringLiteral(".exe")){
                }
            }catch(const BackendError& e){context.checkpoint();errors<<e.text;}
            try{
                auto candidate=Updater::checkPayload(config,root,version,version,context);checked=true;
                if(candidate.hasUpdate)result.payload=std::move(candidate);
            }catch(const BackendError& e){context.checkpoint();errors<<e.text;}
            if(!checked)throw BackendError(errors.join(u'\n'));
            result.status=result.launcher||result.payload?QStringLiteral("有可用更新。"):QStringLiteral("未发现适用于本版本的更新。");
        }catch(const BackendError& e){result.error=e.text;}
        catch(const std::exception& e){result.error=QString::fromUtf8(e.what());}
        return result;
    }));
}
void BackendAdapter::stopSequence(const QString& error){
    const bool active=sequenceActive_;
    sequenceActive_=false;++sequenceGeneration_;connectWaitActive_=false;++connectWaitToken_;
    commands_.clear();waiting_=false;receipt_={};startup_={};applyingStartup_=false;startupPreset_={};
    if(active)event("sequence",false);
    if(!error.isEmpty())event("commandFailed",QJsonObject{{"message",error}});
}
void BackendAdapter::enqueue(QStringList commands){
    if(sequenceActive_)throw BackendError("已有训练操作等待游戏确认。");
    commands_=std::move(commands);sequenceWait_.restart();sequenceActive_=true;event("sequence",true);advance();
}
void BackendAdapter::advance(){
    const auto state=bridge_.state();
    const bool preparing=!startupPreset_.isEmpty()&&!applyingStartup_;
    if(preparing&&startupTime_.elapsed()>StartupPolicy::MaximumTotalStartupSeconds*1000){
        stopSequence(tr("开局未能确认房间和目标职业，未发送预设。","Startup could not confirm the room and requested class; preset commands were not sent."));
        return;
    }
    if(!bridge_.isConnected()){
        // Whole-map reloads recreate the training pipe for a few seconds. Keep
        // the sequence alive while the game process is running so the receipt
        // published after the reload can still settle the command.
        if(backend_.isBusy())return;
        if(!backend_.isRunning()){
            stopSequence(tr("游戏进程已结束；已发送操作的结果未知，未重发。","The game process ended; sent command outcomes are unknown and were not retried."));
            return;
        }
        if(!waiting_&&!preparing&&!connectWaitActive_){
            connectWaitActive_=true;const auto generation=sequenceGeneration_,token=++connectWaitToken_;
            QTimer::singleShot(30000,&context_,[this,generation,token]{
                if(generation!=sequenceGeneration_||!sequenceActive_||!connectWaitActive_||token!=connectWaitToken_)return;
                if(!bridge_.isConnected()&&!backend_.isBusy()&&backend_.isRunning())
                    stopSequence(tr("训练连接未恢复，未发送操作。","The training connection did not recover; the command was not sent."));
            });
        }
        return;
    }
    connectWaitActive_=false;++connectWaitToken_;
    const auto send=[&](const QString& command){
        receipt_={};waiting_=true;commandTime_.restart();const auto generation=sequenceGeneration_,step=++sequenceStep_;
        QTimer::singleShot(130000,&context_,[this,generation,step]{
            if(generation==sequenceGeneration_&&sequenceActive_&&waiting_&&step==sequenceStep_)
                stopSequence(tr("等待游戏响应超时，结果未知；没有重发，也没有继续执行后面的操作。","The game did not respond in time; the outcome is unknown. Nothing was resent or continued."));
        });
        bridge_.send(command);
    };
    if(waiting_){
        // Scene preparation may publish its failure at the 120-second limit.
        using Outcome=DarkerLab::TrainingReceipt::Outcome;
        const auto outcome=receipt_.outcome(state);
        if(outcome==Outcome::Pending)return;
        if(outcome==Outcome::Rejected){
            const auto message=state.value("last_ack_message");
            stopSequence(message.isEmpty()?QStringLiteral("游戏拒绝了训练操作。"):redact(message));return;
        }
        const auto effect=receipt_.effectOutcome(state);
        if(effect==Outcome::Pending)return;
        if(effect==Outcome::Rejected){
            const auto error=state.value("command_effect_error");
            stopSequence(error.isEmpty()?tr("训练未完成，具体原因见「运行日志」。","Training did not complete; see Logs for details."):redact(error));return;
        }
        waiting_=false;
    }
    if(preparing){
        if(bridge_.pendingCommands())return;
        const auto requestedClass=startupPreset_.value("classIndex").toInt();
        using Action=DarkerLab::TrainingStartup::Action;
        switch(startup_.observe(state,requestedClass)){
        case Action::Wait: return;
        case Action::OpenRoom: send(QStringLiteral("room 1"));return;
        case Action::SwitchClass: send(QStringLiteral("career apply %1").arg(requestedClass));return;
        case Action::SessionLost:
            stopSequence(tr("开局期间游戏进程已变更，未发送预设。","The game process changed during startup; preset commands were not sent."));
            return;
        case Action::ApplyPreset: break;
        }
        event("log",QStringLiteral("startup preset equipment=%1 abilities=%2 monster=%3 mode=%4").arg(startupPreset_.value("equipmentCommands").toArray().size()).arg(startupPreset_.value("abilityCommands").toArray().size()).arg(startupPreset_.value("monsterId").toString(),startupPreset_.value("spawnMode").toString()));
        commands_=OfflineTraining::startupCommands(startupPreset_, !QFileInfo::exists(QDir(root_).filePath("runtime/offline/startup-loadout.lua")));applyingStartup_=true;
    }
    if(commands_.isEmpty()){
        const auto kind=state.value("command_effect_kind");
        const auto title=state.value("status_title");
        const auto detail=state.value("command_effect_detail");
        stopSequence({});
        event("receipt",QJsonObject{{"kind",kind},{"title",title},{"detail",detail}});
        return;
    }
    if(state.value("busy")=="1"||bridge_.pendingCommands())return;
    send(commands_.takeFirst());
}
QJsonObject BackendAdapter::snapshot(bool compact) const {
    auto state=stateJson(bridge_.state());state.insert("pending_commands",bridge_.pendingCommands());
    QJsonObject info{{"version",backend_.version()},{"root",root_},{"config",backend_.config()},{"busy",busy()},{"scanBusy",offline_.isBusy()},{"running",backend_.isRunning()},{"connected",bridge_.isConnected()},{"consent",consent_},{"sequence",sequenceActive_},{"state",state},{"status",status_}};
    if(!compact){
        info.insert("checks",checks_);
        info.insert("catalog",catalog_);
        info.insert("models",modelTexts_);
        info.insert("logText",tail(backend_.unifiedLogPath(),500));
    }
    info.insert("flow",flow());
    if(launcherUpdate_)info.insert("update",QJsonObject{{"version",launcherUpdate_->version},{"notes",launcherUpdate_->notes}});
    else if(payloadUpdate_)info.insert("update",QJsonObject{{"version",payloadUpdate_->version},{"notes","已验证签名的共享运行文件更新"}});
    return info;
}
OfflineImage BackendAdapter::imageResource(const QString& relative) {
    if(relative.startsWith(QStringLiteral("item-icons/"))){
        if(catalog_.value("language").toString()!=backend_.config().value("Language").toString("zh")||
            (catalogArchiveRevision_&&catalogArchiveRevision_!=resources_.archiveRevision()))return {};
        return resources_.image(relative);
    }
    return resources_.image(relative);
}
QString BackendAdapter::image(const QString& id) {
    const auto language=backend_.config().value("Language").toString("zh");
    QString relative;
    if(id.startsWith(QStringLiteral("Id_Monster_"),Qt::CaseInsensitive))relative=resources_.imageRelative(id,{});
    else if(catalog_.value("language").toString()==language&&(!catalogArchiveRevision_||catalogArchiveRevision_==resources_.archiveRevision()))
        relative=resources_.imageRelative(id,catalog_.value("itemIcons").toObject(),catalogArchiveRevision_);
    const bool item = relative.startsWith(QStringLiteral("item-icons/"));
    if (!item && !relative.startsWith(QStringLiteral("monster-thumbnails/"))) return {};
    QUrl url;
    url.setScheme(QStringLiteral("https"));
    url.setHost(item ? QStringLiteral("icons.darkerlab.local") : QStringLiteral("monsters.darkerlab.local"));
    url.setPath(relative.mid(relative.indexOf(u'/')), QUrl::DecodedMode);
    return url.toString(QUrl::FullyEncoded);
}
QJsonValue BackendAdapter::request(const QString& method,const QJsonObject& params){
    if(method=="app.snapshot")return snapshot(params.value("compact").toBool(false));
    if(method=="app.modules")return QJsonObject{{"modules",backend_.config().value(QStringLiteral("Modules"))}};
    if(method=="app.consent"){if(!params.value("accepted").toBool())throw BackendError("尚未同意使用声明。");consent_=true;return QJsonObject{{"accepted",true}};}
    if(method=="app.image")return QJsonObject{{"url",image(checkedText(params,"id",512))}};
    if(method=="db.status")return QJsonObject{{"ok",dataStore_.isOpen()},{"schemaVersion",dataStore_.schemaVersion()},{"path",dataStore_.path()},{"catalog",dataStore_.catalogCounts()}};
    if(method=="window.action"){const auto action=checkedText(params,"action",32);if(!QStringList{"minimize","maximize","close","show-training","reload","show-equipment","show-monsters"}.contains(action))throw BackendError("未知窗口操作。");if(windowAction)windowAction(action);return QJsonObject{{"accepted",true}};}
    requireConsent();
    if(method=="solo.summary"){
        QString error;
        QJsonObject result{{"ok",dataStore_.isOpen()},{"schemaVersion",dataStore_.schemaVersion()}};
        const auto characters=dataStore_.soloCharacters(&error);
        result.insert("characterCount",characters.size());
        const auto selectedId=dataStore_.selectedSoloCharacter(&error);
        if(selectedId>0)result.insert("selected",dataStore_.soloCharacter(selectedId,&error));
        result.insert("mapId",dataStore_.getSetting(QStringLiteral("solo.map"),profile_.defaultMap).toString());
        result.insert("difficulty",dataStore_.getSetting(QStringLiteral("solo.difficulty"),profile_.defaultDifficulty).toString());
        result.insert("catalog",dataStore_.catalogCounts(&error));
        if(!error.isEmpty())result.insert("error",redact(error));
        return result;
    }
    if(updateJob_.isRunning()&&(method.startsWith("launcher.")||method=="config.save")&&method!="launcher.cancel")throw BackendError("更新任务进行中。");
    if(restartRequired_&&(method=="launcher.start"||method=="launcher.install"))throw BackendError("请重新打开启动器以加载已验证的更新。");
    if(method=="launcher.initialize"){
        if(!initialized_&&task_==Task::None&&!backend_.isRunning()){beginFlow(Task::Inspect,QStringLiteral("check"));backend_.initialize();}
        bridge_.start();
        return QJsonObject{{"accepted",true}};
    }
    if(method=="config.save"){
        if(!params.value("values").isObject())throw BackendError("设置必须是对象。");const auto values=params.value("values").toObject();
        static const QStringList keys{"SourcePath","TargetPath","LatestSourcePath","LatestTargetPath","TargetPathDefault","AutoDetectSteam","DarkMode","PaperSidebar","Language","UpdateSource","TrainingPreset","soloMode"};
        for(auto it=values.begin();it!=values.end();++it)if(!keys.contains(it.key()))throw BackendError("不允许修改此设置："+it.key());
        if(values.contains("soloMode")&&!values.value("soloMode").isBool())throw BackendError("单机模式开关无效。");
        if(values.contains("soloMode")&&backend_.isRunning())throw BackendError("请先停止游戏，再切换启动模式。");
        if(backend_.isBusy())throw BackendError("后台任务进行中，设置未保存。");
        const bool paths=values.contains("SourcePath")||values.contains("TargetPath")||values.contains("TargetPathDefault");
        if(paths&&(task_!=Task::None||offline_.isBusy()))throw BackendError(tr("请等待当前准备完成后修改目录。","Wait for setup to finish before changing paths."));
        if(values.contains("TargetPathDefault")&&!values.value("TargetPathDefault").isBool())throw BackendError(tr("副本目录模式无效。","Invalid training-copy path mode."));
        for(const auto* key:{"SourcePath","TargetPath","LatestSourcePath","LatestTargetPath"})if(values.contains(key)){
            const auto path=checkedText(values,key,32768);
            if(backend_.isRunning())throw BackendError("请先停止游戏，再修改游戏目录。");
            if(!path.isEmpty()&&!QDir::isAbsolutePath(path))throw BackendError("请输入完整的游戏目录路径。");
        }
        if(values.contains("Language")&&!QStringList{"zh","en"}.contains(values.value("Language").toString()))throw BackendError("不支持此界面语言。");
        if(values.contains("UpdateSource")&&!QStringList{"GitHub"}.contains(values.value("UpdateSource").toString()))throw BackendError("不支持此更新线路。");
        const auto before=backend_.config();backend_.saveConfig(values);const auto config=backend_.config();
        const bool changed=paths&&(before.value("SourcePath")!=config.value("SourcePath")||before.value("TargetPath")!=config.value("TargetPath"));
        if(changed){checksPassed_=false;stage_.clear();flowError_.clear();checks_={};event("checks",checks_);publishFlow();}
        if(values.contains("TrainingPreset")&&config.value("TrainingPreset")!=values.value("TrainingPreset"))throw BackendError("开局配置未保存，请查看详细错误。");
        if(before.value("Language")!=config.value("Language")||(changed&&!catalogArchiveRevision_))scan();
        return config;
    }
    if(method=="launcher.check"||method=="launcher.install"){
        if(busy()||offline_.isBusy()||task_!=Task::None||backend_.isRunning())throw BackendError(tr("已有训练或后台任务进行中。","Training or setup is already in progress."));
        checksPassed_=false;rebuild_=params.value("rebuild").toBool();
        beginFlow(method=="launcher.install"?Task::Prepare:Task::Inspect,QStringLiteral("check"));
        if(initialized_)backend_.check();else backend_.initialize();
    }
    else if(method=="launcher.start"){
        if(backend_.isBusy()||backend_.isRunning()||sequenceActive_)throw BackendError("已有启动或训练任务进行中。");
        const bool soloRequested=qEnvironmentVariableIsSet("DARKERLAB_SOLO_LAUNCH")||backend_.config().value("soloMode").toBool();
        if(task_!=Task::None||(!soloRequested&&!launchReady()))throw BackendError(tr("请先完成训练营安装并加载资源目录。","Complete training camp installation and load the resource catalog first."));
        beginFlow(Task::Launch,QStringLiteral("service"));
        startupPreset_=soloRequested?QJsonObject{}:backend_.config().value("TrainingPreset").toObject();
        if(!startupPreset_.isEmpty()){
            startupTime_.restart();sequenceWait_.restart();sequenceActive_=true;++sequenceGeneration_;event("sequence",true);
            const auto generation=sequenceGeneration_;
            QTimer::singleShot(int(StartupPolicy::MaximumTotalStartupSeconds*1000),&context_,[this,generation]{
                if(generation!=sequenceGeneration_||!sequenceActive_||startupPreset_.isEmpty()||applyingStartup_)return;
                stopSequence(tr("开局未能确认房间和目标职业，未发送预设。","Startup could not confirm the room and requested class; preset commands were not sent."));
            });
        }
        backend_.start();
    }
    else if(method=="launcher.stop"){
        if(!backend_.isRunning())throw BackendError(tr("训练营没有运行。","The training camp is not running."));
        if(busy()||task_==Task::Stop)throw BackendError(tr("已有任务正在进行，暂时无法停止。","A task is already running; try stopping again in a moment."));
        stopSequence({});offline_.cancel();backend_.cancel();beginFlow(Task::Stop,QStringLiteral("stop"));backend_.stop();
    }
    else if(method=="launcher.cancel"){if(updateCancellation_)updateCancellation_->store(true);else if(offline_.isBusy())offline_.cancel();else backend_.cancel();}
    else if(method=="launcher.checkUpdates")update(false);
    else if(method=="launcher.applyUpdate")update(true);
    else if(method=="catalog.scan"){
        const bool force=params.value("force").toBool();
        if(!force&&(busy()||offline_.isBusy()||task_!=Task::None))return QJsonObject{{"accepted",true}};
        if(force&&(busy()||offline_.isBusy()||task_!=Task::None||backend_.isRunning()))throw BackendError(tr("已有训练或后台任务进行中。","Training or setup is already in progress."));
        scan(force);
    }
    else if(method=="training.send"||method=="training.batch"){
        if(!bridge_.isConnected())throw BackendError("游戏命令桥未连接。");
        const auto input=method=="training.send"?QJsonArray{params.value("command")}:params.value("commands").toArray();
        if(input.isEmpty()||input.size()>64)throw BackendError("训练操作数量无效。");
        static const QStringList allowed{"room","boss-room","boss-monster","switch-scene","reset","reset-position","clear","inventory-clear","reset-character",
            "class-preview","career","ability","equip-slot","item","save-loadout","apply-loadout","load-loadout",
            "guard","autoheal","autorecover","repeat","infinite","monster-healthbar","speed","recover-attack","respawn"};
        QStringList commands;
        for(const auto& value:input){const auto command=value.toString();if(command.size()>16384||command.contains(u'\n')||command.contains(u'\r')||command.contains(QChar(0))||!allowed.contains(command.section(' ',0,0)))throw BackendError("训练命令无效。");commands.append(command);}
        enqueue(std::move(commands));
    }
    else if(method=="model.request"){const auto name=checkedText(params,"name",128);if(!models.contains(name))throw BackendError("不允许读取此模型。");bridge_.requestModel(name);}
    else if(method=="files.listDirectories")return listDirectories(checkedText(params,"path",32768),params.value("initial").toBool());
    else if(method=="files.openDirectory"){
        const auto path=fullPath(checkedText(params,"path",32768));const auto config=backend_.config();const QStringList allowed{root_,QDir(root_).filePath("runtime"),QDir(root_).filePath("user"),fullPath(config.value("SourcePath").toString()),fullPath(config.value("TargetPath").toString()),SourceLocator::resolveTrainingTargetPath(config.value("TargetPath").toString())};
        if(!QFileInfo(path).isDir()||!allowed.contains(path,Qt::CaseInsensitive))throw BackendError("仅允许打开当前工作区或所选游戏目录。");if(reinterpret_cast<INT_PTR>(ShellExecuteW(window_,L"open",reinterpret_cast<LPCWSTR>(path.utf16()),nullptr,nullptr,SW_SHOWNORMAL))<=32)throw BackendError("无法打开目录。");
    }
    else if(method=="logs.read")return QJsonObject{{"text",tail(backend_.unifiedLogPath(),2000)}};
    else if(method=="logs.clear"){QFile file(backend_.unifiedLogPath());if(!file.open(QIODevice::WriteOnly|QIODevice::Truncate))throw BackendError("无法清空统一日志。");event("logReset",QJsonValue());}
    else if(method=="app.builtInLoadouts"){
        const bool chinese=uiLanguage()==UiLanguage::Chinese;
        QJsonArray rows;
        for(const auto& value:loadouts_){
            const auto row=value.toObject();
            rows.append(QJsonObject{{"name",row.value(chinese?QStringLiteral("nameZh"):QStringLiteral("nameEn")).toString()},
                {"className",row.value(chinese?QStringLiteral("classNameZh"):QStringLiteral("classNameEn")).toString()},
                {"classId",row.value(QStringLiteral("classId")).toString()},
                {"primary",row.value(QStringLiteral("primary")).toString()},
                {"gear",row.value(QStringLiteral("gear")).toArray()}});
        }
        return rows;
    }
    else if(method=="training.startupCommands")return QJsonArray::fromStringList(OfflineTraining::startupCommands(params.value("preset").toObject()));
    else throw BackendError("未知接口："+method);
    return QJsonObject{{"accepted",true}};
}

