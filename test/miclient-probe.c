/*
 * miclient-probe: the MI client API (mi.dll) as PowerShell's CIM layer
 * (Microsoft.Management.Infrastructure) calls it, over the local WMI.
 * The ABI is written out here as Microsoft documents it (mi.h), independently
 * of dlls/mi's own header, so a layout slip on either side shows.
 * Prints "check=value" lines and "RESULT: PASS|FAIL".
 * Stained Glass OS; our own code. LGPL-2.1-or-later.
 */
#define COBJMACROS
#include <windows.h>
#include <wbemcli.h>
#include <stdio.h>
#include <stddef.h>

typedef unsigned int MI_Uint32;
typedef unsigned char MI_Boolean;
typedef int MI_Result;
typedef unsigned int MI_Type;
enum { MI_BOOLEAN = 0, MI_UINT16 = 3, MI_UINT32 = 5, MI_SINT32 = 6, MI_UINT64 = 7, MI_DATETIME = 12, MI_STRING = 13,
       MI_REFERENCE = 14, MI_INSTANCE = 15 };
enum { MI_RESULT_OK = 0, MI_RESULT_INVALID_CLASS = 5, MI_RESULT_NOT_SUPPORTED = 7 };
#define MI_FLAG_KEY  (1 << 12)
#define MI_FLAG_IN   (1 << 13)
#define MI_FLAG_OUT  (1 << 14)
#define MI_FLAG_NULL (1 << 29)
#define MI_OPERATIONFLAGS_MANUAL_ACK_RESULTS 1

typedef struct { MI_Uint32 year, month, day, hour, minute, second, microseconds; int utc; } MI_Timestamp;
typedef struct { MI_Uint32 isTimestamp; union { MI_Timestamp timestamp; MI_Uint32 interval[8]; } u; } MI_Datetime;
typedef struct MI_Instance MI_Instance;
typedef union
{
    MI_Boolean boolean; unsigned short uint16; MI_Uint32 uint32; int sint32; unsigned __int64 uint64;
    MI_Datetime datetime; WCHAR *string; MI_Instance *instance; MI_Instance *reference;
    struct { void *data; MI_Uint32 size; } array;
} MI_Value;

typedef void *slot;
struct MI_InstanceFT
{
    slot Clone, Destruct;
    MI_Result (WINAPI *Delete)( MI_Instance * );
    slot IsA;
    MI_Result (WINAPI *GetClassName)( const MI_Instance *, const WCHAR ** );
    slot SetNameSpace, GetNameSpace;
    MI_Result (WINAPI *GetElementCount)( const MI_Instance *, MI_Uint32 * );
    MI_Result (WINAPI *AddElement)( MI_Instance *, const WCHAR *, const MI_Value *, MI_Type, MI_Uint32 );
    slot SetElement, SetElementAt;
    MI_Result (WINAPI *GetElement)( const MI_Instance *, const WCHAR *, MI_Value *, MI_Type *, MI_Uint32 *, MI_Uint32 * );
    slot GetElementAt, ClearElement, ClearElementAt, GetServerName, SetServerName, GetClass;
};
struct MI_Instance { const struct MI_InstanceFT *ft; const void *classDecl; const WCHAR *serverName, *nameSpace; ptrdiff_t reserved[4]; };

typedef struct { unsigned __int64 reserved1; ptrdiff_t reserved2; const void *ft; } MI_Handle;
typedef struct MI_Class MI_Class;
struct MI_ParameterSetFT
{
    MI_Result (WINAPI *GetMethodReturnType)( const MI_Handle *, MI_Type *, MI_Handle * );
    MI_Result (WINAPI *GetParameterCount)( const MI_Handle *, MI_Uint32 * );
    MI_Result (WINAPI *GetParameterAt)( const MI_Handle *, MI_Uint32, const WCHAR **, MI_Type *, WCHAR **, MI_Handle * );
    slot GetParameter;
};
struct MI_QualifierSetFT
{
    MI_Result (WINAPI *GetQualifierCount)( const MI_Handle *, MI_Uint32 * );
    slot GetQualifierAt;
    MI_Result (WINAPI *GetQualifier)( const MI_Handle *, const WCHAR *, MI_Type *, MI_Uint32 *, MI_Value *, MI_Uint32 * );
};
struct MI_ClassFT
{
    MI_Result (WINAPI *GetClassName)( const MI_Class *, const WCHAR ** );
    slot GetNameSpace, GetServerName;
    MI_Result (WINAPI *GetElementCount)( const MI_Class *, MI_Uint32 * );
    MI_Result (WINAPI *GetElement)( const MI_Class *, const WCHAR *, MI_Value *, MI_Boolean *, MI_Type *, WCHAR **,
                                    MI_Handle *, MI_Uint32 *, MI_Uint32 * );
    slot GetElementAt, GetClassQualifierSet;
    MI_Result (WINAPI *GetMethodCount)( const MI_Class *, MI_Uint32 * );
    slot GetMethodAt;
    MI_Result (WINAPI *GetMethod)( const MI_Class *, const WCHAR *, MI_Handle *, MI_Handle *, MI_Uint32 * );
    slot GetParentClassName, GetParentClass, Delete, Clone;
};
struct MI_Class { const struct MI_ClassFT *ft; const void *classDecl; const WCHAR *namespaceName, *serverName; ptrdiff_t reserved[4]; };

