#include "solo_service.h"
#include "data_store.h"
#include "backend_support.h"
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QHash>
#include <QHostAddress>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QJsonParseError>
#include <QMap>
#include <QPointer>
#include <QRandomGenerator>
#include <QRegularExpression>
#include <QSet>
#include <QTcpServer>
#include <QTcpSocket>
#include <QThread>
#include <QTimer>
#include <QFileSystemWatcher>
#include <QVector>
#include <cmath>
#include <cstring>
#include <memory>
#include <utility>

namespace DarkerLab {
namespace {

// ---- minimal protobuf wire writer/reader ------------------------------------
struct ProtoWriter {
    QByteArray out;
    void varint(quint64 value) {
        while(value > 0x7f) {
            out.append(char((value & 0x7f) | 0x80));
            value >>= 7;
        }
        out.append(char(value));
    }
    void tag(quint32 field, quint32 wire) { varint((quint64(field) << 3) | wire); }
    void u(quint32 field, quint64 value) { tag(field, 0); varint(value); }
    void i(quint32 field, qint64 value) { u(field, static_cast<quint64>(value)); }
    void fixed64(quint32 field, quint64 value) {
        tag(field, 1);
        for(int index = 0; index < 8; ++index) out.append(char((value >> (8 * index)) & 0xff));
    }
    void str(quint32 field, const QString& value) { bytes(field, value.toUtf8()); }
    void bytes(quint32 field, const QByteArray& value) {
        tag(field, 2);
        varint(quint64(value.size()));
        out.append(value);
    }
    void msg(quint32 field, const QByteArray& value) { bytes(field, value); }
};

struct ProtoValue {
    int wire = 0;
    quint64 number = 0;
    QByteArray bytes;
    bool ok = false;
};

struct ProtoFields {
    QHash<int, QVector<ProtoValue>> fields;
    ProtoValue first(int field) const {
        const auto it = fields.constFind(field);
        if(it == fields.constEnd() || it->isEmpty()) return {};
        return it->first();
    }
    quint64 u(int field, quint64 fallback = 0) const {
        const auto value = first(field);
        return value.ok && value.wire == 0 ? value.number : fallback;
    }
    QString s(int field, const QString& fallback = {}) const {
        const auto value = first(field);
        return value.ok && value.wire == 2 ? QString::fromUtf8(value.bytes) : fallback;
    }
};

bool readVarint(const QByteArray& data, int& pos, quint64& value) {
    value = 0;
    int shift = 0;
    for(int count = 0; count < 10 && pos < data.size(); ++count) {
        const quint8 byte = quint8(data.at(pos++));
        value |= quint64(byte & 0x7f) << shift;
        if(!(byte & 0x80)) return true;
        shift += 7;
    }
    return false;
}

bool decodeProto(const QByteArray& data, ProtoFields& result) {
    int pos = 0;
    while(pos < data.size()) {
        quint64 key = 0;
        if(!readVarint(data, pos, key)) return false;
        const quint64 number = key >> 3;
        const int wire = int(key & 7);
        if(number == 0) return false;
        ProtoValue value;
        value.wire = wire;
        if(wire == 0) {
            if(!readVarint(data, pos, value.number)) return false;
            value.ok = true;
        } else if(wire == 1) {
            if(pos + 8 > data.size()) return false;
            value.bytes = data.mid(pos, 8);
            pos += 8;
            value.ok = true;
        } else if(wire == 2) {
            quint64 length = 0;
            if(!readVarint(data, pos, length) || length > quint64(data.size() - pos)) return false;
            value.bytes = data.mid(pos, int(length));
            pos += int(length);
            value.ok = true;
        } else if(wire == 5) {
            if(pos + 4 > data.size()) return false;
            value.bytes = data.mid(pos, 4);
            pos += 4;
            value.ok = true;
        } else {
            return false;
        }
        result.fields[number].append(value);
    }
    return true;
}

QByteArray frame(quint16 cmd, const QByteArray& body, quint16 flag = 0) {
    QByteArray out(8 + body.size(), '\0');
    const quint32 length = quint32(8 + body.size());
    out[0] = char(length & 0xff);
    out[1] = char((length >> 8) & 0xff);
    out[2] = char((length >> 16) & 0xff);
    out[3] = char((length >> 24) & 0xff);
    out[4] = char(cmd & 0xff);
    out[5] = char((cmd >> 8) & 0xff);
    out[6] = char(flag & 0xff);
    out[7] = char((flag >> 8) & 0xff);
    if(!body.isEmpty()) memcpy(out.data() + 8, body.constData(), size_t(body.size()));
    return out;
}

// ---- small file/state helpers ----------------------------------------------
QByteArray readFileBytes(const QString& path) {
    QFile file(path);
    if(!file.open(QIODevice::ReadOnly)) return {};
    return file.readAll();
}

bool writeAtomic(const QString& path, const QByteArray& data) {
    if(!QDir().mkpath(QFileInfo(path).absolutePath())) return false;
    const QString temporary = path + QStringLiteral(".tmp");
    QFile file(temporary);
    if(!file.open(QIODevice::WriteOnly | QIODevice::Truncate)) return false;
    const bool written = file.write(data) == data.size();
    file.close();
    if(!written) {
        QFile::remove(temporary);
        return false;
    }
    if(QFileInfo::exists(path)) {
        const QString backup = path + QStringLiteral(".bak");
        QFile::remove(backup);
        QFile::copy(path, backup);
        QFile::remove(path);
    }
    if(!QFile::rename(temporary, path)) {
        QFile::remove(path);
        if(!QFile::rename(temporary, path)) {
            QFile::remove(temporary);
            return false;
        }
    }
    return true;
}

QMap<QString, QString> parseKeyValues(const QByteArray& text) {
    QMap<QString, QString> values;
    for(const auto& rawLine : text.split('\n')) {
        QByteArray line = rawLine;
        if(line.endsWith('\r')) line.chop(1);
        if(line.isEmpty()) continue;
        const int at = line.indexOf('=');
        if(at <= 0) continue;
        values.insert(QString::fromUtf8(line.left(at)), QString::fromUtf8(line.mid(at + 1)));
    }
    return values;
}

constexpr int kMaxPropertyBlobLength = 4096;

bool validPropertyBlob(const QString& value) {
    if(value.isEmpty()) return true;
    if(value.size() > kMaxPropertyBlobLength) return false;
    for(const QChar character : value) {
        const ushort code = character.unicode();
        const bool allowed = (code >= 'a' && code <= 'z') || (code >= 'A' && code <= 'Z') || (code >= '0' && code <= '9') ||
                            code == '_' || code == '.' || code == ':' || code == '%' || code == '|' || code == '=' || code == ';' ||
                            code == ',' || code == '+' || code == '-';
        if(!allowed) return false;
    }
    return true;
}

constexpr int kMaxItemExtraLength = 8192;
constexpr int kMaxItemExtraEntries = 256;
constexpr int kMaxItemExtraArrayItems = 64;

bool validExtraPercentText(const QString& text) {
    const auto isHex = [](ushort code) {
        return (code >= '0' && code <= '9') || (code >= 'a' && code <= 'f') || (code >= 'A' && code <= 'F');
    };
    for(int index = 0; index < text.size(); ++index) {
        const ushort code = text.at(index).unicode();
        if(code == '%') {
            if(index + 2 >= text.size()) return false;
            if(!isHex(text.at(index + 1).unicode()) || !isHex(text.at(index + 2).unicode())) return false;
            index += 2;
            continue;
        }
        const bool allowed = (code >= 'a' && code <= 'z') || (code >= 'A' && code <= 'Z') || (code >= '0' && code <= '9') ||
                            code == '_' || code == '.' || code == ':' || code == '-';
        if(!allowed) return false;
    }
    return true;
}

bool validExtraNumberText(const QString& text) {
    if(text.isEmpty()) return false;
    for(const QChar character : text) {
        const ushort code = character.unicode();
        const bool digit = code >= '0' && code <= '9';
        if(!digit && code != '.' && code != '-' && code != '+' && code != 'e' && code != 'E') return false;
    }
    bool ok = false;
    const double value = text.toDouble(&ok);
    return ok && std::isfinite(value);
}

bool validExtraKey(const QString& key) {
    if(key.isEmpty() || key.startsWith(QChar('.')) || key.endsWith(QChar('.'))) return false;
    bool lastDot = false;
    for(const QChar character : key) {
        const ushort code = character.unicode();
        if(code == '.') {
            if(lastDot) return false;
            lastDot = true;
            continue;
        }
        lastDot = false;
        const bool allowed = (code >= 'a' && code <= 'z') || (code >= 'A' && code <= 'Z') || (code >= '0' && code <= '9') || code == '_';
        if(!allowed) return false;
    }
    return true;
}

bool validExtraArrayValue(const QString& body) {
    if(body.size() < 2 || body.at(1) != QChar(':')) return false;
    const QChar tag = body.at(0);
    if(tag != QChar('n') && tag != QChar('b') && tag != QChar('s')) return false;
    const QString list = body.mid(2);
    if(list.isEmpty()) return true;
    const auto items = list.split(QChar(','));
    if(items.size() > kMaxItemExtraArrayItems) return false;
    for(const auto& item : items) {
        if(item.isEmpty()) return false;
        if(tag == QChar('n') && !validExtraNumberText(item)) return false;
        if(tag == QChar('b') && item != QStringLiteral("0") && item != QStringLiteral("1")) return false;
        if(tag == QChar('s') && !validExtraPercentText(item)) return false;
    }
    return true;
}

bool validExtraValue(const QString& value) {
    if(value.size() < 2 || value.at(1) != QChar(':')) return false;
    const QChar kind = value.at(0);
    const QString body = value.mid(2);
    if(kind == QChar('n')) return validExtraNumberText(body);
    if(kind == QChar('b')) return body == QStringLiteral("0") || body == QStringLiteral("1");
    if(kind == QChar('s')) return validExtraPercentText(body);
    if(kind == QChar('a')) return validExtraArrayValue(body);
    return false;
}

bool validItemExtraBlob(const QString& value) {
    if(value.isEmpty()) return true;
    if(value.size() > kMaxItemExtraLength) return false;
    if(!value.startsWith(QStringLiteral("v1|"))) return false;
    const QString payload = value.mid(3);
    if(payload.isEmpty()) return false;
    const auto entries = payload.split(QChar(';'));
    if(entries.size() > kMaxItemExtraEntries) return false;
    QSet<QString> keys;
    for(const auto& entry : entries) {
        if(entry.isEmpty()) return false;
        const int separator = entry.indexOf(QChar('='));
        if(separator <= 0 || separator == entry.size() - 1) return false;
        const QString key = entry.left(separator);
        const QString raw = entry.mid(separator + 1);
        if(!validExtraKey(key) || !validExtraValue(raw)) return false;
        if(keys.contains(key)) return false;
        keys.insert(key);
    }
    return true;
}

qint64 parseProtocolCharacterId(const QString& value) {
    if(!value.startsWith(QStringLiteral("char-"))) return 0;
    bool ok = false;
    const qint64 id = value.mid(5).toLongLong(&ok, 16);
    return ok && id > 0 ? id : 0;
}

struct MapEntry {
    QString map;
    QString difficulty;
    QString id;
    QString level;
    int floor = 1;
    int grade = 0;
    int gameType = 3;
};

struct MapConfig {
    QVector<MapEntry> entries;
    QStringList order;
    QHash<QString, QString> tags;
    QHash<QString, QStringList> protocolTags;
    QStringList rotationEntries;
    QStringList highRollerTokens;
    QString dungeonIdPrefix;
    QHash<QString, QString> soloSuffix;
    QString contentIdPrefix;
    QHash<QString, QString> tierSuffix;
};

bool loadMapConfig(const QString& path, MapConfig* config, QString* error) {
    if(!config) return false;
    QFile file(path);
    if(!file.open(QIODevice::ReadOnly)) { if(error) *error = QStringLiteral("maps.json open failed: ") + path; return false; }
    QJsonParseError parseError{};
    const auto document = QJsonDocument::fromJson(file.readAll(), &parseError);
    if(!document.isObject()) { if(error) *error = QStringLiteral("maps.json parse failed: ") + parseError.errorString(); return false; }
    const auto root = document.object();
    MapConfig parsed;
    const auto mapsObject = root.value(QStringLiteral("maps")).toObject();
    if(mapsObject.isEmpty()) { if(error) *error = QStringLiteral("maps.json has no maps"); return false; }
    for(auto it = mapsObject.begin(); it != mapsObject.end(); ++it) {
        const auto row = it.value().toObject();
        const auto tag = row.value(QStringLiteral("tag")).toString().trimmed();
        if(tag.isEmpty()) { if(error) *error = QStringLiteral("maps.json map has no tag: ") + it.key(); return false; }
        QStringList protocolTags;
        for(const auto& value : row.value(QStringLiteral("protocolTags")).toArray()) {
            const auto token = value.toString().trimmed();
            if(token.isEmpty()) { if(error) *error = QStringLiteral("maps.json map has empty protocolTags: ") + it.key(); return false; }
            protocolTags.append(token);
        }
        if(protocolTags.isEmpty()) { if(error) *error = QStringLiteral("maps.json map has no protocolTags: ") + it.key(); return false; }
        parsed.tags.insert(it.key(), tag);
        parsed.protocolTags.insert(it.key(), protocolTags);
    }
    for(const auto& value : root.value(QStringLiteral("order")).toArray()) {
        const auto name = value.toString().trimmed();
        if(name.isEmpty() || parsed.order.contains(name)) { if(error) *error = QStringLiteral("maps.json order invalid"); return false; }
        if(!parsed.tags.contains(name)) { if(error) *error = QStringLiteral("maps.json order references unknown map: ") + name; return false; }
        parsed.order.append(name);
    }
    if(parsed.order.isEmpty()) { if(error) *error = QStringLiteral("maps.json has no order"); return false; }
    for(const auto& value : root.value(QStringLiteral("difficultyEntries")).toArray()) {
        const auto object = value.toObject();
        MapEntry entry;
        entry.map = object.value(QStringLiteral("map")).toString();
        entry.difficulty = object.value(QStringLiteral("difficulty")).toString();
        entry.id = object.value(QStringLiteral("id")).toString();
        entry.level = object.value(QStringLiteral("level")).toString();
        entry.floor = object.value(QStringLiteral("floor")).toInt(1);
        entry.grade = object.value(QStringLiteral("grade")).toInt();
        entry.gameType = object.value(QStringLiteral("gameType")).toInt(3);
        if(entry.map.isEmpty() || entry.difficulty.isEmpty() || entry.id.isEmpty() || entry.level.isEmpty() || !parsed.tags.contains(entry.map)) {
            if(error) *error = QStringLiteral("maps.json contains incomplete difficulty entry");
            return false;
        }
        parsed.entries.append(entry);
    }
    if(parsed.entries.isEmpty()) { if(error) *error = QStringLiteral("maps.json has no difficultyEntries"); return false; }
    const auto protocol = root.value(QStringLiteral("protocol")).toObject();
    for(const auto& value : protocol.value(QStringLiteral("rotationEntries")).toArray()) {
        const auto token = value.toString().trimmed();
        if(token.isEmpty()) { if(error) *error = QStringLiteral("maps.json protocol.rotationEntries invalid"); return false; }
        parsed.rotationEntries.append(token);
    }
    for(const auto& value : protocol.value(QStringLiteral("highRollerTokens")).toArray()) {
        const auto token = value.toString().trimmed();
        if(token.isEmpty()) { if(error) *error = QStringLiteral("maps.json protocol.highRollerTokens invalid"); return false; }
        parsed.highRollerTokens.append(token);
    }
    parsed.dungeonIdPrefix = protocol.value(QStringLiteral("dungeonIdPrefix")).toString().trimmed();
    parsed.contentIdPrefix = protocol.value(QStringLiteral("contentIdPrefix")).toString().trimmed();
    const auto soloSuffix = protocol.value(QStringLiteral("soloSuffix")).toObject();
    for(const auto* key : {"normal", "highroller"}) {
        const auto value = soloSuffix.value(QLatin1String(key)).toString().trimmed();
        if(value.isEmpty()) { if(error) *error = QStringLiteral("maps.json protocol.soloSuffix incomplete"); return false; }
        parsed.soloSuffix.insert(QLatin1String(key), value);
    }
    const auto tierSuffix = protocol.value(QStringLiteral("tierSuffix")).toObject();
    for(const auto* key : {"normal", "highroller"}) {
        const auto value = tierSuffix.value(QLatin1String(key)).toString().trimmed();
        if(value.isEmpty()) { if(error) *error = QStringLiteral("maps.json protocol.tierSuffix incomplete"); return false; }
        parsed.tierSuffix.insert(QLatin1String(key), value);
    }
    if(parsed.rotationEntries.isEmpty() || parsed.highRollerTokens.isEmpty() ||
       parsed.dungeonIdPrefix.isEmpty() || parsed.contentIdPrefix.isEmpty()) {
        if(error) *error = QStringLiteral("maps.json protocol section incomplete");
        return false;
    }
    *config = parsed;
    return true;
}

const MapEntry* findMapEntry(const QVector<MapEntry>& entries, const QString& map, const QString& difficulty) {
    const bool high = difficulty.compare(QStringLiteral("highroller"), Qt::CaseInsensitive) == 0;
    for(const auto& entry : entries) {
        if(entry.map == map && (high == (entry.difficulty == QStringLiteral("highroller"))))
            return &entry;
    }
    return nullptr;
}

bool validMap(const QVector<MapEntry>& entries, const QString& map) {
    for(const auto& entry : entries) if(entry.map == map) return true;
    return false;
}

QString protocolMapForTag(const MapConfig& maps, const QString& tag) {
    for(const auto& map : maps.order) {
        QStringList tokens = maps.protocolTags.value(map);
        tokens.prepend(maps.tags.value(map));
        for(const auto& token : tokens)
            if(!token.isEmpty() && tag.contains(token, Qt::CaseInsensitive)) return map;
    }
    return {};
}

QString protocolDifficultyForTag(const MapConfig& maps, const QString& tag) {
    for(const auto& token : maps.highRollerTokens)
        if(tag.contains(token, Qt::CaseInsensitive)) return QStringLiteral("highroller");
    return QStringLiteral("normal");
}

QByteArray accountNickname(const QString& nickname) {
    ProtoWriter writer;
    writer.str(1, nickname);
    writer.str(2, nickname);
    writer.u(3, 0);
    return writer.out;
}

QByteArray nicknameMessage(const QString& nickname) { return accountNickname(nickname); }

struct TcpClient {
    QByteArray buffer;
    bool reverseAlive = false;
};

quint64 expStartForLevel(int level) {
    quint64 total = 0;
    for(int index = 1; index < level && index < 100; ++index) {
        if(index <= 5) total += 50;
        else if(index <= 15) total += 75;
        else total += 100;
    }
    return total;
}

} // namespace

class SoloWorker final : public QObject {
public:
    explicit SoloWorker(SoloService::Options options) : opt_(std::move(options)) {}

