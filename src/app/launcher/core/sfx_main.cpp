#include <windows.h>
#include <shellapi.h>
#include <shlobj.h>
#include <bcrypt.h>
#include <algorithm>
#include <array>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <cctype>
#include <filesystem>
#include <fstream>
#include <set>
#include <stdexcept>
#include <string>
#include <vector>
#include "miniz.h"
#include "distribution_name.h"

namespace fs = std::filesystem;
namespace {
constexpr char Magic[] = "DARKERLABSFX0001";
constexpr size_t MagicSize = sizeof(Magic) - 1;
constexpr size_t FooterSize = MagicSize + 8 + 8 + 32 + 32;
struct Handle {
    HANDLE value = INVALID_HANDLE_VALUE;
    explicit Handle(HANDLE h = INVALID_HANDLE_VALUE) : value(h) {}
    ~Handle() { if (value && value != INVALID_HANDLE_VALUE) CloseHandle(value); }
    Handle(const Handle&) = delete;
    Handle& operator=(const Handle&) = delete;
};
void require(bool condition, const char* message) { if (!condition) throw std::runtime_error(message); }
void pruneAppCaches(const fs::path& base,const fs::path& keep) {
    try {
        std::vector<fs::directory_entry> caches;
        for (const auto& entry : fs::directory_iterator(base)) {
            const auto name = entry.path().filename().wstring();
            if (name.rfind(L"app-", 0) == 0 && entry.is_directory()) caches.push_back(entry);
        }
        const auto now = fs::file_time_type::clock::now();
        for (const auto& entry : caches) {
            if (entry.path() == keep) continue;
            std::error_code error; fs::remove_all(entry.path(), error);
        }
        for (const auto& entry : fs::directory_iterator(base)) {
            const auto name = entry.path().filename().wstring();
            if (name.rfind(L".stage-", 0) != 0 && name.rfind(L".invalid-", 0) != 0) continue;
            if (now - entry.last_write_time() < std::chrono::hours(1)) continue;
            std::error_code error; fs::remove_all(entry.path(), error);
        }
    } catch (...) {}
}
std::wstring friendlyStartupError(const std::string& raw) {
    const auto has=[&](const char* text){return raw.find(text)!=std::string::npos;};
    if(has("Update")) return L"启动器更新没有完成，原版本仍然保留。请重新打开启动器；如果仍然失败，请重新下载完整发布包。";
    if(has("Package cache busy")||has("package lock")) return L"启动器正在被另一个窗口使用，请关闭其他启动器窗口后重试。";
    if(has("LocalAppData")||has("System directory")) return L"启动器无法使用用户数据文件夹。请检查磁盘空间和文件夹权限，然后重试。";
    if(has("Cannot create private package stage")||has("Cannot create package archive")||has("Package extraction failed")||has("Extracted package verification failed")||has("Cannot preserve old package cache")||has("Package commit failed")||has("Cannot commit package cache")||has("Cannot set package root")) return L"启动器无法解压运行文件。请检查磁盘空间和杀毒软件，然后重新打开；如果仍然失败，请重新下载完整发布包。";
    if(has("helper timed out")) return L"启动器解压超时。请检查磁盘空间和杀毒软件，然后重试。";
    if(has("SHA256")||has("ZIP")||has("SFX")||has("launcher image")||has("launcher PE64")||has("signing directory")||has("Truncated")||has("Footer")||has("Incomplete launcher package")) return L"启动器文件损坏或不完整，请重新下载完整发布包。";
    if(has("Cannot resolve launcher path")||has("Cannot open launcher")||has("Cannot start child process")||has("Cannot read child exit code")) return L"启动器无法启动运行组件，请重新下载完整发布包。";
    return L"启动器启动失败。请重新下载完整发布包；如果仍然失败，请检查杀毒软件是否拦截。";
}
std::wstring full(const fs::path& path) { return fs::absolute(path).lexically_normal().wstring(); }
void noReparse(const fs::path& path) {
    fs::path part;
    for (const auto& component : fs::absolute(path)) {
        part /= component;
        DWORD attributes = GetFileAttributesW(part.c_str());
        require(attributes == INVALID_FILE_ATTRIBUTES || !(attributes & FILE_ATTRIBUTE_REPARSE_POINT), "Reparse point in package path");
    }
}
std::wstring quote(const std::wstring& text) {
    std::wstring result = L"\"";
    size_t slashes = 0;
    for (wchar_t c : text) {
        if (c == L'\\') { ++slashes; continue; }
        if (c == L'\"') result.append(slashes * 2 + 1, L'\\');
        else result.append(slashes, L'\\');
        slashes = 0;
        result += c;
    }
    result.append(slashes * 2, L'\\');
    return result + L"\"";
}
DWORD run(const fs::path& executable, const std::wstring& arguments, const fs::path& cwd, bool wait) {
    std::wstring command = quote(executable.wstring()) + L" " + arguments;
    STARTUPINFOW startup{}; startup.cb = sizeof(startup);
    PROCESS_INFORMATION pi{};
    require(CreateProcessW(executable.c_str(), command.data(), nullptr, nullptr, FALSE,
        wait ? CREATE_NO_WINDOW : 0, nullptr, cwd.empty() ? nullptr : cwd.c_str(), &startup, &pi) != FALSE,
        "Cannot start child process");
    Handle process(pi.hProcess), thread(pi.hThread);
    if (!wait) return 0;
    DWORD waited = WaitForSingleObject(process.value, 180000);
    if (waited != WAIT_OBJECT_0) {
        TerminateProcess(process.value, 1);
        WaitForSingleObject(process.value, 5000);
        throw std::runtime_error("Package helper timed out");
    }
    DWORD exitCode = 1;
    require(GetExitCodeProcess(process.value, &exitCode) != FALSE, "Cannot read child exit code");
    return exitCode;
}
std::wstring hex(const unsigned char* bytes, size_t size) {
    static constexpr wchar_t digits[] = L"0123456789abcdef";
    std::wstring result(size * 2, L'0');
    for (size_t i = 0; i < size; ++i) { result[i * 2] = digits[bytes[i] >> 4]; result[i * 2 + 1] = digits[bytes[i] & 15]; }
    return result;
}
void extractPackage(const fs::path& archive, const fs::path& destination) {
    mz_zip_archive zip{};
    require(mz_zip_reader_init_file(&zip, archive.string().c_str(), 0) != MZ_FALSE, "Package extraction failed");
    struct ZipCleanup { mz_zip_archive& z; ~ZipCleanup() { mz_zip_reader_end(&z); } } cleanup{zip};
    const mz_uint count = mz_zip_reader_get_num_files(&zip);
    require(count > 0, "Package extraction failed");
    const fs::path root = fs::absolute(destination).lexically_normal();
    const std::wstring prefix = root.native() + fs::path::preferred_separator;
    for (mz_uint index = 0; index < count; ++index) {
        mz_zip_archive_file_stat stat{};
        require(mz_zip_reader_file_stat(&zip, index, &stat) != MZ_FALSE, "Package extraction failed");
        std::string name(stat.m_filename);
        if (name.empty()) throw std::runtime_error("Package extraction failed");
        fs::path relative = fs::u8path(name);
        require(!relative.is_absolute(), "Package extraction failed");
        for (const auto& part : relative) require(part != L".." && part != L".", "Package extraction failed");
        const fs::path target = (root / relative).lexically_normal();
        require(target.native().rfind(prefix, 0) == 0, "Package extraction failed");
        if (stat.m_is_directory) { fs::create_directories(target); continue; }
        fs::create_directories(target.parent_path());
        require(mz_zip_reader_extract_to_file(&zip, index, target.string().c_str(), 0) != MZ_FALSE, "Package extraction failed");
    }
}
std::array<unsigned char, 32> sha256(std::ifstream& stream, uint64_t offset, uint64_t length, std::ofstream* copy = nullptr) {
    BCRYPT_ALG_HANDLE algorithm = nullptr;
    BCRYPT_HASH_HANDLE hash = nullptr;
    require(BCryptOpenAlgorithmProvider(&algorithm, BCRYPT_SHA256_ALGORITHM, nullptr, 0) >= 0, "Cannot open SHA256");
    struct Cleanup { BCRYPT_ALG_HANDLE& a; BCRYPT_HASH_HANDLE& h; ~Cleanup() { if (h) BCryptDestroyHash(h); if (a) BCryptCloseAlgorithmProvider(a, 0); } } cleanup{algorithm, hash};
    require(BCryptCreateHash(algorithm, &hash, nullptr, 0, nullptr, 0, 0) >= 0, "Cannot create SHA256");
    stream.clear(); stream.seekg(static_cast<std::streamoff>(offset));
    std::array<char, 65536> buffer;
    while (length) {
        size_t count = static_cast<size_t>(std::min<uint64_t>(length, buffer.size()));
        require(bool(stream.read(buffer.data(), count)), "Truncated package");
        require(BCryptHashData(hash, reinterpret_cast<PUCHAR>(buffer.data()), static_cast<ULONG>(count), 0) >= 0, "Cannot hash package");
        if (copy) { copy->write(buffer.data(), count); require(bool(*copy), "Cannot write package cache"); }
        length -= count;
    }
    std::array<unsigned char, 32> digest{};
    require(BCryptFinishHash(hash, digest.data(), static_cast<ULONG>(digest.size()), 0) >= 0, "Cannot finish SHA256");
    return digest;
}
uint16_t u16(const unsigned char* p) { uint16_t n; std::memcpy(&n,p,2); return n; }
uint32_t u32(const unsigned char* p) { uint32_t n; std::memcpy(&n,p,4); return n; }
uint64_t u64(const unsigned char* p) { uint64_t n; std::memcpy(&n,p,8); return n; }
std::vector<unsigned char> readAt(std::ifstream& stream, uint64_t offset, size_t length) {
    std::vector<unsigned char> bytes(length);
    stream.clear(); stream.seekg(static_cast<std::streamoff>(offset));
    require(bool(stream.read(reinterpret_cast<char*>(bytes.data()), length)), "Truncated package metadata");
    return bytes;
}
void safeZipName(const std::string& name) {
    require(!name.empty() && name.size() < 1024 && name.front() != '/' && name.front() != '\\', "Unsafe ZIP name");
    require(name.find('\\') == std::string::npos && name.find(':') == std::string::npos && name.find('\0') == std::string::npos, "Unsafe ZIP path");
    const bool directory = name.back() == '/';
    const size_t endName = directory ? name.size() - 1 : name.size();
    require(endName > 0 && name[endName - 1] != '/', "Unsafe ZIP path");
    size_t start = 0;
    while (start < endName) {
        const size_t found = name.find('/', start);
        const size_t end = found == std::string::npos || found >= endName ? endName : found;
        const std::string part = name.substr(start, end - start);
        require(!part.empty() && part != "." && part != ".." && part.back() != '.' && part.back() != ' ', "Unsafe ZIP component");
        std::string stem = part.substr(0, part.find('.'));
        std::transform(stem.begin(), stem.end(), stem.begin(), [](unsigned char c) { return static_cast<char>(std::toupper(c)); });
        require(stem != "CON" && stem != "PRN" && stem != "AUX" && stem != "NUL" && !(stem.size()==4 && (stem.substr(0,3)=="COM" || stem.substr(0,3)=="LPT") && stem[3]>='1' && stem[3]<='9'), "Reserved ZIP component");
        require(part.find_first_of("<>\"|?*") == std::string::npos && std::none_of(part.begin(),part.end(),[](unsigned char c){return c<32;}), "Invalid ZIP component");
        if (end == endName) break;
        start = end + 1;
    }
}
void validateZip(std::ifstream& stream, uint64_t offset, uint64_t length) {
    require(length >= 22 && length <= 0xffffffffULL, "ZIP size unsupported");
    const size_t tailSize = static_cast<size_t>(std::min<uint64_t>(length, 65557));
    auto tail = readAt(stream, offset + length - tailSize, tailSize);
    size_t end = tail.size() - 22;
    while (u32(tail.data()+end) != 0x06054b50 || end + 22 + u16(tail.data()+end+20) != tail.size()) {
        require(end != 0, "ZIP end record missing"); --end;
    }
    const auto* e = tail.data()+end;
    require(u16(e+4)==0 && u16(e+6)==0 && u16(e+8)==u16(e+10) && u16(e+10)!=0xffff, "Multi-volume/ZIP64 archive rejected");
    uint64_t cursor = u32(e+16), centralEnd = cursor + u32(e+12);
    require(centralEnd == length-tailSize+end, "ZIP central directory out of bounds");
    uint64_t expanded=0;
    std::set<std::string> names;
    for (unsigned i=0;i<u16(e+10);++i) {
        require(cursor+46<=centralEnd, "ZIP directory truncated");
        auto h=readAt(stream,offset+cursor,46);
        require(u32(h.data())==0x02014b50, "Invalid ZIP central entry");
        const auto flags=u16(h.data()+8), method=u16(h.data()+10);
        require(!(flags & 1) && (method==0 || method==8), "Encrypted or unsupported ZIP method");
        require((u32(h.data()+38)>>16 & 0170000)!=0120000, "ZIP symlink rejected");
        const size_t nameSize=u16(h.data()+28), extra=u16(h.data()+30), comment=u16(h.data()+32);
        require(cursor+46+nameSize+extra+comment<=centralEnd, "ZIP entry length out of bounds");
        auto n=readAt(stream,offset+cursor+46,nameSize);
        std::string name(n.begin(),n.end()); std::replace(name.begin(),name.end(),'\\','/'); safeZipName(name);
        if (!name.empty() && name.back()=='/') name.pop_back();
        std::transform(name.begin(),name.end(),name.begin(),[](unsigned char c){return static_cast<char>(std::tolower(c));});
        require(names.insert(name).second, "Duplicate ZIP path");
        const uint64_t local=u32(h.data()+42), compressed=u32(h.data()+20);
        require(local+30<=u32(e+16) && compressed!=0xffffffffULL && u32(h.data()+24)!=0xffffffffUL, "ZIP local data out of bounds");
        auto l=readAt(stream,offset+local,30);
        require(u32(l.data())==0x04034b50 && u16(l.data()+6)==flags && u16(l.data()+8)==method && u16(l.data()+26)==nameSize, "ZIP local/central mismatch");
        auto localName=readAt(stream,offset+local+30,nameSize);
        require(localName==n && local+30+nameSize+u16(l.data()+28)+compressed<=u32(e+16), "ZIP local path/data mismatch");
        expanded += u32(h.data()+24);
        require(expanded <= 8ULL*1024*1024*1024, "ZIP expansion limit exceeded");
        cursor+=46+nameSize+extra+comment;
    }
    require(cursor==centralEnd && names.count("darkerlablauncher.exe") && names.count("payload.zip") && names.count("package-index.json"), "Incomplete launcher package");
}
struct Package { uint64_t offset, length; std::array<unsigned char,32> hash,indexHash; };
Package packageInfo(std::ifstream& stream) {
    stream.seekg(0,std::ios::end); const auto size=static_cast<uint64_t>(stream.tellg());
    require(size>FooterSize+512, "SFX package missing");
    uint64_t end=size;
    auto dos=readAt(stream,0,64); require(u16(dos.data())==0x5a4d,"Invalid launcher image");
    auto pe=readAt(stream,u32(dos.data()+60),24+152);
    require(u32(pe.data())==0x4550 && u16(pe.data()+24)==0x20b, "Invalid launcher PE64");
    const uint32_t cert=u32(pe.data()+24+144), certSize=u32(pe.data()+24+148);
    if (cert && certSize) { require(uint64_t(cert)+certSize<=size,"Invalid signing directory"); end=cert; }
    for (unsigned padding=0;padding<8 && end>=FooterSize+padding;++padding) {
        auto f=readAt(stream,end-FooterSize-padding,FooterSize);
        if (std::memcmp(f.data(),Magic,MagicSize)) continue;
        Package p{}; p.offset=u64(f.data()+MagicSize); p.length=u64(f.data()+MagicSize+8);
        std::copy_n(f.data()+MagicSize+16,32,p.hash.begin()); std::copy_n(f.data()+MagicSize+48,32,p.indexHash.begin());
        require(p.offset>512 && p.length>22 && p.offset<end && p.length==end-FooterSize-padding-p.offset,"Invalid SFX extent");
        return p;
    }
    throw std::runtime_error("SFX footer missing");
}
fs::path workspace(const fs::path& self, const std::vector<std::wstring>& args) {
    for (size_t i=1;i+1<args.size();++i) if (args[i]==L"--workspace") return fs::absolute(args[i+1]);
    auto root=self.parent_path();
    const auto dirName=root.filename().wstring();
    if (_wcsicmp(dirName.c_str(),L"dist")==0 || _wcsicmp(dirName.c_str(),L"release")==0) root=root.parent_path();
    return root;
}
void applyUpdate(const fs::path& self,const std::vector<std::wstring>& args) {
    require(args.size()>=4 && args[1]==L"--apply-update", "Invalid update arguments");
    fs::path target=fs::absolute(args[2]).lexically_normal();
    require(DarkerLab::isDistributionName(target.filename().native()),"Update target is not a launcher EXE");
    require(_wcsicmp(full(self).c_str(),full(target).c_str())!=0,"Update source equals destination");
    noReparse(target);
    {
        std::ifstream original(target,std::ios::binary); require(bool(original),"Update destination does not exist");
        const auto previous=packageInfo(original);
        require(sha256(original,previous.offset,previous.length)==previous.hash,"Update target is not a valid launcher distribution");
    }
    size_t parsed=0; const auto pid=std::stoul(args[3],&parsed);
    require(parsed==args[3].size() && pid>0 && pid<=MAXDWORD && pid!=GetCurrentProcessId(),"Invalid update parent PID");
    Handle parent(OpenProcess(SYNCHRONIZE|PROCESS_QUERY_LIMITED_INFORMATION,FALSE,static_cast<DWORD>(pid)));
    if (parent.value) {
        std::array<wchar_t,32768> image{}; DWORD imageSize=static_cast<DWORD>(image.size());
        require(QueryFullProcessImageNameW(parent.value,0,image.data(),&imageSize)!=FALSE && _wcsicmp(fs::path(image.data()).filename().c_str(),L"DarkerLabLauncher.exe")==0,"Update parent is not the launcher");
        require(WaitForSingleObject(parent.value,60000)==WAIT_OBJECT_0,"Update parent did not exit");
    } else require(GetLastError()==ERROR_INVALID_PARAMETER,"Cannot open update parent");
    const fs::path temporary=target.wstring()+L".update-"+std::to_wstring(GetCurrentProcessId());
    const fs::path backup=target.wstring()+L".backup-"+std::to_wstring(GetTickCount64());
    noReparse(temporary); noReparse(backup);
    require(CopyFileW(self.c_str(),temporary.c_str(),TRUE)!=FALSE,"Cannot stage launcher update");
    bool replaced=false;
    for (unsigned retry=0;retry<40;++retry) {
        if (ReplaceFileW(target.c_str(),temporary.c_str(),backup.c_str(),REPLACEFILE_WRITE_THROUGH,nullptr,nullptr)) { replaced=true; break; }
        const auto error=GetLastError();
        if (error!=ERROR_SHARING_VIOLATION && error!=ERROR_ACCESS_DENIED && error!=ERROR_LOCK_VIOLATION) break;
        Sleep(250);
    }
    if (!replaced) { DeleteFileW(temporary.c_str()); throw std::runtime_error("Cannot replace launcher; original retained"); }
    try { run(target,L"--workspace "+quote(workspace(self,args).wstring()),target.parent_path(),false); }
    catch (...) {
        if (!ReplaceFileW(target.c_str(),backup.c_str(),nullptr,REPLACEFILE_WRITE_THROUGH,nullptr,nullptr))
            throw std::runtime_error("Restart and rollback failed; original launcher retained in .backup file");
        throw;
    }
}
}

