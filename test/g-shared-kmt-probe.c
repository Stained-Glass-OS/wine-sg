/*
 * G-SHARED probe: D3DKMT resources backed by shared memory (win32u, patch 3321, include/wine/kmtshare.h) on
 * Wine's D3DKMT object model: a resource made in one process, its content written, opened by a global share handle,
 * an inherited NT handle (D3DKMTShareObjects) and a named NT handle (D3DKMTOpenNtHandleFromName) in another process;
 * the other process reads the content and writes, the first reads that back. The private runtime data round-trips.
 * Prints FAIL lines and RESULT: PASS / FAIL.
 */
#define WIN32_NO_STATUS
#include <windows.h>
#include <winternl.h>
#include <ddk/d3dkmthk.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifndef STATUS_SUCCESS
#define STATUS_SUCCESS ((NTSTATUS)0)
#endif
#define ST_INVALID_PARAMETER ((NTSTATUS)0xC000000D)

/* include/wine/kmtshare.h */
#define WINE_KMT_ALLOC_MAGIC  0x4d48534b
#define WINE_KMT_ESCAPE_MAGIC 0x53474b4d
struct wine_kmt_alloc_data { UINT magic, reserved; UINT64 size; };
struct wine_kmt_escape
{
    UINT magic, command;
    D3DKMT_HANDLE handle;
    UINT reserved;
    UINT64 section, offset, size;
    LUID luid;
};

#define CONTENT 4096

static NTSTATUS (WINAPI *pD3DKMTOpenAdapterFromHdc)(D3DKMT_OPENADAPTERFROMHDC *);
static NTSTATUS (WINAPI *pD3DKMTCreateDevice)(D3DKMT_CREATEDEVICE *);
static NTSTATUS (WINAPI *pD3DKMTEscape)(const D3DKMT_ESCAPE *);
static NTSTATUS (WINAPI *pD3DKMTCreateAllocation)(D3DKMT_CREATEALLOCATION *);
static NTSTATUS (WINAPI *pD3DKMTCreateAllocation2)(D3DKMT_CREATEALLOCATION *);
static NTSTATUS (WINAPI *pD3DKMTDestroyAllocation)(const D3DKMT_DESTROYALLOCATION *);
static NTSTATUS (WINAPI *pD3DKMTShareObjects)(UINT, const D3DKMT_HANDLE *, OBJECT_ATTRIBUTES *, UINT, HANDLE *);
static NTSTATUS (WINAPI *pD3DKMTOpenResource2)(D3DKMT_OPENRESOURCE *);
static NTSTATUS (WINAPI *pD3DKMTOpenResourceFromNtHandle)(D3DKMT_OPENRESOURCEFROMNTHANDLE *);
/* D3DKMT_OPENNTHANDLEFROMNAME (not in every SDK's ddk/d3dkmthk.h) */
struct open_nt_from_name { DWORD dwDesiredAccess; OBJECT_ATTRIBUTES *pObjAttrib; HANDLE hNtHandle; };
static NTSTATUS (WINAPI *pD3DKMTOpenNtHandleFromName)(struct open_nt_from_name *);
static NTSTATUS (WINAPI *pD3DKMTQueryResourceInfo)(D3DKMT_QUERYRESOURCEINFO *);
static NTSTATUS (WINAPI *pD3DKMTQueryResourceInfoFromNtHandle)(D3DKMT_QUERYRESOURCEINFOFROMNTHANDLE *);
static void (WINAPI *pRtlInitUnicodeString)(UNICODE_STRING *, const WCHAR *);

static int failures, checks;
#define CHECK(cond, ...) do { checks++; if (!(cond)) { failures++; printf("FAIL  line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } } while (0)
#define CHECK_ST(status, expected, what) do { NTSTATUS st_ = (status); CHECK(st_ == (NTSTATUS)(expected), "%s: status %#lx, expected %#lx", what, (unsigned long)st_, (unsigned long)(expected)); } while (0)