    bool start(QString* error) {
        if(running_) return true;
        logPath_ = QDir(opt_.dataRoot).filePath(QStringLiteral("runtime/logs/offline-lobby.log"));
        QDir().mkpath(QFileInfo(logPath_).absolutePath());
        QDir().mkpath(hallPath(QStringLiteral("saves/hall")));
        QDir().mkpath(hallPath(QStringLiteral("saves/characters")));
        if(!opt_.runtimeDir.isEmpty()) QDir().mkpath(opt_.runtimeDir);
        QFile::remove(logPath_);
        QString failure;
        db_ = std::make_unique<DataStore>(opt_.dataRoot);
        if(!db_->open(&failure)) {
            if(error) *error = QStringLiteral("无法打开单机数据库：") + failure;
            db_.reset();
            return false;
        }
        {
            QString profilePath = opt_.profilePath;
            if(profilePath.isEmpty() && !opt_.mapsPath.isEmpty())
                profilePath = QFileInfo(opt_.mapsPath).absoluteDir().filePath(QStringLiteral("profile.json"));
            if(profilePath.isEmpty()) {
                if(error) *error = QStringLiteral("未提供 adapt/profile.json");
                db_->close();
                db_.reset();
                return false;
            }
            try {
                profile_ = Config::loadAdaptProfile(profilePath);
            } catch(const BackendError& e) {
                if(error) *error = QStringLiteral("单机适配 profile 加载失败：") + e.text;
                db_->close();
                db_.reset();
                return false;
            }
            if(opt_.gameBuild != profile_.build) {
                if(error) *error = QStringLiteral("单机适配版本不一致：运行 %1，profile.json=%2").arg(opt_.gameBuild, profile_.build);
                db_->close();
                db_.reset();
                return false;
            }
            QString mapError;
            if(opt_.mapsPath.isEmpty() || !loadMapConfig(opt_.mapsPath, &maps_, &mapError)) {
                if(error) *error = QStringLiteral("单机地图配置加载失败：") + (opt_.mapsPath.isEmpty() ? QStringLiteral("未提供 adapt/maps.json") : mapError);
                db_->close();
                db_.reset();
                return false;
            }
            if(!validMap(maps_.entries, profile_.defaultMap) || !maps_.tags.contains(profile_.defaultMap)) {
                if(error) *error = QStringLiteral("adapt/maps.json 缺少 profile.json default map：") + profile_.defaultMap;
                db_->close();
                db_.reset();
                return false;
            }
        }
        map_ = db_->getSetting(QStringLiteral("solo.map"), profile_.defaultMap).toString();
        if(!validMap(maps_.entries, map_)) map_ = profile_.defaultMap;
        difficulty_ = db_->getSetting(QStringLiteral("solo.difficulty"), profile_.defaultDifficulty).toString();
        if(difficulty_ != QStringLiteral("normal") && difficulty_ != QStringLiteral("highroller")) difficulty_ = profile_.defaultDifficulty;
        const qint64 defaultId = db_->ensureDefaultSoloCharacter(QStringLiteral("OfflinePlayer"), profile_.defaultClassId, 1, &failure);
        if(defaultId <= 0) {
            if(error) *error = QStringLiteral("无法初始化单机角色：") + (failure.isEmpty() ? QStringLiteral("未知错误") : failure);
            db_->close();
            db_.reset();
            return false;
        }
        auto active = activeCharacter();
        if(!active.isEmpty()) {
            ensureStarter(active, false);
            publishCharacter(active);
        }

        tcp_ = new QTcpServer(this);
        http_ = new QTcpServer(this);
        connect(tcp_, &QTcpServer::newConnection, this, [this] {
            while(tcp_->hasPendingConnections()) attachTcp(tcp_->nextPendingConnection());
        });
        connect(http_, &QTcpServer::newConnection, this, [this] {
            while(http_->hasPendingConnections()) attachHttp(http_->nextPendingConnection());
        });
        if(!tcp_->listen(QHostAddress::LocalHost, quint16(opt_.tcpPort))) {
            if(error) *error = QStringLiteral("无法监听单机大厅端口 127.0.0.1:%1：%2").arg(opt_.tcpPort).arg(tcp_->errorString());
            closeServers();
            if(db_) { db_->close(); db_.reset(); }
            return false;
        }
        if(!http_->listen(QHostAddress::LocalHost, quint16(opt_.httpPort))) {
            if(error) *error = QStringLiteral("无法监听单机 HTTP 端口 127.0.0.1:%1：%2").arg(opt_.httpPort).arg(http_->errorString());
            closeServers();
            if(db_) { db_->close(); db_.reset(); }
            return false;
        }
        const QString hallDir = QDir(opt_.hallRoot).filePath(QStringLiteral("saves/hall"));
        QDir().mkpath(hallDir);
        bridgeWatcher_ = new QFileSystemWatcher(this);
        if(bridgeWatcher_->addPath(hallDir)) {
            connect(bridgeWatcher_, &QFileSystemWatcher::directoryChanged, this, [this](const QString&) { processBridge(); });
            connect(bridgeWatcher_, &QFileSystemWatcher::fileChanged, this, [this](const QString&) { processBridge(); });
        }
        processBridge();
        aliveTimer_ = new QTimer(this);
        aliveTimer_->setInterval(2000);
        connect(aliveTimer_, &QTimer::timeout, this, [this] {
            for(auto it = clients_.begin(); it != clients_.end(); ++it) {
                if(it.value().reverseAlive && it.key() && it.key()->state() == QAbstractSocket::ConnectedState)
                    it.key()->write(frame(5, QByteArray()));
            }
        });
        aliveTimer_->start();
        running_ = true;
        log(QStringLiteral("START tcp=%1 http=%2 session=%3 build=%4 map=%5 difficulty=%6 db=%7")
                .arg(opt_.tcpPort).arg(opt_.httpPort).arg(opt_.session, opt_.gameBuild, map_, difficulty_, db_->path()));
        return true;
    }

    void shutdown() {
        running_ = false;
        if(bridgeWatcher_) bridgeWatcher_->deleteLater();
        if(aliveTimer_) aliveTimer_->stop();
        closeServers();
        for(auto* socket : clients_.keys()) {
            if(socket) {
                socket->disconnect(this);
                socket->abort();
                socket->deleteLater();
            }
        }
        clients_.clear();
        for(auto* socket : httpBuffers_.keys()) {
            if(socket) {
                socket->disconnect(this);
                socket->abort();
                socket->deleteLater();
            }
        }
        httpBuffers_.clear();
        publisher_.clear();
        if(db_) {
            db_->close();
            db_.reset();
        }
        log(QStringLiteral("STOP"));
    }

private:
    void closeServers() {
        if(tcp_) { tcp_->close(); tcp_->deleteLater(); tcp_ = nullptr; }
        if(http_) { http_->close(); http_->deleteLater(); http_ = nullptr; }
    }

    void log(const QString& message) {
        if(logPath_.isEmpty()) return;
        QDir().mkpath(QFileInfo(logPath_).absolutePath());
        QFile file(logPath_);
        if(file.open(QIODevice::WriteOnly | QIODevice::Append)) {
            file.write((QDateTime::currentDateTime().toString(Qt::ISODateWithMs) + u' ' + message + u'\n').toUtf8());
        }
    }

    QString hallPath(const QString& relative) const { return QDir(opt_.hallRoot).filePath(relative); }
    QString savesHall(const QString& name) const { return hallPath(QStringLiteral("saves/hall/") + name); }
    QString starterKitPath(int classId) const {
        return hallPath(QStringLiteral("tools/output/starter-kits/%1/class-%2.txt").arg(opt_.gameBuild).arg(classId));
    }

    QMap<QString, QString> readState() const { return parseKeyValues(readFileBytes(savesHall(QStringLiteral("state.txt")))); }

