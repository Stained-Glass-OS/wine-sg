/* regsdpersist-probe: registry key security descriptors set by programs (test/regsdpersist-gate.sh,
 * patches/sg/8752). HKLM keys, 64-bit view.
 *   grant KEY      open KEY (created if missing) for WRITE_DAC and give it Steam's descriptor:
 *                  SYSTEM, Administrators and Users full (inherited by subkeys) -> "GRANT <error>"
 *   createsd KEY   create KEY (its parent existing) with that descriptor, NtCreateKey's object attributes
 *                  (kernelbase's RegCreateKeyEx does not pass security attributes on) -> "CREATESD <status>"
 *   write KEY      set a value in KEY (KEY_SET_VALUE) -> "WRITE <error>"
 *   setdacl KEY    give KEY that descriptor (RegSetKeySecurity) -> "SETDACL <error>"
 *   create KEY     create KEY with no descriptor of its own -> "CREATE <error>" */
#include <windows.h>
#include <sddl.h>
#include <aclapi.h>
#include <stdio.h>
#include <winternl.h>

NTSTATUS WINAPI NtCreateKey( HANDLE *, ACCESS_MASK, const OBJECT_ATTRIBUTES *, ULONG, const UNICODE_STRING *, ULONG, ULONG * );

static const WCHAR steam_sddl[] = L"D:P(A;CI;KA;;;SY)(A;CI;KA;;;BA)(A;CI;KA;;;BU)";

int wmain( int argc, WCHAR **argv )
{
    PSECURITY_DESCRIPTOR sd = NULL;
    HKEY key;
    LONG err;

    if (argc < 3) return 2;
    if (!ConvertStringSecurityDescriptorToSecurityDescriptorW( steam_sddl, SDDL_REVISION_1, &sd, NULL ))
    {
        printf( "SDDL %lu\n", GetLastError() );
        return 1;
    }
    if (!wcscmp( argv[1], L"grant" ))
    {
        BOOL present, defaulted;
        PACL dacl;
        err = RegCreateKeyExW( HKEY_LOCAL_MACHINE, argv[2], 0, NULL, 0, KEY_WOW64_64KEY | WRITE_DAC | KEY_READ,
                               NULL, &key, NULL );
        if (!err)
        {
            GetSecurityDescriptorDacl( sd, &present, &dacl, &defaulted );
            err = SetSecurityInfo( key, SE_REGISTRY_KEY, DACL_SECURITY_INFORMATION | PROTECTED_DACL_SECURITY_INFORMATION,
                                   NULL, NULL, dacl, NULL );
            RegCloseKey( key );
        }
        printf( "GRANT %ld\n", err );
    }
    else if (!wcscmp( argv[1], L"createsd" ))
    {
        WCHAR path[512];
        UNICODE_STRING name;
        OBJECT_ATTRIBUTES attr;
        HANDLE h;
        NTSTATUS status;
        swprintf( path, ARRAYSIZE(path), L"\\Registry\\Machine\\%ls", argv[2] );
        RtlInitUnicodeString( &name, path );
        InitializeObjectAttributes( &attr, &name, OBJ_CASE_INSENSITIVE, NULL, sd );
        status = NtCreateKey( &h, KEY_READ | KEY_WOW64_64KEY, &attr, 0, NULL, 0, NULL );
        if (!status) CloseHandle( h );
        printf( "CREATESD %lx\n", status );
    }
    else if (!wcscmp( argv[1], L"create" ))
    {
        err = RegCreateKeyExW( HKEY_LOCAL_MACHINE, argv[2], 0, NULL, 0, KEY_WOW64_64KEY | KEY_READ, NULL, &key, NULL );
        if (!err) RegCloseKey( key );
        printf( "CREATE %ld\n", err );
    }
    else if (!wcscmp( argv[1], L"write" ))
    {
        DWORD v = 1;
        err = RegOpenKeyExW( HKEY_LOCAL_MACHINE, argv[2], 0, KEY_WOW64_64KEY | KEY_SET_VALUE, &key );
        if (!err)
        {
            err = RegSetValueExW( key, L"SgProbe", 0, REG_DWORD, (BYTE *)&v, sizeof(v) );
            RegCloseKey( key );
        }
        printf( "WRITE %ld\n", err );
    }
    else if (!wcscmp( argv[1], L"setdacl" ))
    {
        err = RegOpenKeyExW( HKEY_LOCAL_MACHINE, argv[2], 0, KEY_WOW64_64KEY | WRITE_DAC, &key );
        if (!err)
        {
            err = RegSetKeySecurity( key, DACL_SECURITY_INFORMATION, sd );
            RegCloseKey( key );
        }
        printf( "SETDACL %ld\n", err );
    }
    LocalFree( sd );
    fflush( stdout );
    return 0;
}
