#include "contracts.h"
#include "i18n.h"
#include <QByteArray>
#include <QMetaObject>
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <deque>
#include <exception>
#include <memory>
#include <mutex>
#include <thread>
#include <QThread>
#include <utility>
#include <windows.h>

namespace DarkerLab {
namespace {
constexpr wchar_t PipeName[] = LR"(\\.\pipe\DarkerLabTrainingV2)";
constexpr qsizetype MaxResponseBytes = 128 * 1024 * 1024;
constexpr qsizetype MaxCommandBytes = 64 * 1024;
constexpr size_t QueueLimit = 64;
using Clock = std::chrono::steady_clock;

class Handle {
public:
    explicit Handle(HANDLE value = INVALID_HANDLE_VALUE) : value_(value) {}
    ~Handle() { if (valid()) CloseHandle(value_); }
    Handle(const Handle&) = delete;
    Handle& operator=(const Handle&) = delete;
    bool valid() const { return value_ && value_ != INVALID_HANDLE_VALUE; }
    HANDLE get() const { return value_; }
private:
    HANDLE value_;
};

QString systemError(const QString& operation, DWORD code) {
    wchar_t* buffer = nullptr;
    const DWORD length = FormatMessageW(FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM |
        FORMAT_MESSAGE_IGNORE_INSERTS, nullptr, code, 0, reinterpret_cast<wchar_t*>(&buffer), 0, nullptr);
    const QString detail = length ? QString::fromWCharArray(buffer, int(length)).trimmed() : QString();
    if (buffer) LocalFree(buffer);
    return QStringLiteral("%1: %2 (%3)").arg(operation, detail).arg(code);
}

struct Request {
    bool model = false;
    QString text;
    Clock::time_point deadline = Clock::now() + std::chrono::seconds(15);
};

struct Session {
    explicit Session(TrainingBridge* owner) : target(owner), cancelEvent(CreateEventW(nullptr, TRUE, FALSE, nullptr)) {}
    std::mutex targetMutex;
    TrainingBridge* target;
    Handle cancelEvent;
    std::atomic<bool> cancelled{false};
    std::mutex queueMutex;
    std::condition_variable queueSignal;
    std::deque<Request> queue;