    QJsonObject activeCharacter() const {
        if(!db_) return {};
        const qint64 id = db_->selectedSoloCharacter();
        if(id <= 0) return {};
        auto character = db_->soloCharacter(id);
        if(character.isEmpty()) return {};
        if(character.value(QStringLiteral("classId")).toInt() < 1) character.insert(QStringLiteral("classId"), profile_.defaultClassId);
        return character;
    }

    QJsonObject syncClass() {
        return activeCharacter();
    }

    int selectedClassFallback(const QJsonObject& active) const {
        const int activeClass = active.value(QStringLiteral("classId")).toInt(0);
        return profile_.validClassId(activeClass) ? activeClass : profile_.defaultClassId;
    }

    void writeNativeLogin() {
        writeAtomic(savesHall(QStringLiteral("native-login.txt")),
                    QStringLiteral("session=%1\nready=1\n").arg(opt_.session).toUtf8());
    }

    void signalLoginReady() {
        if(opt_.runtimeDir.isEmpty()) return;
        QDir().mkpath(opt_.runtimeDir);
        writeAtomic(QDir(opt_.runtimeDir).filePath(QStringLiteral("login-ready.txt")),
                    QDateTime::currentDateTimeUtc().toString(Qt::ISODate).toUtf8());
    }

    void writeNativeSelection(const QJsonObject& active) {
        writeAtomic(savesHall(QStringLiteral("native-selection.txt")),
                    QStringLiteral("class=%1\ncharacter_id=%2\nsession=%3\n")
                        .arg(active.value(QStringLiteral("classId")).toInt())
                        .arg(active.value(QStringLiteral("characterId")).toString(), opt_.session).toUtf8());
    }

    void writeNativeMap(const QJsonObject& active) {
        const int classId = active.isEmpty() ? selectedClassFallback(active) : active.value(QStringLiteral("classId")).toInt(profile_.defaultClassId);
        writeAtomic(savesHall(QStringLiteral("native-map.txt")),
                    QStringLiteral("map=%1\ndifficulty=%2\nclass=%3\nsession=%4\n")
                        .arg(map_, difficulty_).arg(classId).arg(opt_.session).toUtf8());
    }

    void writeNativeAction(int classId, const QString& map, const QString& difficulty) {
        const QString sequence = QString::number(QDateTime::currentMSecsSinceEpoch()) + u'-' + QString::number(++seq_);
        writeAtomic(savesHall(QStringLiteral("native-action.txt")),
                    QStringLiteral("seq=%1\nsession=%2\naction=enter\nclass=%3\nmap=%4\ndifficulty=%5\nmode=exploration\n")
                        .arg(sequence, opt_.session).arg(classId).arg(map, difficulty).toUtf8());
    }

    void writeDeathDone(const QMap<QString, QString>& death) {
        writeAtomic(savesHall(QStringLiteral("death-done.txt")),
                    QStringLiteral("id=%1\nseq=%2\nsession=%3\n")
                        .arg(death.value(QStringLiteral("id")), death.value(QStringLiteral("seq")), opt_.session).toUtf8());
    }

    void writeActiveCharacter(const QJsonObject& active) {
        const QString dir = hallPath(QStringLiteral("saves/characters/") + active.value(QStringLiteral("characterId")).toString());
        QDir().mkpath(dir);
        const int level = qBound(1, active.value(QStringLiteral("level")).toInt(1), 100);
        const qint64 experience = active.value(QStringLiteral("experience")).toVariant().toLongLong();
        const quint64 expBegin = expStartForLevel(level);
        const quint64 expLimit = expStartForLevel(qMin(100, level + 1));
        const QByteArray text = QStringLiteral("id=%1\nclass=%2\nlevel=%3\nmaxLevel=100\nname=%4\ngender=%5\nexp=%6\nexpBegin=%7\nexpLimit=%8\n")
                                    .arg(active.value(QStringLiteral("characterId")).toString())
                                    .arg(active.value(QStringLiteral("classId")).toInt())
                                    .arg(level)
                                    .arg(active.value(QStringLiteral("name")).toString())
                                    .arg(active.value(QStringLiteral("gender")).toInt(1))
                                    .arg(experience)
                                    .arg(expBegin)
                                    .arg(expLimit).toUtf8();
        writeAtomic(hallPath(QStringLiteral("saves/characters/active-character.txt")), text);
        writeAtomic(QDir(dir).filePath(QStringLiteral("appearance.txt")),
                    QStringLiteral("gender=%1\n").arg(active.value(QStringLiteral("gender")).toInt(1)).toUtf8());
    }

    void writeEmptyActive() {
        writeAtomic(hallPath(QStringLiteral("saves/characters/active-character.txt")), QByteArrayLiteral("id=\nclass=0\n"));
    }

    void publishCharacter(const QJsonObject& active) {
        if(active.isEmpty()) {
            writeEmptyActive();
            return;
        }
        writeActiveCharacter(active);
        writeNativeSelection(active);
    }

    quint64 randomItemId() const {
        auto* generator = QRandomGenerator::global();
        const quint64 value = (quint64(generator->generate()) << 32) | generator->generate();
        return 1000000000000ULL + (value % 8000000000000ULL);
    }

    bool ensureStarter(const QJsonObject& character, bool force = false, int classOverride = 0) {
        if(character.isEmpty()) return false;
        const int classId = classOverride > 0 ? classOverride : character.value(QStringLiteral("classId")).toInt(profile_.defaultClassId);
        const QString characterId = character.value(QStringLiteral("characterId")).toString();
        const QString base = hallPath(QStringLiteral("saves/characters/") + characterId);
        const QString carry = QDir(base).filePath(QStringLiteral("carry"));
        QDir().mkpath(carry);
        QDir().mkpath(QDir(base).filePath(QStringLiteral("storage")));
        const QString headPath = QDir(carry).filePath(QStringLiteral("%1-class-%2.head").arg(opt_.gameBuild).arg(classId));
        if(!force && QFileInfo::exists(headPath)) return true;
        QFile kit(starterKitPath(classId));
        if(!kit.open(QIODevice::ReadOnly)) {
            log(QStringLiteral("STARTER missing kit=%1").arg(kit.fileName()));
            return false;
        }
        QByteArray text = kit.readAll();
        kit.close();
        auto lines = text.split('\n');
        QSet<int> recordIndices;
        QSet<quint64> usedIds;
        for(int lineIndex = 0; lineIndex < lines.size(); ++lineIndex) {
            QByteArray line = lines.at(lineIndex);
            const bool carriage = line.endsWith('\r');
            if(carriage) line.chop(1);
            auto parts = line.split('\t');
            if(parts.size() >= 3 && parts.at(0).startsWith("records/")) {
                const QByteArray key = parts.at(0);
                if(key.endsWith("/ItemUniqueId")) {
                    quint64 value = randomItemId();
                    while(usedIds.contains(value)) value = randomItemId();
                    usedIds.insert(value);
                    parts[2] = QByteArray::number(value);
                    line = parts.join('\t');
                    if(carriage) line.append('\r');
                    lines[lineIndex] = line;
                    bool ok = false;
                    const int index = key.split('/').value(1).toInt(&ok);
                    if(ok && index > 0) recordIndices.insert(index);
                } else if(key.endsWith("/LootState") || key.endsWith("/Tradable")) {
                    parts[2] = "1";
                    line = parts.join('\t');
                    if(carriage) line.append('\r');
                    lines[lineIndex] = line;
                }
            }
        }
        const int count = recordIndices.size();
        const QString fileName = QStringLiteral("profile-%1-c%2-%3-%4-%5.txt")
                                     .arg(opt_.gameBuild).arg(classId)
                                     .arg(QDateTime::currentSecsSinceEpoch()).arg(++fileSeq_)
                                     .arg(100000 + int(QRandomGenerator::global()->bounded(900000)));
        if(!writeAtomic(QDir(carry).filePath(fileName), lines.join('\n'))) {
            log(QStringLiteral("STARTER write failed character=%1").arg(characterId));
            return false;
        }
        const QByteArray head = QStringLiteral("WAREHOUSE_V1\t%1\t%2\n%3\t%4\n")
                                    .arg(opt_.gameBuild).arg(classId).arg(fileName).arg(count).toUtf8();
        if(!writeAtomic(headPath, head)) {
            log(QStringLiteral("STARTER head failed character=%1").arg(characterId));
            return false;
        }
        log(QStringLiteral("STARTER character=%1 class=%2 items=%3").arg(characterId).arg(classId).arg(count));
        return true;
    }

    // ---- protobuf bodies ---------------------------------------------------
    QByteArray encodeItem(const QJsonObject& row, int defaultInventoryId) const {
        ProtoWriter item;
        const qint64 rowId = row.value(QStringLiteral("id")).toVariant().toLongLong();
        item.u(1, 1000000000000ULL + quint64(rowId));
        QString itemId = row.value(QStringLiteral("itemId")).toString();
        if(!itemId.contains(QChar(u':'))) itemId = QStringLiteral("DesignDataItem:") + itemId;
        item.str(2, itemId);
        item.u(3, quint64(qMax(1, row.value(QStringLiteral("quantity")).toInt(1))));
        int inventoryId = defaultInventoryId;
        const QJsonDocument document = QJsonDocument::fromJson(row.value(QStringLiteral("data")).toString().toUtf8());
        if(document.isObject() && document.object().contains(QStringLiteral("inventoryId")))
            inventoryId = document.object().value(QStringLiteral("inventoryId")).toInt(defaultInventoryId);
        item.u(4, quint64(inventoryId));
        item.u(5, quint64(qMax(0, row.value(QStringLiteral("slot")).toInt(0))));
        return item.out;
    }

    QByteArray classListBody() const {
        ProtoWriter out;
        for(int index = 1; index <= profile_.classNames.size(); ++index) {
            ProtoWriter entry;
            entry.str(1, profile_.classDesign(index));
            entry.u(3, 1);
            out.msg(1, entry.out);
        }
        for(const auto& extra : profile_.extraClasses) {
            ProtoWriter entry;
            entry.str(1, extra.second);
            entry.u(3, 0);
            out.msg(1, entry.out);
        }
        return out.out;
    }

    QByteArray policyBody() const {
        static const QVector<QPair<quint32, quint32>> values = {
            {1, 200}, {2, 3000}, {3, 5}, {4, 100}, {5, 3000}, {6, 5}, {7, 0}, {8, 10000},
            {9, 3000}, {10, 5}, {11, 1}, {12, 1}, {13, 0}, {14, 1}, {15, 10}, {21, 2},
            {25, 100}, {26, 5}, {27, 3600}, {28, 3600}, {29, 10}, {30, 999999}, {31, 0}, {32, 0},
            {33, 1}, {39, 0}, {40, 0}, {41, 1}, {42, 0}, {43, 0}, {46, 0}, {47, 0},
            {48, 0}, {49, 0}, {50, 0}, {51, 0}, {52, 0}, {53, 1}, {54, 1}, {59, 1},
            {62, 1}, {66, 1}, {84, 1}
        };
        ProtoWriter out;
        for(const auto& pair : values) {
            ProtoWriter policy;
            policy.u(1, pair.first);
            policy.u(2, pair.second);
            out.msg(1, policy.out);
        }
        return out.out;
    }

    QByteArray mapRotationBody() const {
        ProtoWriter out;
        int index = 0;
        for(const auto& name : maps_.rotationEntries) {
            ProtoWriter normal;
            normal.u(1, quint64(index * 2 + 1));
            normal.str(2, maps_.dungeonIdPrefix + name + maps_.soloSuffix.value(QStringLiteral("normal")));
            out.msg(1, normal.out);
            ProtoWriter high;
            high.u(1, quint64(index * 2 + 2));
            high.str(2, maps_.dungeonIdPrefix + name + maps_.soloSuffix.value(QStringLiteral("highroller")));
            out.msg(1, high.out);
            ++index;
        }
        out.str(3, QStringLiteral("2026-12-31"));
        out.str(4, QStringLiteral("00:00:00"));
        return out.out;
    }

    QByteArray openDungeonBody() const {
        ProtoWriter out;
        int mapIndex = 0;
        for(const auto& mapId : maps_.order) {
            const auto name = maps_.tags.value(mapId);
            for(int tier = 0; tier < 2; ++tier) {
                ProtoWriter gearPool;
                gearPool.u(1, 1);
                gearPool.u(2, 0);
                gearPool.u(3, 2147483647ULL);
                ProtoWriter dungeonPool;
                dungeonPool.u(1, 1);
                dungeonPool.u(2, 8);
                dungeonPool.u(3, 0);
                dungeonPool.u(4, quint64(tier ? 300 : 0));
                dungeonPool.u(5, quint64(tier ? 15 : 1));
                dungeonPool.u(6, 0);
                dungeonPool.u(7, 1);
                dungeonPool.u(8, 0);
                dungeonPool.u(9, 0);
                ProtoWriter info;
                info.u(1, quint64(mapIndex * 2 + tier + 1));
                info.u(2, quint64(tier ? 5 : 3));
                info.msg(3, gearPool.out);
                info.msg(4, dungeonPool.out);
                info.str(5, maps_.contentIdPrefix + name + u'.' + maps_.tierSuffix.value(tier ? QStringLiteral("highroller") : QStringLiteral("normal")));
                info.str(6, QString());
                info.u(7, 0);
                out.msg(1, info.out);
            }
            ++mapIndex;
        }
        return out.out;
    }