static D3DKMT_HANDLE device, adapter_handle;
static const char runtime_data[] = "RUNTIME-DATA-0123456789";

static void load(void)
{
    HMODULE gdi = LoadLibraryA("gdi32.dll"), nt = GetModuleHandleA("ntdll.dll");
#define L(n) p##n = (void *)GetProcAddress(gdi, #n); if (!p##n) { printf("FAIL  no %s\n", #n); exit(1); }
    L(D3DKMTOpenAdapterFromHdc) L(D3DKMTCreateDevice) L(D3DKMTEscape)
    L(D3DKMTCreateAllocation) L(D3DKMTCreateAllocation2) L(D3DKMTDestroyAllocation)
    L(D3DKMTShareObjects) L(D3DKMTOpenResource2) L(D3DKMTOpenResourceFromNtHandle) L(D3DKMTOpenNtHandleFromName)
    L(D3DKMTQueryResourceInfo) L(D3DKMTQueryResourceInfoFromNtHandle)
    pRtlInitUnicodeString = (void *)GetProcAddress(nt, "RtlInitUnicodeString");
}

static void setup_device(void)
{
    D3DKMT_OPENADAPTERFROMHDC adapter = {0};
    D3DKMT_CREATEDEVICE dev = {0};

    adapter.hDc = GetDC(NULL);
    CHECK_ST(pD3DKMTOpenAdapterFromHdc(&adapter), STATUS_SUCCESS, "OpenAdapterFromHdc");
    adapter_handle = adapter.hAdapter;
    dev.hAdapter = adapter.hAdapter;
    CHECK_ST(pD3DKMTCreateDevice(&dev), STATUS_SUCCESS, "CreateDevice");
    device = dev.hDevice;
}

/* a memory-backed resource of one allocation; flags: 1 CreateShared, 2 NtSecuritySharing, 4 CreateAllocation2 */
static NTSTATUS create_resource(UINT flags, const struct wine_kmt_alloc_data *data, UINT count,
        D3DKMT_HANDLE *res, D3DKMT_HANDLE *alloc, UINT *global)
{
    struct wine_kmt_alloc_data def = {WINE_KMT_ALLOC_MAGIC, 0, CONTENT};
    D3DKMT_CREATEALLOCATION c = {0};
    D3DDDI_ALLOCATIONINFO info[2] = {{0}};
    D3DDDI_ALLOCATIONINFO2 info2[2] = {{0}};
    NTSTATUS st;

    if (!data) data = &def;
    c.hDevice = device;
    c.pPrivateRuntimeData = runtime_data;
    c.PrivateRuntimeDataSize = sizeof(runtime_data);
    c.NumAllocations = count;
    c.Flags.CreateResource = 1;
    c.Flags.CreateShared = (flags & 1) != 0;
    c.Flags.NtSecuritySharing = (flags & 2) != 0;
    if (flags & 4)
    {
        info2[0].pPrivateDriverData = info2[1].pPrivateDriverData = (void *)data;
        info2[0].PrivateDriverDataSize = info2[1].PrivateDriverDataSize = sizeof(*data);
        c.pAllocationInfo2 = info2;
        st = pD3DKMTCreateAllocation2(&c);
        if (!st) *alloc = info2[0].hAllocation;
    }
    else
    {
        info[0].pPrivateDriverData = info[1].pPrivateDriverData = (void *)data;
        info[0].PrivateDriverDataSize = info[1].PrivateDriverDataSize = sizeof(*data);
        c.pAllocationInfo = info;
        st = pD3DKMTCreateAllocation(&c);
        if (!st) *alloc = info[0].hAllocation;
    }
    if (!st) { *res = c.hResource; *global = c.hGlobalShare; }
    return st;
}

static void destroy_resource(D3DKMT_HANDLE res)
{
    D3DKMT_DESTROYALLOCATION d = {0};

    d.hDevice = device;
    d.hResource = res;
    CHECK_ST(pD3DKMTDestroyAllocation(&d), STATUS_SUCCESS, "DestroyAllocation");
}

