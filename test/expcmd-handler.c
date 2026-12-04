/* test/expcmd-gate.sh (patches/sg/8338): a COM server with an IExplorerCommand for a registry verb's
 * ExplorerCommandHandler. Its title is "Probe command <bag value>" (the verb key's "ProbeValue",
 * read from the property bag IInitializeCommand gives it); the verb named "ProbeHidden" answers
 * ECS_HIDDEN; Invoke writes the verb's name and the first item's path to
 * %TEMP%\expcmd-invoked.txt. */
#define COBJMACROS
#include <windows.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <stdio.h>

static const CLSID clsid_probe = {0x5e1f7c2a,0x8d3b,0x4c6e,{0x9a,0x10,0x2b,0x77,0x41,0x5c,0x83,0x01}};
static const GUID iid_initialize_command = {0x85075acf,0x231f,0x40ea,{0x96,0x10,0xd2,0x6b,0x7b,0x58,0xf6,0x38}};

typedef struct init_cmd init_cmd;
struct init_cmd_vtbl
{
    HRESULT (WINAPI *QueryInterface)(init_cmd *, REFIID, void **);
    ULONG (WINAPI *AddRef)(init_cmd *);
    ULONG (WINAPI *Release)(init_cmd *);
    HRESULT (WINAPI *Initialize)(init_cmd *, const WCHAR *, IPropertyBag *);
};
struct init_cmd { const struct init_cmd_vtbl *lpVtbl; };

struct command
{
    IExplorerCommand IExplorerCommand_iface;
    init_cmd init_iface;
    LONG ref;
    WCHAR verb[64];
    WCHAR value[64];
};

static struct command *impl(IExplorerCommand *iface) { return CONTAINING_RECORD(iface, struct command, IExplorerCommand_iface); }
static struct command *impl_init(init_cmd *iface) { return CONTAINING_RECORD(iface, struct command, init_iface); }

static HRESULT WINAPI cmd_QueryInterface(IExplorerCommand *iface, REFIID iid, void **out)
{
    struct command *cmd = impl(iface);
    if (IsEqualIID(iid, &IID_IUnknown) || IsEqualIID(iid, &IID_IExplorerCommand)) *out = &cmd->IExplorerCommand_iface;
    else if (IsEqualIID(iid, &iid_initialize_command)) *out = &cmd->init_iface;
    else { *out = NULL; return E_NOINTERFACE; }
    InterlockedIncrement(&cmd->ref);
    return S_OK;
}
static ULONG WINAPI cmd_AddRef(IExplorerCommand *iface) { return InterlockedIncrement(&impl(iface)->ref); }
static ULONG WINAPI cmd_Release(IExplorerCommand *iface)
{
    struct command *cmd = impl(iface);
    ULONG ref = InterlockedDecrement(&cmd->ref);
    if (!ref) HeapFree(GetProcessHeap(), 0, cmd);
    return ref;
}
static WCHAR *dup_co(const WCHAR *s)
{
    WCHAR *r = CoTaskMemAlloc((lstrlenW(s) + 1) * sizeof(WCHAR));
    if (r) lstrcpyW(r, s);
    return r;
}
static HRESULT WINAPI cmd_GetTitle(IExplorerCommand *iface, IShellItemArray *items, WCHAR **name)
{
    WCHAR buf[160];
    wsprintfW(buf, L"Probe command %s", impl(iface)->value);
    *name = dup_co(buf);
    return *name ? S_OK : E_OUTOFMEMORY;
}
static HRESULT WINAPI cmd_GetIcon(IExplorerCommand *iface, IShellItemArray *items, WCHAR **icon) { *icon = NULL; return E_NOTIMPL; }
static HRESULT WINAPI cmd_GetToolTip(IExplorerCommand *iface, IShellItemArray *items, WCHAR **tip) { *tip = NULL; return E_NOTIMPL; }
static HRESULT WINAPI cmd_GetCanonicalName(IExplorerCommand *iface, GUID *name) { *name = GUID_NULL; return E_NOTIMPL; }
static HRESULT WINAPI cmd_GetState(IExplorerCommand *iface, IShellItemArray *items, BOOL slow, EXPCMDSTATE *state)
{
    *state = lstrcmpiW(impl(iface)->verb, L"ProbeHidden") ? ECS_ENABLED : ECS_HIDDEN;
    return S_OK;
}
static HRESULT WINAPI cmd_Invoke(IExplorerCommand *iface, IShellItemArray *items, IBindCtx *bc)
{
    WCHAR path[MAX_PATH], *name = NULL;
    IShellItem *item;
    FILE *f;

    GetTempPathW(MAX_PATH, path);
    lstrcatW(path, L"expcmd-invoked.txt");
    if (!(f = _wfopen(path, L"w"))) return E_FAIL;
    if (items && SUCCEEDED(IShellItemArray_GetItemAt(items, 0, &item)))
    {
        IShellItem_GetDisplayName(item, SIGDN_FILESYSPATH, &name);
        IShellItem_Release(item);
    }
    fprintf(f, "%ls %ls\n", impl(iface)->verb, name ? name : L"(no item)");
    fclose(f);
    CoTaskMemFree(name);
    return S_OK;
}
static HRESULT WINAPI cmd_GetFlags(IExplorerCommand *iface, EXPCMDFLAGS *flags) { *flags = ECF_DEFAULT; return S_OK; }
static HRESULT WINAPI cmd_EnumSubCommands(IExplorerCommand *iface, IEnumExplorerCommand **list) { *list = NULL; return E_NOTIMPL; }