int WINAPI wWinMain(HINSTANCE,HINSTANCE,PWSTR,int) {
    try {
        std::array<wchar_t,32768> module{};
        DWORD count=GetModuleFileNameW(nullptr,module.data(),static_cast<DWORD>(module.size()));
        require(count && count<module.size(),"Cannot resolve launcher path");
        fs::path self(module.data());
        int argc=0; auto argv=CommandLineToArgvW(GetCommandLineW(),&argc);
        require(argv!=nullptr,"Cannot parse launcher arguments");
        std::vector<std::wstring> args; for (int i=0;i<argc;++i) args.emplace_back(argv[i]); LocalFree(argv);
        std::ifstream input(self,std::ios::binary); require(bool(input),"Cannot open launcher");
        const Package package=packageInfo(input);
        require(sha256(input,package.offset,package.length)==package.hash,"Launcher package SHA256 mismatch");
        validateZip(input,package.offset,package.length);
        if (args.size()>1 && args[1]==L"--apply-update") { applyUpdate(self,args); return 0; }
        PWSTR local=nullptr; require(SUCCEEDED(SHGetKnownFolderPath(FOLDERID_LocalAppData,0,nullptr,&local)),"LocalAppData unavailable");
        const fs::path base=fs::path(local)/L"DarkerLab"; CoTaskMemFree(local);
        noReparse(base); fs::create_directories(base);
        const auto identity=hex(package.hash.data(),package.hash.size());
        fs::path cache=base/(L"app-"+identity+L"-v2");
        noReparse(cache);
        Handle mutex(CreateMutexW(nullptr,FALSE,(L"Local\\DarkerLabApp-"+identity).c_str()));
        require(mutex.value!=nullptr,"Cannot create package lock");
        const DWORD lock=WaitForSingleObject(mutex.value,180000);
        require(lock==WAIT_OBJECT_0 || lock==WAIT_ABANDONED,"Package cache busy");
        struct Unlock { HANDLE h; ~Unlock() { ReleaseMutex(h); } } unlock{mutex.value};
        auto verify = [&](const fs::path& root) {
            try {
                noReparse(root);
                const fs::path index=root/L"package-index.json";
                noReparse(index);
                if (!fs::is_regular_file(index)) return false;
                std::ifstream file(index,std::ios::binary);
                if (!file) return false;
                if (!fs::is_regular_file(root/L".darkerlab-app-cache-v1")) return false;
                return sha256(file,0,fs::file_size(index))==package.indexHash;
            } catch (...) { return false; }
        };
        if (!fs::exists(cache) || !verify(cache)) {
            const fs::path staging=base/(L".stage-"+identity+L"-"+std::to_wstring(GetCurrentProcessId())+L"-"+std::to_wstring(GetTickCount64()));
            const fs::path archive=fs::path(staging.wstring()+L".zip");
            noReparse(staging); noReparse(archive);
            require(CreateDirectoryW(staging.c_str(),nullptr)!=FALSE,"Cannot create private package stage");
            struct Clean { fs::path a,b; ~Clean(){std::error_code e;fs::remove(a,e);fs::remove_all(b,e);} } clean{archive,staging};
            { std::ofstream output(archive,std::ios::binary); require(bool(output),"Cannot create package archive"); require(sha256(input,package.offset,package.length,&output)==package.hash,"Package copy hash mismatch"); }
            extractPackage(archive,staging);
            {
                std::ofstream marker(staging/L".darkerlab-app-cache-v1",std::ios::binary);
                require(bool(marker),"Cannot write package cache marker");
                marker << "1\n";
            }
            require(verify(staging),"Extracted package verification failed");
            const fs::path previous=base/(L".invalid-"+identity+L"-"+std::to_wstring(GetTickCount64()));
            bool moved=false;
            if (fs::exists(cache)) {
                noReparse(cache); noReparse(previous);
                if (MoveFileExW(cache.c_str(),previous.c_str(),MOVEFILE_WRITE_THROUGH)!=FALSE) {
                    moved=true;
                } else {
                    cache=base/(L"app-"+identity+L"-v2-"+std::to_wstring(GetCurrentProcessId())+L"-"+std::to_wstring(GetTickCount64()));
                    noReparse(cache);
                }
            }
            if (!MoveFileExW(staging.c_str(),cache.c_str(),MOVEFILE_WRITE_THROUGH)) {
                if (moved && !MoveFileExW(previous.c_str(),cache.c_str(),MOVEFILE_WRITE_THROUGH))
                    throw std::runtime_error("Package commit failed; previous cache retained in .invalid directory");
                throw std::runtime_error("Cannot commit package cache");
            }
            if (moved) { std::error_code error; fs::remove_all(previous,error); }
        }
        if (fs::exists(cache)) pruneAppCaches(base, cache);
        require(SetEnvironmentVariableW(L"DARKERLAB_PACKAGE_ROOT",cache.c_str())!=FALSE,"Cannot set package root");
        std::wstring childArgs=L"--workspace "+quote(workspace(self,args).wstring())+L" --distribution-exe "+quote(self.wstring());
        for (size_t i=1;i<args.size();++i) { if(args[i]==L"--workspace" || args[i]==L"--distribution-exe") {++i;continue;} childArgs+=L" "+quote(args[i]); }
        run(cache/L"DarkerLabLauncher.exe",childArgs,workspace(self,args),false);
        return 0;
    } catch(const std::exception& error) {
        const std::wstring text=friendlyStartupError(error.what());
        MessageBoxW(nullptr,text.c_str(),L"DarkerLab 启动失败",MB_OK|MB_ICONERROR);
        return 1;
    }
}