/* the content of an allocation (or of its resource): a view of the section, and where the content is in it */
static BYTE *map_alloc(D3DKMT_HANDLE handle, UINT64 *size, void **base)
{
    struct wine_kmt_escape e = {WINE_KMT_ESCAPE_MAGIC, 1, handle};
    D3DKMT_ESCAPE esc = {0};
    NTSTATUS st;
    HANDLE section;
    BYTE *view;

    esc.hAdapter = adapter_handle;
    esc.hDevice = device;
    esc.Type = D3DKMT_ESCAPE_DRIVERPRIVATE;
    esc.pPrivateDriverData = &e;
    esc.PrivateDriverDataSize = sizeof(e);
    st = pD3DKMTEscape(&esc);
    if (st) { printf("FAIL  escape status %#lx\n", (unsigned long)st); failures++; return NULL; }
    section = (HANDLE)(ULONG_PTR)e.section;
    view = MapViewOfFile(section, FILE_MAP_ALL_ACCESS, 0, 0, 0);
    CloseHandle(section);
    if (!view) { printf("FAIL  map %lu\n", GetLastError()); failures++; return NULL; }
    *base = view;
    *size = e.size;
    return view + e.offset;
}

static void fill(BYTE *p, UINT n)
{
    UINT i;
    for (i = 8; i < n; i++) p[i] = (BYTE)(i * 7 + 3);
}

static int check_fill(const BYTE *p, UINT n)
{
    UINT i;
    for (i = 8; i < n; i++) if (p[i] != (BYTE)(i * 7 + 3)) return 0;
    return 1;
}

static BOOL is_global(UINT handle)
{
    return (handle & 0xc0000000) && (handle & 0x3f) == 2;
}

/* opens a global share handle in this process: the runtime data comes back */
static NTSTATUS open_global(UINT global, D3DKMT_HANDLE *res, D3DKMT_HANDLE *alloc, char *runtime)
{
    D3DKMT_QUERYRESOURCEINFO q = {0};
    D3DKMT_OPENRESOURCE o = {0};
    D3DDDI_OPENALLOCATIONINFO2 oi = {0};
    char total[64];
    NTSTATUS st;

    q.hDevice = device;
    q.hGlobalShare = global;
    if ((st = pD3DKMTQueryResourceInfo(&q))) return st;
    CHECK(q.NumAllocations == 1 && q.PrivateRuntimeDataSize == sizeof(runtime_data), "query: %u allocations, runtime %u",
          q.NumAllocations, q.PrivateRuntimeDataSize);
    o.hDevice = device;
    o.hGlobalShare = global;
    o.NumAllocations = 1;
    o.pOpenAllocationInfo2 = &oi;
    o.pPrivateRuntimeData = runtime;
    o.PrivateRuntimeDataSize = q.PrivateRuntimeDataSize;
    o.pTotalPrivateDriverDataBuffer = total;
    o.TotalPrivateDriverDataBufferSize = sizeof(total);
    if ((st = pD3DKMTOpenResource2(&o))) return st;
    CHECK(o.PrivateRuntimeDataSize == sizeof(runtime_data) && !memcmp(runtime, runtime_data, sizeof(runtime_data)),
          "runtime data back (%u)", o.PrivateRuntimeDataSize);
    *res = o.hResource;
    *alloc = oi.hAllocation;
    return STATUS_SUCCESS;
}

