// Path-scoped WFP isolation. No game execution and no proxy configuration access.
// Persistent production filters survive helper exit. --self-test uses a separate
// dynamic WFP session and connects only to listeners created by this process.
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <fwpmu.h>
#include <rpc.h>
#include <algorithm>
#include <filesystem>
#include <iostream>
#include <stdexcept>
#include <string>
#include <vector>
#include <sddl.h>
#include <set>
#include <sstream>
#include <iomanip>
#pragma comment(lib, "Fwpuclnt.lib")
#pragma comment(lib, "Ws2_32.lib")
#pragma comment(lib, "Rpcrt4.lib")
#pragma comment(lib, "Advapi32.lib")
namespace fs = std::filesystem;
static const GUID kProvider = {0x54ab1fa8,0xe4a0,0x40ef,{0x82,0x22,0xee,0x7c,0xf8,0x42,0x55,0x81}};
static const GUID kSublayer = {0xceec36b1,0x17ee,0x47a8,{0xb0,0x40,0xae,0xc0,0x38,0x25,0x1a,0x3b}};
static fs::path gGameRoot;
static const std::vector<UINT16>& allowedPorts(){static const std::vector<UINT16> ports=[]{std::vector<UINT16> p;for(UINT16 v=29122;v<=29131;++v)p.push_back(v);for(UINT16 v=30000;v<=30009;++v)p.push_back(v);p.push_back(30001);std::sort(p.begin(),p.end());p.erase(std::unique(p.begin(),p.end()),p.end());return p;}();return ports;}
static fs::path noacRoot() {
    if (gGameRoot.empty()) throw std::runtime_error("--game-root is required; no game root was provided");
    return gGameRoot;
}
static void setGameRoot(const std::wstring& value) {
    if (value.empty()) throw std::runtime_error("--game-root requires a path");
    gGameRoot = fs::absolute(fs::path(value));
    if (!fs::is_directory(gGameRoot)) throw std::runtime_error("game root directory does not exist");
}
static void check(DWORD code, const char* name) {
    if (code != ERROR_SUCCESS) throw std::runtime_error(std::string(name)+" failed: "+std::to_string(code));
}
static void requireAdmin() {
    HANDLE token=nullptr;
    if(!OpenProcessToken(GetCurrentProcess(),TOKEN_QUERY,&token)) throw std::runtime_error("OpenProcessToken failed: "+std::to_string(GetLastError()));
    TOKEN_ELEVATION elevation{}; DWORD size=0;
    BOOL ok=GetTokenInformation(token,TokenElevation,&elevation,sizeof(elevation),&size); CloseHandle(token);
    if(!ok) throw std::runtime_error("GetTokenInformation failed: "+std::to_string(GetLastError()));
    if(!elevation.TokenIsElevated) throw std::runtime_error("administrator elevation required for WFP engine access (ERROR_ACCESS_DENIED=5); rerun this helper from an elevated shell");
}
struct Engine {
    HANDLE handle = nullptr;
    bool transaction = false;
    std::multiset<std::string>* captured = nullptr;
    explicit Engine(bool dynamic,std::multiset<std::string>* capture=nullptr):captured(capture) {
        if(captured)return;
        FWPM_SESSION0 s{};
        if (dynamic) s.flags = FWPM_SESSION_FLAG_DYNAMIC;
        check(FwpmEngineOpen0(nullptr,RPC_C_AUTHN_WINNT,nullptr,&s,&handle),"FwpmEngineOpen");
    }
    ~Engine() { if (transaction) FwpmTransactionAbort0(handle); if (handle) FwpmEngineClose0(handle); }
    void begin() { check(FwpmTransactionBegin0(handle,0),"transaction begin"); transaction=true; }
    void commit() { check(FwpmTransactionCommit0(handle),"transaction commit"); transaction=false; }
};
struct AppId {
    FWP_BYTE_BLOB* value = nullptr;
    explicit AppId(const std::wstring& path) { check(FwpmGetAppIdFromFileName0(path.c_str(),&value),"application identity"); }
    ~AppId() { if(value) FwpmFreeMemory0(reinterpret_cast<void**>(&value)); }
};
static FWPM_FILTER_CONDITION0 appCondition(FWP_BYTE_BLOB* app) {
    FWPM_FILTER_CONDITION0 c{}; c.fieldKey=FWPM_CONDITION_ALE_APP_ID;
    c.matchType=FWP_MATCH_EQUAL; c.conditionValue.type=FWP_BYTE_BLOB_TYPE; c.conditionValue.byteBlob=app; return c;
}
static std::string bytesKey(const void* data,size_t length) {
    if(length&&!data)throw std::runtime_error("null bytes in filter identity");
    const auto* bytes=static_cast<const unsigned char*>(data);std::ostringstream out;
    for(size_t i=0;i<length;++i)out<<std::hex<<std::setw(2)<<std::setfill('0')<<unsigned(bytes[i]);
    return out.str();
}
static std::string valueKey(const FWP_VALUE0& value) {
    switch(value.type){
    case FWP_UINT8:return "u8:"+std::to_string(value.uint8);
    case FWP_UINT16:return "u16:"+std::to_string(value.uint16);
    case FWP_UINT32:return "u32:"+std::to_string(value.uint32);
    default:throw std::runtime_error("unsupported filter scalar type");
    }
}
static std::string conditionKey(const FWPM_FILTER_CONDITION0& condition) {
    const auto& v=condition.conditionValue;std::string body;
    if(v.type==FWP_BYTE_BLOB_TYPE){
        if(!v.byteBlob)throw std::runtime_error("null application blob");
        body="blob:"+bytesKey(v.byteBlob->data,v.byteBlob->size);
    }else if(v.type==FWP_RANGE_TYPE){
        if(!v.rangeValue)throw std::runtime_error("null range");
        body="range:"+valueKey(v.rangeValue->valueLow)+":"+valueKey(v.rangeValue->valueHigh);
    }else{
        FWP_VALUE0 scalar{};scalar.type=v.type;
        if(v.type==FWP_UINT8)scalar.uint8=v.uint8;
        else if(v.type==FWP_UINT16)scalar.uint16=v.uint16;
        else if(v.type==FWP_UINT32)scalar.uint32=v.uint32;
        body=valueKey(scalar);
    }
    return bytesKey(&condition.fieldKey,sizeof(GUID))+":"+std::to_string(condition.matchType)+":"+body;
}
static std::vector<UINT64> policyIds(Engine& engine);
static std::string filterKey(const FWPM_FILTER0& filter) {
    if(!filter.providerKey)throw std::runtime_error("missing dedicated provider");
    if(filter.numFilterConditions&&!filter.filterCondition)throw std::runtime_error("null filter conditions");
    std::vector<std::string> conditions;
    for(UINT32 i=0;i<filter.numFilterConditions;++i)conditions.push_back(conditionKey(filter.filterCondition[i]));
    std::sort(conditions.begin(),conditions.end());
    std::ostringstream out;
    out<<bytesKey(filter.providerKey,sizeof(GUID))<<'|'<<bytesKey(&filter.subLayerKey,sizeof(GUID))<<'|'
       <<bytesKey(&filter.layerKey,sizeof(GUID))<<'|'
       // Windows may add FWPM_FILTER_FLAG_INDEXED when persisting a filter.
       // It is an engine-derived optimization bit, not part of our policy
       // contract, so normalize it before comparing installed filters.
       <<(filter.flags & ~FWPM_FILTER_FLAG_INDEXED)<<'|'<<filter.action.type<<'|'<<valueKey(filter.weight);
    for(const auto& condition:conditions)out<<'|'<<condition;
    return out.str();
}
static std::string filterAppKey(const FWPM_FILTER0& filter) {
    for(UINT32 i=0;i<filter.numFilterConditions;++i) {
        const auto& condition=filter.filterCondition[i];
        if(!IsEqualGUID(condition.fieldKey,FWPM_CONDITION_ALE_APP_ID)) continue;
        if(condition.conditionValue.type!=FWP_BYTE_BLOB_TYPE || !condition.conditionValue.byteBlob)
            throw std::runtime_error("application condition is not a byte blob");
        return "blob:"+bytesKey(condition.conditionValue.byteBlob->data,condition.conditionValue.byteBlob->size);
    }
    throw std::runtime_error("filter has no application condition");
}
struct ExistingFilter {
    UINT64 id;
    std::string app;
    std::string key;
};
static std::vector<ExistingFilter> existingOwnFilters(Engine& engine) {
    std::vector<ExistingFilter> result;
    for(auto id:policyIds(engine)) {
        FWPM_FILTER0* filter=nullptr;
        check(FwpmFilterGetById0(engine.handle,id,&filter),"read filter");
        try {
            result.push_back({id,filterAppKey(*filter),filterKey(*filter)});
        } catch(...) {
            FwpmFreeMemory0(reinterpret_cast<void**>(&filter));
            throw;
        }
        FwpmFreeMemory0(reinterpret_cast<void**>(&filter));
    }
    return result;
}
static void addFilter(Engine& engine,const GUID& sublayer,bool persistent,
    const std::wstring& path,const GUID& layer,std::vector<FWPM_FILTER_CONDITION0> conditions,const wchar_t* label,
    const std::multiset<std::string>* existing=nullptr) {
    FWPM_FILTER0 f{};
    f.displayData.name=const_cast<wchar_t*>(label); f.displayData.description=const_cast<wchar_t*>(path.c_str());
    if(persistent) { f.flags=FWPM_FILTER_FLAG_PERSISTENT; f.providerKey=const_cast<GUID*>(&kProvider); }
    f.layerKey=layer; f.subLayerKey=sublayer; f.action.type=FWP_ACTION_BLOCK;
    f.weight.type=FWP_UINT8; f.weight.uint8=15;
    f.numFilterConditions=static_cast<UINT32>(conditions.size()); f.filterCondition=conditions.data();
    if(engine.captured){engine.captured->insert(filterKey(f));return;}
    if(existing && existing->find(filterKey(f))!=existing->end()) return;
    UINT64 id=0; check(FwpmFilterAdd0(engine.handle,&f,nullptr,&id),"FwpmFilterAdd");
    std::wcout << L"FILTER id=" << id << L" rule=" << label << L" path=" << path << L"\n";
}
// All filters BLOCK disjoint denied regions; no permit rule can accidentally
// override the user's firewall. Port whitelist is IPv4 TCP 127.0.0.1 only.
static void addPolicy(Engine& engine,const GUID& sublayer,bool persistent,
    const std::wstring& path,std::vector<UINT16> ports,const std::multiset<std::string>* existing=nullptr) {
    AppId app(path); auto ac=appCondition(app.value);
    auto add=[&](const GUID& layer,std::vector<FWPM_FILTER_CONDITION0> cs,const wchar_t* label) {
        cs.insert(cs.begin(),ac); addFilter(engine,sublayer,persistent,path,layer,cs,label,existing);
    };
    add(FWPM_LAYER_ALE_AUTH_CONNECT_V6,{},L"NoAC deny IPv6");
    FWP_RANGE0 range{}; range.valueLow.type=range.valueHigh.type=FWP_UINT32;
    FWPM_FILTER_CONDITION0 remote{}; remote.fieldKey=FWPM_CONDITION_IP_REMOTE_ADDRESS;
    remote.matchType=FWP_MATCH_RANGE; remote.conditionValue.type=FWP_RANGE_TYPE; remote.conditionValue.rangeValue=&range;
    range.valueLow.uint32=0; range.valueHigh.uint32=0x7f000000;
    add(FWPM_LAYER_ALE_AUTH_CONNECT_V4,{remote},L"NoAC deny IPv4 below loopback");
    range.valueLow.uint32=0x7f000002; range.valueHigh.uint32=0xffffffff;
    add(FWPM_LAYER_ALE_AUTH_CONNECT_V4,{remote},L"NoAC deny IPv4 above loopback");
    remote.matchType=FWP_MATCH_EQUAL; remote.conditionValue.type=FWP_UINT32; remote.conditionValue.uint32=0x7f000001;
    FWPM_FILTER_CONDITION0 protocol{}; protocol.fieldKey=FWPM_CONDITION_IP_PROTOCOL;
    protocol.matchType=FWP_MATCH_NOT_EQUAL; protocol.conditionValue.type=FWP_UINT8; protocol.conditionValue.uint8=IPPROTO_TCP;
    add(FWPM_LAYER_ALE_AUTH_CONNECT_V4,{remote,protocol},L"NoAC deny non-TCP loopback");
    protocol.matchType=FWP_MATCH_EQUAL;
    std::sort(ports.begin(),ports.end()); ports.erase(std::unique(ports.begin(),ports.end()),ports.end());
    range.valueLow.type=range.valueHigh.type=FWP_UINT16;
    FWPM_FILTER_CONDITION0 port{}; port.fieldKey=FWPM_CONDITION_IP_REMOTE_PORT;
    port.matchType=FWP_MATCH_RANGE; port.conditionValue.type=FWP_RANGE_TYPE; port.conditionValue.rangeValue=&range;
    unsigned start=0;
    for(unsigned allowed:ports) {
        if(start<allowed) { range.valueLow.uint16=static_cast<UINT16>(start); range.valueHigh.uint16=static_cast<UINT16>(allowed-1);
            add(FWPM_LAYER_ALE_AUTH_CONNECT_V4,{remote,protocol,port},L"NoAC deny TCP port range"); }
        start=allowed+1;
    }
    if(start<=65535) { range.valueLow.uint16=static_cast<UINT16>(start); range.valueHigh.uint16=65535;
        add(FWPM_LAYER_ALE_AUTH_CONNECT_V4,{remote,protocol,port},L"NoAC deny TCP port range"); }
}
static void addSublayer(Engine& engine,const GUID& key,bool persistent) {
    FWPM_SUBLAYER0 s{}; s.subLayerKey=key; s.weight=0xefff;
    s.displayData.name=const_cast<wchar_t*>(L"DarkerLab NoAC exact-path isolation");
    if(persistent) { s.flags=FWPM_SUBLAYER_FLAG_PERSISTENT; s.providerKey=const_cast<GUID*>(&kProvider); }
    check(FwpmSubLayerAdd0(engine.handle,&s,nullptr),"FwpmSubLayerAdd");
}
static std::vector<UINT64> policyIds(Engine& engine) {
    // An absent provider makes a provider-filtered enumeration fail with
    // FWP_E_NEVER_MATCH. Enumerate read-only and select our exact GUID instead.
    HANDLE enumerator=nullptr; check(FwpmFilterCreateEnumHandle0(engine.handle,nullptr,&enumerator),"filter enumeration");
    std::vector<UINT64> ids;
    try {
        for(;;) { FWPM_FILTER0** items=nullptr; UINT32 count=0;
            check(FwpmFilterEnum0(engine.handle,enumerator,256,&items,&count),"filter enumeration page");
            for(UINT32 i=0;i<count;++i) {
                if(!items[i]->providerKey || !IsEqualGUID(*items[i]->providerKey,kProvider)) continue;
                ids.push_back(items[i]->filterId);
                std::wcout << L"POLICY id=" << items[i]->filterId << L" flags=" << items[i]->flags
                    << L" path=" << (items[i]->displayData.description?items[i]->displayData.description:L"") << L"\n"; }
            if(items) FwpmFreeMemory0(reinterpret_cast<void**>(&items));
            if(count<256) break;
        }
    } catch(...) { FwpmFilterDestroyEnumHandle0(engine.handle,enumerator); throw; }
    FwpmFilterDestroyEnumHandle0(engine.handle,enumerator); return ids;
}
static void removePolicy() {
    requireAdmin();
    Engine engine(false); engine.begin();
    for(auto id:policyIds(engine)) check(FwpmFilterDeleteById0(engine.handle,id),"delete own filter");
    DWORD c=FwpmSubLayerDeleteByKey0(engine.handle,&kSublayer); if(c!=FWP_E_SUBLAYER_NOT_FOUND) check(c,"delete own sublayer");
    c=FwpmProviderDeleteByKey0(engine.handle,&kProvider); if(c!=FWP_E_PROVIDER_NOT_FOUND) check(c,"delete own provider");
    engine.commit(); std::cout << "REMOVED only DarkerLab dedicated provider\n";
}
static std::vector<std::wstring> executablePaths() {
    std::vector<std::wstring> paths;
    for(const auto& e:fs::recursive_directory_iterator(noacRoot())){
        if(!e.is_regular_file())continue;auto extension=e.path().extension().wstring();
        std::transform(extension.begin(),extension.end(),extension.begin(),towlower);
        if(extension==L".exe")paths.push_back(fs::absolute(e.path()).wstring());
    }
    if(paths.empty())throw std::runtime_error("fixed NoAC root contains no executables");
    std::sort(paths.begin(),paths.end());return paths;
}
static std::set<std::string> appKeysForPaths(const std::vector<std::wstring>& paths) {
    std::set<std::string> keys;
    for(const auto& path:paths) {
        AppId app(path);
        FWPM_FILTER_CONDITION0 condition=appCondition(app.value);
        keys.insert("blob:"+bytesKey(condition.conditionValue.byteBlob->data,condition.conditionValue.byteBlob->size));
    }
    return keys;
}
static std::multiset<std::string> expectedFilters(const std::vector<std::wstring>& paths) {
    std::multiset<std::string> expected;
    Engine capture(false,&expected);
    for(const auto& path:paths)addPolicy(capture,kSublayer,true,path,allowedPorts());
    return expected;
}
static bool providerExists(Engine& engine) {
    FWPM_PROVIDER0* provider=nullptr;
    DWORD result=FwpmProviderGetByKey0(engine.handle,&kProvider,&provider);
    if(result==FWP_E_PROVIDER_NOT_FOUND) return false;
    check(result,"FwpmProviderGetByKey");
    FwpmFreeMemory0(reinterpret_cast<void**>(&provider));
    return true;
}
static bool sublayerExists(Engine& engine) {
    FWPM_SUBLAYER0* sublayer=nullptr;
    DWORD result=FwpmSubLayerGetByKey0(engine.handle,&kSublayer,&sublayer);
    if(result==FWP_E_SUBLAYER_NOT_FOUND) return false;
    check(result,"FwpmSubLayerGetByKey");
    FwpmFreeMemory0(reinterpret_cast<void**>(&sublayer));
    return true;
}
static void verifyPolicy() {
    requireAdmin();
    const auto paths=executablePaths();
    const auto expected=expectedFilters(paths);
    const auto apps=appKeysForPaths(paths);
    Engine engine(false);
    const auto existing=existingOwnFilters(engine);
    std::set<std::string> observed;
    for(const auto& filter:existing) if(apps.count(filter.app)) observed.insert(filter.key);
    const std::set<std::string> expectedSet(expected.begin(),expected.end());
    if(observed!=expectedSet)throw std::runtime_error("dedicated WFP filter conditions differ for current game root: expected="+std::to_string(expectedSet.size())+" observed="+std::to_string(observed.size()));
    std::cout<<"VERIFIED executables="<<paths.size()<<" filters="<<observed.size()
             <<" app-id/action/layer/sublayer/flags/weight/matches/address/protocol/ports=exact runtime=NOT_TESTED\n";
}
static void install() {
    requireAdmin();
    // Never mutate while the fixed working copy is running. Parent launcher must
    // independently check all its copy processes before installing/starting.
    const auto paths=executablePaths();
    const auto expected=expectedFilters(paths);
    const auto apps=appKeysForPaths(paths);
    Engine engine(false);
    const auto existing=existingOwnFilters(engine);
    std::multiset<std::string> observed;
    for(const auto& filter:existing) if(apps.count(filter.app)) observed.insert(filter.key);
    const std::set<std::string> uniqueObserved(observed.begin(),observed.end());
    std::multiset<std::string> missing=expected;
    std::vector<UINT64> stale;
    for(const auto& key:uniqueObserved) {
        auto it=missing.find(key);
        if(it==missing.end()) {
            for(const auto& filter:existing) if(filter.key==key&&apps.count(filter.app)) stale.push_back(filter.id);
        } else missing.erase(it);
    }
    const bool hasProvider=providerExists(engine);
    const bool hasSublayer=sublayerExists(engine);
    if(missing.empty() && stale.empty() && hasProvider && hasSublayer) {
        std::wcout << L"UNCHANGED current game root already has exact WFP coverage; preserved existing filters\n";
        verifyPolicy();
        return;
    }
    engine.begin();
    for(auto id:stale) { check(FwpmFilterDeleteById0(engine.handle,id),"delete stale current-root filter"); std::wcout << L"REMOVED stale filter id=" << id << L"\n"; }
    if(!hasProvider) {
        FWPM_PROVIDER0 provider{}; provider.providerKey=kProvider; provider.flags=FWPM_PROVIDER_FLAG_PERSISTENT;
        provider.displayData.name=const_cast<wchar_t*>(L"DarkerLab NoAC network isolation");
        check(FwpmProviderAdd0(engine.handle,&provider,nullptr),"FwpmProviderAdd");
    }
    if(!hasSublayer) addSublayer(engine,kSublayer,true);
    for(const auto& path:paths) addPolicy(engine,kSublayer,true,path,allowedPorts(),&observed);
    engine.commit();
    std::wcout << L"INSTALLED incremental executables=" << paths.size() << L" added_filters=" << missing.size()
        << L" removed_stale_filters=" << stale.size()
        << L" preserved_existing_filters=" << observed.size()
        << L" allowed=TCP:127.0.0.1:{29122-29131,30000-30009} all-IPv6-and-UDP=blocked\n";
    verifyPolicy();
}
struct Listener {
    SOCKET socket=INVALID_SOCKET; int family=AF_INET; UINT16 port=0;
    explicit Listener(int af):family(af) {
        socket=::socket(af,SOCK_STREAM,IPPROTO_TCP); if(socket==INVALID_SOCKET) throw std::runtime_error("listener socket failed");
        sockaddr_storage address{}; int size=0;
        if(af==AF_INET) { auto* a=reinterpret_cast<sockaddr_in*>(&address); a->sin_family=AF_INET;
            a->sin_addr.s_addr=htonl(INADDR_LOOPBACK); size=sizeof(*a); }
        else { auto* a=reinterpret_cast<sockaddr_in6*>(&address); a->sin6_family=AF_INET6;
            a->sin6_addr=in6addr_loopback; size=sizeof(*a); }
        if(bind(socket,reinterpret_cast<sockaddr*>(&address),size)||listen(socket,8)||
            getsockname(socket,reinterpret_cast<sockaddr*>(&address),&size)) {
            auto error=WSAGetLastError(); closesocket(socket); socket=INVALID_SOCKET;
            throw std::runtime_error("listener setup failed: "+std::to_string(error)); }
        port=ntohs(af==AF_INET?reinterpret_cast<sockaddr_in*>(&address)->sin_port:reinterpret_cast<sockaddr_in6*>(&address)->sin6_port);
    }
    ~Listener() { if(socket!=INVALID_SOCKET) closesocket(socket); }
    Listener(const Listener&)=delete;
};
static int connectLocal(const Listener& listener) {
    SOCKET s=socket(listener.family,SOCK_STREAM,IPPROTO_TCP);
    if(s==INVALID_SOCKET) throw std::runtime_error("client socket failed");
    sockaddr_storage address{}; int size=0;
    if(listener.family==AF_INET) { auto* a=reinterpret_cast<sockaddr_in*>(&address); a->sin_family=AF_INET;
        a->sin_addr.s_addr=htonl(INADDR_LOOPBACK); a->sin_port=htons(listener.port); size=sizeof(*a); }
    else { auto* a=reinterpret_cast<sockaddr_in6*>(&address); a->sin6_family=AF_INET6;
        a->sin6_addr=in6addr_loopback; a->sin6_port=htons(listener.port); size=sizeof(*a); }
    auto result=connect(s,reinterpret_cast<sockaddr*>(&address),size); int error=result?WSAGetLastError():0;
    closesocket(s); return error;
}
static void expect(const char* label,int actual,int wanted) {
    std::cout << "CHECK " << label << " actual=" << actual << " expected=" << wanted << "\n";
    if(actual!=wanted) throw std::runtime_error(std::string(label)+" mismatch");
}
static void selfTest() {
    requireAdmin();
    WSADATA data{}; check(WSAStartup(MAKEWORD(2,2),&data),"WSAStartup");
    Listener allowed(AF_INET),denied(AF_INET),v6(AF_INET6);
    expect("baseline allowed",connectLocal(allowed),0); expect("baseline denied",connectLocal(denied),0);
    expect("baseline IPv6",connectLocal(v6),0);
    wchar_t path[32768]{}; DWORD len=GetModuleFileNameW(nullptr,path,32768);
    if(!len || len>=32768) throw std::runtime_error("helper path unavailable");
    {
        Engine engine(true); engine.begin(); GUID sublayer{}; check(UuidCreate(&sublayer),"temporary GUID");
        addSublayer(engine,sublayer,false); addPolicy(engine,sublayer,false,path,{allowed.port}); engine.commit();
        expect("filtered allowed",connectLocal(allowed),0);
        expect("filtered denied",connectLocal(denied),WSAEACCES);
        expect("filtered IPv6",connectLocal(v6),WSAEACCES);
    }
    expect("restored denied",connectLocal(denied),0); expect("restored IPv6",connectLocal(v6),0);
    std::cout << "PASS local TCP allow/deny, IPv6 block, dynamic cleanup; external traffic NOT tested\n";
    WSACleanup();
}
int wmain(int argc,wchar_t** argv) {
    try {
        if(argc<2) throw std::runtime_error("usage: network_policy --self-test | --install | --status | --verify | --remove [--game-root <path>]");
        std::wstring mode=argv[1];
        for(int i=2;i<argc;++i) {
            if(std::wstring(argv[i])==L"--game-root") {
                if(i+1>=argc) throw std::runtime_error("--game-root requires a path");
                setGameRoot(argv[++i]);
            } else {
                throw std::runtime_error("unknown argument; usage includes --game-root <path>");
            }
        }
        if(mode==L"--self-test") selfTest();
        else if(mode==L"--install") install();
        else if(mode==L"--remove") removePolicy();
        else if(mode==L"--verify") verifyPolicy();
        else if(mode==L"--status") { requireAdmin(); Engine engine(false); auto ids=policyIds(engine);
            std::cout << "COUNT=" << ids.size() << "\n"; return ids.empty()?3:0; }
        else throw std::runtime_error("unknown mode");
        return 0;
    } catch(const std::exception& e) { std::cerr << "ERROR " << e.what() << "\n"; return 1; }
}
