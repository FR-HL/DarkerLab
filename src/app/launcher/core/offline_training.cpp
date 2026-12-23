#include "offline_training.h"
#include "offline_resources.h"
#include "payload_store.h"
#include "i18n.h"
#include <QDir>
#include <QDateTime>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QRegularExpression>
#include <QSaveFile>
#include <QScopeGuard>
#include <QSet>
#include <QTemporaryDir>
#include <utility>

namespace DarkerLab {
namespace {
QString selectedRoot(const QJsonObject& config) {
    const auto target = SourceLocator::resolveTrainingTargetPath(config.value("TargetPath").toString());
    if (!target.isEmpty()&&QFileInfo::exists(QDir(target).filePath("DungeonCrawler/Content/Paks"))) return target;
    const auto source = config.value("SourcePath").toString();
    if (!source.isEmpty()&&QFileInfo::exists(QDir(source).filePath("DungeonCrawler/Content/Paks"))) return source;
    return {};
}
QString activeBuild(const QJsonObject& registry) {
    const auto build = registry.value("active").toObject().value("gameVersion").toString();
    if (build.isEmpty()) throw BackendError(tr("活动游戏版本配置缺失。", "The active game build is missing from the configuration."));
    return build;
}
void validateLanguage(const QString& language) {
    if (language != "zh" && language != "en") throw BackendError(tr("不支持此目录语言。", "Unsupported catalog language."));
}
void validateCatalog(const QJsonObject& catalog, const QString& language, const QString& build) {
    if (catalog.value("schema").toInt() != 1 || catalog.value("fingerprint").toString().isEmpty())
        throw BackendError(tr("目录格式无效。", "Invalid catalog format."));
    if (catalog.value("language").toString() != language || catalog.value("build").toString() != build)
        throw BackendError(tr("目录语言或游戏版本不匹配。", "The catalog language or game build does not match."));
    const auto models = catalog.value("models").toObject();
    const QPair<QString,QString> headers[] = {
        {"panel-monsters.tsv", "DARKERLAB_MONSTERS_V2"}, {"panel-boss-rooms.tsv", "DARKERLAB_ROOMS_V2"},
        {"panel-classes.tsv", "DARKERLAB_CLASSES_V2"}, {"panel-abilities-all.tsv", "#schema=1"},
        {"panel-items.tsv", "DARKERLAB_ITEMS_V2"}, {"panel-property-pools.tsv", "DARKERLAB_POOLS_V2"}
    };
    for (const auto& model : headers) {
        const auto text = models.value(model.first).toString();
        if (text.section(u'\n', 0, 0).trimmed() != model.second || (model.first == "panel-items.tsv" && text.section(u'\n', 1).trimmed().isEmpty()))
            throw BackendError(tr("目录缺少有效的数据表：", "The catalog is missing a valid model: ") + model.first);
    }
    if (catalog.value("classDefaults").toObject().size() != 10 || !catalog.value("itemIcons").isObject())
        throw BackendError(tr("目录缺少职业或图标索引。", "The catalog is missing class defaults or the icon index."));
}

QJsonObject readPackagedCatalog(OfflineResources& resources, const QString& language, const QString& build, quint64* revision = nullptr) {
    const auto bytes = resources.catalogBytes(language, revision);
    if (bytes.isEmpty()) throw BackendError(tr("找不到随包资源目录：", "Packaged catalog not found: ") + "catalog-" + language + ".json");
    auto catalog = QJsonDocument::fromJson(bytes).object();
    validateCatalog(catalog, language, build);
    return catalog;
}
QString scanInputs(const QString& gameRoot, const QString& gameExe) {
    const QDir game(gameRoot);
    const QFileInfo exe(game.filePath(gameExe));
    QString inputs = QString::number(exe.size()) + u'|' + QString::number(exe.lastModified().toMSecsSinceEpoch());
    const QDir packages(game.filePath("DungeonCrawler/Content/Paks"));
    for (const auto& file : packages.entryInfoList({"*.utoc", "*.ucas", "*.pak"}, QDir::Files, QDir::Name))
        inputs += u'|' + file.fileName() + u':' + QString::number(file.size()) + u':' + QString::number(file.lastModified().toMSecsSinceEpoch());
    return inputs;
}
const auto iconDirectory = QStringLiteral("runtime/offline/item-icons/");
const auto stagedCatalog = QStringLiteral("catalog.json");
void validateAndRebaseIcons(QJsonObject& catalog, const QDir& stage, const QString& destination) {
    const auto fingerprint = catalog.value("fingerprint").toString();
    const auto source = iconDirectory + fingerprint + u'/';
    auto icons = catalog.value("itemIcons").toObject();
    const auto invalid = [] { return BackendError(tr("扫描图标与目录索引不匹配。", "The scan's icons do not match its catalog index.")); };
    if (fingerprint.isEmpty() || icons.isEmpty()) throw invalid();
    for (auto it = icons.begin(); it != icons.end(); ++it) {
        const auto relative = it.value().toString();
        const auto name = relative.mid(source.size());
        if (!relative.startsWith(source) || name.isEmpty() || name.contains(u'/') || name.contains(u'\\') || !name.endsWith(".png")) throw invalid();
        if (!QFileInfo(PayloadStore::resolveUnder(stage.absolutePath(), relative)).isFile()) throw invalid();
        it.value() = destination + name;
    }
    catalog.insert("itemIcons", icons);
}
}
QString OfflineTraining::cachePath(const QString& root, const QString& language) {
    return QDir(root).filePath("runtime/offline/catalog-" + language + ".json");
}
OfflineTraining::OfflineTraining(const QString& root, OfflineResources& resources, QObject* parent)
    : QObject(parent), resources_(resources), root_(root) {
    timeout_.setSingleShot(true); timeout_.setInterval(180000);
    connect(&timeout_, &QTimer::timeout, this, [this] {
        stopReason_ = DarkerLab::tr("本地资源扫描超时。", "Local resource scan timed out.");
        process_.kill();
    });
    connect(&process_, &QProcess::readyReadStandardError, this, [this] {
        consumeStderr();
    });
    connect(&process_, &QProcess::errorOccurred, this, [this](QProcess::ProcessError error) {
        if (error != QProcess::FailedToStart) return;
        finishScan(stopReason_.isEmpty() ? process_.errorString() : stopReason_);
    });
    connect(&process_, qOverload<int,QProcess::ExitStatus>(&QProcess::finished), this, [this](int code, QProcess::ExitStatus exit) {
        consumeStderr(true);
        if (superseded_ || !stopReason_.isEmpty()) { finishScan(stopReason_); return; }
        if (code != 0 || exit != QProcess::NormalExit) {
            const auto detail = QString::fromUtf8(errors_).trimmed();
            finishScan(detail.isEmpty() ? DarkerLab::tr("本地扫描进程异常退出。", "The local scanner exited unsuccessfully.") : detail);
            return;
        }
        try { commitScan(); }
        catch (const BackendError& e) { finishScan(e.text); return; }
        finishScan();
    });
}
OfflineTraining::~OfflineTraining() {
    if (process_.state() != QProcess::NotRunning) {
        process_.disconnect(this);
        process_.kill();
        process_.waitForFinished(3000);
    }
}
void OfflineTraining::consumeStderr(bool flush) {
    stderrBuffer_ += process_.readAllStandardError();
    int start = 0;
    for (;;) {
        const int end = stderrBuffer_.indexOf('\n', start);
        if (end < 0) break;
        const auto line = QString::fromUtf8(stderrBuffer_.mid(start, end - start)).trimmed();
        start = end + 1;
        if (line.isEmpty()) continue;
        if (line.startsWith(QStringLiteral("PROGRESS "))) {
            const auto parts = line.split(' ');
            bool currentOk = false, totalOk = false;
            const auto current = parts.value(1).toLongLong(&currentOk);
            const auto total = parts.value(2).toLongLong(&totalOk);
            if (currentOk && totalOk && total > 0) emit progressChanged(current, total);
        } else {
            errors_ += line.toUtf8(); errors_ += '\n';
            emit statusChanged(line);
        }
    }
    stderrBuffer_.remove(0, start);
    if (flush && !stderrBuffer_.trimmed().isEmpty()) {
        const auto line = QString::fromUtf8(stderrBuffer_).trimmed();
        if (line.startsWith(QStringLiteral("PROGRESS "))) {
            const auto parts = line.split(' ');
            bool currentOk = false, totalOk = false;
            const auto current = parts.value(1).toLongLong(&currentOk);
            const auto total = parts.value(2).toLongLong(&totalOk);
            if (currentOk && totalOk && total > 0) emit progressChanged(current, total);
        } else {
            errors_ += stderrBuffer_; errors_ += '\n';
            emit statusChanged(line);
        }
        stderrBuffer_.clear();
    }
}
void OfflineTraining::finishScan(const QString& error) {
    timeout_.stop();
    const bool superseded = superseded_;
    stage_.reset();
    emit busyChanged(false);
    if (superseded) return;
    if (!error.isEmpty()) emit scanFailed(error);
    else emit catalogReady(catalog_);
}
void OfflineTraining::commitScan() {
    const auto registry = Config::readGame(root_);
    if (activeBuild(registry) != scanBuild_ || registry.value("gameExe").toString() != scanExe_ ||
        resources_.archiveRevision() != scanArchiveRevision_ || scanInputs(scanRoot_, scanExe_) != scanInputs_)
        throw BackendError(DarkerLab::tr("扫描期间游戏或随包数据已变更，请重新扫描。", "The game or packaged data changed during the scan. Rescan to continue."));
    const QDir stage(stage_->path());
    auto next = BackendSupport::readJson(stage.filePath(stagedCatalog));
    validateCatalog(next, scanLanguage_, scanBuild_);
    if (!BackendSupport::samePath(next.value("gameRoot").toString(), scanRoot_))
        throw BackendError(DarkerLab::tr("扫描目录与所选游戏位置不匹配。", "The scan catalog does not match the selected game folder."));

    // Publish immutable icons under a new name. The atomic catalog write is the commit point.
    const auto destination = iconDirectory + stage.dirName().mid(1) + u'/';
    validateAndRebaseIcons(next, stage, destination);
    const auto icons = PayloadStore::resolveUnder(root_, iconDirectory.chopped(1));
    const auto published = PayloadStore::resolveUnder(root_, destination.chopped(1));
    const auto stagedIcons = stage.filePath(iconDirectory + next.value("fingerprint").toString());
    if (!QDir().mkpath(icons) || !QDir().rename(stagedIcons, published))
        throw BackendError(DarkerLab::tr("无法发布本地扫描图标。", "Could not publish the local scan icons."));
    auto rollback = qScopeGuard([&published] { QDir(published).removeRecursively(); });
    BackendSupport::writeJson(cachePath(root_, scanLanguage_), next);
    rollback.dismiss();
    catalog_ = std::move(next);
    catalogScanRoot_ = scanRoot_;
    catalogRevision_ = scanArchiveRevision_;
}
void OfflineTraining::cancel() {
    if (!isBusy()) return;
    timeout_.stop();
    stopReason_ = DarkerLab::tr("资源扫描已取消。", "Resource scan cancelled.");
    process_.kill();
}
bool OfflineTraining::isBusy() const { return bool(stage_); }
bool OfflineTraining::catalogMatches(const QString& language) const {
    if (catalog_.value("language").toString() != language) return false;
    try {
        return catalogRevision_ == resources_.archiveRevision() &&
            catalog_.value("build").toString() == activeBuild(Config::readGame(root_));
    } catch (const BackendError&) { return false; }
}
void OfflineTraining::loadCatalog(const QJsonObject& config, const QString& language) {
    const auto build = activeBuild(Config::readGame(root_));
    const auto revision = resources_.archiveRevision();
    if (revision == catalogRevision_ && catalog_.value("language").toString() == language &&
        catalog_.value("build").toString() == build &&
        (catalogScanRoot_.isEmpty() ? revision != 0 : BackendSupport::samePath(catalogScanRoot_, selectedRoot(config)))) return;
    if (!catalogScanRoot_.isEmpty()) {
        catalog_ = {};
        catalogScanRoot_.clear();
        catalogRevision_ = 0;
    }
    quint64 nextRevision = 0;
    auto next = readPackagedCatalog(resources_, language, build, &nextRevision);
    catalog_ = std::move(next);
    catalogRevision_ = nextRevision;
    emit catalogReady(catalog_);
}
void OfflineTraining::scan(const QJsonObject& config, const QString& language, bool force) {
    try {
        validateLanguage(language);
        if (!force && isBusy()) { superseded_ = true; cancel(); }
        if (!force) { loadCatalog(config, language); return; }
        if (isBusy()) throw BackendError(DarkerLab::tr("本地扫描正在进行。", "A local scan is already in progress."));

        const QDir root(root_);
        const auto scanner = Config::readSoftware(root_).value("scanner").toObject();
        const auto host = root.filePath(scanner.value("executable").toString());
        const auto assembly = root.filePath(scanner.value("assembly").toString());
        const auto mapping = scanner.value("mappings").toString();
        const auto dependencies = scanner.value("dependencyManifest").toString();
        if (!QFileInfo(host).isFile() || !QFileInfo(assembly).isFile() || mapping.isEmpty() || dependencies.isEmpty() ||
            !QFileInfo(root.filePath(mapping)).isFile() || !QFileInfo(root.filePath(dependencies)).isFile())
            throw BackendError(DarkerLab::tr("未安装完整的本地扫描组件，无法重新扫描。", "The local scanner is not fully installed; cannot rescan."));
        const auto registry = Config::readGame(root_);
        const auto selected = selectedRoot(config);
        if (selected.isEmpty())
            throw BackendError(DarkerLab::tr("请选择含完整游戏资源的本地目录。", "Select a local directory containing the complete game resources."));
        scanRoot_ = BackendSupport::fullPath(selected);
        scanBuild_ = activeBuild(registry);
        scanExe_ = registry.value("gameExe").toString();
        scanInputs_ = scanInputs(scanRoot_, scanExe_);
        scanArchiveRevision_ = resources_.archiveRevision();

        const auto offline = PayloadStore::resolveUnder(root_, QStringLiteral("runtime/offline"));
        if (!QDir().mkpath(offline)) throw BackendError(DarkerLab::tr("无法创建扫描暂存目录。", "Could not create the scan staging directory."));
        auto stage = std::make_unique<QTemporaryDir>(QDir(offline).filePath(".scan-XXXXXXXXXXXX"));
        if (!stage->isValid()) throw BackendError(DarkerLab::tr("无法创建扫描暂存目录。", "Could not create the scan staging directory."));
        // The scanner resolves dependencies and writes icons under --root. Run it with a private root.
        for (const auto& relative : QStringList{QLatin1String(Config::GameRelative), QLatin1String(Config::SoftwareRelative),
                mapping, dependencies})
            BackendSupport::copyFile(PayloadStore::resolveUnder(root_, relative), PayloadStore::resolveUnder(stage->path(), relative));
        for (const auto& relative : QStringList{QStringLiteral("src/mod/adapt/maps.json"), QStringLiteral("src/mod/adapt/maps.lua"),
                QStringLiteral("src/mod/adapt/profile.json"), QStringLiteral("src/mod/adapt/profile.lua"), QStringLiteral("src/mod/adapt/protocol.lua"),
                QStringLiteral("src/mod/adapt/loadouts.json")}) {
            const auto source = PayloadStore::resolveUnder(root_, relative);
            if (QFileInfo::exists(source))
                BackendSupport::copyFile(source, PayloadStore::resolveUnder(stage->path(), relative));
        }

        const auto output = QDir(stage->path()).filePath(stagedCatalog);
        process_.setArguments({assembly, "--root", stage->path(), "--game-dir", scanRoot_, "--output", output, "--language", language});
        auto environment = QProcessEnvironment::systemEnvironment(); environment.insert("DOTNET_MULTILEVEL_LOOKUP", "0");
        process_.setProcessEnvironment(environment); process_.setWorkingDirectory(root_); process_.setProgram(host);
        scanLanguage_ = language;
        superseded_ = false; stopReason_.clear(); errors_.clear(); stderrBuffer_.clear();
        stage_ = std::move(stage);
        timeout_.start();
        emit busyChanged(true);
        emit progressChanged(0, 100);
        if (stopReason_.isEmpty())
            emit statusChanged(DarkerLab::tr("正在扫描本机游戏资源，不会启动游戏…", "Scanning local game resources without starting the game…"));
        if (stopReason_.isEmpty()) process_.start();
        else finishScan(stopReason_);
    } catch (const BackendError& e) { emit scanFailed(e.text); }
}
std::unique_ptr<QTemporaryDir> OfflineTraining::prepareStartup(const QString& root, const QJsonObject& config, QProcessEnvironment& environment, const OperationContext& context) {
    const auto preset = config.value("TrainingPreset").toObject();
    environment.remove("DARKERLAB_STARTUP_REQUEST");
    environment.remove("DARKERLAB_CLASS_PROFILES_PATH");
    environment.remove("DARKERLAB_STARTUP_LOADOUT");
    const QDir offline(PayloadStore::resolveUnder(root, QStringLiteral("runtime/offline")));
    const auto output = offline.filePath("startup-loadout.lua");
    if (preset.isEmpty()) {
        QFile::remove(output);
        return {};
    }
    context.checkpoint();
    const auto classIndex = preset.value("classIndex").toInt();
    const auto classId = preset.value("classId").toString();
    const auto profile = Config::readProfile(root);
    if (classIndex < 1 || classIndex > profile.classKeys.size() ||
        classId != profile.classKeys.at(classIndex - 1))
        throw BackendError(tr("开局职业无效。", "The startup class is invalid."));
    const auto presetBuild = preset.value("build").toString();
    if (!presetBuild.isEmpty() && presetBuild != activeBuild(Config::readGame(root)))
        throw BackendError(tr("开局预设属于另一个游戏版本，请重新扫描和选择。", "The startup preset belongs to a different game build; scan and select again."));
    QStringList skills, perks, spells, musics;
    static const QRegularExpression abilityPattern(QStringLiteral(R"(^ability apply (skill|perk|spell#[12]|music#[12]|shift#[12]) (.*)$)"));
    for (const auto& value : preset.value("abilityCommands").toArray()) {
        context.checkpoint();
        const auto command = value.toString();
        const auto match = abilityPattern.match(command);
        if (!match.hasMatch()) throw BackendError(tr("开局技能命令无效：", "Invalid startup ability command: ") + command);
        QStringList values;
        for (const auto& item : match.captured(2).split(u'|')) if (!item.isEmpty()) values.append(item);
        const auto selector = match.captured(1);
        const auto category = selector.section(u'#',0,0);
        const int limit = category == "perk" ? 4 : category == "skill" || category == "shift" ? 2 : 10;
        if (values.size() > limit)
            throw BackendError(tr("开局技能数量超出上限：", "Too many startup abilities: ") + command);
        if (category == "skill") skills = values;
        else if (category == "perk") perks = values;
        else if (category == "spell") spells.append(values);
        else if (category == "music") musics.append(values);
    }
    const auto luaString = [](const QString& value) {
        auto escaped = value; escaped.replace(u'\\', QStringLiteral("\\\\")); escaped.replace(u'"', QStringLiteral("\\\""));
        return u'"' + escaped + u'"';
    };
    const auto luaArray = [&](const QStringList& values) {
        QStringList parts; for (const auto& value : values) parts.append(luaString(value));
        return u'{' + parts.join(u',') + u'}';
    };
    if (!QDir().mkpath(offline.path())) throw BackendError(tr("无法创建开局目录。", "Could not create the startup directory."));
    QSaveFile file(output);
    if (!file.open(QIODevice::WriteOnly | QIODevice::Text))
        throw BackendError(tr("无法写入开局配装文件：", "Could not write the startup loadout: ") + file.errorString());
    const auto text = QStringLiteral("return { [%1] = { class=%2, skill=%3, perk=%4, spell=%5, music=%6 } }\n")
        .arg(classIndex).arg(luaString(classId), luaArray(skills), luaArray(perks), luaArray(spells), luaArray(musics));
    file.write(text.toUtf8());
    context.checkpoint();
    if (!file.commit()) throw BackendError(tr("无法保存开局配装文件：", "Could not save the startup loadout: ") + file.errorString());
    environment.insert("DARKERLAB_STARTUP_LOADOUT", output);
    return {};
}
QStringList OfflineTraining::startupCommands(const QJsonObject& preset, bool includeAbilities) {
    QStringList commands{"guard on","clear","inventory-clear"};
    if(includeAbilities)for(const auto& row:preset.value("abilityCommands").toArray())commands.append(row.toString());
    for(const auto& row:preset.value("equipmentCommands").toArray())commands.append(row.toString());
    for(const auto& row:preset.value("bagCommands").toArray())commands.append(row.toString());
    const auto monster=preset.value("monsterId").toString().trimmed();
    if(monster.startsWith(QStringLiteral("Id_Monster_"))&&!monster.contains(QLatin1Char(' '))&&!monster.contains(QLatin1Char('\t'))&&!monster.contains(QLatin1Char('\r'))&&!monster.contains(QLatin1Char('\n'))){
        commands.append(preset.value("spawnMode").toString()=="boss"?"spawn-mode room":"spawn-mode current");
        commands.append(QStringLiteral("spawn ")+monster);
    }
    const auto settings=preset.value("settings").toObject();
    for(const auto& pair:QVector<QPair<QString,QString>>{{"auto_heal","autoheal"},{"auto_recover","autorecover"},{"repeat_training","repeat"},{"infinite_stackables","infinite"},{"monster_healthbar","monster-healthbar"}})
        commands.append(pair.second+(settings.value(pair.first).toBool()?" on":" off"));
    commands.append("speed both "+settings.value("player_speed").toString()+" "+settings.value("monster_speed").toString());
    commands.append(settings.value("guard").toBool()?"guard on":"guard off");
    return commands;
}
}