static NTSTATUS open_nt(HANDLE handle, D3DKMT_HANDLE *res, char *runtime)
{
    D3DKMT_QUERYRESOURCEINFOFROMNTHANDLE q = {0};
    D3DKMT_OPENRESOURCEFROMNTHANDLE o = {0};
    D3DDDI_OPENALLOCATIONINFO2 oi = {0};
    char total[64];
    NTSTATUS st;

    q.hDevice = device;
    q.hNtHandle = handle;
    if ((st = pD3DKMTQueryResourceInfoFromNtHandle(&q))) return st;
    CHECK(q.NumAllocations == 1 && q.PrivateRuntimeDataSize == sizeof(runtime_data), "nt query: %u allocations, runtime %u",
          q.NumAllocations, q.PrivateRuntimeDataSize);
    o.hDevice = device;
    o.hNtHandle = handle;
    o.NumAllocations = 1;
    o.pOpenAllocationInfo2 = &oi;
    o.pPrivateRuntimeData = runtime;
    o.PrivateRuntimeDataSize = q.PrivateRuntimeDataSize;
    o.pTotalPrivateDriverDataBuffer = total;
    o.TotalPrivateDriverDataBufferSize = sizeof(total);
    if ((st = pD3DKMTOpenResourceFromNtHandle(&o))) return st;
    CHECK(!memcmp(runtime, runtime_data, sizeof(runtime_data)), "nt runtime data back");
    *res = o.hResource;
    return STATUS_SUCCESS;
}

/* the opener, in a child process. kind: g (global handle) n (NT handle value) s (name) */
static int child_main(char kind, const char *arg)
{
    char runtime[64] = {0};
    D3DKMT_HANDLE res = 0, alloc = 0;
    UINT64 size = 0;
    void *base = NULL;
    BYTE *content;
    NTSTATUS st;

    setup_device();
    if (kind == 'g')
    {
        st = open_global(strtoul(arg, NULL, 0), &res, &alloc, runtime);
        CHECK_ST(st, STATUS_SUCCESS, "child OpenResource2");
    }
    else
    {
        HANDLE nt = NULL;

        if (kind == 'n') nt = (HANDLE)(ULONG_PTR)strtoul(arg, NULL, 0);
        else
        {
            struct open_nt_from_name on = {0};
            OBJECT_ATTRIBUTES attr;
            UNICODE_STRING str;
            WCHAR name[128];

            MultiByteToWideChar(CP_ACP, 0, arg, -1, name, 128);
            pRtlInitUnicodeString(&str, name);
            InitializeObjectAttributes(&attr, &str, 0, NULL, NULL);
            on.dwDesiredAccess = GENERIC_ALL;
            on.pObjAttrib = &attr;
            CHECK_ST(pD3DKMTOpenNtHandleFromName(&on), STATUS_SUCCESS, "child OpenNtHandleFromName");
            nt = on.hNtHandle;
        }
        st = open_nt(nt, &res, runtime);
        CHECK_ST(st, STATUS_SUCCESS, "child OpenResourceFromNtHandle");
        alloc = res;
    }
    if (!st && (content = map_alloc(alloc, &size, &base)))
    {
        CHECK(size == CONTENT, "content size %llu", (unsigned long long)size);
        CHECK(!memcmp(content, "FROMPAR!", 8) && check_fill(content, CONTENT), "the parent's pixels are not there");
        memcpy(content, "FROMKID!", 8);
        UnmapViewOfFile(base);
    }
    if (res) destroy_resource(res);
    printf("CHILD %s checks %d failures %d\n", failures ? "FAIL" : "OK", checks, failures);
    return failures ? 1 : 0;
}

static int run_child(const char *args, BOOL inherit, char *out, size_t out_size)
{
    char cmd[512], exe[MAX_PATH];
    SECURITY_ATTRIBUTES sa = {sizeof(sa), NULL, TRUE};
    STARTUPINFOA si = {sizeof(si)};
    PROCESS_INFORMATION pi;
    HANDLE rd, wr;
    DWORD code = 99, n, total = 0;

    GetModuleFileNameA(NULL, exe, sizeof(exe));
    snprintf(cmd, sizeof(cmd), "\"%s\" %s", exe, args);
    CreatePipe(&rd, &wr, &sa, 0);
    SetHandleInformation(rd, HANDLE_FLAG_INHERIT, 0);
    si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdOutput = wr; si.hStdError = wr; si.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
    if (!CreateProcessA(NULL, cmd, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi)) { printf("FAIL  CreateProcess %lu\n", GetLastError()); failures++; return 98; }
    CloseHandle(wr);
    while (ReadFile(rd, out + total, out_size - 1 - total, &n, NULL) && n) total += n;
    out[total] = 0;
    WaitForSingleObject(pi.hProcess, 30000);
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hProcess); CloseHandle(pi.hThread); CloseHandle(rd);
    (void)inherit;
    return code;
}