static IExplorerCommandVtbl cmd_vtbl =
{
    cmd_QueryInterface, cmd_AddRef, cmd_Release, cmd_GetTitle, cmd_GetIcon, cmd_GetToolTip,
    cmd_GetCanonicalName, cmd_GetState, cmd_Invoke, cmd_GetFlags, cmd_EnumSubCommands,
};

static HRESULT WINAPI init_QueryInterface(init_cmd *iface, REFIID iid, void **out)
{ return cmd_QueryInterface(&impl_init(iface)->IExplorerCommand_iface, iid, out); }
static ULONG WINAPI init_AddRef(init_cmd *iface) { return cmd_AddRef(&impl_init(iface)->IExplorerCommand_iface); }
static ULONG WINAPI init_Release(init_cmd *iface) { return cmd_Release(&impl_init(iface)->IExplorerCommand_iface); }
static HRESULT WINAPI init_Initialize(init_cmd *iface, const WCHAR *verb, IPropertyBag *bag)
{
    struct command *cmd = impl_init(iface);
    VARIANT v;

    lstrcpynW(cmd->verb, verb ? verb : L"", 64);
    VariantInit(&v);
    if (bag && SUCCEEDED(IPropertyBag_Read(bag, L"ProbeValue", &v, NULL)) && V_VT(&v) == VT_BSTR)
        lstrcpynW(cmd->value, V_BSTR(&v), 64);
    VariantClear(&v);
    return S_OK;
}
static const struct init_cmd_vtbl init_vtbl = { init_QueryInterface, init_AddRef, init_Release, init_Initialize };

static HRESULT WINAPI cf_QueryInterface(IClassFactory *iface, REFIID iid, void **out)
{
    if (IsEqualIID(iid, &IID_IUnknown) || IsEqualIID(iid, &IID_IClassFactory)) { *out = iface; return S_OK; }
    *out = NULL;
    return E_NOINTERFACE;
}
static ULONG WINAPI cf_AddRef(IClassFactory *iface) { return 2; }
static ULONG WINAPI cf_Release(IClassFactory *iface) { return 1; }
static HRESULT WINAPI cf_CreateInstance(IClassFactory *iface, IUnknown *outer, REFIID iid, void **out)
{
    struct command *cmd;
    HRESULT hr;

    if (outer) return CLASS_E_NOAGGREGATION;
    if (!(cmd = HeapAlloc(GetProcessHeap(), HEAP_ZERO_MEMORY, sizeof(*cmd)))) return E_OUTOFMEMORY;
    cmd->IExplorerCommand_iface.lpVtbl = &cmd_vtbl;
    cmd->init_iface.lpVtbl = &init_vtbl;
    cmd->ref = 1;
    hr = cmd_QueryInterface(&cmd->IExplorerCommand_iface, iid, out);
    cmd_Release(&cmd->IExplorerCommand_iface);
    return hr;
}
static HRESULT WINAPI cf_LockServer(IClassFactory *iface, BOOL lock) { return S_OK; }
static IClassFactoryVtbl cf_vtbl = { cf_QueryInterface, cf_AddRef, cf_Release, cf_CreateInstance, cf_LockServer };
static IClassFactory factory = { &cf_vtbl };

HRESULT WINAPI DllGetClassObject(REFCLSID clsid, REFIID iid, void **out)
{
    if (!IsEqualCLSID(clsid, &clsid_probe)) return CLASS_E_CLASSNOTAVAILABLE;
    return cf_QueryInterface(&factory, iid, out);
}

HRESULT WINAPI DllCanUnloadNow(void) { return S_FALSE; }
