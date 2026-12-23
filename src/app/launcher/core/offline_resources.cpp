#include "offline_resources.h"
#include "i18n.h"
#include <QRegularExpression>
#include "payload_store.h"
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QJsonDocument>
#include <QScopeGuard>
#include <QtCore/private/qzipreader_p.h>
#include <fcntl.h>
#include <io.h>
#include <utility>
#include <windows.h>

namespace DarkerLab {
namespace {
const auto offlineDir = QStringLiteral("runtime/offline/");
const auto itemDir = QStringLiteral("item-icons/");
const auto monsterDir = QStringLiteral("monster-thumbnails/");

QString catalogEntry(const QString& language) {
    return QStringLiteral("catalog-%1.json").arg(language);
}

bool safeEntry(const QString& name) {
    return !name.isEmpty() && !name.contains(QStringLiteral("..")) &&
        !name.contains(u':') && !name.contains(u'\\') && !name.contains(QChar(0)) &&
        !name.startsWith(u'/') && QDir::cleanPath(name) == name;
}

const char* imageMime(const QString& name) {
    if (!safeEntry(name) || (!name.startsWith(itemDir) && !name.startsWith(monsterDir))) return nullptr;
    const auto extension = name.section(u'.', -1).toLower();
    if (extension == QStringLiteral("webp")) return "image/webp";
    if (extension == QStringLiteral("png")) return "image/png";
    if (extension == QStringLiteral("jpg") || extension == QStringLiteral("jpeg")) return "image/jpeg";
    if (extension == QStringLiteral("gif")) return "image/gif";
    return nullptr;
}

QString windowsPath(const QString& path) {
    const auto native = QDir::toNativeSeparators(path);
    if (native.startsWith(QStringLiteral("\\\\?\\"))) return native;
    if (native.startsWith(QStringLiteral("\\\\"))) return QStringLiteral("\\\\?\\UNC\\") + native.mid(2);
    return QStringLiteral("\\\\?\\") + native;
}

bool sameArchive(const BY_HANDLE_FILE_INFORMATION& a, const BY_HANDLE_FILE_INFORMATION& b) {
    return a.dwVolumeSerialNumber == b.dwVolumeSerialNumber &&
        a.nFileIndexHigh == b.nFileIndexHigh && a.nFileIndexLow == b.nFileIndexLow &&
        a.nFileSizeHigh == b.nFileSizeHigh && a.nFileSizeLow == b.nFileSizeLow &&
        CompareFileTime(&a.ftCreationTime, &b.ftCreationTime) == 0 &&
        CompareFileTime(&a.ftLastWriteTime, &b.ftLastWriteTime) == 0;
}
}

struct OfflineResources::Impl {
    explicit Impl(const QString& root)
        : offlineRoot(QDir(root).absoluteFilePath(offlineDir)),
          archivePath(windowsPath(QDir::cleanPath(QDir(offlineRoot).absoluteFilePath(QStringLiteral("data.zip"))))) {}

    QString offlineRoot, archivePath;
    // Keep the parsed central directory, but release the file after each lookup
    // so an idle launcher does not lock the archive against install/repair.
    QFile file;
    std::unique_ptr<QZipReader> reader;
    BY_HANDLE_FILE_INFORMATION stamp{};
    quint64 revision = 0;
    QHash<QString, QString> entries;
    TrainingModels portraits;
    QJsonObject packedIcons;
    bool imageIndexReady = false;

    void clearArchive() {
        reader.reset();
        entries.clear();
        portraits = {};
        packedIcons = {};
        imageIndexReady = false;
    }

