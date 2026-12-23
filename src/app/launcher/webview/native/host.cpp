#include "backend_adapter.h"
#include "backend_support.h"
#include <QCommandLineParser>
#include <QCoreApplication>
#include <QDebug>
#include <QCryptographicHash>
#include <QDir>
#include <QFileInfo>
#include <QFile>
#include <QStandardPaths>
#include <QJsonArray>
#include <QJsonDocument>
#include <QSaveFile>
#include <QSet>
#include <QLocalServer>
#include <QLocalSocket>
#include <QTimer>
#include <QElapsedTimer>
#include <QUrl>
#include <QtGlobal>
#include <shlwapi.h>
#include <objbase.h>
#include <windowsx.h>
#include <dwmapi.h>
#include <oleauto.h>
#include <WebView2.h>
// The pinned SDK uses Clang annotations when this probe is defined, including under MSVC.
#pragma push_macro("__has_attribute")
#undef __has_attribute
#include <WebView2EnvironmentOptions.h>
#pragma pop_macro("__has_attribute")
#include <wrl.h>
#include <memory>
#include <algorithm>
using Microsoft::WRL::Callback;
using Microsoft::WRL::ComPtr;
namespace {
constexpr wchar_t AppUrl[] = L"https://darkerlab.local/index.html";
constexpr wchar_t WindowClass[] = L"DarkerLabWebView";
int resizeInset(HWND window) { return MulDiv(4,GetDpiForWindow(window),96); }
LPCWSTR wide(const QString& value) { return reinterpret_cast<LPCWSTR>(value.utf16()); }
QString productTitle() { return QString::fromUtf8(DARKERLAB_PRODUCT_NAME) + QStringLiteral("v") + QString::fromLatin1(DARKERLAB_VERSION); }
QString takeString(LPWSTR value) { const auto result=QString::fromWCharArray(value ? value : L""); CoTaskMemFree(value); return result; }
bool appPage(const QString& url) {
    const QUrl source(url);
    return source.adjusted(QUrl::RemoveFragment)==QUrl(QString::fromWCharArray(AppUrl));
}
bool localResource(const QUrl& url) {
    return url.scheme()=="https" && url.port()==-1 && url.userInfo().isEmpty() &&
        (url.host()=="darkerlab.local" || url.host()=="assets.darkerlab.local");
}
QString modsDisabledPath(const QString& root) { return QDir(root).filePath(QStringLiteral("runtime/mods-disabled.json")); }
QSet<QString> readDisabledModIds(const QString& root) {
    QSet<QString> ids;
    QFile file(modsDisabledPath(root));
    if(!file.open(QIODevice::ReadOnly) || file.size()>64*1024) return ids;
    QJsonParseError error{};
    const auto document=QJsonDocument::fromJson(file.readAll(),&error);
    if(error.error!=QJsonParseError::NoError || !document.isObject()) return ids;
    const auto object=document.object();
    if(object.value(QStringLiteral("schema")).toInt()!=1) return ids;
    const auto list=object.value(QStringLiteral("disabled"));
    if(!list.isArray()) return ids;
    const auto array=list.toArray();
    if(array.size()>4096) return ids;
    for(const auto& value:array){
        if(!value.isString()) continue;
        const auto id=value.toString();
        if(id.isEmpty() || id.size()>64 || id.contains(u'/') || id.contains(u'\\') || id.contains(QChar(0))) continue;
        ids.insert(id);
    }
    return ids;
}
bool writeDisabledModIds(const QString& root,const QSet<QString>& ids,QString* error) {
    QStringList list;
    for(const auto& id:ids) list.append(id);
    list.sort(Qt::CaseSensitive);
    QJsonArray array;
    for(const auto& id:list) array.append(id);
    const QJsonObject object{{QStringLiteral("schema"),1},{QStringLiteral("disabled"),array}};
    const auto path=modsDisabledPath(root);
    if(!QDir().mkpath(QFileInfo(path).absolutePath())){if(error)*error=QStringLiteral("cannot create runtime directory");return false;}
    QSaveFile file(path);
    file.setDirectWriteFallback(false);
    const auto bytes=QJsonDocument(object).toJson(QJsonDocument::Compact);
    if(!file.open(QIODevice::WriteOnly)||file.write(bytes)!=bytes.size()||!file.commit()){
        if(error)*error=file.errorString();
        return false;
    }
    return true;
}
struct Host {
    HWND window=nullptr;
    ComPtr<ICoreWebView2Environment> environment;
    ComPtr<ICoreWebView2Controller> controller;
    ComPtr<ICoreWebView2> view;
    std::unique_ptr<BackendAdapter> backend;
    QString root, data, web, resources, smoke;
    bool closing=false, maximized=false, dark=true, headlessWindow=false, control=false;
    void fail(const QString& stage,HRESULT code) {
        const auto text=QStringLiteral("%1 (0x%2)\n请检查 Microsoft Edge WebView2 Runtime 与应用文件。").arg(stage,QString::number(quint32(code),16));
        if(!headlessWindow)MessageBoxW(window,wide(text),wide(productTitle()),MB_ICONERROR);
        else qCritical().noquote()<<text;
        QCoreApplication::exit(1);
    }
    void resize() {
        if(!controller||!window||IsIconic(window))return;
        RECT bounds{};GetClientRect(window,&bounds);
        controller->put_Bounds(bounds);
    }
    void theme(const QJsonObject& config) {
        const bool useDark=config.value("DarkMode").toBool(true);
        if(dark!=useDark){dark=useDark;InvalidateRect(window,nullptr,TRUE);}
    }
    void post(const QJsonObject& object) {
        if(!view||closing)return;
        const auto json=QString::fromUtf8(QJsonDocument(object).toJson(QJsonDocument::Compact));
        view->PostWebMessageAsJson(wide(json));
    }
    QJsonValue request(const QString& method,const QJsonObject& params) {
        if(method==QStringLiteral("mods.setEnabled")){
            if(!backend)throw DarkerLab::BackendError(QStringLiteral("backend not ready"));
            const auto modIdValue=params.value(QStringLiteral("modId"));
            if(!modIdValue.isString())throw DarkerLab::BackendError(QStringLiteral("modId must be a string"));
            const auto modId=modIdValue.toString();
            if(modId.isEmpty() || modId.size()>64 || modId.contains(u'/') || modId.contains(u'\\') || modId.contains(QChar(0)))
                throw DarkerLab::BackendError(QStringLiteral("invalid modId"));
            for(const auto ch:modId) if(ch.unicode()<0x20 || ch.unicode()==0x7f) throw DarkerLab::BackendError(QStringLiteral("invalid modId"));
            const auto enabledValue=params.value(QStringLiteral("enabled"));
            if(!enabledValue.isBool())throw DarkerLab::BackendError(QStringLiteral("enabled must be a boolean"));
            auto ids=readDisabledModIds(data);
            if(enabledValue.toBool()) ids.remove(modId); else ids.insert(modId);
            QString error;
            if(!writeDisabledModIds(data,ids,&error))throw DarkerLab::BackendError(error.isEmpty()?QStringLiteral("cannot write mods-disabled.json"):error);
            return backend->request(QStringLiteral("app.modules"),QJsonObject{});
        }
        return backend->request(method,params);
    }
    void action(const QString& value) {
        if(value=="minimize")ShowWindow(window,SW_MINIMIZE);
        else if(value=="maximize")ShowWindow(window,IsZoomed(window)?SW_RESTORE:SW_MAXIMIZE);
        else if(value=="close")PostMessageW(window,WM_CLOSE,0,0);
        else if(value=="show-training"){ShowWindow(window,SW_RESTORE);SetForegroundWindow(window);post({{"type","event"},{"name","showTraining"}});} else if(value=="reload" && view){view->Reload();} else if(value=="show-equipment" && view){view->ExecuteScript(L"location.hash='equipment'",nullptr);} else if(value=="show-monsters" && view){view->ExecuteScript(L"location.hash='monsters'",nullptr);}
    }
    HRESULT setup() {
        HRESULT hr=controller->get_CoreWebView2(&view);if(FAILED(hr))return hr;
        ComPtr<ICoreWebView2_3> mapped; if(FAILED(hr=view.As(&mapped)))return hr;
        const auto map=[&](LPCWSTR name,const QString& folder){return mapped->SetVirtualHostNameToFolderMapping(name,wide(QDir::toNativeSeparators(folder)),COREWEBVIEW2_HOST_RESOURCE_ACCESS_KIND_DENY_CORS);};
        if(FAILED(hr=map(L"darkerlab.local",web)))return hr;
        if(FAILED(hr=map(L"assets.darkerlab.local",QDir(resources).filePath(QStringLiteral("assets")))))return hr;
        ComPtr<ICoreWebView2Settings> settings; if(FAILED(hr=view->get_Settings(&settings)))return hr;
        if(FAILED(hr=settings->put_AreHostObjectsAllowed(FALSE)))return hr;
        if(FAILED(hr=settings->put_IsStatusBarEnabled(FALSE)))return hr;
        if(FAILED(hr=settings->put_AreDefaultContextMenusEnabled(FALSE)))return hr;
        if(FAILED(hr=settings->put_IsZoomControlEnabled(FALSE)))return hr;
        if(FAILED(hr=settings->put_AreDevToolsEnabled(!smoke.isEmpty())))return hr;
        ComPtr<ICoreWebView2Settings6> desktop;
        if(SUCCEEDED(settings.As(&desktop))){
            if(FAILED(hr=desktop->put_AreBrowserAcceleratorKeysEnabled(FALSE)))return hr;
            if(FAILED(hr=desktop->put_IsPinchZoomEnabled(FALSE)))return hr;
            if(FAILED(hr=desktop->put_IsSwipeNavigationEnabled(FALSE)))return hr;
            if(FAILED(hr=desktop->put_IsGeneralAutofillEnabled(FALSE)))return hr;
            if(FAILED(hr=desktop->put_IsPasswordAutosaveEnabled(FALSE)))return hr;
        }
        ComPtr<ICoreWebView2Controller4> drop;
        if(SUCCEEDED(controller.As(&drop))&&FAILED(hr=drop->put_AllowExternalDrop(FALSE)))return hr;
        ComPtr<ICoreWebView2Settings9> chrome;
        if(SUCCEEDED(settings.As(&chrome)))chrome->put_IsNonClientRegionSupportEnabled(TRUE);
        EventRegistrationToken token{};
        if(FAILED(hr=view->add_NavigationStarting(Callback<ICoreWebView2NavigationStartingEventHandler>([](auto*,auto* args)->HRESULT{
            LPWSTR uri=nullptr;args->get_Uri(&uri);return args->put_Cancel(!appPage(takeString(uri)));}).Get(),&token)))return hr;
        if(FAILED(hr=view->add_NewWindowRequested(Callback<ICoreWebView2NewWindowRequestedEventHandler>([](auto*,auto* args)->HRESULT{return args->put_Handled(TRUE);}).Get(),&token)))return hr;
        if(FAILED(hr=view->add_PermissionRequested(Callback<ICoreWebView2PermissionRequestedEventHandler>([](auto*,auto* args)->HRESULT{return args->put_State(COREWEBVIEW2_PERMISSION_STATE_DENY);}).Get(),&token)))return hr;
        ComPtr<ICoreWebView2_4> downloads;if(SUCCEEDED(view.As(&downloads)))
            downloads->add_DownloadStarting(Callback<ICoreWebView2DownloadStartingEventHandler>([](auto*,auto* args)->HRESULT{return args->put_Cancel(TRUE);}).Get(),&token);
        if(FAILED(hr=view->AddWebResourceRequestedFilter(L"*",COREWEBVIEW2_WEB_RESOURCE_CONTEXT_ALL)))return hr;
        if(FAILED(hr=view->add_WebResourceRequested(Callback<ICoreWebView2WebResourceRequestedEventHandler>([this](auto*,auto* args)->HRESULT{
            ComPtr<ICoreWebView2WebResourceRequest> req; LPWSTR raw=nullptr;
            if(SUCCEEDED(args->get_Request(&req))&&SUCCEEDED(req->get_Uri(&raw))){
                const auto url=QUrl(takeString(raw));
                const bool itemHost=url.host()==QStringLiteral("icons.darkerlab.local");
                const bool monsterHost=url.host()==QStringLiteral("monsters.darkerlab.local");
                if((itemHost||monsterHost)&&url.scheme()=="https"&&url.port()==-1&&url.userInfo().isEmpty()){
                    const auto path=url.path(QUrl::FullyDecoded);
                    const auto prefix=itemHost?QStringLiteral("item-icons"):QStringLiteral("monster-thumbnails");
                    const auto image=backend && path.startsWith(u'/') ? backend->imageResource(prefix+path) : DarkerLab::OfflineImage{};
                    ComPtr<ICoreWebView2WebResourceResponse> response;
                    HRESULT result;
                    if(image.bytes.isEmpty()){
                        result=environment->CreateWebResourceResponse(nullptr,404,L"Not Found",L"Content-Type: text/plain\r\nCache-Control: no-store",&response);
                    }else{
                        ComPtr<IStream> stream;
                        stream.Attach(SHCreateMemStream(reinterpret_cast<const BYTE*>(image.bytes.constData()),UINT(image.bytes.size())));
                        if(!stream)return E_OUTOFMEMORY;
                        const auto headers=QStringLiteral("Content-Type: %1\r\nCache-Control: no-store").arg(QString::fromLatin1(image.mimeType));
                        result=environment->CreateWebResourceResponse(stream.Get(),200,L"OK",wide(headers),&response);
                    }
                    return FAILED(result)?result:args->put_Response(response.Get());
                }
                if(localResource(url))return S_OK;
            }
            ComPtr<ICoreWebView2WebResourceResponse> response;
            const HRESULT result=environment->CreateWebResourceResponse(nullptr,403,L"Forbidden",L"Content-Type: text/plain",&response);
            return FAILED(result)?result:args->put_Response(response.Get());
        }).Get(),&token)))return hr;
        if(FAILED(hr=view->add_WebMessageReceived(Callback<ICoreWebView2WebMessageReceivedEventHandler>([this](auto*,auto* args)->HRESULT{
            LPWSTR uri=nullptr; if(FAILED(args->get_Source(&uri))||!appPage(takeString(uri)))return S_OK;
            LPWSTR raw=nullptr;const HRESULT hr=args->TryGetWebMessageAsString(&raw); if(FAILED(hr)&&FAILED(args->get_WebMessageAsJson(&raw)))return S_OK;
            const auto text=takeString(raw); if(text.size()>1024*1024)return S_OK;
            const auto object=QJsonDocument::fromJson(text.toUtf8()).object();const auto id=object.value("id");
            if(!id.isDouble()||!object.value("method").isString()||!object.value("params").isObject())return S_OK;
            QJsonObject reply{{"type","reply"},{"id",id}};
            try{
                const auto method=object.value("method").toString();
                auto result=request(method,object.value("params").toObject());
                if(method=="app.snapshot"){
                    auto snapshot=result.toObject();
                    theme(snapshot.value("config").toObject());
                    snapshot.insert("maximized",maximized);
                    result=snapshot;
                }
                reply.insert("result",result);reply.insert("ok",true);
            }
            catch(const DarkerLab::BackendError& error){reply.insert("error",error.text);reply.insert("ok",false);}
            catch(const std::exception& error){reply.insert("error",QString::fromUtf8(error.what()));reply.insert("ok",false);}
            post(reply);return S_OK;
        }).Get(),&token)))return hr;
        resize(); controller->put_IsVisible(TRUE);
        return view->Navigate(AppUrl);
    }
    void start() {
        const auto profile=QDir(data).filePath(smoke.isEmpty()?QStringLiteral("runtime/webview/%1").arg(QStringLiteral(DARKERLAB_VERSION)):QStringLiteral("runtime/webview/smoke-%1").arg(QCoreApplication::applicationPid()));
        auto options=Microsoft::WRL::Make<CoreWebView2EnvironmentOptions>();
        if(!options){fail(QStringLiteral("WebView2 环境设置失败"),E_OUTOFMEMORY);return;}
        if(!smoke.isEmpty()){
            const auto arguments=qEnvironmentVariable("DARKERLAB_WEBVIEW2_SMOKE_ARGUMENTS");
            if(!arguments.isEmpty())options->put_AdditionalBrowserArguments(wide(arguments));
        }
        const auto hr=CreateCoreWebView2EnvironmentWithOptions(nullptr,wide(profile),options.Get(),Callback<ICoreWebView2CreateCoreWebView2EnvironmentCompletedHandler>([this](HRESULT error,ICoreWebView2Environment* env)->HRESULT{
            if(closing)return S_OK;
            if(FAILED(error)||!env){fail(QStringLiteral("WebView2 环境初始化失败"),error);return S_OK;}
            environment=env;
            const auto result=environment->CreateCoreWebView2Controller(window,Callback<ICoreWebView2CreateCoreWebView2ControllerCompletedHandler>([this](HRESULT status,ICoreWebView2Controller* instance)->HRESULT{
                if(closing)return S_OK;
                if(FAILED(status)||!instance){fail(QStringLiteral("WebView2 窗口初始化失败"),status);return S_OK;}
                controller=instance;
                const auto result=setup(); if(FAILED(result))fail(QStringLiteral("无法加载本地界面"),result);
                return S_OK;
            }).Get());
            if(FAILED(result))fail(QStringLiteral("无法创建 WebView2 控制器"),result);
            return S_OK;
        }).Get());
        if(FAILED(hr))fail(QStringLiteral("找不到可用的 WebView2 运行时"),hr);
    }
};
LRESULT CALLBACK windowProc(HWND window,UINT message,WPARAM w,LPARAM l) {
    if(message==WM_NCCREATE)SetWindowLongPtrW(window,GWLP_USERDATA,LONG_PTR(reinterpret_cast<CREATESTRUCTW*>(l)->lpCreateParams));
    auto* host=reinterpret_cast<Host*>(GetWindowLongPtrW(window,GWLP_USERDATA));
    if(message==WM_GETMINMAXINFO){const auto dpi=GetDpiForWindow(window);auto* limits=reinterpret_cast<MINMAXINFO*>(l);limits->ptMinTrackSize={MulDiv(1120,dpi,96),MulDiv(760,dpi,96)};return 0;}
    if(message==WM_NCCALCSIZE){
        if(w&&IsZoomed(window)){
            auto& proposed=reinterpret_cast<NCCALCSIZE_PARAMS*>(l)->rgrc[0];
            MONITORINFO monitor{};monitor.cbSize=sizeof(monitor);
            if(GetMonitorInfoW(MonitorFromRect(&proposed,MONITOR_DEFAULTTONEAREST),&monitor))proposed=monitor.rcWork;
        }
        return 0;
    }
    if(message==WM_NCHITTEST&&!IsZoomed(window)){
        RECT bounds{};GetWindowRect(window,&bounds);
        const int x=GET_X_LPARAM(l),y=GET_Y_LPARAM(l),inset=resizeInset(window);
        const bool left=x<bounds.left+inset,right=x>=bounds.right-inset;
        if(y<bounds.top+inset)return left?HTTOPLEFT:right?HTTOPRIGHT:HTTOP;
        if(y>=bounds.bottom-inset)return left?HTBOTTOMLEFT:right?HTBOTTOMRIGHT:HTBOTTOM;
        return left?HTLEFT:right?HTRIGHT:HTCLIENT;
    }
    if(message==WM_ERASEBKGND&&host){
        const auto dc=reinterpret_cast<HDC>(w);
        const auto previous=SetDCBrushColor(dc,host->dark?RGB(20,21,26):RGB(239,240,246));
        RECT bounds{};GetClientRect(window,&bounds);
        FillRect(dc,&bounds,static_cast<HBRUSH>(GetStockObject(DC_BRUSH)));
        SetDCBrushColor(dc,previous);
        return 1;
    }
    if(message==WM_MOVE&&host&&host->controller)host->controller->NotifyParentWindowPositionChanged();
    if(message==WM_SIZE&&host){
        if(w!=SIZE_MINIMIZED){
            host->resize();
            const bool maximized=w==SIZE_MAXIMIZED;
            if(host->maximized!=maximized){
                host->maximized=maximized;
                host->post({{"type","event"},{"name","windowState"},{"data",QJsonObject{{"maximized",maximized}}}});
            }
        }
        return 0;
    }
    if(message==WM_DESTROY){if(host){host->closing=true;if(host->controller)host->controller->Close();}QCoreApplication::quit();return 0;}
    return DefWindowProcW(window,message,w,l);
}
QString findWorkspace(const QString& supplied,const QString& distribution) {
    if(!supplied.isEmpty())return QDir(supplied).absolutePath();
    const auto env=qEnvironmentVariable("DARKERLAB_ROOT");if(!env.isEmpty())return QDir(env).absolutePath();
    for(auto dir:{QFileInfo(distribution).absoluteDir(),QDir(QCoreApplication::applicationDirPath())}){
        do{if(dir.exists(QLatin1String(DarkerLab::Config::SoftwareRelative)))return dir.absolutePath();}while(dir.cdUp());
    }
    return QFileInfo(distribution).absolutePath();
}
}
int main(int argc,char** argv){
    const auto instance=GetModuleHandleW(nullptr);
    STARTUPINFOW startup{};startup.cb=sizeof(startup);GetStartupInfoW(&startup);
    const int show=(startup.dwFlags&STARTF_USESHOWWINDOW)?startup.wShowWindow:SW_SHOWNORMAL;
    const auto co=CoInitializeEx(nullptr,COINIT_APARTMENTTHREADED);if(FAILED(co))return 1;
    struct ComGuard{~ComGuard(){CoUninitialize();}} com;
    SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    QCoreApplication app(argc,argv);app.setApplicationName("DarkerLab");app.setOrganizationName("DarkerLab");
    app.setApplicationVersion(QStringLiteral(DARKERLAB_VERSION));
    QCommandLineParser parser;parser.addOptions({{"workspace","DarkerLab workspace","path"},{"distribution-exe","Distribution executable","path"},{"web-root","Web resources directory","path"},{"headless-smoke","Render without a desktop window"},{"visible-smoke","Render with a desktop window and automation"},{"show-training","Open the training page"},{"control","Allow local JSON control commands"}});parser.process(app);
    Host host;
    const auto distribution=parser.isSet("distribution-exe")?QFileInfo(parser.value("distribution-exe")).absoluteFilePath():QCoreApplication::applicationFilePath();
    host.root=findWorkspace(parser.value("workspace"),distribution);
    const auto installed=QCoreApplication::applicationDirPath();
    const auto dataRoot=QDir(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)).filePath("DarkerLab");
    if(dataRoot.isEmpty()){qCritical("无法确定本地数据目录");return 2;}
    host.data=dataRoot;
    const auto legacyData=QDir(dataRoot).filePath("DarkerLab");if(QFileInfo(legacyData).isDir()){const auto legacyConfig=QDir(legacyData).filePath("config.json");const auto outerConfig=QDir(dataRoot).filePath("config.json");if(!QFileInfo::exists(outerConfig)&&QFileInfo::exists(legacyConfig))QFile::copy(legacyConfig,outerConfig);const auto legacyUser=QDir(legacyData).filePath("user");const auto outerUser=QDir(dataRoot).filePath("user");if(QFileInfo(legacyUser).isDir()){QDir().mkpath(outerUser);for(const auto& entry:QDir(legacyUser).entryInfoList(QDir::Files|QDir::NoDotAndDotDot)){const auto target=QDir(outerUser).filePath(entry.fileName());if(!QFileInfo::exists(target))QFile::copy(entry.absoluteFilePath(),target);}}QDir(legacyData).removeRecursively();}
    const auto dataMarker=QDir(dataRoot).filePath(".darkerlab-data");
    const auto dataVersion=QStringLiteral(DARKERLAB_VERSION);
    QFile markerFile(dataMarker);
    if(markerFile.exists()){
        if(!markerFile.open(QIODevice::ReadOnly|QIODevice::Text)){qCritical("无法读取本地数据版本");return 2;}
        const auto parts=QString::fromUtf8(markerFile.readAll()).trimmed().split(u'\t');
        markerFile.close();
        const int oldSchema=parts.value(0).toInt();
        const auto oldVersion=parts.value(1);
        if(oldSchema>2){qCritical("本地数据来自更新版本的启动器");return 2;}
        if(oldSchema!=2||oldVersion!=dataVersion){
            for(const auto& name:{"manifest.json","payload-feed.json","payload-feed.pending"}){
                const auto path=QDir(dataRoot).filePath(name);
                if(QFileInfo::exists(path)&&!QFile::remove(path)){qCritical("无法清理旧版本数据状态");return 2;}
            }
            QDir(QDir(dataRoot).filePath("runtime/offline")).removeRecursively();QDir(QDir(dataRoot).filePath("runtime/webview")).removeRecursively();
            const auto loadouts=QDir(dataRoot).filePath("user/loadouts.lua");QFile oldLoadouts(loadouts);if(oldLoadouts.exists()&&oldLoadouts.open(QIODevice::ReadOnly)){const auto body=oldLoadouts.readAll();oldLoadouts.close();const bool v2=body.contains("4441524b45524c41425f4c4f41444f55545f5632");if(!v2)QFile::remove(loadouts);}
            QDir(QDir(dataRoot).filePath("backup")).removeRecursively();
            for(const auto& entry:QDir(dataRoot).entryInfoList(QStringList{"payload-*"},QDir::Dirs|QDir::NoDotAndDotDot))
                QDir(entry.absoluteFilePath()).removeRecursively();
        }
    }
    QFile markerOut(dataMarker);
    if(!markerOut.open(QIODevice::WriteOnly|QIODevice::Truncate)||markerOut.write(QStringLiteral("2\t%1\n").arg(dataVersion).toUtf8())<0){qCritical("无法写入本地数据版本");return 2;}
    markerOut.close();
    const auto configSource=QDir(installed).filePath("src/build/config");
    const auto configTarget=QDir(dataRoot).filePath("src/build/config");
    if(QDir(configSource).exists()){
        QDir().mkpath(configTarget);
        for(const auto& name:{"software.json","scanner-dependencies.json"}){
            const auto from=QDir(configSource).filePath(name),to=QDir(configTarget).filePath(name);
            if(QFileInfo(from).isFile()){QFile::remove(to);QFile::copy(from,to);}
        }
    }
    QString adaptSource=QDir(host.root).filePath("src/mod/adapt");
    if(!QFileInfo(QDir(adaptSource).filePath("profile.json")).isFile())adaptSource=QDir(installed).filePath("src/mod/adapt");
    const auto adaptTarget=QDir(dataRoot).filePath("src/mod/adapt");
    if(QDir(adaptSource).exists()){
        QDir().mkpath(adaptTarget);
        for(const auto& entry:QDir(adaptSource).entryInfoList(QDir::Files)){
            const auto target=QDir(adaptTarget).filePath(entry.fileName());
            QFile::remove(target);
            QFile::copy(entry.absoluteFilePath(),target);
        }
    }
    const auto packaged=QDir(installed).filePath("webview");
    host.web=parser.isSet("web-root")?QDir(parser.value("web-root")).absolutePath():QFileInfo(QDir(packaged).filePath("index.html")).isFile()?packaged:QDir(host.root).filePath("src/app/launcher/webview");
    host.resources=QFileInfo(QDir(installed).filePath(QStringLiteral("assets/logo.ico"))).isFile()?installed:QDir(host.root).filePath("src/app/launcher");
    const bool headless=parser.isSet("headless-smoke");
    host.headlessWindow=headless;
    if(headless||parser.isSet("visible-smoke"))host.smoke="1";host.control=parser.isSet("control")||qEnvironmentVariable("DARKERLAB_CONTROL")=="1";
    qputenv("DARKERLAB_DATA_ROOT",dataRoot.toUtf8());qputenv("DARKERLAB_ROOT",dataRoot.toUtf8());qputenv("DARKERLAB_PACKAGE_ROOT",installed.toUtf8());qputenv("DARKERLAB_WORKSPACE",host.root.toUtf8());qputenv("DARKERLAB_DISTRIBUTION_EXE",distribution.toUtf8());qputenv("DARKERLAB_LAUNCHER_EXE",distribution.toUtf8());
    const auto lockName=QStringLiteral("DarkerLabLauncher-")+QString::fromLatin1(QCryptographicHash::hash(host.root.toCaseFolded().toUtf8(),QCryptographicHash::Sha256).toHex().left(24));
    QLocalSocket existing;existing.connectToServer(lockName);if(existing.waitForConnected(350)){existing.write(parser.isSet("show-training")?"training\n":"activate\n");existing.waitForBytesWritten(1000);return 0;}
    QLocalServer lock;lock.setSocketOptions(QLocalServer::UserAccessOption);if(!lock.listen(lockName))return 2;
    const auto logo=QDir::toNativeSeparators(QDir(host.resources).filePath("assets/logo.ico"));
    struct WindowIcon{HICON handle;~WindowIcon(){if(handle)DestroyIcon(handle);}} icon{
        static_cast<HICON>(LoadImageW(nullptr,wide(logo),IMAGE_ICON,0,0,LR_DEFAULTSIZE|LR_LOADFROMFILE))};
    WNDCLASSW klass{};klass.hInstance=instance;klass.lpfnWndProc=windowProc;klass.lpszClassName=WindowClass;klass.hCursor=LoadCursorW(nullptr,IDC_ARROW);klass.hIcon=icon.handle;
    if(!RegisterClassW(&klass))return 2;
    const auto dpi=GetDpiForSystem();
    RECT work{0,0,GetSystemMetrics(SM_CXSCREEN),GetSystemMetrics(SM_CYSCREEN)};
    SystemParametersInfoW(SPI_GETWORKAREA,0,&work,0);
    const int width=std::min<int>(MulDiv(1350,dpi,96),work.right-work.left);
    const int height=std::min<int>(MulDiv(914,dpi,96),work.bottom-work.top);
    host.window=CreateWindowW(WindowClass,wide(productTitle()),WS_OVERLAPPEDWINDOW|WS_CLIPCHILDREN,
        work.left+(work.right-work.left-width)/2,work.top+(work.bottom-work.top-height)/2,width,height,nullptr,nullptr,instance,&host);
    if(!host.window)return 2;
    const DWM_WINDOW_CORNER_PREFERENCE corners=DWMWCP_ROUND;
    DwmSetWindowAttribute(host.window,DWMWA_WINDOW_CORNER_PREFERENCE,&corners,sizeof(corners));
    const COLORREF border=DWMWA_COLOR_NONE;
    DwmSetWindowAttribute(host.window,DWMWA_BORDER_COLOR,&border,sizeof(border));
    QObject::connect(&lock,&QLocalServer::newConnection,&app,[&]{while(auto* socket=lock.nextPendingConnection()){
        const auto receive=[&,socket]{const auto command=QString::fromUtf8(socket->readAll()).trimmed();if(host.control&&command.startsWith(QLatin1Char('{'))){QJsonObject object=QJsonDocument::fromJson(command.toUtf8()).object();QJsonObject reply;try{if(!host.backend)throw DarkerLab::BackendError(QStringLiteral("backend not ready"));const auto result=host.request(object.value("method").toString(),object.value("params").toObject());reply={{"ok",true},{"result",result}};}catch(const DarkerLab::BackendError&error){reply={{"ok",false},{"error",error.text}};}catch(const std::exception&error){reply={{"ok",false},{"error",QString::fromUtf8(error.what())}};}const auto payload=QJsonDocument(reply).toJson(QJsonDocument::Compact);socket->write(payload);QElapsedTimer writeTimer;writeTimer.start();while(socket->bytesToWrite()>0&&writeTimer.elapsed()<30000){if(!socket->waitForBytesWritten(5000))break;}socket->flush();socket->disconnectFromServer();return;}if(command.startsWith("training"))host.action("show-training");else{ShowWindow(host.window,SW_RESTORE);SetForegroundWindow(host.window);}socket->disconnectFromServer();};
        QObject::connect(socket,&QLocalSocket::readyRead,socket,receive);QObject::connect(socket,&QLocalSocket::disconnected,socket,&QObject::deleteLater);if(socket->bytesAvailable())receive();
    }});
    try {host.backend=std::make_unique<BackendAdapter>(dataRoot,host.window);}
    catch(const std::exception& error){qCritical().noquote()<<QString::fromUtf8(error.what());return 2;}
    host.backend->publish=[&](const QJsonObject& event){
        if(event.value("name").toString()=="config")host.theme(event.value("data").toObject());
        host.post(event);
    };
    host.backend->windowAction=[&](const QString& action){host.action(action);};
    if(!headless)ShowWindow(host.window,show);
    QTimer::singleShot(0,&app,[&]{host.start();});
    const auto exit=app.exec();host.closing=true;host.backend.reset();if(host.controller)host.controller->Close();
    return exit;
}
