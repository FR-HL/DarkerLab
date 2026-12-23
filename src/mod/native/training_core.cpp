// Fixed-build native core for original monster initialization, tutorial class
// selection, and the shipped MsgMonsterAIStart callback. This DLL never
// synthesizes combat, AI decisions, abilities, attributes, or damage.
//
// Load only in the isolated NoAC copy and call exports from the game thread.
#include <windows.h>
#include <tlhelp32.h>
#include "paths.h"
#include "build_profiles.h"
#include "../adapt/signatures.h"
extern "C" {
#include "lua54/lua.h"
#include "lua54/lauxlib.h"
}
#include <cstdio>
#include <cstdint>
#include <cwchar>
#include <cstring>
#include <wincrypt.h>
#pragma comment(lib, "advapi32.lib")

static const std::string rootStorage = DarkerLabOutA();
static const char* root = rootStorage.c_str();
static const DarkerLabNativeBuildProfile* verifiedBuild = nullptr;
static std::uintptr_t verifiedModule = 0;
static bool verifiedBuildKnown = false;
static bool verifiedBuildFailed = false;

static bool isWorkingCopyExecutable(const wchar_t* path) {
    if (!path) return false;
    std::wstring current(path);
    for (wchar_t& c : current) if (c == L'\\') c = L'/';
    return _wcsicmp(current.c_str(), DarkerLabWin64ExeW().c_str()) == 0;
}

static uintptr_t resolveRoutine(uintptr_t rva, const unsigned char* sig, size_t size, uintptr_t& cache) {
    if (cache) return cache;
    const auto hit = DarkerLabFindUniqueSignature(sig, size);
    cache = hit ? hit : (reinterpret_cast<uintptr_t>(GetModuleHandleW(nullptr)) + rva);
    
    return cache;
}

static bool fixed_build(const wchar_t* path) {
    const auto module = reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr));
    if (verifiedBuildKnown && verifiedModule == module && verifiedBuild) return true;
    if (verifiedBuildFailed) return false;
    HCRYPTPROV provider = 0;
    HCRYPTHASH hash = 0;
    HANDLE file = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE | FILE_SHARE_DELETE,
                              nullptr, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (file == INVALID_HANDLE_VALUE) return false;
    bool ok = CryptAcquireContextW(&provider, nullptr, nullptr, PROV_RSA_AES, CRYPT_VERIFYCONTEXT) &&
              CryptCreateHash(provider, CALG_SHA_256, 0, 0, &hash);
    unsigned char buffer[65536]; DWORD size = 0;
    while (ok) {
        if (!ReadFile(file, buffer, sizeof(buffer), &size, nullptr)) { ok = false; break; }
        if (!size) break;
        ok = CryptHashData(hash, buffer, size, 0) != FALSE;
    }
    unsigned char digest[32] = {}; DWORD length = sizeof(digest);
    ok = ok && CryptGetHashParam(hash, HP_HASHVAL, digest, &length, 0);
    char hex[65] = {};
    for (unsigned i = 0; i < sizeof(digest); ++i) sprintf_s(hex + 2 * i, 3, "%02x", digest[i]);
    verifiedBuild = ok ? DarkerLabFindBuild(hex) : nullptr;
    if (ok && !verifiedBuild && DarkerLabSignaturesMatch()) verifiedBuild = &kDarkerLabNativeBuilds[0];
    ok = ok && verifiedBuild != nullptr;
    if (ok) { verifiedModule = module; verifiedBuildKnown = true; }
    else { verifiedBuildFailed = true; }
    if (hash) CryptDestroyHash(hash);
    if (provider) CryptReleaseContext(provider, 0);
    CloseHandle(file);
    return ok;
}

// Per-instance tutorial class getter. Original creation/GAS stays native and
// the executable pages are never patched.
static volatile LONG selectedClass = 5;
static std::uintptr_t* boundMode = nullptr;
static std::uintptr_t* originalTable = nullptr;
static std::uintptr_t* ownedTable = nullptr;

static bool readableRange(uintptr_t address, size_t size);

static unsigned char __fastcall trainingClass(void*) {
    return static_cast<unsigned char>(InterlockedCompareExchange(&selectedClass, 0, 0));
}