    void cancel() {
        cancelled.store(true);
        if (cancelEvent.valid()) SetEvent(cancelEvent.get());
        queueSignal.notify_all();
    }
    bool pause(DWORD milliseconds) const {
        return WaitForSingleObject(cancelEvent.get(), milliseconds) == WAIT_TIMEOUT && !cancelled.load();
    }
    template<class Action>
    void post(Action action) {
        std::lock_guard<std::mutex> lock(targetMutex);
        if (target && !cancelled.load()) {
            auto* receiver = target;
            QMetaObject::invokeMethod(receiver, [receiver, action = std::move(action)] { action(receiver); },
                Qt::QueuedConnection);
        }
    }
};

HANDLE openPipe(Session& session, DWORD timeout, QString& error) {
    const auto deadline = Clock::now() + std::chrono::milliseconds(timeout);
    while (!session.cancelled.load()) {
        HANDLE pipe = CreateFileW(PipeName, GENERIC_READ | GENERIC_WRITE, 0, nullptr, OPEN_EXISTING,
            FILE_FLAG_OVERLAPPED | SECURITY_SQOS_PRESENT | SECURITY_IDENTIFICATION, nullptr);
        if (pipe != INVALID_HANDLE_VALUE) return pipe;
        const DWORD code = GetLastError();
        if (code != ERROR_PIPE_BUSY && code != ERROR_FILE_NOT_FOUND) {
            error = systemError(DarkerLab::tr("连接训练管道失败", "Failed to connect to the training pipe"), code);
            return INVALID_HANDLE_VALUE;
        }
        if (Clock::now() >= deadline) {
            error = systemError(DarkerLab::tr("等待训练管道超时", "Timed out waiting for the training pipe"), code);
            return INVALID_HANDLE_VALUE;
        }
        if (code == ERROR_PIPE_BUSY) WaitNamedPipeW(PipeName, 50);
        if (!session.pause(50)) break;
    }
    error = DarkerLab::tr("训练请求已取消", "Training request cancelled");
    return INVALID_HANDLE_VALUE;
}

bool transfer(Session& session, HANDLE pipe, void* data, DWORD size, bool writing,
    DWORD timeout, DWORD& transferred, QString& error) {
    if (session.cancelled.load()) { error = DarkerLab::tr("训练请求已取消", "Training request cancelled"); return false; }
    Handle event(CreateEventW(nullptr, TRUE, FALSE, nullptr));
    if (!event.valid()) { error = systemError(DarkerLab::tr("创建管道事件失败", "Failed to create the pipe event"), GetLastError()); return false; }
    OVERLAPPED operation{};
    operation.hEvent = event.get();
    transferred = 0;
    const BOOL ready = writing ? WriteFile(pipe, data, size, &transferred, &operation) :
        ReadFile(pipe, data, size, &transferred, &operation);
    if (ready) return true;
    const DWORD code = GetLastError();
    if (code != ERROR_IO_PENDING) { error = systemError(DarkerLab::tr("训练管道I/O失败", "Training pipe I/O failed"), code); return false; }
    HANDLE events[] = {session.cancelEvent.get(), event.get()};
    const DWORD result = WaitForMultipleObjects(2, events, FALSE, timeout);
    if (result != WAIT_OBJECT_0 + 1) {
        const DWORD waitError = result == WAIT_FAILED ? GetLastError() : ERROR_SUCCESS;
        CancelIoEx(pipe, &operation);
        // OVERLAPPED and its buffer must outlive cancellation completion (Win32 contract).
        GetOverlappedResult(pipe, &operation, &transferred, TRUE);
        error = result == WAIT_TIMEOUT ? DarkerLab::tr("训练管道响应超时", "Training pipe response timed out") :
            result == WAIT_OBJECT_0 ? DarkerLab::tr("训练请求已取消", "Training request cancelled") :
            systemError(DarkerLab::tr("等待训练管道失败", "Failed while waiting for the training pipe"), waitError);
        return false;
    }
    if (!GetOverlappedResult(pipe, &operation, &transferred, FALSE)) {
        error = systemError(DarkerLab::tr("读取训练管道结果失败", "Failed to read the training pipe result"), GetLastError());
        return false;
    }
    return true;
}

bool writeLine(Session& session, HANDLE pipe, const QByteArray& line, QString& error) {
    qsizetype offset = 0;
    while (offset < line.size()) {
        DWORD count = 0;
        const DWORD size = DWORD(qMin<qsizetype>(line.size() - offset, 64 * 1024));
        if (!transfer(session, pipe, const_cast<char*>(line.constData() + offset), size, true, 5000, count, error))
            return false;
        if (!count) { error = DarkerLab::tr("训练管道写入中断", "Training pipe write interrupted"); return false; }
        offset += count;
    }
    return true;
}

bool readLine(Session& session, HANDLE pipe, QByteArray& buffered, QByteArray& line, DWORD timeout, QString& error) {
    const bool infinite = timeout == INFINITE;
    const auto deadline = Clock::now() + std::chrono::milliseconds(infinite ? 0 : timeout);
    for (;;) {
        const qsizetype newline = buffered.indexOf('\n');
        if (newline >= 0) {
            line = buffered.left(newline);
            buffered.remove(0, newline + 1);
            if (line.endsWith('\r')) line.chop(1);
            return true;
        }
        if (buffered.size() >= MaxResponseBytes) {
            error = DarkerLab::tr("训练响应超过128MiB上限，未截断或应用模型", "Training response exceeds the 128MiB limit; it was not truncated and the model was not applied");
            return false;
        }
        DWORD wait = INFINITE;
        if (!infinite) {
            const auto remaining = std::chrono::duration_cast<std::chrono::milliseconds>(deadline - Clock::now()).count();
            if (remaining <= 0) { error = DarkerLab::tr("训练管道响应超时", "Training pipe response timed out"); return false; }
            wait = DWORD(remaining);
        }
        char chunk[64 * 1024];
        DWORD count = 0;
        const DWORD size = DWORD(qMin<qsizetype>(sizeof(chunk), MaxResponseBytes - buffered.size()));
        if (!transfer(session, pipe, chunk, size, false, wait, count, error)) return false;
        if (!count) { error = DarkerLab::tr("训练管道连接已关闭", "Training pipe connection closed"); return false; }
        buffered.append(chunk, count);
    }
}

bool decode(const QByteArray& encoded, QByteArray& decoded) {
    auto result = QByteArray::fromBase64Encoding(encoded, QByteArray::AbortOnBase64DecodingErrors);
    if (!result) return false;
    decoded = std::move(result.decoded);
    return true;
}
}

class TrainingBridge::Impl {
public:
    explicit Impl(TrainingBridge* owner) : q(owner) {}
    TrainingBridge* q;
    std::shared_ptr<Session> session;
    std::atomic<bool> connected{false};
    std::atomic<int> pending{0};
    mutable std::mutex stateMutex;
    TrainingState snapshot;
    quint64 generation = 0;
    QString lastBridgeError;