    QByteArray selectedDungeonBody() const {
        QString map = map_;
        QString difficulty = difficulty_;
        const auto preferences = parseKeyValues(readFileBytes(savesHall(QStringLiteral("preferences.txt"))));
        if(validMap(maps_.entries, preferences.value(QStringLiteral("map")))) map = preferences.value(QStringLiteral("map"));
        if(!preferences.value(QStringLiteral("difficulty")).isEmpty()) difficulty = preferences.value(QStringLiteral("difficulty"));
        const bool high = difficulty == QStringLiteral("highroller");
        int mapIndex = 0;
        for(int index = 0; index < maps_.order.size(); ++index)
            if(map == maps_.order.at(index)) mapIndex = index;
        ProtoWriter out;
        out.u(1, quint64(mapIndex * 2 + (high ? 2 : 1)));
        out.str(2, maps_.contentIdPrefix + maps_.tags.value(map) + u'.' + maps_.tierSuffix.value(high ? QStringLiteral("highroller") : QStringLiteral("normal")));
        out.u(3, 1);
        return out.out;
    }

    QByteArray arenaScheduleBody() const {
        ProtoWriter schedule;
        schedule.u(1, 9);
        schedule.u(2, 0);
        schedule.u(3, 4294967295ULL);
        ProtoWriter out;
        out.msg(1, schedule.out);
        return out.out;
    }

    QByteArray gameServerBody() const {
        ProtoWriter out;
        out.u(1, quint64(opt_.gameUdpPort));
        out.str(2, QStringLiteral("127.0.0.1"));
        out.str(3, QStringLiteral("sess1"));
        out.str(4, QStringLiteral("1"));
        out.msg(5, nicknameMessage(QStringLiteral("OfflinePlayer")));
        out.str(6, QStringLiteral("http://127.0.0.1:%1").arg(opt_.httpPort));
        out.u(7, 0);
        out.u(8, 0);
        return out.out;
    }

    QByteArray rosterBody(int page) const {
        const QJsonArray rows = db_->soloCharacters();
        const int total = rows.size();
        const int pageIndex = qBound(1, page, 2);
        ProtoWriter out;
        out.u(1, quint64(total));
        out.u(2, quint64(pageIndex));
        const int start = (pageIndex - 1) * 6;
        for(int index = 0; index < 6 && start + index < total; ++index) {
            const auto character = rows.at(start + index).toObject();
            const quint64 created = quint64(character.value(QStringLiteral("createdAt")).toVariant().toLongLong());
            ProtoWriter info;
            info.u(1, quint64(start + index));
            info.str(2, character.value(QStringLiteral("characterId")).toString());
            info.msg(3, nicknameMessage(character.value(QStringLiteral("name")).toString()));
            info.str(4, profile_.classDesign(character.value(QStringLiteral("classId")).toInt(profile_.defaultClassId)));
            info.u(5, created);
            info.u(6, quint64(character.value(QStringLiteral("gender")).toInt(1)));
            info.u(7, quint64(character.value(QStringLiteral("level")).toInt(1)));
            info.u(8, created);
            info.u(13, 0);
            info.u(14, quint64(start + index + 1));
            out.msg(3, info.out);
        }
        for(int index = 0; index < 6; ++index) {
            ProtoWriter slot;
            slot.u(1, quint64((pageIndex - 1) * 6 + index));
            slot.u(2, 0);
            slot.u(3, 0);
            slot.u(4, 0);
            out.msg(4, slot.out);
        }
        out.u(5, 12);
        return out.out;
    }

    QByteArray characterInfoBody() {
        const auto active = syncClass();
        ProtoWriter out;
        if(active.isEmpty()) {
            out.u(1, 2);
            return out.out;
        }
        const qint64 id = active.value(QStringLiteral("id")).toVariant().toLongLong();
        ProtoWriter base;
        base.str(1, QStringLiteral("1"));
        base.str(2, QStringLiteral("离线冒险者"));
        base.msg(3, nicknameMessage(active.value(QStringLiteral("name")).toString()));
        base.str(4, profile_.classDesign(active.value(QStringLiteral("classId")).toInt(profile_.defaultClassId)));
        base.str(5, active.value(QStringLiteral("characterId")).toString());
        base.u(6, quint64(active.value(QStringLiteral("gender")).toInt(1)));
        base.u(7, quint64(active.value(QStringLiteral("level")).toInt(1)));
        for(const auto& value : db_->containerItems(id, QStringLiteral("inventory")))
            base.msg(9, encodeItem(value.toObject(), 2));
        const auto storage = db_->containerItems(id, QStringLiteral("storage"));
        for(const auto& value : storage) base.msg(10, encodeItem(value.toObject(), 4));
        ProtoWriter storagePage;
        storagePage.u(1, 4);
        for(const auto& value : storage) storagePage.msg(2, encodeItem(value.toObject(), 4));
        storagePage.u(3, 1);
        base.msg(11, storagePage.out);
        ProtoWriter sharedPage;
        sharedPage.u(1, 20);
        sharedPage.u(3, 1);
        base.msg(11, sharedPage.out);
        out.u(1, 1);
        out.msg(2, base.out);
        return out.out;
    }

    QByteArray inventoryBody() {
        const auto active = syncClass();
        ProtoWriter out;
        out.u(1, 1);
        if(active.isEmpty()) return out.out;
        const qint64 id = active.value(QStringLiteral("id")).toVariant().toLongLong();
        for(const auto& value : db_->containerItems(id, QStringLiteral("inventory")))
            out.msg(2, encodeItem(value.toObject(), 2));
        return out.out;
    }

    QByteArray storageBody() {
        const auto active = syncClass();
        ProtoWriter out;
        out.u(1, 1);
        if(active.isEmpty()) return out.out;
        const qint64 id = active.value(QStringLiteral("id")).toVariant().toLongLong();
        for(const auto& kind : {QStringLiteral("storage"), QStringLiteral("warehouse")}) {
            for(const auto& value : db_->containerItems(id, kind))
                out.msg(2, encodeItem(value.toObject(), 4));
        }
        return out.out;
    }

    QByteArray partyBody() {
        const auto active = syncClass();
        if(active.isEmpty()) return {};
        ProtoWriter info;
        info.str(1, QStringLiteral("1"));
        info.str(2, QStringLiteral("离线冒险者"));
        info.msg(3, nicknameMessage(active.value(QStringLiteral("name")).toString()));
        info.str(4, profile_.classDesign(active.value(QStringLiteral("classId")).toInt(profile_.defaultClassId)));
        info.str(5, active.value(QStringLiteral("characterId")).toString());
        info.u(6, quint64(active.value(QStringLiteral("gender")).toInt(1)));
        info.u(7, quint64(active.value(QStringLiteral("level")).toInt(1)));
        info.u(8, 1);
        info.u(9, 0);
        info.u(10, 0);
        info.u(12, 0);
        info.u(14, 0);
        ProtoWriter out;
        out.msg(1, info.out);
        return out.out;
    }

    QByteArray classEquipInfoBody() {
        const auto active = syncClass();
        const int level = active.isEmpty() ? 1 : active.value(QStringLiteral("level")).toInt(1);
        static const int perkLevels[] = {1, 5, 10, 15};
        ProtoWriter out;
        for(int index = 0; index < 4; ++index) {
            ProtoWriter entry;
            entry.u(1, quint64(index + 1));
            entry.u(2, level >= perkLevels[index] ? 1ULL : 0ULL);
            entry.u(3, quint64(perkLevels[index]));
            entry.u(4, 1);
            out.msg(1, entry.out);
        }
        for(int index = 0; index < 2; ++index) {
            ProtoWriter entry;
            entry.u(1, quint64(index + 5));
            entry.u(2, 1);
            entry.u(4, 2);
            out.msg(1, entry.out);
        }
        return out.out;
    }

    QByteArray classLevelBody() {
        const auto active = syncClass();
        const int level = active.isEmpty() ? 1 : qBound(1, active.value(QStringLiteral("level")).toInt(1), 100);
        const qint64 experience = active.isEmpty() ? 0 : active.value(QStringLiteral("experience")).toVariant().toLongLong();
        ProtoWriter out;
        out.u(1, quint64(level));
        out.u(2, quint64(experience));
        out.u(3, expStartForLevel(level));
        out.u(4, expStartForLevel(qMin(100, level + 1)));
        out.u(7, 0);
        out.u(8, 0);
        out.u(9, 0);
        return out.out;
    }

    QByteArray loginBody() const {
        ProtoWriter account;
        account.str(1, QStringLiteral("1"));
        ProtoWriter dlc;
        dlc.u(1, 1);
        dlc.u(2, 2592000000ULL);
        ProtoWriter out;
        out.u(1, 1);
        out.msg(2, account.out);
        out.u(3, 0);
        out.str(4, QStringLiteral("127.0.0.1:%1").arg(opt_.tcpPort));
        out.str(5, QStringLiteral("offline-session"));
        out.str(6, QStringLiteral("1"));
        out.u(7, 1);
        out.str(14, QStringLiteral("offline-local"));
        out.u(15, 0);
        out.u(16, 0);
        out.u(17, 0);
        out.u(19, 3);
        out.u(20, 0);
        out.u(21, 0);
        out.u(22, 0);
        out.u(23, 1);
        out.u(24, 2147483647ULL);
        out.msg(25, dlc.out);
        out.u(26, 0);
        return out.out;
    }

    QByteArray dlcCheckBody(int dlcType) const {
        ProtoWriter dlc;
        dlc.u(1, 1);
        dlc.u(2, 86400000);
        ProtoWriter out;
        out.u(1, 1);
        out.u(2, quint64(dlcType));
        out.msg(3, dlc.out);
        return out.out;
    }

    QByteArray pingInfoBody() const {
        ProtoWriter out;
        out.u(1, 1);
        out.str(2, QStringLiteral("http://127.0.0.1:%1/ping").arg(opt_.httpPort));
        out.str(3, QStringLiteral("offline-local"));
        out.u(4, 600000);
        out.u(5, 1);
        return out.out;
    }

    // ---- socket plumbing ---------------------------------------------------
    void attachTcp(QTcpSocket* socket) {
        clients_.insert(socket, TcpClient{});
        connect(socket, &QTcpSocket::readyRead, this, [this, socket] { onTcpReady(socket); });
        connect(socket, &QTcpSocket::disconnected, this, [this, socket] {
            clients_.remove(socket);
            if(publisher_.data() == socket) publisher_.clear();
            socket->deleteLater();
        });
    }

    void sendBody(QTcpSocket* socket, quint16 cmd, const QByteArray& body) {
        if(!socket || socket->state() != QAbstractSocket::ConnectedState) return;
        if(clients_.contains(socket)) publisher_ = socket;
        socket->write(frame(cmd, body));
    }

    void sendWave(QTcpSocket* socket) {
        {
            ProtoWriter w;
            w.str(1, QStringLiteral("OfflineLocal"));
            w.u(2, 1);
            w.u(3, 0);
            sendBody(socket, 921, w.out);
        }
        sendBody(socket, 10500, QByteArray());
        {
            ProtoWriter owned;
            owned.str(1, QStringLiteral("Id_DLCPack_SeasonalPack"));
            owned.u(2, 0);
            ProtoWriter status;
            status.u(1, 2);
            status.msg(2, owned.out);
            sendBody(socket, 10550, status.out);
        }
        {
            ProtoWriter dlc;
            dlc.str(1, QStringLiteral("Id_DLCPack_SeasonalPack"));
            dlc.i(2, 1);
            dlc.i(3, 0);
            dlc.i(4, 0);
            dlc.i(5, 0);
            ProtoWriter info;
            info.msg(1, dlc.out);
            info.i(2, QDateTime::currentMSecsSinceEpoch());
            sendBody(socket, 10552, info.out);
        }
        sendBody(socket, 55, QByteArray());
        sendBody(socket, 70, QByteArray());
        sendBody(socket, 69, QByteArray());
        sendBody(socket, 54, QByteArray());
        sendBody(socket, 10100, mapRotationBody());
        sendBody(socket, 10670, arenaScheduleBody());
        { ProtoWriter w; w.u(1, 1); sendBody(socket, 10640, w.out); }
        sendBody(socket, 4001, QByteArray());
        sendBody(socket, 10101, openDungeonBody());
        sendBody(socket, 1019, selectedDungeonBody());
        sendBody(socket, 90, QByteArray());
        { ProtoWriter w; w.u(1, 1); sendBody(socket, 93, w.out); }
        { ProtoWriter w; w.u(1, 0); w.u(2, 0); sendBody(socket, 94, w.out); }
        sendBody(socket, 758, QByteArray());
        { ProtoWriter w; w.u(1, 0); sendBody(socket, 759, w.out); }
        { ProtoWriter w; w.u(1, 1); sendBody(socket, 10700, w.out); }
        sendBody(socket, 10712, QByteArray());
    }

    void sendLobbyComplete(QTcpSocket* socket) {
        ProtoWriter w;
        w.u(1, 1);
        sendBody(socket, 10020, w.out);
    }

    void onTcpReady(QTcpSocket* socket) {
        auto it = clients_.find(socket);
        if(it == clients_.end()) return;
        it->buffer.append(socket->readAll());
        while(it->buffer.size() >= 8) {
            const QByteArray& buffer = it->buffer;
            const quint32 length = quint32(quint8(buffer[0])) | (quint32(quint8(buffer[1])) << 8) |
                                   (quint32(quint8(buffer[2])) << 16) | (quint32(quint8(buffer[3])) << 24);
            const quint16 cmd = quint16(quint8(buffer[4])) | (quint16(quint8(buffer[5])) << 8);
            if(length < 8 || length > 16u * 1024u * 1024u) {
                log(QStringLiteral("TCP invalid frame length=%1").arg(length));
                socket->disconnectFromHost();
                return;
            }
            if(quint32(it->buffer.size()) < length) break;
            const QByteArray body = it->buffer.mid(8, int(length) - 8);
            it->buffer.remove(0, int(length));
            handleCommand(socket, cmd, body);
            it = clients_.find(socket);
            if(it == clients_.end()) return;
        }
    }

