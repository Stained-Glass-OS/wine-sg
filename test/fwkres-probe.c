/* Resources of the framework package an application depends on (patches/sg/8982, 8983), found through its
 * package graph: ResourceManager.AllResourceMaps by the packages' names, and ms-appx://Package/... in
 * markup -- the application's App.xaml merges the framework's dictionaries (text, from its resource index,
 * relative ones), a picture. Run from the installed package of test/mkfwkpkg.py by test/fwkres-gate.sh.
 * Interface identity per windows-rs (MIT). Prints KEY=VALUE lines. */
#define COBJMACROS
#include <windows.h>
#include <initguid.h>
#include <winstring.h>
#include <roapi.h>
#include <inspectable.h>
#include <stdio.h>

DEFINE_GUID(IID_ManagerStatics, 0x28258a12, 0x7d82, 0x505b, 0xb2, 0x10, 0x71, 0x2b, 0x04, 0xa5, 0x88, 0x82);
DEFINE_GUID(IID_SourceFactory,  0x5cd61dc0, 0x2561, 0x56e1, 0x8e, 0x75, 0x6e, 0x44, 0x17, 0x38, 0x05, 0xe3);
DEFINE_GUID(IID_SourceNative,   0x3cbcf1bf, 0x2f76, 0x4e9c, 0x96, 0xab, 0xe8, 0x4b, 0x37, 0x97, 0x25, 0x54);
DEFINE_GUID(IID_UIE,            0x676d0be9, 0xb65c, 0x41c6, 0xba, 0x40, 0x58, 0xcf, 0x87, 0xf2, 0x01, 0xc1);
DEFINE_GUID(IID_ReaderStatics,  0x9891c6bd, 0x534f, 0x4955, 0xb8, 0x5a, 0x8a, 0x8d, 0xc0, 0xdc, 0xa6, 0x02);
DEFINE_GUID(IID_AppFactory,     0x93bbe361, 0xbe5a, 0x4ee3, 0xb4, 0xa3, 0x95, 0x11, 0x8d, 0xc9, 0x7a, 0x89);

typedef struct { void **vtbl; } obj;
#define SLOT(o, n) ((o)->vtbl[n])
typedef HRESULT (WINAPI *qi_fn)(obj *, REFIID, void **);
typedef HRESULT (WINAPI *get_fn)(obj *, obj **);
typedef HRESULT (WINAPI *create_fn)(obj *, IInspectable *, IInspectable **, obj **);
typedef HRESULT (WINAPI *putobj_fn)(obj *, obj *);
typedef HRESULT (WINAPI *load_fn)(obj *, HSTRING, obj **);

static HSTRING hs(const WCHAR *s) { HSTRING h; WindowsCreateString(s, lstrlenW(s), &h); return h; }
static obj *factory(const WCHAR *name, REFIID iid)
{
    obj *f = NULL;
    HRESULT hr = RoGetActivationFactory(hs(name), iid, (void **)&f);
    if (FAILED(hr)) printf("factory %ls=%08lx\n", name, hr);
    return f;
}
static obj *as(void *o, REFIID iid) { obj *r = NULL; if (o) ((qi_fn)SLOT((obj *)o, 0))(o, iid, (void **)&r); return r; }
static void pump(int ms)
{
    DWORD end = GetTickCount() + ms;
    MSG msg;
    while (GetTickCount() < end)
    {
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) { TranslateMessage(&msg); DispatchMessageW(&msg); }
        Sleep(10);
    }
}
static int close_to(COLORREF c, int r, int g, int b)
{
    return abs(GetRValue(c) - r) < 40 && abs(GetGValue(c) - g) < 40 && abs(GetBValue(c) - b) < 40;
}

DEFINE_GUID(IID_ResStatics,     0x1cc0fdfc, 0x69ee, 0x4e43, 0x99, 0x01, 0x47, 0xf1, 0x26, 0x87, 0xba, 0xf7);
/* IMapView<String, ResourceMap>: its signature's IID */
DEFINE_GUID(IID_AllMaps,        0xd4349ade, 0x93b1, 0x5325, 0xba, 0x5c, 0x05, 0xf3, 0x5e, 0xef, 0xfc, 0x55);

typedef HRESULT (WINAPI *lookup_fn)(obj *, HSTRING, obj **);
typedef HRESULT (WINAPI *str_fn)(obj *, HSTRING *);
typedef HRESULT (WINAPI *haskey_fn)(obj *, HSTRING, boolean *);
typedef HRESULT (WINAPI *size_fn)(obj *, UINT32 *);

/* a package's map, then its strings as WinUI 2 reads its own: GetSubtree, GetValue, ValueAsString */
static void title(const char *tag, obj *maps, const WCHAR *package)
{
    obj *map = NULL, *sub = NULL, *cand = NULL;
    HSTRING v = NULL;
    boolean has = 2;
    HRESULT hr;

    ((haskey_fn)SLOT(maps, 8))(maps, hs(package), &has);
    hr = ((lookup_fn)SLOT(maps, 6))(maps, hs(package), &map);
    if (FAILED(hr)) { printf("%s=has %d hr %08lx\n", tag, has, hr); return; }
    hr = ((lookup_fn)SLOT(map, 9))(map, hs(L"custom"), &sub);
    if (SUCCEEDED(hr)) hr = ((lookup_fn)SLOT(sub, 7))(sub, hs(L"Title"), &cand);
    if (SUCCEEDED(hr)) hr = ((str_fn)SLOT(cand, 10))(cand, &v);
    printf("%s=has %d hr %08lx %ls\n", tag, has, hr, WindowsGetStringRawBuffer(v, NULL));
}