static void test_validation(void)
{
    struct wine_kmt_alloc_data bad = {0x1234, 0, CONTENT}, empty = {WINE_KMT_ALLOC_MAGIC, 0, 0};
    D3DKMT_HANDLE res, alloc;
    UINT global;

    CHECK_ST(pD3DKMTCreateAllocation(NULL), ST_INVALID_PARAMETER, "CreateAllocation(NULL)");
    CHECK_ST(create_resource(0, NULL, 1, &res, &alloc, &global), ST_INVALID_PARAMETER, "memory without CreateShared");
    CHECK_ST(create_resource(1, &bad, 1, &res, &alloc, &global), ST_INVALID_PARAMETER, "private data of another driver");
    CHECK_ST(create_resource(1, &empty, 1, &res, &alloc, &global), ST_INVALID_PARAMETER, "no content");
    CHECK_ST(create_resource(1, NULL, 2, &res, &alloc, &global), ST_INVALID_PARAMETER, "two allocations");
}

static void test_same_process(void)
{
    D3DKMT_HANDLE res, alloc, ores, oalloc, ores2, oalloc2;
    char runtime[64];
    void *b1 = NULL, *b2 = NULL;
    BYTE *c1, *c2;
    UINT64 size = 0;
    UINT global;
    HANDLE nt = NULL;

    CHECK_ST(create_resource(1, NULL, 1, &res, &alloc, &global), STATUS_SUCCESS, "create");
    CHECK(is_global(global), "global handle %#x", global);
    /* a resource for global sharing is not shared by NT handle */
    CHECK_ST(pD3DKMTShareObjects(1, &res, NULL, GENERIC_ALL, &nt), ST_INVALID_PARAMETER, "ShareObjects of a global resource");
    c1 = map_alloc(alloc, &size, &b1);
    CHECK(c1 && size == CONTENT, "creator content size %llu", (unsigned long long)size);
    if (!c1) return;
    CHECK(c1[0] == 0 && c1[CONTENT - 1] == 0 && c1[777] == 0, "content starts zeroed");
    memcpy(c1, "FROMPAR!", 8);
    fill(c1, CONTENT);

    CHECK_ST(open_global(global, &ores, &oalloc, runtime), STATUS_SUCCESS, "OpenResource2 in the creating process");
    CHECK(ores != res && oalloc && oalloc != alloc, "the opener has handles of its own");
    c2 = map_alloc(oalloc, &size, &b2);
    CHECK(c2 && size == CONTENT, "opener content");
    if (c2)
    {
        CHECK(!memcmp(c2, "FROMPAR!", 8) && check_fill(c2, CONTENT), "the opener sees the pixels");
        c2[100] = 0x5a;
        CHECK(c1[100] == 0x5a, "a write through the opener reaches the creator");
    }
    UnmapViewOfFile(b1);
    destroy_resource(res);
    if (c2) CHECK(c2[100] == 0x5a, "the pixels live on for the opener");
    CHECK_ST(open_global(global, &ores2, &oalloc2, runtime), STATUS_SUCCESS, "the global handle works while the opener holds it");
    destroy_resource(ores2);
    if (b2) UnmapViewOfFile(b2);
    destroy_resource(ores);
    CHECK(open_global(global, &ores2, &oalloc2, runtime) != STATUS_SUCCESS, "the global handle is gone with the last resource");
}

