/* acnoreopen-probe.c (wine-sg 8461 and 8462, ledger i1512): the auto-suggest list under an edit closes on
 * Enter and stays closed, and it has no taskbar button.
 *   acnoreopen-probe.exe OUTFILE
 * An edit with IAutoComplete2 (ACO_AUTOSUGGEST) over a fixed list ("192.168.77.2", "192.168.77.20")
 * gets "192" typed (WM_CHAR, as TranslateMessage makes it): the list shows. Then Enter, as a key
 * press makes it -- WM_KEYDOWN VK_RETURN and WM_CHAR '\r': the list must be hidden. A plain
 * WS_EX_NOACTIVATE popup, and one with WS_EX_APPWINDOW, are shown too; after 3 s the taskbar's
 * buttons are written to OUTFILE ("button=noact", "button=noact-app", "button=top"). */
#define COBJMACROS
#include <windows.h>
#include <shlobj.h>
#include <stdio.h>

static FILE *out;
static HWND top_wnd, noact_wnd, noactapp_wnd;

/* ---- a fixed IEnumString ---- */
static const WCHAR *const strs[] = { L"192.168.77.2", L"192.168.77.20" };
typedef struct { IEnumString IEnumString_iface; LONG ref; ULONG pos; } enumstr;
static HRESULT WINAPI es_qi(IEnumString *iface, REFIID riid, void **obj)
{
    if (IsEqualGUID(riid, &IID_IUnknown) || IsEqualGUID(riid, &IID_IEnumString)) { *obj = iface; IEnumString_AddRef(iface); return S_OK; }
    *obj = NULL;
    return E_NOINTERFACE;
}
static ULONG WINAPI es_addref(IEnumString *iface) { return InterlockedIncrement(&((enumstr *)iface)->ref); }
static ULONG WINAPI es_release(IEnumString *iface) { return InterlockedDecrement(&((enumstr *)iface)->ref); }
static HRESULT WINAPI es_next(IEnumString *iface, ULONG n, LPOLESTR *s, ULONG *got)
{
    enumstr *e = (enumstr *)iface;
    ULONG k = 0;
    while (k < n && e->pos < ARRAYSIZE(strs))
    {
        size_t len = (lstrlenW(strs[e->pos]) + 1) * sizeof(WCHAR);
        s[k] = CoTaskMemAlloc(len);
        memcpy(s[k], strs[e->pos], len);
        k++; e->pos++;
    }
    if (got) *got = k;
    return k == n ? S_OK : S_FALSE;
}
static HRESULT WINAPI es_skip(IEnumString *iface, ULONG n) { ((enumstr *)iface)->pos += n; return S_OK; }
static HRESULT WINAPI es_reset(IEnumString *iface) { ((enumstr *)iface)->pos = 0; return S_OK; }
static HRESULT WINAPI es_clone(IEnumString *iface, IEnumString **out) { *out = NULL; return E_NOTIMPL; }
static IEnumStringVtbl es_vtbl = { es_qi, es_addref, es_release, es_next, es_skip, es_reset, es_clone };
static enumstr the_enum = { { &es_vtbl }, 1, 0 };

static HWND suggest_wnd;
static BOOL CALLBACK find_suggest(HWND hwnd, LPARAM lp)
{
    WCHAR cls[64];
    GetClassNameW(hwnd, cls, ARRAYSIZE(cls));
    /* the list's owner: a borderless popup holding a list box */
    if ((GetWindowLongW(hwnd, GWL_STYLE) & WS_POPUP) && FindWindowExW(hwnd, NULL, L"ListBox", NULL)) suggest_wnd = hwnd;
    return TRUE;
}

static void pump(DWORD ms)
{
    MSG msg;
    DWORD start = GetTickCount();
    while (GetTickCount() - start < ms)
    {
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) { TranslateMessage(&msg); DispatchMessageW(&msg); }
        Sleep(20);
    }
}