    void scheduleGameServer(QTcpSocket* socket, int delayMs) {
        QPointer<QTcpSocket> guard(socket);
        QTimer::singleShot(delayMs, this, [this, guard] {
            if(guard && clients_.contains(guard.data())) sendBody(guard.data(), 753, gameServerBody());
        });
    }

    void handleCommand(QTcpSocket* socket, quint16 cmd, const QByteArray& body) {
        log(QStringLiteral("RECV cmd=%1 len=%2").arg(cmd).arg(body.size()));
        ProtoFields fields;
        if(!body.isEmpty()) decodeProto(body, fields);
        switch(cmd) {
        case 1:
            sendBody(socket, 2, QByteArray());
            break;
        case 6: {
            ProtoWriter w;
            w.u(1, 1);
            sendBody(socket, 7, w.out);
            break;
        }
        case 11:
            sendBody(socket, 12, loginBody());
            {
                ProtoWriter w;
                w.str(1, QStringLiteral("OfflineLocal"));
                w.u(2, 1);
                w.u(3, 0);
                sendBody(socket, 921, w.out);
            }
            sendBody(socket, 25, classListBody());
            sendBody(socket, 10050, policyBody());
            break;
        case 23:
            { ProtoWriter w; w.u(1, 1); sendBody(socket, 24, w.out); }
            sendWave(socket);
            sendLobbyComplete(socket);
            break;
        case 26: {
            sendBody(socket, 27, QByteArray());
            { ProtoWriter w; w.u(1, 1); sendBody(socket, 10692, w.out); }
            { ProtoWriter w; w.u(1, 1); sendBody(socket, 10693, w.out); }
            if(clients_.contains(socket)) clients_[socket].reverseAlive = true;
            writeNativeLogin();
            QPointer<QTcpSocket> guard(socket);
            QTimer::singleShot(100, this, [this, guard] {
                QTcpSocket* target = guard.data();
                if(!target || !clients_.contains(target)) return;
                sendWave(target);
                sendLobbyComplete(target);
                sendBody(target, 18, rosterBody(pageIndex_));
                signalLoginReady();
            });
            break;
        }
        case 15: {
            const QString nickname = fields.s(1);
            const int classId = profile_.classIdFromString(fields.s(2));
            int gender = int(fields.u(3, 1));
            if(gender != 1 && gender != 2) gender = 1;
            QString failure;
            const qint64 id = db_->createSoloCharacter(nickname, classId, gender, &failure);
            ProtoWriter result;
            if(id <= 0) {
                log(QStringLiteral("CHARACTER_CREATE rejected name=%1 class=%2 error=%3").arg(nickname).arg(classId).arg(failure));
                result.u(1, 2);
                sendBody(socket, 16, result.out);
                break;
            }
            auto active = activeCharacter();
            ensureStarter(active, false);
            pageIndex_ = 1;
            publishCharacter(active);
            result.u(1, 1);
            sendBody(socket, 16, result.out);
            sendBody(socket, 18, rosterBody(1));
            break;
        }
        case 17: {
            sendBody(socket, 25, classListBody());
            int page = pendingPage_ > 0 ? pendingPage_ : int(fields.u(1, 1));
            pendingPage_ = 0;
            if(page < 1 || page > 2) page = 1;
            pageIndex_ = page;
            sendBody(socket, 18, rosterBody(page));
            break;
        }
        case 19: {
            const qint64 id = parseProtocolCharacterId(fields.s(1));
            QString failure;
            ProtoWriter result;
            if(!db_->deleteSoloCharacter(id, &failure)) {
                log(QStringLiteral("CHARACTER_DELETE rejected id=%1 error=%2").arg(fields.s(1), failure));
                result.u(1, 2);
                sendBody(socket, 20, result.out);
                break;
            }
            result.u(1, 1);
            result.u(2, 0);
            sendBody(socket, 20, result.out);
            auto active = activeCharacter();
            if(!active.isEmpty()) publishCharacter(active);
            else writeEmptyActive();
            sendBody(socket, 18, rosterBody(pageIndex_));
            break;
        }
        case 41:
            pageIndex_ = selectedPage();
            pendingPage_ = pageIndex_;
            { ProtoWriter w; w.u(1, 1); sendBody(socket, 42, w.out); }
            sendBody(socket, 18, rosterBody(pageIndex_));
            break;
        case 21: {
            const qint64 id = parseProtocolCharacterId(fields.s(1));
            QString failure;
            ProtoWriter result;
            if(id <= 0 || !db_->selectSoloCharacter(id, &failure)) {
                log(QStringLiteral("LOBBY_ENTER rejected id=%1 error=%2").arg(fields.s(1), failure));
                result.u(1, 2);
                sendBody(socket, 22, result.out);
                break;
            }
            auto active = activeCharacter();
            ensureStarter(active, false);
            publishCharacter(active);
            result.u(1, 1);
            result.str(2, QStringLiteral("1"));
            sendBody(socket, 22, result.out);
            sendBody(socket, 44, characterInfoBody());
            sendBody(socket, 1009, partyBody());
            sendBody(socket, 1019, selectedDungeonBody());
            sendBody(socket, 502, inventoryBody());
            sendBody(socket, 552, storageBody());
            sendBody(socket, 90, QByteArray());
            break;
        }
        case 43:
            sendBody(socket, 44, characterInfoBody());
            break;
        case 501:
            sendBody(socket, 502, inventoryBody());
            break;
        case 503:
            sendBody(socket, 504, inventoryBody());
            break;
        case 49:
            handleTrainingReturn();
            sendBody(socket, 1019, selectedDungeonBody());
            { ProtoWriter w; w.u(1, 1); sendBody(socket, 50, w.out); }
            sendBody(socket, 44, characterInfoBody());
            sendBody(socket, 502, inventoryBody());
            break;
        case 51: {
            const QString tag = fields.s(2);
            const QString map = protocolMapForTag(maps_, tag);
            ProtoWriter result;
            if(map.isEmpty()) {
                result.u(1, 2);
                result.u(2, fields.u(1, 0));
                result.str(3, tag);
                result.u(4, fields.u(3, 0));
                sendBody(socket, 52, result.out);
                break;
            }
            difficulty_ = protocolDifficultyForTag(maps_, tag);
            map_ = map;
            db_->setSetting(QStringLiteral("solo.map"), map_);
            db_->setSetting(QStringLiteral("solo.difficulty"), difficulty_);
            writeNativeMap(activeCharacter());
            result.u(1, 1);
            result.u(2, fields.u(1, 0));
            result.str(3, tag);
            result.u(4, fields.u(3, 0));
            sendBody(socket, 52, result.out);
            break;
        }
        case 751: {
            const auto state = readState();
            int classId = 0;
            QString map = map_;
            QString difficulty = difficulty_;
            QString contentId;
            bool valid = false;
            if(!state.isEmpty()) {
                const bool sameSession = state.value(QStringLiteral("session")) == opt_.session;
                const QString phase = state.value(QStringLiteral("phase"));
                if(sameSession && (phase == QStringLiteral("admission") || phase == QStringLiteral("loading") || phase == QStringLiteral("dungeon"))) {
                    ProtoWriter w;
                    w.u(1, 1);
                    sendBody(socket, 752, w.out);
                    break;
                }
                map = state.value(QStringLiteral("map"));
                difficulty = state.value(QStringLiteral("difficulty"));
                bool classOk = false;
                classId = state.value(QStringLiteral("class")).toInt(&classOk);
                const bool modeOk = state.value(QStringLiteral("mode")) == QStringLiteral("exploration") || state.value(QStringLiteral("mode")) == QStringLiteral("training");
                const bool diffOk = difficulty == QStringLiteral("normal") || difficulty == QStringLiteral("highroller") || difficulty == QStringLiteral("eldritch");
                valid = sameSession && phase == QStringLiteral("hall") && validMap(maps_.entries, map) && diffOk && modeOk && classOk && profile_.validClassId(classId);
            } else {
                const auto active = activeCharacter();
                if(!active.isEmpty()) {
                    classId = active.value(QStringLiteral("classId")).toInt(profile_.defaultClassId);
                    valid = profile_.validClassId(classId) && (difficulty == QStringLiteral("normal") || difficulty == QStringLiteral("highroller"));
                }
            }
            if(!valid) {
                ProtoWriter w;
                w.u(1, 2);
                sendBody(socket, 752, w.out);
                break;
            }
            if(difficulty == QStringLiteral("highroller")) {
                const auto active = activeCharacter();
                if(active.value(QStringLiteral("level")).toInt(1) < 15) {
                    ProtoWriter w;
                    w.u(1, 2);
                    sendBody(socket, 752, w.out);
                    break;
                }
            }
            map_ = map;
            difficulty_ = difficulty;
            contentId = maps_.contentIdPrefix + maps_.tags.value(map) + u'.' + maps_.tierSuffix.value(difficulty == QStringLiteral("highroller") ? QStringLiteral("highroller") : QStringLiteral("normal"));
            writeNativeAction(classId, map, difficulty);
            ProtoWriter w;
            w.u(1, 1);
            w.u(2, 0);
            w.str(3, contentId);
            sendBody(socket, 752, w.out);
            if(opt_.testHandoff) scheduleGameServer(socket, 300);
            break;
        }
        case 63: {
            ProtoWriter w;
            w.u(1, 1);
            sendBody(socket, 64, w.out);
            if(opt_.testHandoff) scheduleGameServer(socket, 500);
            break;
        }
        case 4301: { ProtoWriter w; w.u(1, 1); sendBody(socket, 4302, w.out); break; }
        case 4303: { ProtoWriter w; w.u(1, 1); sendBody(socket, 4304, w.out); sendBody(socket, 4338, QByteArray()); break; }
        case 4305: {
            ProtoWriter w;
            w.u(1, 1);
            sendBody(socket, 4306, w.out);
            QPointer<QTcpSocket> guard(socket);
            QTimer::singleShot(300, this, [this, guard] {
                if(guard && clients_.contains(guard.data())) {
                    sendBody(guard.data(), 4342, QByteArray());
                    if(opt_.testHandoff) scheduleGameServer(guard.data(), 500);
                }
            });
            break;
        }
        case 4309: { ProtoWriter w; w.u(1, 1); sendBody(socket, 4310, w.out); break; }
        case 4321: { ProtoWriter w; w.u(1, 1); sendBody(socket, 4322, w.out); break; }
        case 4319: { ProtoWriter w; w.u(1, 1); sendBody(socket, 4320, w.out); break; }
        case 4307: { ProtoWriter w; w.u(1, 1); sendBody(socket, 4308, w.out); break; }
        case 4327: { ProtoWriter w; w.u(1, 1); sendBody(socket, 4328, w.out); break; }
        case 4201: { ProtoWriter w; w.u(1, 1); sendBody(socket, 4202, w.out); break; }
        case 2562: { ProtoWriter w; w.u(1, 1); sendBody(socket, 2563, w.out); break; }
        case 10680: {
            const int dlcType = int(fields.u(1, 1));
            sendBody(socket, 10681, dlcCheckBody(dlcType > 0 ? dlcType : 1));
            break;
        }
        case 10001: {
            const quint64 location = fields.u(1, 0);
            ProtoWriter w;
            w.u(1, location);
            sendBody(socket, 10002, w.out);
            break;
        }
        case 10701: {
            ProtoWriter w;
            w.u(1, 1);
            sendBody(socket, 10702, w.out);
            break;
        }
        case 10690: {
            sendBody(socket, 10691, pingInfoBody());
            ProtoWriter w;
            w.u(1, 1);
            w.u(2, 1);
            sendBody(socket, 10694, w.out);
            break;
        }
        case 3001:
            sendBody(socket, 3002, classLevelBody());
            break;
        case 3031:
            sendBody(socket, 3032, classEquipInfoBody());
            break;
        case 3041: sendBody(socket, 3042, QByteArray()); break;
        case 3043: sendBody(socket, 3044, QByteArray()); break;
        case 3045: sendBody(socket, 3046, QByteArray()); break;
        case 3047: sendBody(socket, 3048, QByteArray()); break;
        case 3049: sendBody(socket, 3050, QByteArray()); break;
        case 551:
            sendBody(socket, 552, storageBody());
            break;
        default:
            log(QStringLiteral("UNHANDLED cmd=%1").arg(cmd));
            break;
        }
    }

    int selectedPage() const {
        const QJsonArray rows = db_->soloCharacters();
        const qint64 selected = db_->selectedSoloCharacter();
        for(int index = 0; index < rows.size(); ++index) {
            if(rows.at(index).toObject().value(QStringLiteral("id")).toVariant().toLongLong() == selected)
                return index / 6 + 1;
        }
        return 1;
    }

