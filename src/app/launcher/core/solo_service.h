#pragma once
#include <QMutex>
#include <QObject>
#include <QString>

class QThread;

namespace DarkerLab {

class SoloWorker;

// Minimal local solo lobby: Qt network protocol on 127.0.0.1:29122 and REST on
// 127.0.0.1:30000, backed by the shared SQLite DataStore. The worker owns a
// dedicated event-loop thread so callers can start/stop it from any thread.
class SoloService final : public QObject {
public:
    struct Options {
        QString hallRoot;      // runtime overlay root: saves/hall, saves/characters, ...
        QString dataRoot;      // directory containing darkerlab.db and runtime/logs
        QString runtimeDir;    // DARKERLAB_SOLO_RUNTIME (login-ready.txt)
        QString session;       // DARKERLAB_SESSION
        QString gameBuild;     // current game version profile, e.g. 0.18.163.11282
        QString mapsPath;      // deployed src/mod/adapt/maps.json
        QString profilePath;   // deployed src/mod/adapt/profile.json
        int tcpPort = 29122;
        int httpPort = 30000;
        int gameUdpPort = 29123;
        bool testHandoff = false;
    };

    explicit SoloService(Options options, QObject* parent = nullptr);
    ~SoloService() override;
    SoloService(const SoloService&) = delete;
    SoloService& operator=(const SoloService&) = delete;

    bool start(QString* error = nullptr);
    void stop();
    bool isRunning() const;
    QString errorString() const;
    quint16 tcpPort() const;
    quint16 httpPort() const;

private:
    Options options_;
    mutable QMutex mutex_;
    QThread* thread_ = nullptr;
    SoloWorker* worker_ = nullptr;
    bool running_ = false;
    QString error_;
};

}
