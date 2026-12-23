// Headless game-thread mailbox and DarkerLabTrainingV2 transport.
// Qt owns every training window. This DLL owns only data and commands.
#define UNICODE
#define _UNICODE
#define WIN32_LEAN_AND_MEAN
#define NOMINMAX
#include <windows.h>
#include <wincrypt.h>
#include "paths.h"
#include "build_profiles.h"
#include "../adapt/signatures.h"
#include <atomic>
#include <chrono>
#include <condition_variable>
#include <cstdio>
#include <cstring>
#include <deque>
#include <limits>
#include <map>
#include <memory>
#include <mutex>
#include <sstream>
#include <string>
#include <utility>
extern "C" {
#include "lua54/lua.h"
#include "lua54/lauxlib.h"
}
#pragma comment(lib, "advapi32.lib")
#pragma comment(lib, "user32.lib") // Foreground permission only; no native UI.

namespace {
constexpr wchar_t PipeName[] = LR"(\\.\pipe\DarkerLabTrainingV2)";
constexpr size_t QueueLimit = 64, CommandBytes = 64 * 1024, RequestBytes = 96 * 1024;
constexpr char Base64[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
void bridgeLog(const std::string& message) {
    FILE* out = nullptr;
    _wfopen_s(&out, (DarkerLabModW() + L"panel-native.log").c_str(), L"a");
    if (!out) return;
    SYSTEMTIME t; GetLocalTime(&t);
    fprintf(out, "%04u-%02u-%02u %02u:%02u:%02u pid=%lu thread=%lu %s\n", t.wYear,t.wMonth,
        t.wDay,t.wHour,t.wMinute,t.wSecond,GetCurrentProcessId(),GetCurrentThreadId(),message.c_str());
    fclose(out);
}
class Handle {
public:
    explicit Handle(HANDLE value = INVALID_HANDLE_VALUE) : value_(value) {}
    ~Handle() { if (valid()) CloseHandle(value_); }
    Handle(const Handle&) = delete;
    Handle& operator=(const Handle&) = delete;
    bool valid() const { return value_ && value_ != INVALID_HANDLE_VALUE; }
    HANDLE get() const { return value_; }
    HANDLE release() { HANDLE value = value_; value_ = INVALID_HANDLE_VALUE; return value; }
private:
    HANDLE value_;
};
std::wstring environment(const wchar_t* key) {
    const DWORD size = GetEnvironmentVariableW(key, nullptr, 0);
    if (!size) return {};
    std::wstring value(size, L'\0');
    const DWORD written = GetEnvironmentVariableW(key, value.data(), size);
    if (!written || written >= size) return {};
    value.resize(written);
    return value;
}
std::string base64Encode(const std::string& input) {
    std::string output;
    output.reserve((input.size() + 2) / 3 * 4);
    unsigned value = 0; int bits = -6;
    for (unsigned char c : input) {
        value = (value << 8) + c; bits += 8;
        while (bits >= 0) { output.push_back(Base64[(value >> bits) & 63]); bits -= 6; }
    }
    if (bits > -6) output.push_back(Base64[((value << 8) >> (bits + 8)) & 63]);
    while (output.size() % 4) output.push_back('=');
    return output;
}
bool base64Decode(const std::string& input, std::string& output) {
    if (input.empty() || input.size() % 4) return false;
    output.clear(); output.reserve(input.size() / 4 * 3);
    unsigned value = 0; int bits = -8; size_t padding = 0;
    for (size_t i = 0; i < input.size(); ++i) {
        const unsigned char c = input[i];
        if (c == '=') { if (i < input.size() - 2 || ++padding > 2) return false; continue; }
        if (padding) return false;
        const char* digit = c ? strchr(Base64, c) : nullptr;
        if (!digit) return false;
        value = (value << 6) + unsigned(digit - Base64); bits += 6;
        if (bits >= 0) { output.push_back(char((value >> bits) & 255)); bits -= 8; }
    }
    return (padding == 0 && bits == -8) || (padding == 1 && bits == -6 && !(value & 3)) ||
        (padding == 2 && bits == -4 && !(value & 15));
}
std::string clean(std::string value) {
    for (char& c : value) if (c == '\t' || c == '\r' || c == '\n') c = ' ';
    return value;
}
bool fixedCopy() {
    wchar_t path[32768] = {};
    if (!GetModuleFileNameW(nullptr, path, 32768)) return false;
    for (wchar_t* c = path; *c; ++c) if (*c == L'\\') *c = L'/';
    if (_wcsicmp(path, (DarkerLabWin64W() + L"/DungeonCrawler.exe").c_str())) return false;
    Handle file(CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_DELETE | FILE_SHARE_WRITE,
        nullptr, OPEN_EXISTING, 0, nullptr));
    if (!file.valid()) return false;
    HCRYPTPROV provider = 0; HCRYPTHASH hash = 0;
    bool ok = CryptAcquireContextW(&provider, nullptr, nullptr, PROV_RSA_AES, CRYPT_VERIFYCONTEXT) &&
        CryptCreateHash(provider, CALG_SHA_256, 0, 0, &hash);
    unsigned char block[65536]; DWORD count = 0;
    while (ok) {
        if (!ReadFile(file.get(), block, sizeof(block), &count, nullptr)) { ok = false; break; }
        if (!count) break;
        ok = CryptHashData(hash, block, count, 0) != FALSE;
    }
    unsigned char digest[32] = {}; DWORD size = sizeof(digest); char hex[65] = {};
    ok = ok && CryptGetHashParam(hash, HP_HASHVAL, digest, &size, 0);
    for (unsigned i = 0; i < 32; ++i) sprintf_s(hex + i * 2, 3, "%02x", digest[i]);
    ok = ok && (DarkerLabFindBuild(hex) != nullptr || DarkerLabSignaturesMatch());
    if (hash) CryptDestroyHash(hash);
    if (provider) CryptReleaseContext(provider, 0);
    return ok;
}
struct Command { int id; std::string text; };
std::mutex bridgeMutex;
std::condition_variable stateSignal;
std::deque<Command> commands;
std::map<std::string, std::string> state;
struct ModelEntry { std::shared_ptr<const std::string> text; unsigned long long version = 0; };
std::map<std::string, ModelEntry> models;
unsigned long long modelGeneration = 0;
unsigned long long stateGeneration = 0;
int nextCommandId = 1, lastAck = 0;
int lastErrorId = 0;
std::string lastErrorMessage;
std::string lastAckStatus, lastAckMessage, bridgeError;
std::atomic<int> serviceState{0}; // 0 idle, 1 validating, 2 serving, -1 rejected
std::atomic<int> subscribers{0};
std::map<DWORD, unsigned> subscriberProcesses;
std::atomic<bool> launcherPending{false};
std::mutex launcherMutex;
bool launchAfterStart = false;
void setBridgeError(std::string message) {
    bridgeLog(message);
    { std::lock_guard<std::mutex> lock(bridgeMutex); bridgeError = std::move(message); ++stateGeneration; }
    stateSignal.notify_all();
}
std::string statePayload() {
    std::lock_guard<std::mutex> lock(bridgeMutex);
    std::ostringstream out;
    out << "last_ack\t" << lastAck << "\nlast_ack_status\t" << clean(lastAckStatus) <<
        "\nlast_ack_message\t" << clean(lastAckMessage) << "\nbridge_pid\t" << GetCurrentProcessId() <<
        "\nbridge_error\t" << clean(bridgeError) << "\nlast_error_id\t" << lastErrorId <<
        "\nlast_error_message\t" << clean(lastErrorMessage) << '\n';
    for (const auto& pair : state) out << clean(pair.first) << '\t' << clean(pair.second) << '\n';
    return out.str();
}
int enqueueCommand(std::string text) {
    std::lock_guard<std::mutex> lock(bridgeMutex);
    if (commands.size() >= QueueLimit || nextCommandId == std::numeric_limits<int>::max()) return 0;
    const int id = nextCommandId++;
    commands.push_back({id, std::move(text)});
    return id;
}
bool completeIo(HANDLE pipe, OVERLAPPED& operation, BOOL ready, DWORD& count, DWORD timeout) {
    if (ready) return true;
    if (GetLastError() != ERROR_IO_PENDING) return false;
    if (WaitForSingleObject(operation.hEvent, timeout) == WAIT_OBJECT_0)
        return GetOverlappedResult(pipe, &operation, &count, FALSE) != FALSE;
    CancelIoEx(pipe, &operation);
    GetOverlappedResult(pipe, &operation, &count, TRUE);
    return false;
}
bool pipeWrite(HANDLE pipe, const std::string& text) {
    Handle event(CreateEventW(nullptr, TRUE, FALSE, nullptr));
    if (!event.valid()) return false;
    size_t offset = 0;
    while (offset < text.size()) {
        OVERLAPPED operation{}; operation.hEvent = event.get(); ResetEvent(event.get());
        DWORD count = 0;
        const DWORD size = DWORD((text.size() - offset) > 65536 ? 65536 : text.size() - offset);
        const BOOL ready = WriteFile(pipe, text.data() + offset, size, &count, &operation);
        if (!completeIo(pipe, operation, ready, count, 10000) || !count) return false;
        offset += count;
    }
    return true;
}
bool pipeReadLine(HANDLE pipe, std::string& line) {
    Handle event(CreateEventW(nullptr, TRUE, FALSE, nullptr));
    if (!event.valid()) return false;
    const ULONGLONG deadline = GetTickCount64() + 5000;
    while (line.size() < RequestBytes) {
        OVERLAPPED operation{}; operation.hEvent = event.get(); ResetEvent(event.get());
        char chunk[4096]; DWORD count = 0;
        const ULONGLONG now = GetTickCount64();
        if (now >= deadline) return false;
        const BOOL ready = ReadFile(pipe, chunk, sizeof(chunk), &count, &operation);
        if (!completeIo(pipe, operation, ready, count, DWORD(deadline - now)) || !count) return false;
        line.append(chunk, count);
        const auto newline = line.find('\n');
        if (newline != std::string::npos) {
            line.resize(newline);
            if (!line.empty() && line.back() == '\r') line.pop_back();
            return line.size() < RequestBytes;
        }
    }
    return false;
}
bool subscribeState(HANDLE pipe) {
    const int count = subscribers.fetch_add(1);
    struct Subscription {
        DWORD process = 0;
        ~Subscription() {
            if (process) {
                std::lock_guard<std::mutex> lock(bridgeMutex);
                auto found = subscriberProcesses.find(process);
                if (found != subscriberProcesses.end() && --found->second == 0) subscriberProcesses.erase(found);
            }
            subscribers.fetch_sub(1);
        }
    } subscription;
    if (count >= 2) return pipeWrite(pipe, "ERR subscriber-limit\n");
    ULONG process = 0;
    if (GetNamedPipeClientProcessId(pipe, &process) && process) {
        std::lock_guard<std::mutex> lock(bridgeMutex);
        subscription.process = process;
        ++subscriberProcesses[process];
    }
    unsigned long long seen, seenModel;
    std::vector<std::pair<std::string, std::shared_ptr<const std::string>>> initial;
    {
        std::lock_guard<std::mutex> lock(bridgeMutex);
        seen = stateGeneration;
        seenModel = modelGeneration;
        initial.reserve(models.size());
        for (const auto& entry : models) initial.emplace_back(entry.first, entry.second.text);
    }
    for (const auto& entry : initial) {
        if (!pipeWrite(pipe, "MODEL " + entry.first + " " + base64Encode(*entry.second) + "\n")) return false;
    }
    if (!pipeWrite(pipe, "STATE " + base64Encode(statePayload()) + "\n")) return false;
    for (;;) {
        std::vector<std::pair<std::string, std::shared_ptr<const std::string>>> pending;
        bool stateChanged = false;
        {
            std::unique_lock<std::mutex> lock(bridgeMutex);
            stateSignal.wait(lock, [&] { return stateGeneration != seen || modelGeneration != seenModel; });
            if (modelGeneration != seenModel) {
                for (const auto& entry : models) if (entry.second.version > seenModel) pending.emplace_back(entry.first, entry.second.text);
                seenModel = modelGeneration;
            }
            stateChanged = stateGeneration != seen;
            seen = stateGeneration;
        }
        for (const auto& item : pending) {
            if (!pipeWrite(pipe, "MODEL " + item.first + " " + base64Encode(*item.second) + "\n")) return false;
        }
        if (stateChanged && !pipeWrite(pipe, "STATE " + base64Encode(statePayload()) + "\n")) return false;
    }
}
bool handleLine(HANDLE pipe, const std::string& line) {
    if (line == "HELLO") return pipeWrite(pipe, "HELLO 1\n");
    if (line == "PING") return pipeWrite(pipe, "PONG\n");
    if (line == "SUBSCRIBE") return subscribeState(pipe);
    if (line == "STATE") return pipeWrite(pipe, "STATE " + base64Encode(statePayload()) + "\n");
    if (line.rfind("MODEL ", 0) == 0) {
        std::shared_ptr<const std::string> model;
        {
            std::lock_guard<std::mutex> lock(bridgeMutex);
            const auto found = models.find(line.substr(6));
            if (found != models.end()) model = found->second.text;
        }
        return !model || model->empty() ? pipeWrite(pipe, "MODEL-EMPTY\n") :
            pipeWrite(pipe, "MODEL " + base64Encode(*model) + "\n");
    }
    if (line.rfind("CMD ", 0) == 0) {
        std::string command;
        if (!base64Decode(line.substr(4), command) || command.empty() || command.size() > CommandBytes ||
            command.find_first_of(std::string("\0\r\n", 3)) != std::string::npos)
            return pipeWrite(pipe, "ERR bad-command\n");
        const int id = enqueueCommand(std::move(command));
        return pipeWrite(pipe, id ? "OK " + std::to_string(id) + "\n" : "ERR queue-full\n");
    }
    return pipeWrite(pipe, "ERR protocol\n");
}
void awaitClientClose(HANDLE pipe) {
    // DisconnectNamedPipe discards unread bytes. Keep responses alive until the
    // client closes after reading the complete line, including multi-MiB MODEL.
    Handle event(CreateEventW(nullptr, TRUE, FALSE, nullptr));
    if (!event.valid()) return;
    OVERLAPPED operation{}; operation.hEvent = event.get();
    char byte; DWORD count = 0;
    const BOOL ready = ReadFile(pipe, &byte, 1, &count, &operation);
    completeIo(pipe, operation, ready, count, 10000);
}
DWORD WINAPI connectionWorker(void* raw) {
    HANDLE pipe = static_cast<HANDLE>(raw);
    std::string line;
    if (pipeReadLine(pipe, line) && handleLine(pipe, line)) awaitClientClose(pipe);
    DisconnectNamedPipe(pipe);
    CloseHandle(pipe);
    return 0;
}
DWORD WINAPI pipeWorker(void*) {
    for (;;) {
        Handle pipe(CreateNamedPipeW(PipeName, PIPE_ACCESS_DUPLEX | FILE_FLAG_OVERLAPPED,
            PIPE_TYPE_BYTE | PIPE_READMODE_BYTE | PIPE_WAIT | PIPE_REJECT_REMOTE_CLIENTS,
            PIPE_UNLIMITED_INSTANCES, 64 * 1024, 64 * 1024, 0, nullptr));
        if (!pipe.valid()) {
            setBridgeError("CreateNamedPipe failed: " + std::to_string(GetLastError())); Sleep(1000); continue;
        }
        Handle event(CreateEventW(nullptr, TRUE, FALSE, nullptr));
        if (!event.valid()) { Sleep(1000); continue; }
        OVERLAPPED operation{}; operation.hEvent = event.get();
        const BOOL connected = ConnectNamedPipe(pipe.get(), &operation);
        const DWORD code = connected ? ERROR_SUCCESS : GetLastError();
        DWORD ignored = 0;
        if (!connected && code != ERROR_PIPE_CONNECTED) {
            if (code != ERROR_IO_PENDING || WaitForSingleObject(event.get(), INFINITE) != WAIT_OBJECT_0 ||
                !GetOverlappedResult(pipe.get(), &operation, &ignored, FALSE)) continue;
        }
        HANDLE worker = CreateThread(nullptr, 0, connectionWorker, pipe.get(), 0, nullptr);
        if (!worker) continue;
        CloseHandle(worker);
        pipe.release();
    }
}
std::wstring quoteArgument(const std::wstring& text) {
    std::wstring result = L"\""; size_t slashes = 0;
    for (wchar_t c : text) {
        if (c == L'\\') { ++slashes; continue; }
        result.append(c == L'\"' ? slashes * 2 + 1 : slashes, L'\\'); slashes = 0;
        result.push_back(c);
    }
    result.append(slashes * 2, L'\\'); result.push_back(L'\"');
    return result;
}
DWORD WINAPI launchQtWorker(void*) {
    struct Pending { ~Pending() { launcherPending.store(false); } } pending;
    const auto launcher = environment(L"DARKERLAB_LAUNCHER_EXE");
    const DWORD attributes = launcher.empty() ? INVALID_FILE_ATTRIBUTES : GetFileAttributesW(launcher.c_str());
    if (attributes == INVALID_FILE_ATTRIBUTES || (attributes & FILE_ATTRIBUTE_DIRECTORY)) {
        setBridgeError("DARKERLAB_LAUNCHER_EXE does not name the installed Qt launcher"); return 0;
    }
    const auto root = DarkerLabRootW();
    auto command = quoteArgument(launcher) + L" --show-training --workspace " + quoteArgument(root);
    STARTUPINFOW startup{}; startup.cb = sizeof(startup); PROCESS_INFORMATION process{};
    if (!CreateProcessW(launcher.c_str(), command.data(), nullptr, nullptr, FALSE, 0, nullptr,
        root.c_str(), &startup, &process)) {
        setBridgeError("Qt launcher failed: " + std::to_string(GetLastError())); return 0;
    }
    AllowSetForegroundWindow(process.dwProcessId);
    CloseHandle(process.hThread); CloseHandle(process.hProcess);
    bridgeLog("Qt training activation requested");
    return 0;
}
void requestQt() {
    // The existing subscriber receives the genuine Lua panel_request instead.
    if (subscribers.load() > 0) {
        std::lock_guard<std::mutex> lock(bridgeMutex);
        for (const auto& process : subscriberProcesses) AllowSetForegroundWindow(process.first);
        return;
    }
    if (launcherPending.exchange(true)) return;
    Handle worker(CreateThread(nullptr, 0, launchQtWorker, nullptr, 0, nullptr));
    if (!worker.valid()) {
        launcherPending.store(false);
        setBridgeError("Qt launch worker failed: " + std::to_string(GetLastError()));
    }
}
DWORD WINAPI startServiceWorker(void*) {
    if (!fixedCopy()) {
        serviceState.store(-1); setBridgeError("Training bridge rejected fixed-copy path/hash"); return 0;
    }
    unsigned started = 0;
    for (unsigned i = 0; i < 8; ++i) {
        Handle worker(CreateThread(nullptr, 0, pipeWorker, nullptr, 0, nullptr));
        if (worker.valid()) ++started;
    }
    bool launch;
    {
        std::lock_guard<std::mutex> lock(launcherMutex);
        serviceState.store(started ? 2 : -1);
        launch = launchAfterStart; launchAfterStart = false;
    }
    if (!started) { setBridgeError("Training pipe workers could not start"); return 0; }
    bridgeLog("Headless training bridge ready; pipe workers=" + std::to_string(started));
    if (launch) requestQt();
    return 0;
}
void ensureService() {
    int idle = 0;
    if (!serviceState.compare_exchange_strong(idle, 1)) return;
    HMODULE module = nullptr;
    if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
        reinterpret_cast<LPCWSTR>(&ensureService), &module)) {
        serviceState.store(-1); setBridgeError("Could not pin training bridge module"); return;
    }
    Handle worker(CreateThread(nullptr, 0, startServiceWorker, nullptr, 0, nullptr));
    if (!worker.valid()) {
        serviceState.store(0);
        setBridgeError("Could not start training bridge validation: " + std::to_string(GetLastError()));
    }
}
}