static int selectClassCore(unsigned long long address, unsigned choice) {
    wchar_t path[32768] = {};
    GetModuleFileNameW(nullptr, path, 32768);
    for (wchar_t* c = path; *c; ++c) if (*c == 92) *c = 47;
    if (_wcsicmp(path, DarkerLabWin64ExeW().c_str()) || !fixed_build(path)) return 0;
    char output[MAX_PATH];
    sprintf_s(output, "%snative-class-binding.log", root);
    FILE* out = nullptr;
    fopen_s(&out, output, "a");
    if (!out) return 0;
    fprintf(out, "pid=%lu thread=%lu mode=0x%llx choice=%u\n", GetCurrentProcessId(), GetCurrentThreadId(), address, choice);
    if (!address || choice > 10) { fprintf(out, "rejected invalid input\n"); fclose(out); return 0; }
    const auto module = reinterpret_cast<uintptr_t>(GetModuleHandleW(nullptr));
    const auto profileGetter = module + verifiedBuild->playerClassGetterRva;
    volatile LONG applied = 0;
    __try {
        auto object = reinterpret_cast<std::uintptr_t*>(address);
        auto table = reinterpret_cast<std::uintptr_t*>(*object);
        if (choice == 0) {
            if (object == boundMode && table == ownedTable) {
                *object = reinterpret_cast<std::uintptr_t>(originalTable);
                boundMode = nullptr; ownedTable = nullptr; originalTable = nullptr; applied = 1;
                fprintf(out, "restored original instance table\n");
            } else {
                fprintf(out, "restore skipped: no owned binding\n");
            }
        } else if (object == boundMode && table == ownedTable) {
            InterlockedExchange(&selectedClass, choice);
            applied = 1;
            fprintf(out, "updated owned class input getter=%u\n", trainingClass(object));
        } else {
            int slot = -1;
            bool ambiguous = false;
            for (int i = 0; i < 0x400; ++i) {
                const auto candidate = table[i];
                if (!readableRange(candidate, 3)) continue;
                const auto body = reinterpret_cast<const unsigned char*>(candidate);
                if (body[0] == 0xb0 && body[1] == 0x05 && body[2] == 0xc3) {
                    if (slot >= 0) { ambiguous = true; break; }
                    slot = i;
                }
            }
            if (ambiguous) {
                // Fall back to the profile RVA when several vtable entries share
                // the tiny class getter body.
                slot = -1;
                for (int i = 0; i < 0x400; ++i) {
                    if (table[i] == profileGetter) { slot = i; break; }
                }
            }
            if (slot < 0) {
                fprintf(out, "rejected class getter slot not found ambiguous=%d\n", ambiguous ? 1 : 0);
            } else {
                size_t bytes = size_t(slot + 1) * sizeof(std::uintptr_t);
                if (bytes < 0xa40) bytes = 0xa40;
                auto copy = static_cast<std::uintptr_t*>(HeapAlloc(GetProcessHeap(), 0, bytes));
                if (copy) {
                    memcpy(copy, table, bytes);
                    copy[slot] = reinterpret_cast<std::uintptr_t>(&trainingClass);
                    HMODULE pinned = nullptr;
                    GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                                       reinterpret_cast<LPCWSTR>(&trainingClass), &pinned);
                    originalTable = table; ownedTable = copy; boundMode = object;
                    InterlockedExchange(&selectedClass, choice);
                    *object = reinterpret_cast<std::uintptr_t>(copy);
                    applied = 1;
                    fprintf(out, "bound instance only slot=%d original=%p replacement=%p getter=%u\n",
                            slot, table, copy, trainingClass(object));
                } else {
                    fprintf(out, "rejected allocation failed\n");
                }
            }
        }
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        fprintf(out, "exception=0x%lx\n", GetExceptionCode());
    }
    const bool committed = applied != 0;
    fclose(out);
    return committed ? 1 : 0;
}

extern "C" __declspec(dllexport) int native_training_select_class_direct(lua_State* L) {
    const auto address = static_cast<unsigned long long>(luaL_checkinteger(L, 1));
    const auto choice = static_cast<int>(luaL_checkinteger(L, 2));
    lua_pushinteger(L, selectClassCore(address, choice < 0 ? 0u : static_cast<unsigned>(choice)));
    return 1;
}

