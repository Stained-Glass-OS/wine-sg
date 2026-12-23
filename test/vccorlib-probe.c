/* vccorlib-probe.c: Wine's vccorlib140.dll (the C++/CX runtime) as a C++/CX program uses it,
 * through the names the real DLL exports (Wine 12's vccorlib140.spec mirrors its export list; Wine's
 * Windows-run vccorlib140 test is the reference for the layouts).  The raisers must throw a C++ exception a "catch (Platform::Exception^ e)" block
 * takes: the catch matches by decorated type name, copies the handle (one more reference), reads
 * e->Message and e->HResult, and the thrown handle is released after the catch.  A vectored
 * handler sees each throw and does what the C++ runtime's catch does, then ends the thread.
 * Prints key=value lines. */
#include <windows.h>
#include <objbase.h>
#include <stdio.h>
#include <string.h>
#include <winstring.h>
#include <roapi.h>

typedef HRESULT (__cdecl *init_fn)(int);
typedef HRESULT (__stdcall *factory_fn)(void *, GUID *, void **);   /* YG on i386 */
#ifdef _WIN64
#define MEMBER __cdecl
#define NAME(n64, n32) n64
#define HANDLE_NAME(cls) ".PE$AAV" cls "@Platform@@"
#else
#define MEMBER __thiscall   /* thiscall members (Q$AAE/AAE) and the C++ runtime's copy/destroy calls */
#define NAME(n64, n32) n32
#define HANDLE_NAME(cls) ".P$AAV" cls "@Platform@@"   /* the 32-bit handle type names */
#endif
/* Exception::Message is a cdecl member on i386 (Q$AAA) */
typedef HSTRING (__cdecl *message_fn)(void *);
typedef void (__stdcall *raise_fn)(void);          /* YG on i386 */
typedef void (__stdcall *raise_hr_fn)(HRESULT);
typedef void * (MEMBER *copy_fn)(void **, void **);
typedef void (MEMBER *dtor_fn)(void **);
typedef ULONG (__stdcall *addref_fn)(void *);

static message_fn get_message;

/* e->HResult: vccorlib.h reads it from the object (no export for it): the hr of the exception's inner
 * data after its four interfaces, as Wine's Windows-run vccorlib140 test (struct platform_exception) */
static HRESULT get_hresult(void *handle)
{
    return *(HRESULT *)((char *)handle + 4 * sizeof(void *) + 4 * sizeof(void *));
}

struct type_info { const void *vtable; char *name; char mangled[64]; };
struct catchable { UINT flags; int type_info; int off[3]; UINT size; int copy_ctor; };
struct table { UINT count; int info[8]; };
struct throw_info { UINT flags; int dtor; int handler; int table; };

/* what the vectored handler saw */
static struct
{
    int seen, magic_ok;
    char first[64];
    int caught_by_exception, caught_by_comexception, caught_by_object, caught_by_specific;
    HRESULT hr;
    WCHAR message[256];
    ULONG ref_in_catch, ref_after_catch;
    const char *want;
} r;

static ULONG refcount(void *obj)
{
    void **vtbl = *(void ***)obj;
    ((addref_fn)vtbl[1])(obj);
    return ((addref_fn)vtbl[2])(obj);
}

static int catches(const struct table *t, char *base, const char *name, void *obj, void **copy)
{
    UINT i;
    for (i = 0; i < t->count; i++)
    {
        const struct catchable *c = (const struct catchable *)(base + t->info[i]);
        const struct type_info *ti = (const struct type_info *)(base + c->type_info);
        if (strcmp(ti->mangled, name)) continue;
        if (copy)
        {
            if (c->flags & 1) memcpy(copy, obj, c->size);
            else ((copy_fn)(base + c->copy_ctor))(copy, obj);
            /* CT_IsWinRTHandle (8): the C++ runtime's catch takes a reference of its own */
            if ((c->flags & 8) && *copy) ((addref_fn)(*(void ***)*copy)[1])(*copy);
        }
        return 1;
    }
    return 0;
}