namespace DarkerLabTraining {
int bridgeTake(lua_State* lua) {
    ensureService(); Command command{};
    {
        std::lock_guard<std::mutex> lock(bridgeMutex);
        if (!commands.empty()) { command = std::move(commands.front()); commands.pop_front(); }
    }
    if (!command.id) { lua_pushnil(lua); return 1; }
    lua_pushinteger(lua, command.id); lua_pushlstring(lua, command.text.data(), command.text.size());
    return 2;
}
int bridgeAck(lua_State* lua) {
    const lua_Integer rawId = luaL_checkinteger(lua, 1);
    const char* status = luaL_optstring(lua, 2, "ok");
    const char* message = luaL_optstring(lua, 3, "");
    if (rawId <= 0 || rawId >= std::numeric_limits<int>::max()) return luaL_error(lua, "invalid command id");
    {
        std::lock_guard<std::mutex> lock(bridgeMutex);
        if (rawId >= lastAck) {
            lastAck = int(rawId); lastAckStatus = status; lastAckMessage = message; ++stateGeneration;
            if (lastAckStatus == "error") { lastErrorId = int(rawId); lastErrorMessage = message; }
        }
    }
    stateSignal.notify_all();
    return 0;
}
int bridgePublishState(lua_State* lua) {
    if (lua_type(lua, 1) != LUA_TTABLE) return luaL_error(lua, "state table expected");
    std::map<std::string, std::string> next;
    lua_pushnil(lua);
    while (lua_next(lua, 1)) {
        if (lua_type(lua, -2) == LUA_TSTRING) {
            size_t keyLength = 0; const char* key = lua_tolstring(lua, -2, &keyLength);
            const int type = lua_type(lua, -1); std::string value;
            if (type == LUA_TSTRING) {
                size_t length = 0; const char* text = lua_tolstring(lua, -1, &length); value.assign(text, length);
            } else if (type == LUA_TBOOLEAN) value = lua_toboolean(lua, -1) ? "1" : "0";
            else if (type == LUA_TNUMBER) {
                char buffer[64]; const int length = snprintf(buffer, sizeof(buffer), "%.17g", lua_tonumber(lua, -1));
                if (length > 0) value.assign(buffer, size_t(length));
            }
            if (type == LUA_TSTRING || type == LUA_TBOOLEAN || type == LUA_TNUMBER)
                next.emplace(std::string(key, keyLength), std::move(value));
        }
        lua_pop(lua, 1);
    }
    {
        std::lock_guard<std::mutex> lock(bridgeMutex);
        if (next != state) { state = std::move(next); ++stateGeneration; }
    }
    stateSignal.notify_all(); ensureService();
    return 0;
}
int bridgePublishModel(lua_State* lua) {
    size_t nameLength = 0, textLength = 0;
    const char* name = luaL_checklstring(lua, 1, &nameLength);
    const char* text = luaL_checklstring(lua, 2, &textLength);
    auto content = std::make_shared<const std::string>(text, textLength);
    { std::lock_guard<std::mutex> lock(bridgeMutex); models[std::string(name, nameLength)] = {std::move(content), ++modelGeneration}; }
    stateSignal.notify_all(); ensureService(); return 0;
}
int bridgeLastAck(lua_State* lua) {
    int id;
    { std::lock_guard<std::mutex> lock(bridgeMutex); id = lastAck; }
    lua_pushinteger(lua, id); ensureService(); return 1;
}
}