// Keep provisional GAS health from taking the crystal's original retreat
// branch. Restore the combat threshold before returning to the game thread.
static unsigned char* crystalBootstrapThreshold(uintptr_t function) {
    struct ScriptArray { unsigned char* data; int32_t count, capacity; };
    constexpr size_t scriptOffset = 0x60; // UStruct::Script in the pinned client.
    if (!readableRange(function, scriptOffset + sizeof(ScriptArray))) return nullptr;
    const auto& script = *reinterpret_cast<const ScriptArray*>(function + scriptOffset);
    if (script.count < 32 || script.count > 16384 || script.capacity < script.count ||
        !readableRange(reinterpret_cast<uintptr_t>(script.data), script.count)) return nullptr;
    unsigned char needle[10] = {0x37}; // EX_DoubleConst(9799), EX_EndFunctionParms
    constexpr double threshold = 9799.0;
    memcpy(needle + 1, &threshold, sizeof(threshold));
    needle[9] = 0x16;
    unsigned char* hit = nullptr;
    for (int i = 0; i <= script.count - static_cast<int>(sizeof(needle)); ++i) {
        if (memcmp(script.data + i, needle, sizeof(needle)) != 0) continue;
        if (hit) return nullptr;
        hit = script.data + i + 1;
    }
    MEMORY_BASIC_INFORMATION region{};
    if (!hit || !VirtualQuery(hit, &region, sizeof(region)) || (region.Protect & 0xff) != PAGE_READWRITE) return nullptr;
    return hit;
}
// Invoke the ORIGINAL complete monster setup callback. It does not synthesize
// abilities, flags, attributes, AI decisions, or damage.
static int initializeCore(unsigned long long address, unsigned long long ascAddress, unsigned long long dataAddress, uintptr_t crystalGraph) {
    wchar_t path[MAX_PATH] = {};
    GetModuleFileNameW(nullptr, path, MAX_PATH);
    if (!isWorkingCopyExecutable(path)) return 0;
    char output[MAX_PATH];
#ifdef DARKERLAB_MONSTER_V3
    sprintf_s(output, "%snative-initialize-v3.log", root);
#else
    sprintf_s(output, "%snative-initialize.log", root);
#endif
    FILE* out = nullptr;
    fopen_s(&out, output, "w");
    if (!out) return 0;
    const auto module = reinterpret_cast<std::uintptr_t>(GetModuleHandleW(nullptr));
    const bool build_ok = fixed_build(path);
    static uintptr_t initializeCache = 0;
    const auto routine = build_ok
        ? reinterpret_cast<const unsigned char*>(resolveRoutine(verifiedBuild->monsterInitializeRva,
              kSigMonsterInitialize, sizeof(kSigMonsterInitialize), initializeCache))
        : reinterpret_cast<const unsigned char*>(module);
    fprintf(out, "pid=%lu thread=%lu object=0x%llx routine=%p\n", GetCurrentProcessId(), GetCurrentThreadId(), address, routine);
    const bool input_ok = address != 0;
    const bool routine_ok = build_ok && routine != reinterpret_cast<const unsigned char*>(module);
    if (!input_ok || !build_ok || !routine_ok) {
        fprintf(out, "rejected: input=%d build=%d routine=%d path_ok=%d observed=",
                input_ok, build_ok, routine_ok, isWorkingCopyExecutable(path));
        if (build_ok) for (size_t i = 0; i < sizeof(kSigMonsterInitialize); ++i) fprintf(out, "%02x", routine[i]);
        fprintf(out, " expected=");
        for (auto byte : kSigMonsterInitialize) fprintf(out, "%02x", byte);
        fprintf(out, "\n");
        fclose(out);
        return 0;
    }
    const auto object = reinterpret_cast<std::uintptr_t*>(address);
    if (!ascAddress) {
        fprintf(out, "rejected: asc address missing\n");
        fclose(out);
        return 0;
    }
    const int handles = *reinterpret_cast<int*>(ascAddress + 0x1698);
    const unsigned char initialized = *reinterpret_cast<unsigned char*>(ascAddress + 0x12c8);
    const unsigned char role = *(reinterpret_cast<unsigned char*>(object) + 0x168);
    fprintf(out, "state role=%u initialized=%u handles=%d data_ca8=%p data_d88=%p b0=%p cd8=%p asc780=%p\n",
            role, initialized, handles,
            reinterpret_cast<void*>(object[0xca8 / 8]), reinterpret_cast<void*>(object[0xd88 / 8]),
            reinterpret_cast<void*>(object[0xcb0 / 8]), reinterpret_cast<void*>(object[0xcd8 / 8]),
            reinterpret_cast<void*>(object[0x780 / 8]));
    if (handles != 0) {
        fprintf(out, "rejected: ability handles already present\n");
        fclose(out);
        return 0;
    }
    if (auto cd8 = object[0xcd8 / 8]) {
        fprintf(out, "cd8_info class=%p count=%d array=%p\n",
                *reinterpret_cast<void**>(cd8 + 0x10), *reinterpret_cast<int*>(cd8 + 0x60),
                *reinterpret_cast<void**>(cd8 + 0x58));
    } else {
        fprintf(out, "cd8_info null\n");
    }
    fprintf(out, "begin original setup callback data_arg=%p\n", reinterpret_cast<void*>(dataAddress));
    fflush(out);
    unsigned char* threshold = crystalGraph ? crystalBootstrapThreshold(crystalGraph) : nullptr;
    if (crystalGraph && !threshold) {
        fprintf(out, "rejected: original crystal initialization layout not recognized\n");
        fclose(out);
        return 0;
    }
    constexpr double original = 9799.0, initializing = 0.0;
    if (threshold) memcpy(threshold, &initializing, sizeof(initializing));
    auto actor = object;
    EXCEPTION_POINTERS* info = nullptr;
    __try {
        reinterpret_cast<void(*)(std::uintptr_t**, void*)>(routine)(&actor, reinterpret_cast<void*>(dataAddress));
        if (threshold) memcpy(threshold, &original, sizeof(original));
    } __except (info = GetExceptionInformation(), EXCEPTION_EXECUTE_HANDLER) {
        if (threshold) memcpy(threshold, &original, sizeof(original));
        auto* record = info->ExceptionRecord;
        fprintf(out, "exception code=0x%lx address=%p\n", record->ExceptionCode, record->ExceptionAddress);
        fflush(out);
        fclose(out);
        return 0;
    }
    fprintf(out, "returned original setup callback%s\n", threshold ? " (crystal combat threshold restored)" : "");
    fclose(out);
    return 1;
}