    bool openArchive() {
        const auto handle = CreateFileW(reinterpret_cast<LPCWSTR>(archivePath.utf16()), GENERIC_READ,
            FILE_SHARE_READ | FILE_SHARE_DELETE, nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
        if (handle == INVALID_HANDLE_VALUE) { clearArchive(); return false; }
        auto closeHandle = qScopeGuard([handle] { CloseHandle(handle); });
        BY_HANDLE_FILE_INFORMATION current{};
        if (!GetFileInformationByHandle(handle, &current)) { clearArchive(); return false; }
        if (!reader || !sameArchive(stamp, current)) clearArchive();

        const auto fd = _open_osfhandle(reinterpret_cast<intptr_t>(handle), _O_RDONLY | _O_BINARY);
        if (fd < 0) { clearArchive(); return false; }
        closeHandle.dismiss(); // QFile takes ownership of the CRT descriptor below.
        if (!file.open(fd, QIODevice::ReadOnly, QFileDevice::AutoCloseHandle)) {
            _close(fd);
            clearArchive();
            return false;
        }
        if (reader) return true;

        auto next = std::make_unique<QZipReader>(&file);
        for (const auto& entry : next->fileInfoList()) {
            if (!entry.isFile || !safeEntry(entry.filePath)) continue;
            const auto key = entry.filePath.toCaseFolded();
            if (!entries.contains(key)) entries.insert(key, entry.filePath);
        }
        // QZipReader can report NoError for a corrupt ZIP with no readable index.
        if (next->status() != QZipReader::NoError || entries.isEmpty()) {
            entries.clear();
            return false;
        }
        stamp = current;
        reader = std::move(next);
        ++revision;
        return true;
    }

    QString packedEntry(const QString& name) const {
        return entries.value(name.toCaseFolded());
    }

    QByteArray readEntry(const QString& name) const {
        const auto stored = packedEntry(name);
        if (!reader || stored.isEmpty()) return {};
        const auto data = reader->fileData(stored);
        return reader->status() == QZipReader::NoError ? data : QByteArray();
    }

    void ensureImageIndex() {
        if (imageIndexReady || !reader) return;
        portraits.setPack(entries.values(), readEntry(monsterDir + QStringLiteral("manifest.json")));
        for (const auto& language : {QStringLiteral("zh"), QStringLiteral("en")}) {
            packedIcons = QJsonDocument::fromJson(readEntry(catalogEntry(language))).object().value("itemIcons").toObject();
            if (!packedIcons.isEmpty()) break;
        }
        imageIndexReady = true;
    }

};

OfflineResources::OfflineResources(const QString& root) : impl_(std::make_unique<Impl>(root)) {}
OfflineResources::~OfflineResources() = default;

quint64 OfflineResources::archiveRevision() {
    const auto close = qScopeGuard([this] { impl_->file.close(); });
    return impl_->openArchive() ? impl_->revision : 0;
}

QByteArray OfflineResources::catalogBytes(const QString& language, quint64* revision) {
    const auto close = qScopeGuard([this] { impl_->file.close(); });
    const bool available = impl_->openArchive();
    if (revision) *revision = available ? impl_->revision : 0;
    return available ? impl_->readEntry(catalogEntry(language)) : QByteArray();
}

QString OfflineResources::imageRelative(const QString& id, const QJsonObject& liveIcons, quint64 catalogRevision) {
    const auto close = qScopeGuard([this] { impl_->file.close(); });
    const bool available = impl_->openArchive();
    if (available) impl_->ensureImageIndex();
    if (const auto portrait = impl_->portraits.imageRelative(id); imageMime(portrait))
        return impl_->packedEntry(portrait);

    const auto iconPath = [](const QJsonValue& value) {
        const auto path = QDir::fromNativeSeparators(value.toString());
        return path.startsWith(offlineDir + itemDir) ? path.mid(offlineDir.size()) : QString();
    };
    if (!catalogRevision || (available && impl_->revision == catalogRevision)) {
        const auto live = iconPath(liveIcons.value(id));
        if (imageMime(live)) {
            const auto found = impl_->packedEntry(live);
            if (!found.isEmpty()) return found;
                   }
    }
    const auto packed = iconPath(impl_->packedIcons.value(id));
    return imageMime(packed) ? impl_->packedEntry(packed) : QString();
}

OfflineImage OfflineResources::image(const QString& relative) {
    const auto mime = imageMime(relative);
    if (!mime) return {};
    {
        const auto close = qScopeGuard([this] { impl_->file.close(); });
        if (impl_->openArchive()) {
            auto bytes = impl_->readEntry(relative);
            if (!bytes.isEmpty()) return {std::move(bytes), mime};
        }
    }
    return {};
}

void TrainingModels::setPack(const QStringList& entries,const QByteArray& monsterManifest){
    files_.clear();portraitFiles_.clear();monsterAliases_.clear();monsterResolved_.clear();
    for(auto value:entries){
        value=QDir::fromNativeSeparators(value);
        if(value.isEmpty()||value.contains("..")||QDir::isAbsolutePath(value))continue;
        files_.insert(value.toLower());
        if(value.startsWith("monster-thumbnails/")&&value.endsWith(".webp")){
            const auto name=value.section('/',-1);
            QString key=name.toLower();key.remove('-');
            portraitFiles_.insert(key,"monster-thumbnails/"+name);
        }
    }
    const auto aliases=QJsonDocument::fromJson(monsterManifest).object().value("aliases").toObject();
    for(auto it=aliases.begin();it!=aliases.end();++it){
        const auto name=it.value().toString();
        if(name.isEmpty()||name!=QFileInfo(name).fileName())continue;
        const auto relative=QStringLiteral("monster-thumbnails/")+name;
        if(files_.contains(relative.toLower()))monsterAliases_.insert(it.key(),relative);
    }
}
void TrainingModels::setItemIcons(const QJsonObject& itemIcons){
    itemIcons_.clear();
    for(auto it=itemIcons.begin();it!=itemIcons.end();++it){
        auto relative=QDir::fromNativeSeparators(it.value().toString());
        if(!relative.startsWith("runtime/offline/item-icons/")||relative.contains("..")||QDir::isAbsolutePath(relative))continue;
        relative=relative.mid(int(qstrlen("runtime/offline/")));
        if(files_.contains(relative.toLower()))itemIcons_.insert(it.key(),relative);
    }
}
QString TrainingModels::imageRelative(const QString& id) const {
    if(id.startsWith("Id_Item_"))return itemIcons_.value(id);
    if(!id.startsWith("Id_Monster_",Qt::CaseInsensitive)||files_.isEmpty())return {};
    const auto existing=monsterResolved_.constFind(id);if(existing!=monsterResolved_.cend())return *existing;
    const auto alias=monsterAliases_.constFind(id);if(alias!=monsterAliases_.cend()){monsterResolved_.insert(id,*alias);return *alias;}
    QString family=id.mid(11),grade="common";
    const auto suffix=QRegularExpression("_(Common|Elite|Nightmare)$",QRegularExpression::CaseInsensitiveOption).match(family);
    if(suffix.hasMatch()){grade=suffix.captured(1).toLower();family.chop(suffix.capturedLength());}
    QStringList names{family};for(const auto* ending:{"_FromFakeDeath","_Summoned","_Tutorial","_Unique"})if(family.endsWith(QLatin1String(ending)))names.append(family.left(family.size()-int(qstrlen(ending))));
    const QString withoutFakeDeath=family.endsWith("FromFakeDeath")?family.left(family.size()-13):QString();if(!withoutFakeDeath.isEmpty())names.append(withoutFakeDeath);
    const auto nestedGrade=QRegularExpression("_(Common|Elite|Nightmare)_(Summoned|Tutorial)$",QRegularExpression::CaseInsensitiveOption).match(family);if(nestedGrade.hasMatch()){grade=nestedGrade.captured(1).toLower();names.append(family.left(nestedGrade.capturedStart()));}
    if(family.startsWith("Mimic_"))names.prepend(family.mid(6)+"_Mimic");
    const QHash<QString,QString> jellyfish{{"Large","GiantJellyfish"},{"Medium","Jellyfish"},{"Small","SmallJellyfish"},{"Tiny","TinyJellyfish"}};
    if(family.startsWith("Jellyfish_")&&jellyfish.contains(family.mid(10)))names.prepend(jellyfish.value(family.mid(10)));
    if(family=="Seaurchin")names.prepend("Sea_Urchin");
    for(auto name:names){
        name.replace(QRegularExpression("([a-z0-9])([A-Z])"),"\\1-\\2");name.replace('_','-');name=name.toLower();name.replace(QRegularExpression("-+"),"-");
        for(const auto& variant:QStringList{grade,"common"}){
            QString lookup=name+'_'+variant+".webp";lookup.remove('-');
            const auto found=portraitFiles_.constFind(lookup);if(found!=portraitFiles_.cend()){monsterResolved_.insert(id,*found);return *found;}
        }
    }
    monsterResolved_.insert(id,{});return {};
}

}