// Required package.loadlib ABI; neither entry stops the data service.
extern "C" __declspec(dllexport) int darkerlab_training_gui_start(lua_State* lua) {
    ensureService();
    bool ready, rejected;
    {
        std::lock_guard<std::mutex> lock(launcherMutex);
        ready = serviceState.load() == 2;
        rejected = serviceState.load() < 0;
        if (!ready && !rejected) launchAfterStart = true;
    }
    if (rejected) return luaL_error(lua, "Training bridge rejected path/hash or failed to initialize; see panel-native.log");
    if (ready) requestQt();
    return 0;
}

// Lua ABI exports for panel_runtime.lua. Kept in this translation unit so the
// gui.dll target has one source file for its mailbox and its Lua surface.
extern "C" __declspec(dllexport) int darkerlab_bridge_take_command(lua_State* L) { return DarkerLabTraining::bridgeTake(L); }
extern "C" __declspec(dllexport) int darkerlab_bridge_ack(lua_State* L) { return DarkerLabTraining::bridgeAck(L); }
extern "C" __declspec(dllexport) int darkerlab_bridge_publish_state(lua_State* L) { return DarkerLabTraining::bridgePublishState(L); }
extern "C" __declspec(dllexport) int darkerlab_bridge_publish_model(lua_State* L) { return DarkerLabTraining::bridgePublishModel(L); }
extern "C" __declspec(dllexport) int darkerlab_bridge_last_ack(lua_State* L) { return DarkerLabTraining::bridgeLastAck(L); }