typedef struct
{
    void *callbackContext;
    slot promptUser, writeError, writeMessage, writeProgress;
    void (WINAPI *instanceResult)( MI_Handle *, void *, const MI_Instance *, MI_Boolean, MI_Result, const WCHAR *,
                                   const MI_Instance *, MI_Result (WINAPI *)( MI_Handle * ) );
    slot indicationResult;
    void (WINAPI *classResult)( MI_Handle *, void *, const MI_Class *, MI_Boolean, MI_Result, const WCHAR *,
                                const MI_Instance *, MI_Result (WINAPI *)( MI_Handle * ) );
    slot streamedParameterResult;
} MI_OperationCallbacks;

struct MI_ApplicationFT
{
    MI_Result (WINAPI *Close)( MI_Handle * );
    MI_Result (WINAPI *NewSession)( MI_Handle *, const WCHAR *, const WCHAR *, void *, void *, MI_Instance **, MI_Handle * );
    slot NewHostedProvider;
    MI_Result (WINAPI *NewInstance)( MI_Handle *, const WCHAR *, const void *, MI_Instance ** );
    slot NewDestinationOptions, NewOperationOptions, NewSubscriptionDeliveryOptions, NewSerializer, NewDeserializer,
         NewInstanceFromClass, NewClass;
};
struct MI_SessionFT
{
    MI_Result (WINAPI *Close)( MI_Handle *, void *, void (WINAPI *)( void * ) );
    slot GetApplication;
    void (WINAPI *GetInstance)( MI_Handle *, MI_Uint32, void *, const WCHAR *, const MI_Instance *, MI_OperationCallbacks *,
                                MI_Handle * );
    slot ModifyInstance, CreateInstance, DeleteInstance;
    void (WINAPI *Invoke)( MI_Handle *, MI_Uint32, void *, const WCHAR *, const WCHAR *, const WCHAR *, const MI_Instance *,
                           const MI_Instance *, MI_OperationCallbacks *, MI_Handle * );
    void (WINAPI *EnumerateInstances)( MI_Handle *, MI_Uint32, void *, const WCHAR *, const WCHAR *, MI_Boolean,
                                       MI_OperationCallbacks *, MI_Handle * );
    void (WINAPI *QueryInstances)( MI_Handle *, MI_Uint32, void *, const WCHAR *, const WCHAR *, const WCHAR *,
                                   MI_OperationCallbacks *, MI_Handle * );
    slot AssociatorInstances, ReferenceInstances, Subscribe;
    void (WINAPI *GetClass)( MI_Handle *, MI_Uint32, void *, const WCHAR *, const WCHAR *, MI_OperationCallbacks *,
                             MI_Handle * );
    slot EnumerateClasses, TestConnection;
};
struct MI_OperationFT
{
    MI_Result (WINAPI *Close)( MI_Handle * );
    slot Cancel, GetSession;
    MI_Result (WINAPI *GetInstance)( MI_Handle *, const MI_Instance **, MI_Boolean *, MI_Result *, const WCHAR **,
                                     const MI_Instance ** );
    slot GetIndication;
    MI_Result (WINAPI *GetClass)( MI_Handle *, const MI_Class **, MI_Boolean *, MI_Result *, const WCHAR **,
                                  const MI_Instance ** );
};

#define APP(a)  ((const struct MI_ApplicationFT *)(a)->ft)
#define SESS(s) ((const struct MI_SessionFT *)(s)->ft)
#define OP(o)   ((const struct MI_OperationFT *)(o)->ft)