static LONG CALLBACK handler(EXCEPTION_POINTERS *ptrs)
{
    EXCEPTION_RECORD *rec = ptrs->ExceptionRecord;
    const struct throw_info *info;
    const struct table *t;
    char *base;
    void **object, *handle = NULL;
    HSTRING msg;
    UINT32 len;

    if (rec->ExceptionCode != 0xe06d7363 || rec->NumberParameters < 3) return EXCEPTION_CONTINUE_SEARCH;
    r.seen = 1;
    r.magic_ok = rec->ExceptionInformation[0] == 0x19930520;
    object = (void **)rec->ExceptionInformation[1];
    info = (const struct throw_info *)rec->ExceptionInformation[2];
    base = rec->NumberParameters >= 4 ? (char *)rec->ExceptionInformation[3] : NULL;   /* 32-bit: pointers */
    t = (const struct table *)(base + info->table);
    if (t->count)
    {
        const struct catchable *c = (const struct catchable *)(base + t->info[0]);
        lstrcpynA(r.first, ((const struct type_info *)(base + c->type_info))->mangled, sizeof(r.first));
    }
    r.caught_by_specific = r.want && catches(t, base, r.want, object, NULL);
    r.caught_by_comexception = catches(t, base, HANDLE_NAME("COMException"), object, NULL);
    r.caught_by_object = catches(t, base, HANDLE_NAME("Object"), object, NULL);
    /* catch (Platform::Exception^ e) { e->Message; e->HResult; } */
    r.caught_by_exception = catches(t, base, HANDLE_NAME("Exception"), object, &handle);
    if (r.caught_by_exception && handle)
    {
        r.ref_in_catch = refcount(handle);
        r.hr = get_hresult(handle);
        msg = get_message(handle);
        lstrcpynW(r.message, WindowsGetStringRawBuffer(msg, &len), ARRAYSIZE(r.message));
        WindowsDeleteString(msg);
        ((addref_fn)(*(void ***)handle)[2])(handle);   /* the catch's copy goes out of scope */
        ((addref_fn)(*(void ***)handle)[1])(handle);   /* keep it alive to look at it */
        /* the exception object is destroyed: TI_IsWinRT (16) = the handle is released (Wine's Windows-run
         * vccorlib140 test: these throw infos have no destructor) */
        if (info->flags & 16) ((addref_fn)(*(void ***)*object)[2])(*object);
        else if (info->dtor) ((dtor_fn)(base + info->dtor))(object);
        r.ref_after_catch = ((addref_fn)(*(void ***)handle)[2])(handle);
    }
    ExitThread(0);
    return EXCEPTION_CONTINUE_SEARCH;
}

static DWORD WINAPI raise_thread(void *arg)
{
    ((raise_fn)arg)();
    return 1;
}

static HRESULT raise_hr_value;
static raise_hr_fn raise_hr;
static DWORD WINAPI raise_hr_thread(void *arg)
{
    raise_hr(raise_hr_value);
    return 1;
}

static void run(const char *key, LPTHREAD_START_ROUTINE fn, void *arg, const char *want, HRESULT want_hr)
{
    HANDLE th;
    char msg[256];
    WCHAR sys[256];
    DWORD sys_len;
    memset(&r, 0, sizeof(r));
    r.want = want;
    th = CreateThread(NULL, 0, fn, arg, 0, NULL);
    WaitForSingleObject(th, 10000);
    CloseHandle(th);
    WideCharToMultiByte(CP_ACP, 0, r.message, -1, msg, sizeof(msg), NULL, NULL);
    /* e->Message is FormatMessage's text for the error, and nothing when the system has none (Wine's
     * Windows-run vccorlib140 test) */
    sys_len = FormatMessageW(FORMAT_MESSAGE_FROM_SYSTEM, NULL, want_hr, 0, sys, ARRAYSIZE(sys), NULL);
    printf("%s_thrown=%d %s_cxx=%d %s_type=%d %s_catch_exception=%d %s_catch_com=%d %s_catch_object=%d "
           "%s_hr=%d %s_message=%d %s_ref_in_catch=%lu %s_released=%d\n",
           key, r.seen, key, r.magic_ok, key, r.caught_by_specific, key, r.caught_by_exception,
           key, r.caught_by_comexception, key, r.caught_by_object, key, r.hr == want_hr,
           key, sys_len ? !wcscmp(r.message, sys) : !r.message[0], key, r.ref_in_catch, key, r.ref_after_catch == 0);
    printf("%s_first=%s %s_text=%s\n", key, r.first, key, msg);
}