    void handleTrainingReturn() {
        const QString path = savesHall(QStringLiteral("training-return.txt"));
        if(!QFileInfo::exists(path)) return;
        const auto values = parseKeyValues(readFileBytes(path));
        if(values.value(QStringLiteral("session")) != opt_.session) return;
        bool ok = false;
        const int classId = values.value(QStringLiteral("class")).toInt(&ok);
        if(!ok || classId < 1 || classId > 10) return;
        auto active = activeCharacter();
        if(!active.isEmpty()) {
            if(db_->setSoloCharacterClass(active.value(QStringLiteral("id")).toVariant().toLongLong(), classId, nullptr)) {
                active = activeCharacter();
                publishCharacter(active);
            }
        }
        QFile::remove(path);
    }

    void checkDeathRequest() {
        const QString requestPath = savesHall(QStringLiteral("death-request.txt"));
        if(!QFileInfo::exists(requestPath)) return;
        const auto death = parseKeyValues(readFileBytes(requestPath));
        if(death.value(QStringLiteral("session")) != opt_.session) return;
        const auto active = activeCharacter();
        if(active.isEmpty() || death.value(QStringLiteral("id")) != active.value(QStringLiteral("characterId")).toString()) return;
        bool classOk = false;
        const int classId = death.value(QStringLiteral("class")).toInt(&classOk);
        if(!classOk || classId < 1 || classId > 10) return;
        const auto state = readState();
        if(state.value(QStringLiteral("phase")) != QStringLiteral("death") || state.value(QStringLiteral("mode")) != QStringLiteral("exploration")) return;
        if(state.value(QStringLiteral("class")).toInt() != classId) return;
        const QString run = state.value(QStringLiteral("run"));
        if(run.isEmpty() || death.value(QStringLiteral("run")) != run || death.value(QStringLiteral("seq")) != run + QStringLiteral("-death")) return;
        static const QRegularExpression entryPattern(QStringLiteral("^profile-[\\w.-]+\\.txt$"));
        if(!entryPattern.match(death.value(QStringLiteral("entry"))).hasMatch()) return;
        const auto done = parseKeyValues(readFileBytes(savesHall(QStringLiteral("death-done.txt"))));
        if(done.value(QStringLiteral("session")) == opt_.session && done.value(QStringLiteral("id")) == death.value(QStringLiteral("id")) &&
           done.value(QStringLiteral("seq")) == death.value(QStringLiteral("seq"))) return;
        const qint64 id = active.value(QStringLiteral("id")).toVariant().toLongLong();
        if(active.value(QStringLiteral("classId")).toInt() != classId)
            db_->setSoloCharacterClass(id, classId, nullptr);
        db_->clearContainer(id, QStringLiteral("inventory"), nullptr);
        db_->clearContainer(id, QStringLiteral("storage"), nullptr);
        auto updated = activeCharacter();
        ensureStarter(updated, true, classId);
        publishCharacter(updated);
        QString recordError;
        if(!db_->recordSoloRun(id, run, state.value(QStringLiteral("map")), QStringLiteral("death"), 0, 0, 0, &recordError))
            log(QStringLiteral("DEATH run record failed: %1").arg(recordError));
        writeDeathDone(death);
        QFile::remove(requestPath);
        log(QStringLiteral("DEATH settled id=%1 class=%2 run=%3").arg(death.value(QStringLiteral("id"))).arg(classId).arg(run));
    }

    void checkInventorySave() {
        const QString requestPath = savesHall(QStringLiteral("inventory-save-request.txt"));
        if(!QFileInfo::exists(requestPath)) return;
        const auto values = parseKeyValues(readFileBytes(requestPath));
        if(values.value(QStringLiteral("session")) != opt_.session) return;
        const QString id = values.value(QStringLiteral("id"));
        const QString run = values.value(QStringLiteral("run"));
        bool classOk = false;
        const int classId = values.value(QStringLiteral("class")).toInt(&classOk);
        const auto active = activeCharacter();
        const auto fail = [&](const QString& reason) {
            log(QStringLiteral("INVENTORY save rejected: %1").arg(reason));
            writeAtomic(savesHall(QStringLiteral("inventory-save-done.txt")),
                        QStringLiteral("session=%1\nid=%2\nrun=%3\nok=0\n").arg(opt_.session, id, run).toUtf8());
            QFile::remove(requestPath);
        };
        if(active.isEmpty() || id.isEmpty() || id != active.value(QStringLiteral("characterId")).toString() || !classOk ||
           classId < 1 || classId > 10 || classId != active.value(QStringLiteral("classId")).toInt()) {
            fail(QStringLiteral("character mismatch"));
            return;
        }
        const auto runFields = parseKeyValues(readFileBytes(savesHall(QStringLiteral("run.txt"))));
        if(run.isEmpty() || runFields.value(QStringLiteral("run")) != run || runFields.value(QStringLiteral("phase")) != QStringLiteral("extracted")) {
            fail(QStringLiteral("run is not an accepted extraction"));
            return;
        }
        bool countOk = false;
        const int count = values.value(QStringLiteral("count")).toInt(&countOk);
        if(!countOk || count < 0 || count > 512) {
            fail(QStringLiteral("invalid item count"));
            return;
        }
        QJsonArray rows;
        QSet<qint64> usedUnique;
        int extraCount = 0;
        for(int index = 0; index < count; ++index) {
            const QString prefix = QStringLiteral("item_%1_").arg(index);
            const QString itemId = values.value(prefix + QStringLiteral("id")).trimmed();
            if(itemId.isEmpty()) {
                fail(QStringLiteral("missing item id at %1").arg(index));
                return;
            }
            bool ok = false;
            const int quantity = qMax(1, values.value(prefix + QStringLiteral("quantity")).toInt(&ok));
            if(!ok) {
                fail(QStringLiteral("invalid quantity at %1").arg(index));
                return;
            }
            const int inventory = values.value(prefix + QStringLiteral("inventory")).toInt();
            if(inventory != 2 && inventory != 3) {
                fail(QStringLiteral("invalid inventory at %1").arg(index));
                return;
            }
            bool slotOk = false;
            const int slot = values.value(prefix + QStringLiteral("slot")).toInt(&slotOk);
            if(!slotOk) {
                fail(QStringLiteral("invalid slot at %1").arg(index));
                return;
            }
            bool uniqueOk = false;
            qint64 unique = values.value(prefix + QStringLiteral("unique")).toLongLong(&uniqueOk);
            if(!uniqueOk || unique <= 0 || usedUnique.contains(unique)) {
                unique = 4000000000000LL + index;
                while(usedUnique.contains(unique)) ++unique;
            }
            usedUnique.insert(unique);
            const QString propsPrimary = values.value(prefix + QStringLiteral("props_primary"));
            const QString propsSecondary = values.value(prefix + QStringLiteral("props_secondary"));
            if(!validPropertyBlob(propsPrimary) || !validPropertyBlob(propsSecondary)) {
                fail(QStringLiteral("invalid item properties at %1").arg(index));
                return;
            }
            const QString itemExtra = values.value(prefix + QStringLiteral("extra"));
            if(!validItemExtraBlob(itemExtra)) {
                fail(QStringLiteral("invalid item extra at %1").arg(index));
                return;
            }
            QJsonObject data;
            data.insert(QStringLiteral("inventoryId"), inventory);
            data.insert(QStringLiteral("slotId"), slot);
            data.insert(QStringLiteral("itemUniqueId"), double(unique));
            if(!propsPrimary.isEmpty()) data.insert(QStringLiteral("props_primary"), propsPrimary);
            if(!propsSecondary.isEmpty()) data.insert(QStringLiteral("props_secondary"), propsSecondary);
            if(!itemExtra.isEmpty()) {
                data.insert(QStringLiteral("item_data"), itemExtra);
                ++extraCount;
            }
            QJsonObject row;
            row.insert(QStringLiteral("itemId"), itemId);
            row.insert(QStringLiteral("quantity"), quantity);
            row.insert(QStringLiteral("slot"), slot);
            row.insert(QStringLiteral("data"), QString::fromUtf8(QJsonDocument(data).toJson(QJsonDocument::Compact)));
            rows.append(row);
        }
        const qint64 characterId = active.value(QStringLiteral("id")).toVariant().toLongLong();
        QString failure;
        if(!db_->replaceContainerItems(characterId, QStringLiteral("inventory"), rows, &failure)) {
            log(QStringLiteral("INVENTORY save failed: %1").arg(failure));
            writeAtomic(savesHall(QStringLiteral("inventory-save-done.txt")),
                        QStringLiteral("session=%1\nid=%2\nrun=%3\nok=0\n").arg(opt_.session, id, run).toUtf8());
        } else {
            log(QStringLiteral("INVENTORY saved id=%1 run=%2 items=%3 extras=%4").arg(id, run).arg(count).arg(extraCount));
            writeAtomic(savesHall(QStringLiteral("inventory-save-done.txt")),
                        QStringLiteral("session=%1\nid=%2\nrun=%3\ncount=%4\nok=1\n").arg(opt_.session, id, run).arg(count).toUtf8());
        }
        QFile::remove(requestPath);
    }

    void checkInventoryLoad() {
        const QString requestPath = savesHall(QStringLiteral("inventory-load-request.txt"));
        if(!QFileInfo::exists(requestPath)) return;
        const auto requested = parseKeyValues(readFileBytes(requestPath));
        if(requested.value(QStringLiteral("session")) != opt_.session) return;
        const QString id = requested.value(QStringLiteral("id"));
        const QString run = requested.value(QStringLiteral("run"));
        const QString nonce = requested.value(QStringLiteral("nonce"));
        bool classOk = false;
        const int classId = requested.value(QStringLiteral("class")).toInt(&classOk);
        const auto active = activeCharacter();
        QByteArray response;
        response += "session=" + opt_.session.toUtf8() + "\n";
        response += "id=" + id.toUtf8() + "\n";
        response += "run=" + run.toUtf8() + "\n";
        response += "nonce=" + nonce.toUtf8() + "\n";
        if(active.isEmpty() || id.isEmpty() || id != active.value(QStringLiteral("characterId")).toString() || !classOk ||
           classId < 1 || classId > 10 || classId != active.value(QStringLiteral("classId")).toInt()) {
            response += "ok=0\ncount=0\n";
            writeAtomic(savesHall(QStringLiteral("inventory-restore.txt")), response);
            QFile::remove(requestPath);
            log(QStringLiteral("INVENTORY load rejected: character mismatch"));
            return;
        }
        const qint64 characterId = active.value(QStringLiteral("id")).toVariant().toLongLong();
        const auto items = db_->containerItems(characterId, QStringLiteral("inventory"));
        response += "class=" + QByteArray::number(classId) + "\n";
        response += "ok=1\n";
        response += "count=" + QByteArray::number(items.size()) + "\n";
        int extraCount = 0;
        int invalidExtras = 0;
        for(int index = 0; index < items.size(); ++index) {
            const auto row = items.at(index).toObject();
            const auto data = QJsonDocument::fromJson(row.value(QStringLiteral("data")).toString().toUtf8()).object();
            int inventory = data.value(QStringLiteral("inventoryId")).toInt(2);
            if(inventory != 2 && inventory != 3) inventory = 2;
            qint64 unique = data.value(QStringLiteral("itemUniqueId")).toVariant().toLongLong();
            if(unique <= 0) unique = 2000000000000LL + row.value(QStringLiteral("id")).toVariant().toLongLong();
            const int slot = row.value(QStringLiteral("slot")).toInt(-1);
            const QString prefix = QStringLiteral("item_%1_").arg(index);
            const QString propsPrimary = data.value(QStringLiteral("props_primary")).toString();
            const QString propsSecondary = data.value(QStringLiteral("props_secondary")).toString();
            const QString itemExtra = data.value(QStringLiteral("item_data")).toString();
            const bool extraValid = !itemExtra.isEmpty() && validItemExtraBlob(itemExtra);
            if(!itemExtra.isEmpty() && !extraValid) ++invalidExtras;
            QString text = prefix + QStringLiteral("id=") + row.value(QStringLiteral("itemId")).toString() + "\n"
                           + prefix + QStringLiteral("quantity=") + QString::number(qMax(1, row.value(QStringLiteral("quantity")).toInt(1))) + "\n"
                           + prefix + QStringLiteral("inventory=") + QString::number(inventory) + "\n"
                           + prefix + QStringLiteral("slot=") + QString::number(slot) + "\n"
                           + prefix + QStringLiteral("unique=") + QString::number(unique) + "\n";
            if(!propsPrimary.isEmpty() && validPropertyBlob(propsPrimary))
                text += prefix + QStringLiteral("props_primary=") + propsPrimary + QStringLiteral("\n");
            if(!propsSecondary.isEmpty() && validPropertyBlob(propsSecondary))
                text += prefix + QStringLiteral("props_secondary=") + propsSecondary + QStringLiteral("\n");
            if(extraValid) {
                text += prefix + QStringLiteral("extra=") + itemExtra + QStringLiteral("\n");
                ++extraCount;
            }
            response += text.toUtf8();
        }
        if(invalidExtras > 0)
            log(QStringLiteral("INVENTORY load ignored invalid item extra count=%1").arg(invalidExtras));
        writeAtomic(savesHall(QStringLiteral("inventory-restore.txt")), response);
        QFile::remove(requestPath);
        log(QStringLiteral("INVENTORY load response id=%1 run=%2 items=%3 extras=%4").arg(id, run).arg(items.size()).arg(extraCount));
    }