static int failures;
static void check( const char *name, int ok, const char *fmt, ... )
{
    va_list args;
    printf( "%s=%s", name, ok ? "ok" : "FAIL" );
    if (fmt) { printf( " (" ); va_start( args, fmt ); vprintf( fmt, args ); va_end( args ); printf( ")" ); }
    printf( "\n" );
    fflush( stdout );
    if (!ok) failures++;
}

static MI_Handle app, session;

/* pull: every instance of an operation; the property NAME of the first as a string (or number) */
static int pull_all( MI_Handle *op, MI_Result *final, const WCHAR *name, WCHAR *first, MI_Type *type, MI_Uint32 *flags,
                     MI_Value *copy )
{
    const MI_Instance *inst;
    MI_Boolean more = TRUE;
    const WCHAR *err;
    const MI_Instance *details;
    int n = 0;

    if (first) first[0] = 0;
    while (more)
    {
        MI_Result res = 0;
        if (OP(op)->GetInstance( op, &inst, &more, &res, &err, &details )) break;
        if (inst)
        {
            MI_Value v; MI_Type t; MI_Uint32 f;
            if (!n && name && !inst->ft->GetElement( inst, name, &v, &t, &f, NULL ))
            {
                if (type) *type = t;
                if (flags) *flags = f;
                if (copy) *copy = v;
                if (first && t == MI_STRING && !(f & MI_FLAG_NULL)) lstrcpynW( first, v.string, 256 );
            }
            n++;
        }
        if (!more) *final = res;
    }
    OP(op)->Close( op );
    return n;
}

/* push, with manual acknowledgement */
static struct
{
    LONG calls, instances, final_seen;
    MI_Result result;
    HANDLE done;
} push;

static DWORD WINAPI ack_later( void *arg )
{
    MI_Result (WINAPI *ack)( MI_Handle * ) = ((void **)arg)[0];
    MI_Handle *op = ((void **)arg)[1];
    Sleep( 20 );
    ack( op );
    return 0;
}

static void WINAPI push_result( MI_Handle *op, void *ctx, const MI_Instance *inst, MI_Boolean more, MI_Result result,
                                const WCHAR *err, const MI_Instance *details, MI_Result (WINAPI *ack)( MI_Handle * ) )
{
    static void *args[2];
    InterlockedIncrement( &push.calls );
    if (inst) InterlockedIncrement( &push.instances );
    if (!more)
    {
        push.final_seen = 1;
        push.result = result;
        SetEvent( push.done );
    }
    if (ack)
    {
        /* acknowledged from another thread, a little later: the next result must wait for it */
        args[0] = ack; args[1] = op;
        CloseHandle( CreateThread( NULL, 0, ack_later, args, 0, NULL ) );
    }
}