/* Platform::Details::Heap and ControlBlock (7850): a ref class with weak references, as the compiler
 * and vccorlib.h's inline code handle it */
struct cb
{
    const struct cb_vtbl { HRESULT (__stdcall *qi)(struct cb *, const GUID *, void **); ULONG (__stdcall *addref)(struct cb *);
        ULONG (__stdcall *release)(struct cb *); HRESULT (__stdcall *resolve)(struct cb *, const GUID *, void **); } *vtbl;
    LONG weak, strong;
    void *target;
    BOOLEAN single, aligned, exception;
};

/* the object: an IUnknown whose strong references are the control block's (as __abi_FTMWeakRefData's) */
struct obj
{
    const struct obj_vtbl { HRESULT (__stdcall *qi)(struct obj *, const GUID *, void **); ULONG (__stdcall *addref)(struct obj *);
        ULONG (__stdcall *release)(struct obj *); } *vtbl;
    struct cb *weak_ref_source;   /* the __abi_FTMWeakRefData at rcOffset */
    void *marshal;
    int destroyed;
};

static void (MEMBER *release_target)(struct cb *);
static int obj_destroyed;
static HRESULT __stdcall obj_qi(struct obj *o, const GUID *iid, void **out) { o->vtbl->addref(o); *out = o; return S_OK; }
static ULONG __stdcall obj_addref(struct obj *o) { return InterlockedIncrement(&o->weak_ref_source->strong); }
static ULONG __stdcall obj_release(struct obj *o)
{
    struct cb *cb = o->weak_ref_source;
    ULONG ref = InterlockedDecrement(&cb->strong);
    if (!ref)
    {
        /* what the compiler's destructor and ReleaseControlBlock do */
        cb->strong = (LONG)0xc0000000;
        obj_destroyed++;
        release_target(cb);
        cb->vtbl->release(cb);
    }
    return ref;
}
static const struct obj_vtbl obj_vtbl = { obj_qi, obj_addref, obj_release };