extern "C" __declspec(dllexport) int native_training_initialize_direct(lua_State* L) {
    const auto address = static_cast<unsigned long long>(luaL_checkinteger(L, 1));
    const auto asc_address = static_cast<unsigned long long>(luaL_optinteger(L, 2, 0));
    const auto data_address = static_cast<unsigned long long>(luaL_optinteger(L, 3, 0));
    const auto crystal_graph = static_cast<uintptr_t>(luaL_optinteger(L, 4, 0));
    lua_pushinteger(L, initializeCore(address, asc_address, data_address, crystal_graph));
    return 1;
}

// Resume the shipped AI-start lifecycle only when neither native start marker exists.
// Verified in both supported builds: SetTimer receives controller+0x4c0, and
// the registered perception component's multicast array is at +0x190.
static int aiStartCore(uintptr_t controller, uintptr_t perception) {
    if (!controller || !perception) return 0;
    wchar_t path[MAX_PATH] = {};
    GetModuleFileNameW(nullptr, path, MAX_PATH);
    if (!isWorkingCopyExecutable(path) || !fixed_build(path)) return 0;
    static uintptr_t route = 0;
    if (!route) {
        const auto candidate = DarkerLabFindMonsterAiStart();
        if (!candidate) return 0;
        const unsigned char timer[] = {0x48, 0x8d, 0x93, 0xc0, 0x04, 0x00, 0x00};
        const unsigned char component[] = {0x48, 0x8b, 0xb3, 0x90, 0x03, 0x00, 0x00};
        const unsigned char delegate[] = {0x48, 0x8d, 0x8e, 0x90, 0x01, 0x00, 0x00};
        if (memcmp(reinterpret_cast<const void*>(candidate + 0x1a8), timer, sizeof(timer)) ||
            memcmp(reinterpret_cast<const void*>(candidate + 0x3ab), component, sizeof(component)) ||
            memcmp(reinterpret_cast<const void*>(candidate + 0x3cf), delegate, sizeof(delegate))) return 0;
        route = candidate;
    }
    __try {
        if (*reinterpret_cast<const uintptr_t*>(controller + 0x390) != perception) return 0;
        if (!(*reinterpret_cast<const unsigned char*>(perception + 0x98) & 1)) return 4;
        const auto* timer = reinterpret_cast<const uint64_t*>(controller + 0x4c0);
        const auto* bindings = reinterpret_cast<const int32_t*>(perception + 0x198);
        if (*bindings < 0 || *bindings > bindings[1]) return 0;
        if (*timer || *bindings) return *timer && *bindings ? 2 : 3;
        reinterpret_cast<void(*)(void*)>(route)(reinterpret_cast<void*>(controller));
        if (*timer && *bindings > 0) return 1;
        return *timer || *bindings > 0 ? 3 : 0;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

extern "C" __declspec(dllexport) int native_training_ai_start_direct(lua_State* L) {
    const auto controller = static_cast<uintptr_t>(luaL_checkinteger(L, 1));
    const auto perception = static_cast<uintptr_t>(luaL_checkinteger(L, 2));
    lua_pushinteger(L, aiStartCore(controller, perception));
    return 1;
}

// Null-only compatibility getter for Vault. When ServerAccountSubsystem is
// missing, return the CURRENT GameState's real DCGameInfo; non-null behavior
// remains the original +0x190 getter. No tag, death flag, achievement result,
// or loot is synthesized.
static unsigned char gameInfoSaved[8] = {};
static void* gameInfoTarget = nullptr;
static void* gameInfoThunk = nullptr;
static void* volatile liveGameInfo = nullptr;

static bool readableRange(uintptr_t address, size_t size) {
    if (!address || address > UINTPTR_MAX - size) return false;
    MEMORY_BASIC_INFORMATION info = {};
    if (VirtualQuery((void*)address, &info, sizeof(info)) != sizeof(info) ||
        info.State != MEM_COMMIT || (info.Protect & (PAGE_NOACCESS | PAGE_GUARD))) return false;
    uintptr_t base = (uintptr_t)info.BaseAddress;
    return address >= base && address - base <= info.RegionSize &&
           size <= info.RegionSize - (address - base);
}

static bool writeGameInfoResult(const char* name, const char* value) {
    char path[MAX_PATH];
    sprintf_s(path, "%s%s", root, name);
    FILE* f = nullptr;
    fopen_s(&f, path, "w");
    if (!f) return false;
    fputs(value, f);
    fclose(f);
    return true;
}


static void* allocateNear(uintptr_t address) {
    SYSTEM_INFO si = {};
    GetSystemInfo(&si);
    uintptr_t gran = si.dwAllocationGranularity;
    uintptr_t center = address & ~(gran - 1);
    constexpr uintptr_t radius = 0x70000000ULL;
    for (uintptr_t delta = gran; delta < radius; delta += gran) {
        uintptr_t candidates[2] = {center + delta, center > delta ? center - delta : 0};
        for (uintptr_t candidate : candidates) {
            if (!candidate) continue;
            void* p = VirtualAlloc((void*)candidate, gran, MEM_RESERVE | MEM_COMMIT, PAGE_EXECUTE_READWRITE);
            if (!p) continue;
            intptr_t rel = (intptr_t)p - (intptr_t)(address + 5);
            if (rel >= INT32_MIN && rel <= INT32_MAX) return p;
            VirtualFree(p, 0, MEM_RELEASE);
        }
    }
    return nullptr;
}

static int installGameInfoCore(unsigned long long state, unsigned long long gameInfoAddress = 0) {
    const auto* profile = verifiedBuild;
    const bool fromLua = gameInfoAddress != 0;
    const unsigned long pid = GetCurrentProcessId();
    uintptr_t info = gameInfoAddress ? (uintptr_t)gameInfoAddress : (uintptr_t)state + profile->gameInfoOffset;
    static uintptr_t gameInfoGetterCache = 0;
    uintptr_t entry = resolveRoutine(profile->gameInfoGetterRva, kSigGameInfoGetter,
                                     sizeof(kSigGameInfoGetter), gameInfoGetterCache);
    if (!gameInfoAddress && !readableRange((uintptr_t)state, profile->gameInfoOffset + sizeof(void*))) {
        return writeGameInfoResult("gameinfo-fallback-status.txt", "REJECTED state-range\n"), 0;
    }
    if (!readableRange(info, 0x140) || !readableRange(entry, 8)) {
        return writeGameInfoResult("gameinfo-fallback-status.txt", "REJECTED unreadable-range\n"), 0;
    }
    if (gameInfoTarget) {
        if (gameInfoTarget != (void*)entry || !gameInfoThunk) {
            return writeGameInfoResult("gameinfo-fallback-status.txt", "REJECTED installed-target-mismatch\n"), 0;
        }
        InterlockedExchangePointer(&liveGameInfo, (void*)info);
        char result[256];
        sprintf_s(result, "REBOUND pid=%lu source=%s getter=%p thunk=%p live_gameinfo=%p\n",
                  pid, fromLua ? "lua" : "offset", gameInfoTarget, gameInfoThunk, (void*)liveGameInfo);
        writeGameInfoResult("gameinfo-fallback-status.txt", result);
        return 1;
    }
    unsigned char getterBytes[8] = {};
    memcpy(getterBytes, (void*)entry, sizeof(getterBytes));
    if (getterBytes[0] != 0x48 || getterBytes[1] != 0x8d || getterBytes[2] != 0x81 || getterBytes[7] != 0xc3) {
        return writeGameInfoResult("gameinfo-fallback-status.txt", "REJECTED getter-shape\n"), 0;
    }
    unsigned int fieldOffset = 0;
    memcpy(&fieldOffset, getterBytes + 3, sizeof(fieldOffset));
    void* code = allocateNear(entry);
    if (!code) return writeGameInfoResult("gameinfo-fallback-status.txt", "REJECTED no-near-thunk\n"), 0;
    // test rcx; non-null -> original lea+ret; null -> live GameInfo.
    unsigned char stub[32] = {0x48, 0x85, 0xc9, 0x74, 0x08, 0x48, 0x8d, 0x81, 0x00, 0x00, 0x00, 0x00, 0xc3, 0x48, 0xb8};
    memcpy(stub + 8, &fieldOffset, sizeof(fieldOffset));
    uintptr_t slot = (uintptr_t)&liveGameInfo;
    memcpy(stub + 15, &slot, sizeof(slot));
    stub[23] = 0x48; stub[24] = 0x8b; stub[25] = 0x00; stub[26] = 0xc3;
    InterlockedExchangePointer(&liveGameInfo, (void*)info);
    memcpy(code, stub, sizeof(stub));
    FlushInstructionCache(GetCurrentProcess(), code, sizeof(stub));
    intptr_t displacement = (intptr_t)code - (intptr_t)(entry + 5);
    if (displacement < INT32_MIN || displacement > INT32_MAX) {
        VirtualFree(code, 0, MEM_RELEASE);
        return writeGameInfoResult("gameinfo-fallback-status.txt", "REJECTED rel32-range\n"), 0;
    }
    unsigned char jump[5] = {0xe9};
    int32_t rel = (int32_t)displacement;
    memcpy(jump + 1, &rel, sizeof(rel));
    DWORD old = 0, restore = 0;
    if (!VirtualProtect((void*)entry, 5, PAGE_EXECUTE_READWRITE, &old)) {
        VirtualFree(code, 0, MEM_RELEASE);
        return writeGameInfoResult("gameinfo-fallback-status.txt", "REJECTED protect\n"), 0;
    }
    memcpy(gameInfoSaved, (void*)entry, sizeof(gameInfoSaved));
    memcpy((void*)entry, jump, sizeof(jump));
    FlushInstructionCache(GetCurrentProcess(), (void*)entry, 5);
    VirtualProtect((void*)entry, 5, old, &restore);
    gameInfoTarget = (void*)entry;
    gameInfoThunk = code;
    InterlockedExchangePointer(&liveGameInfo, (void*)info);
    char result[256];
    sprintf_s(result, "INSTALLED pid=%lu source=%s getter=%p field=0x%x thunk=%p live_gameinfo=%p original=%02x%02x%02x%02x%02x%02x%02x%02x\n",
              pid, fromLua ? "lua" : "offset", gameInfoTarget, fieldOffset, gameInfoThunk, (void*)liveGameInfo,
              gameInfoSaved[0], gameInfoSaved[1], gameInfoSaved[2], gameInfoSaved[3],
              gameInfoSaved[4], gameInfoSaved[5], gameInfoSaved[6], gameInfoSaved[7]);
    writeGameInfoResult("gameinfo-fallback-status.txt", result);
    return 1;
}

extern "C" __declspec(dllexport) int native_training_gameinfo_fallback_install_direct(lua_State* L) {
    const auto state = static_cast<unsigned long long>(luaL_checkinteger(L, 1));
    const auto gameInfoAddress = static_cast<unsigned long long>(luaL_optinteger(L, 2, 0));
    wchar_t path[MAX_PATH] = {};
    GetModuleFileNameW(nullptr, path, MAX_PATH);
    int result = 0;
    if (fixed_build(path)) result = installGameInfoCore(state, gameInfoAddress);
    else writeGameInfoResult("gameinfo-fallback-status.txt", "REJECTED fixed-build\n");
    lua_pushinteger(L, result);
    return 1;
}

// Wwise 2024.1.15 Spatial Audio walks fixed-size object groups from parallel
// update tasks. During dungeon level streaming a group can contain count=5
// with one slot cleared; the stock leaf helpers dereference it and fault at
// +0xB20 on the audio thread. In solo mode, guard both leaf helpers: skip
// incomplete groups and keep the original behavior for complete ones.
using SpatialResolveFn = void* (__fastcall*)(void* object, void* out);

static SpatialResolveFn spatialResolveFn = nullptr;
static bool spatialGuardInstalled = false;

static unsigned char __fastcall spatialGroupEligible(void* group) {
    __try {
        if (!group) return 0;
        const auto bytes = static_cast<const unsigned char*>(group);
        const auto count = *reinterpret_cast<const uint32_t*>(bytes + 0x80);
        for (uint32_t index = 0; index < count; ++index) {
            const void* object = reinterpret_cast<const void* const*>(bytes)[index];
            if (!object) return 0;
            if (*reinterpret_cast<const unsigned char*>(static_cast<const char*>(object) + 0xB20) == 0) return 0;
        }
        return 1;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

static unsigned char __fastcall spatialGroupMatches(void* group, uintptr_t key) {
    __try {
        if (!group) return 0;
        const auto bytes = static_cast<const unsigned char*>(group);
        const auto count = *reinterpret_cast<const uint32_t*>(bytes + 0x80);
        if (count == 0) return 0;
        const void* object = *reinterpret_cast<const void* const*>(
            bytes + 0x40 + static_cast<size_t>(count - 1) * sizeof(void*));
        if (!object || !spatialResolveFn) return 0;
        unsigned long long resolved = 0;
        spatialResolveFn(const_cast<void*>(object), &resolved);
        return resolved == key ? 1 : 0;
    } __except (EXCEPTION_EXECUTE_HANDLER) {
        return 0;
    }
}

static void writeSpatialGuardResult(const char* value) {
    char path[MAX_PATH];
    sprintf_s(path, "%snative-spatial-audio-guard.log", root);
    FILE* f = nullptr;
    fopen_s(&f, path, "w");
    if (!f) return;
    fputs(value, f);
    fclose(f);
}

static bool spatialBytesMatch(uintptr_t address, const unsigned char* expected, size_t size) {
    MEMORY_BASIC_INFORMATION info = {};
    if (!address || VirtualQuery(reinterpret_cast<void*>(address), &info, sizeof(info)) != sizeof(info) ||
        info.State != MEM_COMMIT || (info.Protect & (PAGE_NOACCESS | PAGE_GUARD)) ||
        address - reinterpret_cast<uintptr_t>(info.BaseAddress) > info.RegionSize ||
        size > info.RegionSize - (address - reinterpret_cast<uintptr_t>(info.BaseAddress))) return false;
    return memcmp(reinterpret_cast<const void*>(address), expected, size) == 0;
}

static const unsigned char kSpatialGroupBytes[] = {
    0x44,0x8b,0x81,0x80,0x00,0x00,0x00,0x33,0xd2,0x45,0x85,0xc0,0x74,0x19,0x66,0x90,
    0x48,0x8b,0x01,0x80,0xb8,0x20,0x0b,0x00,0x00,0x00,0x74,0x0e,0xff,0xc2,0x48,0x83,
    0xc1,0x08,0x41,0x3b,0xd0,0x72,0xe9,0xb0,0x01,0xc3,0x32,0xc0,0xc3};
static const unsigned char kSpatialMatchHead[] = {
    0x40,0x53,0x48,0x83,0xec,0x20,0x8b,0x81,0x80,0x00,0x00,0x00,0x48,0x8b,0xda,0xff,
    0xc8,0x48,0x8d,0x54,0x24,0x30,0x48,0x8b,0x4c,0xc1,0x40};
static const unsigned char kSpatialMatchTail[] = {
    0x48,0x39,0x18,0x0f,0x94,0xc0,0x48,0x83,0xc4,0x20,0x5b,0xc3};
static const unsigned char kSpatialResolveHead[] = {
    0x40,0x53,0x48,0x83,0xec,0x20,0x48,0x81,0xc1,0xb0,0x00,0x00,0x00,0x48,0x8b,0xda};
static const unsigned char kSpatialResolveTail[] = {
    0x48,0x8b,0xc3,0x48,0x83,0xc4,0x20,0x5b,0xc3};

static void* makeSpatialStub(uintptr_t entry, void* target) {
    void* page = allocateNear(entry);
    if (!page) return nullptr;
    unsigned char code[12] = {0x48, 0xb8};
    const auto targetValue = reinterpret_cast<uintptr_t>(target);
    memcpy(code + 2, &targetValue, sizeof(targetValue));
    code[10] = 0xff; code[11] = 0xe0;
    memcpy(page, code, sizeof(code));
    FlushInstructionCache(GetCurrentProcess(), page, sizeof(code));
    return page;
}

struct SpatialPatch {
    uintptr_t entry;
    unsigned char jump[5];
    DWORD originalProtect;
};

static bool applySpatialPatches(SpatialPatch* patches, int count) {
    for (int i = 0; i < count; ++i) {
        const uintptr_t page = patches[i].entry & ~uintptr_t(0xfff);
        DWORD old = 0;
        bool seen = false;
        for (int j = 0; j < i; ++j) {
            if ((patches[j].entry & ~uintptr_t(0xfff)) == page) {
                patches[i].originalProtect = patches[j].originalProtect;
                seen = true;
                break;
            }
        }
        if (!seen) {
            if (!VirtualProtect(reinterpret_cast<void*>(patches[i].entry), 5, PAGE_EXECUTE_READWRITE, &old)) {
                for (int j = 0; j < i; ++j) {
                    const uintptr_t prevPage = patches[j].entry & ~uintptr_t(0xfff);
                    bool first = true;
                    for (int k = 0; k < j; ++k) {
                        if ((patches[k].entry & ~uintptr_t(0xfff)) == prevPage) { first = false; break; }
                    }
                    if (first) VirtualProtect(reinterpret_cast<void*>(prevPage), 0x1000, patches[j].originalProtect, &old);
                }
                return false;
            }
            patches[i].originalProtect = old;
        }
    }
    constexpr int kMaxThreads = 1024;
    bool written = false;
    for (int attempt = 0; attempt < 100 && !written; ++attempt) {
        HANDLE threads[kMaxThreads] = {};
        int threadCount = 0;
        HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
        if (snapshot == INVALID_HANDLE_VALUE) break;
        THREADENTRY32 entry = {};
        entry.dwSize = sizeof(entry);
        if (Thread32First(snapshot, &entry)) {
            do {
                if (entry.th32OwnerProcessID != GetCurrentProcessId() ||
                    entry.th32ThreadID == GetCurrentThreadId() || threadCount >= kMaxThreads) continue;
                HANDLE handle = OpenThread(THREAD_SUSPEND_RESUME | THREAD_GET_CONTEXT | THREAD_QUERY_INFORMATION,
                                           FALSE, entry.th32ThreadID);
                if (!handle) continue;
                if (SuspendThread(handle) == static_cast<DWORD>(-1)) { CloseHandle(handle); continue; }
                threads[threadCount++] = handle;
            } while (Thread32Next(snapshot, &entry));
        }
        CloseHandle(snapshot);
        bool conflict = false;
        for (int i = 0; i < threadCount && !conflict; ++i) {
            CONTEXT context = {};
            context.ContextFlags = CONTEXT_CONTROL;
            if (!GetThreadContext(threads[i], &context)) continue;
            for (int p = 0; p < count; ++p) {
                if (context.Rip >= patches[p].entry && context.Rip < patches[p].entry + 5) {
                    conflict = true;
                    break;
                }
            }
        }
        if (!conflict) {
            for (int p = 0; p < count; ++p) {
                memcpy(reinterpret_cast<void*>(patches[p].entry), patches[p].jump, 5);
                FlushInstructionCache(GetCurrentProcess(), reinterpret_cast<void*>(patches[p].entry), 5);
            }
            written = true;
        }
        for (int i = threadCount - 1; i >= 0; --i) {
            ResumeThread(threads[i]);
            CloseHandle(threads[i]);
        }
        if (!written) Sleep(1);
    }
    DWORD old = 0;
    for (int i = 0; i < count; ++i) {
        const uintptr_t page = patches[i].entry & ~uintptr_t(0xfff);
        bool seen = false;
        for (int j = 0; j < i; ++j) {
            if ((patches[j].entry & ~uintptr_t(0xfff)) == page) { seen = true; break; }
        }
        if (!seen) VirtualProtect(reinterpret_cast<void*>(page), 0x1000, patches[i].originalProtect, &old);
    }
    return written;
}

static int installSpatialGuardCore() {
    if (spatialGuardInstalled) return 1;
    if (!verifiedBuild || !verifiedBuild->spatialAudioGroupRva || !verifiedBuild->spatialAudioMatchRva ||
        !verifiedBuild->spatialAudioResolveRva) {
        writeSpatialGuardResult("REJECTED no-profile-rvas\n");
        return 0;
    }
    const auto module = reinterpret_cast<uintptr_t>(GetModuleHandleW(nullptr));
    const uintptr_t groupEntry = module + verifiedBuild->spatialAudioGroupRva;
    const uintptr_t matchEntry = module + verifiedBuild->spatialAudioMatchRva;
    const uintptr_t resolveEntry = module + verifiedBuild->spatialAudioResolveRva;
    if (!spatialBytesMatch(groupEntry, kSpatialGroupBytes, sizeof(kSpatialGroupBytes)) ||
        !spatialBytesMatch(matchEntry, kSpatialMatchHead, sizeof(kSpatialMatchHead)) ||
        !spatialBytesMatch(matchEntry + 32, kSpatialMatchTail, sizeof(kSpatialMatchTail)) ||
        !spatialBytesMatch(resolveEntry, kSpatialResolveHead, sizeof(kSpatialResolveHead)) ||
        !spatialBytesMatch(resolveEntry + 21, kSpatialResolveTail, sizeof(kSpatialResolveTail))) {
        writeSpatialGuardResult("REJECTED target-bytes\n");
        return 0;
    }
    HMODULE pinned = nullptr;
    GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_PIN,
                       reinterpret_cast<LPCWSTR>(&spatialGroupEligible), &pinned);
    void* groupStub = makeSpatialStub(groupEntry, reinterpret_cast<void*>(&spatialGroupEligible));
    void* matchStub = makeSpatialStub(matchEntry, reinterpret_cast<void*>(&spatialGroupMatches));
    if (!groupStub || !matchStub) {
        if (groupStub) VirtualFree(groupStub, 0, MEM_RELEASE);
        if (matchStub) VirtualFree(matchStub, 0, MEM_RELEASE);
        writeSpatialGuardResult("REJECTED no-near-stub\n");
        return 0;
    }
    SpatialPatch patches[2] = {};
    patches[0].entry = groupEntry;
    patches[1].entry = matchEntry;
    const intptr_t groupDisplacement = reinterpret_cast<intptr_t>(groupStub) - static_cast<intptr_t>(groupEntry + 5);
    const intptr_t matchDisplacement = reinterpret_cast<intptr_t>(matchStub) - static_cast<intptr_t>(matchEntry + 5);
    if (groupDisplacement < INT32_MIN || groupDisplacement > INT32_MAX ||
        matchDisplacement < INT32_MIN || matchDisplacement > INT32_MAX) {
        VirtualFree(groupStub, 0, MEM_RELEASE);
        VirtualFree(matchStub, 0, MEM_RELEASE);
        writeSpatialGuardResult("REJECTED rel32-range\n");
        return 0;
    }
    patches[0].jump[0] = 0xe9;
    const int32_t groupRel = static_cast<int32_t>(groupDisplacement);
    memcpy(patches[0].jump + 1, &groupRel, sizeof(groupRel));
    patches[1].jump[0] = 0xe9;
    const int32_t matchRel = static_cast<int32_t>(matchDisplacement);
    memcpy(patches[1].jump + 1, &matchRel, sizeof(matchRel));
    spatialResolveFn = reinterpret_cast<SpatialResolveFn>(resolveEntry);
    if (!applySpatialPatches(patches, 2)) {
        spatialResolveFn = nullptr;
        VirtualFree(groupStub, 0, MEM_RELEASE);
        VirtualFree(matchStub, 0, MEM_RELEASE);
        writeSpatialGuardResult("REJECTED patch-busy\n");
        return 0;
    }
    spatialGuardInstalled = true;
    char result[320];
    sprintf_s(result, "INSTALLED pid=%lu group=0x%llx->%p match=0x%llx->%p resolve=0x%llx\n",
              GetCurrentProcessId(), static_cast<unsigned long long>(groupEntry), groupStub,
              static_cast<unsigned long long>(matchEntry), matchStub,
              static_cast<unsigned long long>(resolveEntry));
    writeSpatialGuardResult(result);
    return 1;
}

extern "C" __declspec(dllexport) int native_solo_spatial_guard_install_direct(lua_State* L) {
    wchar_t path[32768] = {};
    GetModuleFileNameW(nullptr, path, 32768);
    int result = 0;
    if (fixed_build(path)) result = installSpatialGuardCore();
    else writeSpatialGuardResult("REJECTED fixed-build\n");
    lua_pushinteger(L, result);
    return 1;
}