    void setConnected(bool value) {
        if (connected.exchange(value) != value) emit q->connectionChanged(value);
    }
    void start() {
        if (session) return;
        auto current = std::make_shared<Session>(q);
        if (!current->cancelEvent.valid()) {
            emit q->commandFailed(systemError(DarkerLab::tr("创建训练取消事件失败", "Failed to create the training cancel event"), GetLastError()));
            return;
        }
        session = current;
        const quint64 epoch = ++generation;
        lastBridgeError.clear();
        try {
            std::thread([current, epoch] { subscribeLoop(current, epoch); }).detach();
            std::thread([current, epoch] { requestLoop(current, epoch); }).detach();
        } catch (const std::exception& error) {
            stop(false);
            emit q->commandFailed(DarkerLab::tr("启动训练通信worker失败：%1", "Failed to start the training communication worker: %1").arg(QString::fromUtf8(error.what())));
        }
    }
    void stop(bool report) {
        auto current = std::move(session);
        ++generation;
        if (current) {
            {
                std::lock_guard<std::mutex> lock(current->targetMutex);
                current->target = nullptr;
                current->cancel();
            }
            {
                std::lock_guard<std::mutex> lock(current->queueMutex);
                current->queue.clear();
            }
        }
        const int abandoned = pending.exchange(0);
        setConnected(false);
        if (report && abandoned)
            emit q->commandFailed(DarkerLab::tr("已取消%1条未完成训练命令；已交付游戏的命令不能撤回", "Cancelled %1 unfinished training command(s); commands already delivered to the game cannot be withdrawn").arg(abandoned));
    }
    void enqueue(const QString& text, bool model) {
        start();
        auto current = session;
        if (!current) return;
        bool full = false;
        {
            std::lock_guard<std::mutex> lock(current->queueMutex);
            full = current->queue.size() >= QueueLimit || pending.load() >= int(QueueLimit);
            if (model && !full) {
                for (const auto& queued : current->queue)
                    if (queued.model && queued.text == text) return;
            }
            if (!full) {
                current->queue.push_back({model, text, Clock::now() + std::chrono::seconds(15)});
                if (!model) pending.fetch_add(1);
            }
        }
        if (full) emit q->commandFailed(DarkerLab::tr("训练请求队列已满（64条），请等待游戏处理", "Training request queue is full (64 items); wait for the game to process them"));
        else current->queueSignal.notify_one();
    }

    static void subscribeLoop(const std::shared_ptr<Session>& current, quint64 epoch) {
        for (;;) {
            QString error;
            HANDLE raw = openPipe(*current, 500, error);
            if (raw == INVALID_HANDLE_VALUE) { if (!current->pause(750)) return; continue; }
            Handle pipe(raw);
            if (!writeLine(*current, pipe.get(), QByteArrayLiteral("SUBSCRIBE\n"), error)) { if (!current->pause(750)) return; continue; }
            QByteArray buffered, response;
            bool first = true;
            qulonglong panelRequest = 0;
            QString process;
            while (!current->cancelled.load()) {
                if (!readLine(*current, pipe.get(), buffered, response, INFINITE, error)) break;
                if (response.startsWith("STATE ")) {
                    QByteArray decoded;
                    if (!decode(response.mid(6), decoded)) continue;
                    TrainingState values;
                    for (const QByteArray& row : decoded.split('\n')) {
                        const qsizetype tab = row.indexOf('\t');
                        if (tab > 0) values.insert(QString::fromUtf8(row.left(tab)), QString::fromUtf8(row.mid(tab + 1)));
                    }
                    if (values.isEmpty()) continue;
                    bool validRequest = false;
                    const qulonglong nextRequest = values.value(QStringLiteral("panel_request")).toULongLong(&validRequest);
                    const QString nextProcess = values.value(QStringLiteral("bridge_pid"));
                    const bool toggle = !first && validRequest && process == nextProcess && nextRequest > panelRequest;
                    first = false;
                    panelRequest = nextRequest;
                    process = nextProcess;
                    current->post([epoch, values = std::move(values), toggle](TrainingBridge* owner) {
                        auto* impl = owner->impl_;
                        if (impl->generation != epoch) return;
                        { std::lock_guard<std::mutex> lock(impl->stateMutex); impl->snapshot = values; }
                        impl->setConnected(true);
                        emit owner->stateReceived(values);
                        if (toggle) emit owner->panelToggleRequested();
                        const QString bridgeError = values.value(QStringLiteral("bridge_error"));
                        if (!bridgeError.isEmpty() && bridgeError != impl->lastBridgeError)
                            emit owner->commandFailed(bridgeError);
                        impl->lastBridgeError = bridgeError;
                    });
                } else if (response.startsWith("MODEL ")) {
                    const QByteArray header = response.mid(6);
                    const qsizetype space = header.indexOf(' ');
                    if (space <= 0) continue;
                    QByteArray decoded;
                    if (!decode(header.mid(space + 1), decoded)) continue;
                    const QString name = QString::fromUtf8(header.left(space));
                    const QString text = QString::fromUtf8(decoded);
                    current->post([epoch, name, text](TrainingBridge* owner) {
                        if (owner->impl_->generation != epoch) return;
                        emit owner->modelReceived(name, text);
                    });
                }
            }
            current->post([epoch, error](TrainingBridge* owner) {
                auto* impl = owner->impl_;
                if (impl->generation != epoch) return;
                const bool wasConnected = impl->connected.load();
                impl->setConnected(false);
                if (wasConnected) qInfo() << "Training state connection lost, reconnecting:" << error;
            });
            if (!current->pause(750)) return;
        }
    }