static void heap_tests(HMODULE mod)
{
    void * (__cdecl *alloc)(SIZE_T) = (void *)GetProcAddress(mod, NAME("?Allocate@Heap@Details@Platform@@SAPEAX_K@Z", "?Allocate@Heap@Details@Platform@@SAPAXI@Z"));
    void * (__cdecl *alloc_rc)(SIZE_T, SIZE_T) = (void *)GetProcAddress(mod, NAME("?Allocate@Heap@Details@Platform@@SAPEAX_K0@Z", "?Allocate@Heap@Details@Platform@@SAPAXII@Z"));
    void * (__cdecl *alloc_al)(SIZE_T, SIZE_T, SIZE_T) = (void *)GetProcAddress(mod, NAME("?AlignedAllocate@Heap@Details@Platform@@SAPEAX_K00@Z", "?AlignedAllocate@Heap@Details@Platform@@SAPAXIII@Z"));
    void (__cdecl *heap_free)(void *) = (void *)GetProcAddress(mod, NAME("?Free@Heap@Details@Platform@@SAXPEAX@Z", "?Free@Heap@Details@Platform@@SAXPAX@Z"));
    HRESULT (__stdcall *get_iids)(int, ULONG *, const GUID *, GUID **) = (void *)GetProcAddress(mod, NAME("?GetIidsFn@@YAJHPEAKPEBU__s_GUID@@PEAPEAVGuid@Platform@@@Z", "?GetIidsFn@@YGJHPAKPBU__s_GUID@@PAPAVGuid@Platform@@@Z"));
    void * (__cdecl *delegate_ctor)(void *) = (void *)GetProcAddress(mod, NAME("??0Delegate@Platform@@QE$AAA@XZ", "??0Delegate@Platform@@Q$AAA@XZ"));
    static const GUID iids[2] = { {1,2,3,{4}}, {5,6,7,{8}} };
    struct obj *o;
    struct cb *cb, *weak;
    void *p, *res;
    GUID *got = NULL;
    ULONG n = 0;
    SIZE_T rc = FIELD_OFFSET(struct obj, weak_ref_source);

    release_target = (void *)GetProcAddress(mod, NAME("?ReleaseTarget@ControlBlock@Details@Platform@@AEAAXXZ", "?ReleaseTarget@ControlBlock@Details@Platform@@AAEXXZ"));
    printf("heap_exports=%d\n", alloc && alloc_rc && alloc_al && heap_free && get_iids && delegate_ctor && release_target &&
           GetProcAddress(mod, NAME("?AlignedFree@Heap@Details@Platform@@SAXPEAX@Z", "?AlignedFree@Heap@Details@Platform@@SAXPAX@Z")) &&
           GetProcAddress(mod, NAME("?__abi_translateCurrentException@@YAJ_N@Z", "?__abi_translateCurrentException@@YGJ_N@Z")));
    if (!alloc || !alloc_rc || !heap_free || !release_target || !get_iids || !alloc_al || !delegate_ctor) return;

    p = alloc(100);
    memset(p, 0x5a, 100);
    heap_free(p);
    printf("heap_plain=%d\n", p != NULL);

    /* a ref class with weak references: its control block in front, pointed at from rcOffset */
    o = alloc_rc(rc, sizeof(*o));
    cb = o ? o->weak_ref_source : NULL;
    printf("heap_rc_block=%d\n", cb && (char *)cb < (char *)o && cb->weak == 1 && cb->strong == 1 && cb->target == o && cb->single);
    if (!cb) return;
    o->vtbl = &obj_vtbl;
    o->marshal = (void *)-1;
    /* a weak reference: QueryInterface on the control block (IWeakReference) */
    cb->vtbl->qi(cb, &IID_IUnknown, (void **)&weak);
    printf("heap_weak_qi=%d\n", weak == cb && cb->weak == 2);
    res = NULL;
    cb->vtbl->resolve(cb, &IID_IUnknown, &res);
    printf("heap_resolve_alive=%d\n", res == o && cb->strong == 2);
    if (res) o->vtbl->release(o);
    o->vtbl->release(o);          /* the last strong reference: the object goes */
    /* Windows leaves the out pointer alone when the object is gone (Wine's Windows-run vccorlib140 test,
     * test_AllocateWithWeakRef_inline); vccorlib.h's caller starts it NULL */
    res = NULL;
    printf("heap_resolve_dead=%d", weak->vtbl->resolve(weak, &IID_IUnknown, &res) == S_OK && res == NULL);
    printf(" heap_destroyed=%d\n", obj_destroyed);
    printf("heap_weak_last=%lu\n", weak->vtbl->release(weak));   /* frees the block */

    /* aligned, with a control block */
    o = alloc_al(rc, sizeof(*o), 64);
    printf("heap_aligned=%d\n", o && !((ULONG_PTR)o & 63) && o->weak_ref_source && o->weak_ref_source->aligned);
    if (o) o->weak_ref_source->vtbl->release(o->weak_ref_source);

    printf("heap_iids=%d\n", get_iids(2, &n, iids, &got) == S_OK && n == 2 && got && !memcmp(got, iids, sizeof(iids)));
    if (got) CoTaskMemFree(got);
    printf("heap_delegate=%d\n", delegate_ctor(&n) == &n);
}