    void appendWarehouseResponseItems(QByteArray& response, int& count, const QJsonArray& rows, const QString& kind) const {
        for(const auto& value : rows) {
            const auto row = value.toObject();
            const QString itemId = row.value(QStringLiteral("itemId")).toString();
            if(itemId.isEmpty()) continue;
            const int quantity = qMax(1, row.value(QStringLiteral("quantity")).toInt(1));
            const int slot = row.value(QStringLiteral("slot")).toInt(-1);
            QString data = row.value(QStringLiteral("data")).toString();
            if(data.isEmpty()) data = QStringLiteral("{}");
            data.replace(QChar(u'\n'), QChar(u' ')).replace(QChar(u'\r'), QChar(u' '));
            int inventory = kind == QStringLiteral("warehouse") ? 4 : 2;
            if(kind == QStringLiteral("inventory")) {
                const auto document = QJsonDocument::fromJson(data.toUtf8());
                if(document.isObject()) {
                    const int stored = document.object().value(QStringLiteral("inventoryId")).toInt(2);
                    if(stored == 2 || stored == 3) inventory = stored;
                }
            }
            const QByteArray prefix = QStringLiteral("item_%1_").arg(count).toUtf8();
            response += prefix + "id=" + itemId.toUtf8() + "\n";
            response += prefix + "quantity=" + QByteArray::number(quantity) + "\n";
            response += prefix + "qty=" + QByteArray::number(quantity) + "\n";
            response += prefix + "inventory=" + QByteArray::number(inventory) + "\n";
            response += prefix + "slot=" + QByteArray::number(slot) + "\n";
            response += prefix + "data=" + data.toUtf8() + "\n";
            response += prefix + "kind=" + kind.toUtf8() + "\n";
            ++count;
        }
    }

    void checkWarehouse() {
        const QString requestPath = savesHall(QStringLiteral("warehouse-request.txt"));
        if(!QFileInfo::exists(requestPath)) return;
        const auto requested = parseKeyValues(readFileBytes(requestPath));
        const QString session = requested.value(QStringLiteral("session"));
        const QString id = requested.value(QStringLiteral("id"));
        const QString nonce = requested.value(QStringLiteral("nonce"));
        const QString action = requested.value(QStringLiteral("action")).trimmed().toLower();
        const QString itemId = requested.value(QStringLiteral("itemId")).trimmed();
        bool quantityOk = false;
        const int quantity = requested.value(QStringLiteral("quantity")).toInt(&quantityOk);
        const auto active = activeCharacter();
        QByteArray response;
        response += "session=" + opt_.session.toUtf8() + "\n";
        response += "id=" + id.toUtf8() + "\n";
        response += "nonce=" + nonce.toUtf8() + "\n";
        response += "action=" + action.toUtf8() + "\n";
        const auto reject = [&](const QString& reason) {
            QByteArray clean = reason.toUtf8();
            clean.replace('\n', ' ');
            clean.replace('\r', ' ');
            response += "ok=0\n";
            response += "error=" + clean + "\n";
            response += "count=0\n";
            writeAtomic(savesHall(QStringLiteral("warehouse-done.txt")), response);
            QFile::remove(requestPath);
            log(QStringLiteral("WAREHOUSE rejected action=%1 id=%2 error=%3").arg(action, id, reason));
        };
        if(session != opt_.session) {
            reject(QStringLiteral("session mismatch"));
            return;
        }
        if(active.isEmpty()) {
            reject(QStringLiteral("no active character"));
            return;
        }
        const QString activeId = active.value(QStringLiteral("characterId")).toString();
        if(id.isEmpty() || id != activeId) {
            reject(QStringLiteral("character mismatch"));
            return;
        }
        const int activeClass = active.value(QStringLiteral("classId")).toInt(0);
        if(activeClass < 1 || activeClass > 10) {
            reject(QStringLiteral("invalid active character class"));
            return;
        }
        const QString requestClass = requested.value(QStringLiteral("class")).trimmed();
        if(!requestClass.isEmpty()) {
            bool classOk = false;
            const int requestedClass = requestClass.toInt(&classOk);
            if(!classOk || requestedClass < 1 || requestedClass > 10 || requestedClass != activeClass) {
                reject(QStringLiteral("character class mismatch"));
                return;
            }
        }
        const auto state = readState();
        if(!state.isEmpty()) {
            const bool stateSameSession = state.value(QStringLiteral("session")) == opt_.session;
            if(stateSameSession && !state.value(QStringLiteral("character")).isEmpty() && state.value(QStringLiteral("character")) != id) {
                reject(QStringLiteral("character mismatch"));
                return;
            }
            const QString statePhase = state.value(QStringLiteral("phase"));
            const bool phaseRun = statePhase == QStringLiteral("admission") || statePhase == QStringLiteral("loading") ||
                                  statePhase == QStringLiteral("dungeon") || statePhase == QStringLiteral("death") ||
                                  statePhase == QStringLiteral("returning");
            const bool runField = stateSameSession && !state.value(QStringLiteral("run")).isEmpty();
            const auto runFields = parseKeyValues(readFileBytes(savesHall(QStringLiteral("run.txt"))));
            const bool runDeparting = runFields.value(QStringLiteral("phase")) == QStringLiteral("departing");
            const bool phaseHall = statePhase == QStringLiteral("hall");
            const bool runActive = phaseRun || runField || runDeparting;
            if(!phaseHall && runActive) {
                reject(QStringLiteral("warehouse is only available in hall"));
                return;
            }
        }
        if(action != QStringLiteral("list") && action != QStringLiteral("store") && action != QStringLiteral("take")) {
            reject(QStringLiteral("invalid action"));
            return;
        }
        if(action != QStringLiteral("list")) {
            if(itemId.isEmpty() || itemId.size() > 128) {
                reject(QStringLiteral("invalid itemId"));
                return;
            }
            if(!quantityOk || quantity <= 0 || quantity > 999999) {
                reject(QStringLiteral("invalid quantity"));
                return;
            }
        }
        const qint64 characterId = active.value(QStringLiteral("id")).toVariant().toLongLong();
        QString failure;
        if(action == QStringLiteral("store")) {
            if(!db_->moveContainerItem(characterId, QStringLiteral("inventory"), QStringLiteral("warehouse"), itemId, quantity, &failure)) {
                reject(failure.isEmpty() ? QStringLiteral("store failed") : failure);
                return;
            }
            log(QStringLiteral("WAREHOUSE store id=%1 item=%2 qty=%3 ok=1").arg(id, itemId).arg(quantity));
        } else if(action == QStringLiteral("take")) {
            if(!db_->moveContainerItem(characterId, QStringLiteral("warehouse"), QStringLiteral("inventory"), itemId, quantity, &failure)) {
                reject(failure.isEmpty() ? QStringLiteral("take failed") : failure);
                return;
            }
            log(QStringLiteral("WAREHOUSE take id=%1 item=%2 qty=%3 ok=1").arg(id, itemId).arg(quantity));
        }
        if(action != QStringLiteral("list") && publisher_ && running_) {
            syncClass();
            sendBody(publisher_.data(), 44, characterInfoBody());
            sendBody(publisher_.data(), 504, inventoryBody());
            sendBody(publisher_.data(), 552, storageBody());
        }
        int count = 0;
        if(action == QStringLiteral("list")) {
            const auto inventoryRows = db_->containerItems(characterId, QStringLiteral("inventory"));
            appendWarehouseResponseItems(response, count, inventoryRows, QStringLiteral("inventory"));
            const auto warehouseRows = db_->containerItems(characterId, QStringLiteral("warehouse"));
            appendWarehouseResponseItems(response, count, warehouseRows, QStringLiteral("warehouse"));
            response += "inventoryCount=" + QByteArray::number(inventoryRows.size()) + "\n";
            response += "warehouseCount=" + QByteArray::number(warehouseRows.size()) + "\n";
            log(QStringLiteral("WAREHOUSE list id=%1 items=%2 inventory=%3 warehouse=%4 ok=1")
                    .arg(id).arg(count).arg(inventoryRows.size()).arg(warehouseRows.size()));
        } else {
            const auto warehouseRows = db_->containerItems(characterId, QStringLiteral("warehouse"));
            appendWarehouseResponseItems(response, count, warehouseRows, QStringLiteral("warehouse"));
            response += "inventoryCount=0\n";
            response += "warehouseCount=" + QByteArray::number(warehouseRows.size()) + "\n";
        }
        response += "count=" + QByteArray::number(count) + "\n";
        response += "ok=1\n";
        response += "class=" + QByteArray::number(activeClass) + "\n";
        writeAtomic(savesHall(QStringLiteral("warehouse-done.txt")), response);
        QFile::remove(requestPath);
    }

    void checkDungeonReturn() {
        const QString path = savesHall(QStringLiteral("dungeon-return-inventory.txt"));
        if(!QFileInfo::exists(path)) return;
        const auto returned = parseKeyValues(readFileBytes(path));
        if(returned.value(QStringLiteral("session")) != opt_.session) return;
        const auto active = activeCharacter();
        const bool current = !active.isEmpty() && returned.value(QStringLiteral("id")) == active.value(QStringLiteral("characterId")).toString() &&
                             returned.value(QStringLiteral("class")).toInt() == active.value(QStringLiteral("classId")).toInt();
        const auto state = readState();
        if(!current && state.value(QStringLiteral("phase")) != QStringLiteral("hall")) return;
        const QString runId = returned.value(QStringLiteral("run"));
        if(current && !runId.isEmpty()) {
            const auto runFields = parseKeyValues(readFileBytes(savesHall(QStringLiteral("run.txt"))));
            if(runFields.value(QStringLiteral("run")) == runId && runFields.value(QStringLiteral("phase")) == QStringLiteral("extracted")) {
                const qint64 characterId = active.value(QStringLiteral("id")).toVariant().toLongLong();
                QString recordError;
                if(!db_->recordSoloRun(characterId, runId, runFields.value(QStringLiteral("map")), QStringLiteral("extracted"),
                                       runFields.value(QStringLiteral("itemValue")).toInt(),
                                       runFields.value(QStringLiteral("adventurePoints")).toInt(),
                                       runFields.value(QStringLiteral("experience")).toInt(), &recordError))
                    log(QStringLiteral("RETURN run record failed: %1").arg(recordError));
                else
                    publishCharacter(activeCharacter());
            }
        }
        if(current && publisher_) {
            syncClass();
            sendBody(publisher_.data(), 44, characterInfoBody());
            sendBody(publisher_.data(), 1009, partyBody());
            sendBody(publisher_.data(), 504, inventoryBody());
            sendBody(publisher_.data(), 552, storageBody());
            sendBody(publisher_.data(), 3002, classLevelBody());
            sendBody(publisher_.data(), 90, QByteArray());
            log(QStringLiteral("RETURN notified run=%1").arg(returned.value(QStringLiteral("run"))));
        }
        QFile::remove(path);
    }

    void processBridge() {
        if(!running_) return;
        checkDeathRequest();
        checkInventorySave();
        checkInventoryLoad();
        checkWarehouse();
        checkDungeonReturn();
    }

    // ---- HTTP --------------------------------------------------------------
    void attachHttp(QTcpSocket* socket) {
        httpBuffers_.insert(socket, QByteArray());
        connect(socket, &QTcpSocket::readyRead, this, [this, socket] { onHttpReady(socket); });
        connect(socket, &QTcpSocket::disconnected, this, [this, socket] {
            httpBuffers_.remove(socket);
            socket->deleteLater();
        });
    }

    void onHttpReady(QTcpSocket* socket) {
        auto it = httpBuffers_.find(socket);
        if(it == httpBuffers_.end()) return;
        it.value().append(socket->readAll());
        if(it.value().size() > 1024 * 1024) {
            socket->abort();
            return;
        }
        const int headerEnd = it.value().indexOf("\r\n\r\n");
        if(headerEnd < 0) return;
        const QByteArray head = it.value().left(headerEnd);
        int contentLength = 0;
        const auto lines = head.split('\n');
        for(int index = 1; index < lines.size(); ++index) {
            QByteArray line = lines.at(index).trimmed();
            if(line.toLower().startsWith("content-length:")) contentLength = line.mid(15).trimmed().toInt();
        }
        const int total = headerEnd + 4 + qMax(0, contentLength);
        if(it.value().size() < total) return;
        const QByteArray requestLine = lines.isEmpty() ? QByteArray() : lines.first().trimmed();
        const QByteArray body = it.value().mid(headerEnd + 4, qMax(0, contentLength));
        httpBuffers_.remove(socket);
        const auto parts = requestLine.split(' ');
        const QString target = parts.size() >= 2 ? QString::fromUtf8(parts.at(1)) : QStringLiteral("/");
        const QString path = target.section(QChar(u'?'), 0, 0);
        QByteArray responseBody;
        QByteArray contentType = "application/json";
        if(path == QStringLiteral("/DungeonAI/TickTxt")) {
            responseBody = "T 0 0";
            contentType = "text/plain";
        } else {
            responseBody = QJsonDocument(httpJson(path, body)).toJson(QJsonDocument::Compact);
        }
        const QByteArray response = "HTTP/1.1 200 OK\r\nContent-Type: " + contentType +
                                    "\r\nContent-Length: " + QByteArray::number(responseBody.size()) +
                                    "\r\nConnection: close\r\n\r\n" + responseBody;
        socket->write(response);
        socket->flush();
        socket->disconnectFromHost();
    }