    static void requestLoop(const std::shared_ptr<Session>& current, quint64 epoch) {
        for (;;) {
            Request request;
            {
                std::unique_lock<std::mutex> lock(current->queueMutex);
                current->queueSignal.wait(lock, [&] { return current->cancelled.load() || !current->queue.empty(); });
                if (current->cancelled.load()) return;
                request = std::move(current->queue.front());
                current->queue.pop_front();
            }
            QString error;
            HANDLE raw = INVALID_HANDLE_VALUE;
            while (!current->cancelled.load() && Clock::now() < request.deadline) {
                raw = openPipe(*current, 500, error);
                if (raw != INVALID_HANDLE_VALUE || !current->pause(100)) break;
            }
            Handle pipe(raw);
            QByteArray decoded;
            bool ok = false;
            bool missing = false;
            ULONG serverPid = 0;
            qint64 commandId = 0;
            if (pipe.valid() && !request.model && !GetNamedPipeServerProcessId(pipe.get(), &serverPid)) {
                error = systemError(DarkerLab::tr("无法识别训练命令接收进程", "Could not identify the training command receiver"), GetLastError());
            } else if (pipe.valid()) {
                const QByteArray line = request.model ? QByteArrayLiteral("MODEL ") + request.text.toUtf8() + '\n' :
                    QByteArrayLiteral("CMD ") + request.text.toUtf8().toBase64() + '\n';
                QByteArray buffered, response;
                // Once writing starts, never retry: a lost OK must not execute a command twice.
                if (writeLine(*current, pipe.get(), line, error) &&
                    readLine(*current, pipe.get(), buffered, response, request.model ? 10000 : 5000, error)) {
                    if (request.model) {
                        if (response.startsWith("MODEL ") && decode(response.mid(6), decoded)) ok = true;
                        else if (response == "MODEL-EMPTY") { missing = true; error = DarkerLab::tr("运行时模型尚未发布：%1", "Runtime model not published yet: %1").arg(request.text); }
                        else error = DarkerLab::tr("模型响应无效：%1", "Invalid model response: %1").arg(QString::fromUtf8(response.left(256)));
                    } else {
                        bool validId = false;
                        commandId = response.mid(3).toLongLong(&validId);
                        ok = response.startsWith("OK ") && validId && commandId > 0;
                        if (!ok) error = DarkerLab::tr("训练命令被拒绝：%1", "Training command rejected: %1").arg(QString::fromUtf8(response.left(256)));
                    }
                } else if (!request.model) {
                    error += DarkerLab::tr("；交付状态未知，未自动重发：%1", "; delivery status unknown, not resent automatically: %1").arg(request.text);
                }
            } else if (error.isEmpty()) error = DarkerLab::tr("训练请求在队列中超时：%1", "Training request timed out in the queue: %1").arg(request.text);
            QString modelText;
            if (ok && request.model) modelText = QString::fromUtf8(decoded);
            current->post([epoch, request = std::move(request), ok, missing, serverPid, commandId, modelText = std::move(modelText), error](TrainingBridge* owner) {
                auto* impl = owner->impl_;
                if (impl->generation != epoch) return;
                if (!request.model) impl->pending.fetch_sub(1);
                if (ok && request.model) emit owner->modelReceived(request.text, modelText);
                else if (ok) emit owner->commandAccepted(serverPid, commandId);
                else if (missing && request.model) emit owner->modelUnavailable(request.text);
                else if (!ok) emit owner->commandFailed(error);
            });
        }
    }
};

TrainingReceipt::Outcome TrainingReceipt::outcome(const TrainingState& state) const {
    if (!id || !pid || state.value(QStringLiteral("bridge_pid")).toUInt() != pid ||
        state.value(QStringLiteral("last_ack")).toLongLong() != id) return Outcome::Pending;
    const auto status = state.value(QStringLiteral("last_ack_status"));
    if (status == "error" || status == "failed") return Outcome::Rejected;
    if (status == "ok" && state.value(QStringLiteral("last_ack_message")) != "started") return Outcome::Succeeded;
    return Outcome::Pending;
}

TrainingReceipt::Outcome TrainingReceipt::effectOutcome(const TrainingState& state) const {
    if (!id || !pid || state.value(QStringLiteral("bridge_pid")).toUInt() != pid ||
        state.value(QStringLiteral("command_request_id")).toLongLong() != id) return Outcome::Pending;
    const auto status = state.value(QStringLiteral("command_effect_status"));
    if (status == "error" || status == "failed") return Outcome::Rejected;
    return status == "ok" ? Outcome::Succeeded : Outcome::Pending;
}

TrainingStartup::Action TrainingStartup::observe(const TrainingState& state, int requestedClass) {
    const auto pid = state.value(QStringLiteral("bridge_pid")).toUInt();
    if (pid_ && pid_ != pid) return Action::SessionLost;
    if (!pid || state.value(QStringLiteral("busy")) == "1") return Action::Wait;
    pid_ = pid;
    if (state.value(QStringLiteral("has_player")) != "1" || state.value(QStringLiteral("room_ready")) != "1") {
        if (phase_ != Phase::Initial) return Action::Wait;
        phase_ = Phase::OpeningRoom;
        return Action::OpenRoom;
    }
    if (state.value(QStringLiteral("class_index")).toInt() != requestedClass) {
        if (phase_ == Phase::SwitchingClass) return Action::Wait;
        phase_ = Phase::SwitchingClass;
        return Action::SwitchClass;
    }
    return Action::ApplyPreset;
}

TrainingBridge::TrainingBridge(QObject* parent) : QObject(parent), impl_(new Impl(this)) {
    qRegisterMetaType<DarkerLab::TrainingState>();
}
TrainingBridge::~TrainingBridge() { impl_->stop(false); delete impl_; }
bool TrainingBridge::isConnected() const { return impl_->connected.load(); }
int TrainingBridge::pendingCommands() const { return impl_->pending.load(); }
TrainingState TrainingBridge::state() const {
    std::lock_guard<std::mutex> lock(impl_->stateMutex);
    return impl_->snapshot;
}
void TrainingBridge::start() {
    if (QThread::currentThread() != thread()) {
        QMetaObject::invokeMethod(this, [this] { start(); }, Qt::QueuedConnection);
        return;
    }
    impl_->start();
}
void TrainingBridge::stop() {
    if (QThread::currentThread() != thread()) {
        QMetaObject::invokeMethod(this, [this] { stop(); }, Qt::QueuedConnection);
        return;
    }
    impl_->stop(true);
}
void TrainingBridge::send(const QString& command) {
    if (QThread::currentThread() != thread()) {
        QMetaObject::invokeMethod(this, [this, command] { send(command); }, Qt::QueuedConnection);
        return;
    }
    const QString text = command.trimmed();
    if (text.isEmpty() || text.contains(QChar(u'\0')) || text.contains(QChar(u'\n')) ||
        text.contains(QChar(u'\r')) || text.toUtf8().size() > MaxCommandBytes) {
        emit commandFailed(DarkerLab::tr("训练命令必须为非空单行且不超过64KiB", "Training command must be a non-empty single line of at most 64KiB"));
        return;
    }
    impl_->enqueue(text, false);
}
void TrainingBridge::requestModel(const QString& name) {
    if (QThread::currentThread() != thread()) {
        QMetaObject::invokeMethod(this, [this, name] { requestModel(name); }, Qt::QueuedConnection);
        return;
    }
    if (name.isEmpty() || name.size() > 256 || name.contains(QChar(u'\0')) || name.contains(QChar(u'\n')) ||
        name.contains(QChar(u'\r')) || name.contains(QChar(u'\t'))) {
        emit commandFailed(DarkerLab::tr("运行时模型名无效", "Invalid runtime model name"));
        return;
    }
    impl_->enqueue(name, true);
}
}