int main( int argc, char **argv )
{
    MI_Result (WINAPI *init)( MI_Uint32, const WCHAR *, MI_Instance **, MI_Handle * );
    HMODULE mod = LoadLibraryA( "mi.dll" );
    MI_Handle op, bad;
    MI_Instance *ext = NULL, *keys = NULL, *params = NULL;
    MI_Result res, final;
    WCHAR first[256];
    MI_Type type;
    MI_Uint32 flags, count;
    MI_Value v;
    int n;

    check( "load", mod != NULL, "error %lu", GetLastError() );
    if (!mod) goto done;
    init = (void *)GetProcAddress( mod, "MI_Application_InitializeV1" );
    check( "export", init != NULL, NULL );
    check( "export_ft", GetProcAddress( mod, "mi_clientFT_V1" ) != NULL, NULL );
    if (!init) goto done;
    res = init( 0, L"miclient-probe", &ext, &app );
    check( "application", res == MI_RESULT_OK && app.ft, "result %d", res );
    if (res) goto done;

    res = APP(&app)->NewSession( &app, NULL, L"otherhost.example", NULL, NULL, &ext, &bad );
    check( "remote_refused", res == MI_RESULT_NOT_SUPPORTED, "result %d", res );
    if (ext) ext->ft->Delete( ext );
    res = APP(&app)->NewSession( &app, NULL, NULL, NULL, NULL, NULL, &session );
    check( "session", res == MI_RESULT_OK, "result %d", res );
    if (res) goto done;

    /* Get-CimInstance Win32_OperatingSystem */
    SESS(&session)->EnumerateInstances( &session, 0, NULL, L"root/cimv2", L"Win32_OperatingSystem", FALSE, NULL, &op );
    final = -1;
    n = pull_all( &op, &final, L"Caption", first, &type, &flags, NULL );
    check( "os_enumerate", n == 1 && final == MI_RESULT_OK, "%d instance(s), result %d", n, final );
    check( "os_caption", type == MI_STRING && first[0], "%ls", first );
    SESS(&session)->EnumerateInstances( &session, 0, NULL, L"root\\cimv2", L"Win32_OperatingSystem", FALSE, NULL, &op );
    n = pull_all( &op, &final, L"LastBootUpTime", NULL, &type, &flags, &v );
    check( "os_boottime", type == MI_DATETIME && v.datetime.isTimestamp && v.datetime.u.timestamp.year >= 2000,
           "type %u year %u", type, v.datetime.u.timestamp.year );
    SESS(&session)->EnumerateInstances( &session, 0, NULL, L"root\\cimv2", L"Win32_OperatingSystem", FALSE, NULL, &op );
    n = pull_all( &op, &final, L"TotalVisibleMemorySize", NULL, &type, &flags, &v );
    check( "os_memory_uint64", type == MI_UINT64 && v.uint64 > 1024, "type %u value %I64u", type, v.uint64 );

    /* Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" */
    SESS(&session)->QueryInstances( &session, 0, NULL, L"root/cimv2", L"WQL",
                                    L"SELECT * FROM Win32_LogicalDisk WHERE DriveType=3", NULL, &op );
    n = pull_all( &op, &final, L"DeviceID", first, &type, &flags, NULL );
    check( "fixed_disks", n >= 1 && final == MI_RESULT_OK && first[1] == ':', "%d, first %ls", n, first );
    check( "deviceid_key", (flags & MI_FLAG_KEY) != 0, "flags %#x", flags );

    /* Get-CimInstance Win32_NoSuchClass: an error, not an empty answer */
    SESS(&session)->EnumerateInstances( &session, 0, NULL, L"root/cimv2", L"Win32_NoSuchClass", FALSE, NULL, &op );
    n = pull_all( &op, &final, NULL, NULL, NULL, NULL, NULL );
    check( "invalid_class", n == 0 && final == MI_RESULT_INVALID_CLASS, "%d, result %d", n, final );

    /* a refresh: GetInstance from the keys */
    APP(&app)->NewInstance( &app, L"Win32_LogicalDisk", NULL, &keys );
    v.string = (WCHAR *)L"C:";
    keys->ft->AddElement( keys, L"DeviceID", &v, MI_STRING, MI_FLAG_KEY );
    SESS(&session)->GetInstance( &session, 0, NULL, L"root/cimv2", keys, NULL, &op );
    n = pull_all( &op, &final, L"Size", NULL, &type, &flags, &v );
    check( "get_instance", n == 1 && final == MI_RESULT_OK && type == MI_UINT64 && v.uint64 > 0,
           "%d, result %d, size %I64u", n, final, v.uint64 );
    keys->ft->Delete( keys );

    /* Get-CimClass Win32_Process */
    {
        const MI_Class *klass = NULL;
        MI_Boolean more = TRUE;
        const WCHAR *err;
        const MI_Instance *details;
        MI_Handle quals, params_set;

        SESS(&session)->GetClass( &session, 0, NULL, L"root/cimv2", L"Win32_Process", NULL, &op );
        res = OP(&op)->GetClass( &op, &klass, &more, &final, &err, &details );
        check( "get_class", !res && klass && final == MI_RESULT_OK, "result %d", final );
        if (klass)
        {
            const WCHAR *name = NULL;
            MI_Uint32 methods = 0, pcount = 0, i, outs = 0;
            klass->ft->GetClassName( klass, &name );
            klass->ft->GetElementCount( klass, &count );
            klass->ft->GetMethodCount( klass, &methods );
            check( "class_shape", name && !lstrcmpW( name, L"Win32_Process" ) && count > 10 && methods >= 2,
                   "%ls, %u properties, %u methods", name, count, methods );
            res = klass->ft->GetElement( klass, L"Handle", NULL, NULL, &type, NULL, &quals, &flags, NULL );
            check( "class_key", !res && (flags & MI_FLAG_KEY) && type == MI_STRING, "flags %#x type %u", flags, type );
            res = klass->ft->GetMethod( klass, L"GetOwner", &quals, &params_set, NULL );
            if (!res)
            {
                const struct MI_ParameterSetFT *ps = params_set.ft;
                ps->GetParameterCount( &params_set, &pcount );
                for (i = 0; i < pcount; i++)
                {
                    const WCHAR *pname; WCHAR *ref; MI_Handle pq;
                    if (!ps->GetParameterAt( &params_set, i, &pname, &type, &ref, &pq ) && !lstrcmpiW( pname, L"User" ))
                        outs++;
                }
            }
            check( "class_method", !res && pcount >= 2 && outs == 1, "result %d, %u parameters", res, pcount );
        }
        OP(&op)->Close( &op );
    }

    /* Invoke-CimMethod: StdRegProv.GetStringValue */
    APP(&app)->NewInstance( &app, L"__PARAMETERS", NULL, &params );
    v.uint32 = 0x80000002;
    params->ft->AddElement( params, L"hDefKey", &v, MI_UINT32, MI_FLAG_IN );
    v.string = (WCHAR *)L"Software\\Microsoft\\Windows NT\\CurrentVersion";
    params->ft->AddElement( params, L"sSubKeyName", &v, MI_STRING, MI_FLAG_IN );
    v.string = (WCHAR *)L"CurrentBuildNumber";
    params->ft->AddElement( params, L"sValueName", &v, MI_STRING, MI_FLAG_IN );
    SESS(&session)->Invoke( &session, 0, NULL, L"root/cimv2", L"StdRegProv", L"GetStringValue", NULL, params, NULL, &op );
    n = pull_all( &op, &final, L"sValue", first, &type, &flags, NULL );
    check( "invoke", n == 1 && final == MI_RESULT_OK && first[0] >= '0' && first[0] <= '9', "result %d, %ls", final, first );
    params->ft->Delete( params );

    /* push, manual acknowledgement: every result, one at a time, then the final one */
    {
        MI_OperationCallbacks cb = { 0 };
        push.done = CreateEventW( NULL, TRUE, FALSE, NULL );
        cb.instanceResult = push_result;
        SESS(&session)->EnumerateInstances( &session, MI_OPERATIONFLAGS_MANUAL_ACK_RESULTS, NULL, L"root/cimv2",
                                            L"Win32_LogicalDisk", FALSE, &cb, &op );
        res = WaitForSingleObject( push.done, 30000 );
        check( "push", res == WAIT_OBJECT_0 && push.final_seen && push.result == MI_RESULT_OK && push.instances >= 1,
               "%ld calls, %ld instances, result %d", push.calls, push.instances, push.result );
        OP(&op)->Close( &op );
    }

    /* a script's own WMI object (a WbemScripting one, say) on this thread, held across an operation:
     * wbemprox keeps its table locked to this thread, so the operation must not wait for it elsewhere */
    {
        IWbemLocator *locator = NULL;
        IWbemServices *services = NULL;
        IEnumWbemClassObject *iter = NULL;
        IWbemClassObject *held = NULL;
        MI_OperationCallbacks cb = { 0 };
        ULONG got = 0;

        CoInitializeEx( NULL, COINIT_MULTITHREADED );
        CoCreateInstance( &CLSID_WbemLocator, NULL, CLSCTX_INPROC_SERVER, &IID_IWbemLocator, (void **)&locator );
        if (locator) IWbemLocator_ConnectServer( locator, SysAllocString( L"root\\cimv2" ), NULL, NULL, NULL, 0, NULL, NULL, &services );
        if (services) IWbemServices_CreateInstanceEnum( services, SysAllocString( L"Win32_LogicalDisk" ), 0, NULL, &iter );
        if (iter) IEnumWbemClassObject_Next( iter, WBEM_INFINITE, 1, &held, &got );
        ResetEvent( push.done );
        push.calls = push.instances = push.final_seen = 0;
        cb.instanceResult = push_result;
        SESS(&session)->EnumerateInstances( &session, 0, NULL, L"root/cimv2", L"Win32_LogicalDisk", FALSE, &cb, &op );
        res = WaitForSingleObject( push.done, 20000 );
        check( "held_wmi_object", held && res == WAIT_OBJECT_0 && push.instances >= 1, "held %p, wait %d, %ld instances",
               held, res, push.instances );
        if (res == WAIT_OBJECT_0) OP(&op)->Close( &op );
        else { printf( "RESULT: FAIL\n" ); fflush( stdout ); ExitProcess( 1 ); }  /* deadlocked: no clean close */
        if (held) IWbemClassObject_Release( held );
        if (iter) IEnumWbemClassObject_Release( iter );
        if (services) IWbemServices_Release( services );
        if (locator) IWbemLocator_Release( locator );
    }

    SESS(&session)->Close( &session, NULL, NULL );
    APP(&app)->Close( &app );
done:
    printf( "RESULT: %s\n", failures ? "FAIL" : "PASS" );
    return failures ? 1 : 0;
}