    QJsonObject gameStartJson() const {
        QString map = map_;
        QString difficulty = difficulty_;
        const auto state = readState();
        if(state.value(QStringLiteral("session")) == opt_.session && !state.value(QStringLiteral("map")).isEmpty()) {
            map = state.value(QStringLiteral("map"));
            if(!state.value(QStringLiteral("difficulty")).isEmpty()) difficulty = state.value(QStringLiteral("difficulty"));
        }
        const MapEntry* entry = findMapEntry(maps_.entries, map, difficulty);
        if(!entry) entry = findMapEntry(maps_.entries, map, profile_.defaultDifficulty);
        if(!entry) entry = findMapEntry(maps_.entries, profile_.defaultMap, profile_.defaultDifficulty);
        QJsonObject out;
        out.insert(QStringLiteral("restUrl"), QStringLiteral("http://127.0.0.1:%1").arg(opt_.httpPort));
        out.insert(QStringLiteral("gameId"), 1);
        out.insert(QStringLiteral("maxGameUser"), 1);
        out.insert(QStringLiteral("waitTimeSec"), 0);
        QJsonArray mapIds;
        mapIds.append(entry->level);
        out.insert(QStringLiteral("dungeonMapIds"), mapIds);
        out.insert(QStringLiteral("gameHackPolicy"), 0);
        out.insert(QStringLiteral("validPlayerMeleeAttackRange"), 0);
        out.insert(QStringLiteral("gameType"), entry->gameType);
        out.insert(QStringLiteral("shippingLogOnOffPolicy"), 0);
        out.insert(QStringLiteral("shippingLogLevelPolicy"), 0);
        out.insert(QStringLiteral("gmOnOffPolicy"), 0);
        out.insert(QStringLiteral("shippingLogIronShieldOnOffPolicy"), 0);
        out.insert(QStringLiteral("shippingLogIronShieldLevelPolicy"), 0);
        out.insert(QStringLiteral("currentFloor"), entry->floor);
        out.insert(QStringLiteral("continuousMatchOnOff"), 0);
        out.insert(QStringLiteral("matchmakingType"), 0);
        out.insert(QStringLiteral("region"), QStringLiteral("1"));
        out.insert(QStringLiteral("fleetId"), QStringLiteral("1"));
        out.insert(QStringLiteral("dungeonIdTag"), entry->id);
        out.insert(QStringLiteral("cloudScanUrl"), QString());
        out.insert(QStringLiteral("serverLocate"), 0);
        out.insert(QStringLiteral("matchingQueueType"), 0);
        out.insert(QStringLiteral("baseCampRemovedPolicy"), 0);
        out.insert(QStringLiteral("numReservedUsers"), 0);
        out.insert(QStringLiteral("reservedUserWaitTimeoutSec"), 0);
        out.insert(QStringLiteral("dungeonJoinTimeSec"), 0);
        out.insert(QStringLiteral("finishBufferTimeSec"), 0);
        out.insert(QStringLiteral("spawnSearchRadiusPlayer"), 0);
        out.insert(QStringLiteral("spawnSearchRadiusMonster"), 0);
        out.insert(QStringLiteral("easyPoolType"), 0);
        out.insert(QStringLiteral("escapeFailAdventurePointOnOff"), 0);
        out.insert(QStringLiteral("gearScoreIndex"), 0);
        out.insert(QStringLiteral("dungeonGrade"), entry->grade);
        out.insert(QStringLiteral("rankPointRatio"), 0);
        QJsonObject s3HackInfo;
        s3HackInfo.insert(QStringLiteral("s3BasePath"), QString());
        out.insert(QStringLiteral("s3HackInfo"), s3HackInfo);
        out.insert(QStringLiteral("basecampId"), 0);
        out.insert(QStringLiteral("sessionKind"), 0);
        out.insert(QStringLiteral("basecampDeadlineSec"), 0);
        out.insert(QStringLiteral("dungeonLayoutDisclosureEnabled"), QStringLiteral("false"));
        out.insert(QStringLiteral("initialActorAdmissionEnabled"), QStringLiteral("false"));
        out.insert(QStringLiteral("basecampDepartureCountdownSec"), 0);
        return out;
    }

    QJsonObject httpJson(const QString& path, const QByteArray& body) const {
        Q_UNUSED(body);
        if(path == QStringLiteral("/GameStartServer")) return gameStartJson();
        if(path == QStringLiteral("/GameEnterUser")) {
            const auto active = activeCharacter();
            const int classId = active.isEmpty() ? selectedClassFallback(active) : active.value(QStringLiteral("classId")).toInt(profile_.defaultClassId);
            QJsonObject out;
            out.insert(QStringLiteral("restUrl"), QStringLiteral("http://127.0.0.1:%1").arg(opt_.httpPort));
            out.insert(QStringLiteral("nickName"), active.isEmpty() ? QStringLiteral("OfflinePlayer") : active.value(QStringLiteral("name")).toString());
            out.insert(QStringLiteral("streamingNickName"), active.isEmpty() ? QString() : active.value(QStringLiteral("name")).toString());
            out.insert(QStringLiteral("characterClass"), profile_.classDesign(classId));
            out.insert(QStringLiteral("characterId"), active.isEmpty() ? QStringLiteral("char1") : active.value(QStringLiteral("characterId")).toString());
            out.insert(QStringLiteral("gender"), active.isEmpty() ? 0 : active.value(QStringLiteral("gender")).toInt(1));
            out.insert(QStringLiteral("level"), active.isEmpty() ? 1 : active.value(QStringLiteral("level")).toInt(1));
            out.insert(QStringLiteral("partyId"), QStringLiteral("1"));
            out.insert(QStringLiteral("karmaRating"), 0);
            out.insert(QStringLiteral("reservedPartyMember"), QJsonArray());
            out.insert(QStringLiteral("isRandomJoin"), 0);
            out.insert(QStringLiteral("findRandomTeam"), 0);
            return out;
        }
        if(path == QStringLiteral("/GameCharacterInfo")) {
            const auto active = activeCharacter();
            const int classId = active.isEmpty() ? selectedClassFallback(active) : active.value(QStringLiteral("classId")).toInt(profile_.defaultClassId);
            QJsonObject info;
            info.insert(QStringLiteral("gameId"), 1);
            info.insert(QStringLiteral("accountId"), QStringLiteral("1"));
            info.insert(QStringLiteral("characterId"), active.isEmpty() ? QStringLiteral("char1") : active.value(QStringLiteral("characterId")).toString());
            info.insert(QStringLiteral("items"), QJsonArray());
            info.insert(QStringLiteral("perks"), QJsonArray());
            info.insert(QStringLiteral("skills"), QJsonArray());
            info.insert(QStringLiteral("spells"), QJsonArray());
            info.insert(QStringLiteral("musics"), QJsonArray());
            info.insert(QStringLiteral("shapeShifts"), QJsonArray());
            info.insert(QStringLiteral("characterSkinIds"), QJsonArray());
            info.insert(QStringLiteral("itemSkinIds"), QJsonArray());
            info.insert(QStringLiteral("armorSkinIds"), QJsonArray());
            info.insert(QStringLiteral("emotes"), QJsonArray());
            info.insert(QStringLiteral("actionIds"), QJsonArray());
            info.insert(QStringLiteral("shapeShiftSkinIds"), QJsonArray());
            info.insert(QStringLiteral("monsterSummonSkinIds"), QJsonArray());
            info.insert(QStringLiteral("quests"), QJsonArray());
            info.insert(QStringLiteral("entranceFee"), 0);
            info.insert(QStringLiteral("seasonId"), QString());
            info.insert(QStringLiteral("isSeason"), 0);
            info.insert(QStringLiteral("totalPlayTimeSec"), 0);
            info.insert(QStringLiteral("level"), active.isEmpty() ? 1 : active.value(QStringLiteral("level")).toInt(1));
            info.insert(QStringLiteral("fame"), 0);
            info.insert(QStringLiteral("isBlackList"), 0);
            info.insert(QStringLiteral("gearScore"), 0);
            info.insert(QStringLiteral("religionSeasonId"), QString());
            info.insert(QStringLiteral("religionId"), QString());
            info.insert(QStringLiteral("blessingLv"), 0);
            info.insert(QStringLiteral("chatBlockMin"), 0);
            info.insert(QStringLiteral("mmr"), 0);
            info.insert(QStringLiteral("deathPenalty"), 0);
            info.insert(QStringLiteral("affinities"), QJsonArray());
            info.insert(QStringLiteral("anteGold"), 0);
            info.insert(QStringLiteral("anteGearScoreCarried"), 0);
            info.insert(QStringLiteral("anteLossEstimate"), 0);
            Q_UNUSED(classId);
            return QJsonObject{{QStringLiteral("info"), info}};
        }
        if(path == QStringLiteral("/GamePolicy")) return QJsonObject{{QStringLiteral("appHash"), QJsonArray()}, {QStringLiteral("policyJson"), QStringLiteral("{}")}};
        if(path == QStringLiteral("/GameFileDB")) return QJsonObject{{QStringLiteral("fileDBJson"), QStringLiteral("{}")}};
        if(path == QStringLiteral("/GameAliveCheck")) return QJsonObject{{QStringLiteral("Id"), QStringLiteral("1")}, {QStringLiteral("Us"), QJsonArray()}};
        if(path == QStringLiteral("/GameDown/UserParty")) return QJsonObject{{QStringLiteral("partyMember"), QJsonArray()}};
        if(path == QStringLiteral("/DungeonFloorRuleBlizzard") || path == QStringLiteral("/DungeonFloorRuleDeathSwarm"))
            return QJsonObject{{QStringLiteral("infos"), QJsonArray()}};
        if(path == QStringLiteral("/GameSpectator/Check")) return QJsonObject{{QStringLiteral("isSuccess"), 1}};
        if(path == QStringLiteral("/DungeonAI/Register")) return QJsonObject{{QStringLiteral("id"), QStringLiteral("1")}, {QStringLiteral("cfg"), QJsonObject()}};
        if(path == QStringLiteral("/DungeonAI/Unregister")) return QJsonObject{{QStringLiteral("id"), QStringLiteral("1")}};
        if(path == QStringLiteral("/DungeonAI/Tick")) return QJsonObject{{QStringLiteral("tick"), 0}, {QStringLiteral("serverTime"), 0}, {QStringLiteral("cmds"), QJsonArray()}};
        if(path == QStringLiteral("/DungeonAI/Status")) return QJsonObject{{QStringLiteral("monsters"), 0}, {QStringLiteral("players"), 0}, {QStringLiteral("tick"), 0}};
        if(path == QStringLiteral("/DungeonAI/Reset")) return QJsonObject{{QStringLiteral("ok"), true}};
        if(path.startsWith(QStringLiteral("/news"))) {
            return QJsonObject{{QStringLiteral("result"), 0}, {QStringLiteral("resultCode"), 0}, {QStringLiteral("totalCount"), 0},
                               {QStringLiteral("list"), QJsonArray()}, {QStringLiteral("articles"), QJsonArray()}, {QStringLiteral("data"), QJsonArray()}};
        }
        return QJsonObject{{QStringLiteral("ipAddress"), QStringLiteral("127.0.0.1")}, {QStringLiteral("port"), opt_.tcpPort}};
    }

    SoloService::Options opt_;
    std::unique_ptr<DataStore> db_;
    QTcpServer* tcp_ = nullptr;
    QTcpServer* http_ = nullptr;
    QFileSystemWatcher* bridgeWatcher_ = nullptr;
    QTimer* aliveTimer_ = nullptr;
    QHash<QTcpSocket*, TcpClient> clients_;
    QHash<QTcpSocket*, QByteArray> httpBuffers_;
    QPointer<QTcpSocket> publisher_;
    QString logPath_;
    QString map_;
    QString difficulty_;
    MapConfig maps_;
    AdaptProfile profile_;
    int pageIndex_ = 1;
    int pendingPage_ = 0;
    qint64 seq_ = 0;
    qint64 fileSeq_ = 0;
    bool running_ = false;
};

SoloService::SoloService(Options options, QObject* parent)
    : QObject(parent), options_(std::move(options)) {}

SoloService::~SoloService() { stop(); }

bool SoloService::start(QString* error) {
    QMutexLocker locker(&mutex_);
    if(running_) return true;
    if(thread_ || worker_) return false;
    auto* worker = new SoloWorker(options_);
    auto* thread = new QThread;
    worker->moveToThread(thread);
    thread_ = thread;
    worker_ = worker;
    thread->start();
    bool ok = false;
    QString failure;
    QMetaObject::invokeMethod(worker, [&] { ok = worker->start(&failure); }, Qt::BlockingQueuedConnection);
    if(!ok) {
        thread->quit();
        thread->wait();
        delete worker;
        delete thread;
        worker_ = nullptr;
        thread_ = nullptr;
        error_ = failure;
        if(error) *error = failure;
        return false;
    }
    running_ = true;
    error_.clear();
    return true;
}

void SoloService::stop() {
    QThread* thread = nullptr;
    SoloWorker* worker = nullptr;
    {
        QMutexLocker locker(&mutex_);
        thread = thread_;
        worker = worker_;
        thread_ = nullptr;
        worker_ = nullptr;
        running_ = false;
    }
    if(!thread) return;
    if(thread->isRunning() && worker) {
        QMetaObject::invokeMethod(worker, [worker] { worker->shutdown(); }, Qt::BlockingQueuedConnection);
        thread->quit();
        thread->wait();
    }
    delete worker;
    delete thread;
}

bool SoloService::isRunning() const {
    QMutexLocker locker(&mutex_);
    return running_;
}

QString SoloService::errorString() const {
    QMutexLocker locker(&mutex_);
    return error_;
}

quint16 SoloService::tcpPort() const { return quint16(options_.tcpPort); }

quint16 SoloService::httpPort() const { return quint16(options_.httpPort); }

}