int main(int argc, char **argv)
{
    D3DKMT_HANDLE res, alloc;
    UINT global;
    UINT64 size;
    void *base;
    BYTE *content;
    char out[4096], args[256];
    int code;

    setvbuf(stdout, NULL, _IONBF, 0);
    load();
    if (argc >= 3 && argv[1][0] == '-') return child_main(argv[1][1], argv[2]);
    setup_device();
    test_validation();
    test_same_process();

    /* global share handle, opened in another process */
    CHECK_ST(create_resource(1, NULL, 1, &res, &alloc, &global), STATUS_SUCCESS, "create global");
    if ((content = map_alloc(res, &size, &base)))
    {
        memcpy(content, "FROMPAR!", 8);
        fill(content, CONTENT);
        snprintf(args, sizeof(args), "-g %#x", global);
        code = run_child(args, FALSE, out, sizeof(out));
        printf("%s", out);
        CHECK(code == 0, "global child exit %d", code);
        CHECK(!memcmp(content, "FROMKID!", 8) && check_fill(content, CONTENT), "the child's write is not seen");
        UnmapViewOfFile(base);
    }
    destroy_resource(res);

    /* NT handle (CreateAllocation2), inherited by another process */
    {
        OBJECT_ATTRIBUTES attr;
        HANDLE nt = NULL;

        CHECK_ST(create_resource(1 | 2 | 4, NULL, 1, &res, &alloc, &global), STATUS_SUCCESS, "create NT resource");
        CHECK(!global, "an NT resource has no global handle");
        InitializeObjectAttributes(&attr, NULL, OBJ_INHERIT, NULL, NULL);
        CHECK_ST(pD3DKMTShareObjects(1, &res, &attr, GENERIC_ALL, &nt), STATUS_SUCCESS, "ShareObjects");
        CHECK(nt != NULL, "no handle");
        if (nt && (content = map_alloc(alloc, &size, &base)))
        {
            memcpy(content, "FROMPAR!", 8);
            fill(content, CONTENT);
            snprintf(args, sizeof(args), "-n %#lx", (unsigned long)(ULONG_PTR)nt);
            code = run_child(args, TRUE, out, sizeof(out));
            printf("%s", out);
            CHECK(code == 0, "NT child exit %d", code);
            CHECK(!memcmp(content, "FROMKID!", 8) && check_fill(content, CONTENT), "NT child's write is not seen");
            UnmapViewOfFile(base);
        }
        if (nt) CloseHandle(nt);
        destroy_resource(res);
    }

    /* a named NT handle, opened by its name in another process */
    {
        static const WCHAR nameW[] = L"\\BaseNamedObjects\\sg-gshared-kmt";
        OBJECT_ATTRIBUTES attr;
        UNICODE_STRING str;
        HANDLE nt = NULL;

        CHECK_ST(create_resource(1 | 2, NULL, 1, &res, &alloc, &global), STATUS_SUCCESS, "create named NT resource");
        pRtlInitUnicodeString(&str, nameW);
        InitializeObjectAttributes(&attr, &str, 0, NULL, NULL);
        CHECK_ST(pD3DKMTShareObjects(1, &res, &attr, GENERIC_ALL, &nt), STATUS_SUCCESS, "ShareObjects with a name");
        if (nt && (content = map_alloc(alloc, &size, &base)))
        {
            memcpy(content, "FROMPAR!", 8);
            fill(content, CONTENT);
            code = run_child("-s \\BaseNamedObjects\\sg-gshared-kmt", FALSE, out, sizeof(out));
            printf("%s", out);
            CHECK(code == 0, "named child exit %d", code);
            CHECK(!memcmp(content, "FROMKID!", 8) && check_fill(content, CONTENT), "named child's write is not seen");
            UnmapViewOfFile(base);
        }
        if (nt) CloseHandle(nt);
        destroy_resource(res);
    }

    printf("checks %d failures %d\n", checks, failures);
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures ? 1 : 0;
}