static BOOL CALLBACK button(HWND hwnd, LPARAM lp)
{
    HWND target = (HWND)GetWindowLongPtrW(hwnd, GWLP_ID);
    RECT rc;
    if (!IsWindowVisible(hwnd) || !target || !IsWindow(target)) return TRUE;
    GetWindowRect(hwnd, &rc);
    if (rc.right <= rc.left) return TRUE;
    if (target == noact_wnd) fprintf(out, "button=noact\n");
    else if (target == noactapp_wnd) fprintf(out, "button=noact-app\n");
    else if (target == top_wnd) fprintf(out, "button=top\n");
    else if (target == suggest_wnd) fprintf(out, "button=suggest\n");
    return TRUE;
}

static LRESULT CALLBACK proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp) { return DefWindowProcW(hwnd, msg, wp, lp); }

int main(int argc, char **argv)
{
    WNDCLASSW wc = {0};
    IAutoComplete2 *ac = NULL;
    HWND edit;
    HRESULT hr;

    if (argc < 2 || !(out = fopen(argv[1], "w"))) return 2;
    CoInitialize(NULL);
    wc.lpfnWndProc = proc;
    wc.hInstance = GetModuleHandleW(NULL);
    wc.hbrBackground = (HBRUSH)(COLOR_BTNFACE + 1);
    wc.lpszClassName = L"SgAcProbe";
    RegisterClassW(&wc);
    top_wnd = CreateWindowW(L"SgAcProbe", L"SgAcProbe top", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 100, 100, 400, 200,
                            NULL, NULL, wc.hInstance, NULL);
    noact_wnd = CreateWindowExW(WS_EX_NOACTIVATE, L"SgAcProbe", L"SgAcProbe noact", WS_POPUP | WS_BORDER | WS_VISIBLE,
                                550, 100, 200, 100, NULL, NULL, wc.hInstance, NULL);
    noactapp_wnd = CreateWindowExW(WS_EX_NOACTIVATE | WS_EX_APPWINDOW, L"SgAcProbe", L"SgAcProbe noact-app",
                                   WS_POPUP | WS_BORDER | WS_VISIBLE, 550, 250, 200, 100, NULL, NULL, wc.hInstance, NULL);
    edit = CreateWindowW(L"Edit", L"", WS_CHILD | WS_VISIBLE | WS_BORDER | ES_AUTOHSCROLL, 10, 10, 300, 24,
                         top_wnd, NULL, wc.hInstance, NULL);
    SetForegroundWindow(top_wnd);
    SetFocus(edit);
    hr = CoCreateInstance(&CLSID_AutoComplete, NULL, CLSCTX_INPROC_SERVER, &IID_IAutoComplete2, (void **)&ac);
    if (FAILED(hr)) { fprintf(out, "autocomplete=none %08lx\ndone=1\n", hr); fclose(out); return 1; }
    IAutoComplete2_SetOptions(ac, ACO_AUTOSUGGEST);
    IAutoComplete2_Init(ac, edit, (IUnknown *)&the_enum.IEnumString_iface, NULL, NULL);
    pump(500);

    SendMessageW(edit, WM_CHAR, '1', 1);
    SendMessageW(edit, WM_CHAR, '9', 1);
    SendMessageW(edit, WM_CHAR, '2', 1);
    pump(300);
    EnumThreadWindows(GetCurrentThreadId(), find_suggest, 0);
    fprintf(out, "typed-shown=%d\n", suggest_wnd && IsWindowVisible(suggest_wnd));

    SendMessageW(edit, WM_KEYDOWN, VK_RETURN, 1);
    SendMessageW(edit, WM_CHAR, '\r', 1);
    pump(300);
    fprintf(out, "after-enter-shown=%d\n", suggest_wnd && IsWindowVisible(suggest_wnd));

    /* shown again, for the taskbar's look */
    SendMessageW(edit, WM_CHAR, '.', 1);
    pump(3000);
    fprintf(out, "retyped-shown=%d\n", suggest_wnd && IsWindowVisible(suggest_wnd));
    EnumChildWindows(FindWindowW(L"Shell_TrayWnd", NULL), button, 0);
    fprintf(out, "done=1\n");
    fclose(out);
    IAutoComplete2_Release(ac);
    return 0;
}