static void maps(void)
{
    obj *statics = factory(L"Windows.ApplicationModel.Resources.Core.ResourceManager", &IID_ResStatics), *manager = NULL, *all = NULL;
    UINT32 size = 99;
    HRESULT hr;

    if (!statics) return;
    ((get_fn)SLOT(statics, 6))(statics, &manager);
    hr = ((get_fn)SLOT(manager, 7))(manager, &all);   /* AllResourceMaps */
    printf("allmaps=%08lx qi %d\n", hr, all && as(all, &IID_AllMaps));
    if (!all) return;
    ((size_fn)SLOT(all, 7))(all, &size);
    printf("size=%u\n", size);
    title("framework", all, L"StainedGlass.Controls");
    title("framework_case", all, L"stainedglass.controls");
    title("own", all, L"StainedGlass.ControlsUser");
    title("other", all, L"StainedGlass.NotThere");
}

#define NS L"xmlns=\"http://schemas.microsoft.com/winfx/2006/xaml/presentation\" xmlns:x=\"http://schemas.microsoft.com/winfx/2006/xaml\""
#define BOX(x, brush) L"<Border Width=\"40\" Height=\"40\" HorizontalAlignment=\"Left\" VerticalAlignment=\"Top\" Margin=\"" x L",0,0,0\" Background=\"{" brush L"}\"/>"
#define PIC(x, src) L"<Image Width=\"40\" Height=\"40\" HorizontalAlignment=\"Left\" VerticalAlignment=\"Top\" Margin=\"" x L",0,0,0\" Source=\"" src L"\"/>"

static const WCHAR page_xaml[] =
    L"<Grid " NS L" Background=\"White\">"
    BOX(L"0", L"StaticResource FwkBrush")
    BOX(L"50", L"StaticResource RelBrush")
    BOX(L"100", L"StaticResource RootBrush")
    BOX(L"150", L"ThemeResource ThemeBrush")
    PIC(L"200", L"ms-appx://StainedGlass.Controls/Assets/pic.png")
    PIC(L"250", L"ms-appx:///Assets/pic.png")
    L"</Grid>";

int main(void)
{
    obj *appf, *app = NULL, *rs, *grid = NULL, *ms, *mgr = NULL, *sf, *src = NULL, *native;
    IInspectable *inner = NULL;
    HWND host, island = NULL;
    HRESULT hr;
    HDC hdc;

    setvbuf(stdout, NULL, _IONBF, 0);
    RoInitialize(RO_INIT_SINGLETHREADED);
    maps();
    if (!(appf = factory(L"Windows.UI.Xaml.Application", &IID_AppFactory))) return 1;
    ((create_fn)SLOT(appf, 6))(appf, NULL, &inner, &app);
    if (!(rs = factory(L"Windows.UI.Xaml.Markup.XamlReader", &IID_ReaderStatics))) return 1;
    hr = ((load_fn)SLOT(rs, 6))(rs, hs(page_xaml), &grid);
    printf("load=%08lx\n", hr);
    if (!grid) return 1;
    ms = factory(L"Windows.UI.Xaml.Hosting.WindowsXamlManager", &IID_ManagerStatics);
    ((get_fn)SLOT(ms, 6))(ms, &mgr);
    sf = factory(L"Windows.UI.Xaml.Hosting.DesktopWindowXamlSource", &IID_SourceFactory);
    ((create_fn)SLOT(sf, 6))(sf, NULL, &inner, &src);
    native = as(src, &IID_SourceNative);
    host = CreateWindowExW(0, L"STATIC", L"host", WS_POPUP | WS_VISIBLE, 0, 0, 320, 200, NULL, NULL, NULL, NULL);
    ((HRESULT (WINAPI *)(obj *, HWND))SLOT(native, 3))(native, host);
    ((HRESULT (WINAPI *)(obj *, HWND *))SLOT(native, 4))(native, &island);
    SetWindowPos(island, NULL, 0, 0, 320, 200, SWP_NOZORDER | SWP_SHOWWINDOW);
    ((putobj_fn)SLOT(src, 7))(src, as(grid, &IID_UIE));
    pump(800); UpdateWindow(island); pump(300);
    hdc = GetDC(island);
    printf("text=%d\n", close_to(GetPixel(hdc, 20, 20), 0, 255, 0));
    printf("relative=%d\n", close_to(GetPixel(hdc, 70, 20), 0, 0, 255));
    printf("rooted=%d\n", close_to(GetPixel(hdc, 120, 20), 255, 255, 0));
    printf("indexed=%d\n", close_to(GetPixel(hdc, 170, 20), 0, 255, 255));
    printf("picture=%d\n", close_to(GetPixel(hdc, 220, 20), 255, 0, 255));
    printf("own_picture=%d\n", close_to(GetPixel(hdc, 270, 20), 255, 0, 0));
    ReleaseDC(island, hdc);
    return 0;
}