int main(void)
{
    static const GUID IID_IActivationFactory = {0x00000035,0,0,{0xc0,0,0,0,0,0,0,0x46}};
    HMODULE mod = LoadLibraryA("vccorlib140.dll");
    init_fn init;
    factory_fn factory;
    void *f = NULL;
    HRESULT hr;

    printf("loaded=%d\n", mod != NULL);
    if (!mod) return 1;
    init = (void *)GetProcAddress(mod, NAME("?InitializeData@Details@Platform@@YAJH@Z", "?InitializeData@Details@Platform@@YAJH@Z"));
    factory = (void *)GetProcAddress(mod, NAME("?GetActivationFactoryByPCWSTR@@YAJPEAXAEAVGuid@Platform@@PEAPEAX@Z", "?GetActivationFactoryByPCWSTR@@YGJPAXAAVGuid@Platform@@PAPAX@Z"));
    get_message = (void *)GetProcAddress(mod, NAME("?get@Message@Exception@Platform@@QE$AAAPE$AAVString@3@XZ", "?get@Message@Exception@Platform@@Q$AAAP$AAVString@3@XZ"));
    raise_hr = (void *)GetProcAddress(mod, NAME("?__abi_WinRTraiseCOMException@@YAXJ@Z", "?__abi_WinRTraiseCOMException@@YGXJ@Z"));
    printf("exports=%d\n", init && factory && get_message && raise_hr &&
           GetProcAddress(mod, "?UninitializeData@Details@Platform@@YAXH@Z"));
    if (!(init && factory && get_message && raise_hr)) return 1;
    printf("init=%d\n", init(0) == S_OK);

    RoInitialize(RO_INIT_MULTITHREADED);   /* as the program does before activating */
    hr = factory((void *)L"Windows.System.UserProfile.GlobalizationPreferences", (GUID *)&IID_IActivationFactory, &f);
    printf("factory=%d factory_hr=%#lx\n", hr == S_OK && f, hr);
    if (f) ((addref_fn)(*(void ***)f)[2])(f);
    f = (void *)1;
    hr = factory((void *)L"Sg.No.Such.Class", (GUID *)&IID_IActivationFactory, &f);
    printf("factory_unknown=%d\n", FAILED(hr) && !f);

    AddVectoredExceptionHandler(1, handler);
    run("oom", raise_thread, GetProcAddress(mod, NAME("?__abi_WinRTraiseOutOfMemoryException@@YAXXZ", "?__abi_WinRTraiseOutOfMemoryException@@YGXXZ")),
        HANDLE_NAME("OutOfMemoryException"), E_OUTOFMEMORY);
    run("cast", raise_thread, GetProcAddress(mod, NAME("?__abi_WinRTraiseInvalidCastException@@YAXXZ", "?__abi_WinRTraiseInvalidCastException@@YGXXZ")),
        HANDLE_NAME("InvalidCastException"), E_NOINTERFACE);
    run("wrongthread", raise_thread, GetProcAddress(mod, NAME("?__abi_WinRTraiseWrongThreadException@@YAXXZ", "?__abi_WinRTraiseWrongThreadException@@YGXXZ")),
        HANDLE_NAME("WrongThreadException"), RPC_E_WRONG_THREAD);
    raise_hr_value = E_ACCESSDENIED;
    run("com_mapped", raise_hr_thread, NULL, HANDLE_NAME("AccessDeniedException"), E_ACCESSDENIED);
    raise_hr_value = 0x80041234;
    run("com_other", raise_hr_thread, NULL, HANDLE_NAME("COMException"), 0x80041234);
    heap_tests(mod);
    printf("done=1\n");
    return 0;
}
