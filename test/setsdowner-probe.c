/* setsdowner-probe: who may be named an object's owner by NtSetSecurityObject (test/setsdowner-gate.sh,
 * patches/sg/8760). Keys in the 64-bit view; ROOT is HKLM or HKCU; SID is a string SID or an SDDL alias.
 *   create ROOT KEY            RegCreateKeyExW -> "CREATE <error>"
 *   setowner ROOT KEY SID [restore]   SetSecurityInfo(OWNER) on the key opened for WRITE_OWNER; with
 *                              "restore", SeRestorePrivilege is enabled first -> "SETOWNER <error> <adjust error>"
 *   owner ROOT KEY             the key's owner -> "OWNER <error> <sddl>"
 *   event SID [restore]        an unnamed event of its own: SetKernelObjectSecurity(OWNER) and the
 *                              owner it then has -> "EVENT <error> <sddl>"
 *   delete ROOT KEY            -> "DELETE <error>" */
#include <windows.h>
#include <sddl.h>
#include <aclapi.h>
#include <stdio.h>

static HKEY root_of( const WCHAR *s )
{
    return !wcsicmp( s, L"HKCU" ) ? HKEY_CURRENT_USER : HKEY_LOCAL_MACHINE;
}

static PSID sid_of( const WCHAR *s )
{
    PSECURITY_DESCRIPTOR sd;
    WCHAR sddl[256];
    BOOL defaulted;
    PSID sid = NULL;
    swprintf( sddl, ARRAYSIZE(sddl), L"O:%ls", s );
    if (ConvertStringSecurityDescriptorToSecurityDescriptorW( sddl, SDDL_REVISION_1, &sd, NULL ))
        GetSecurityDescriptorOwner( sd, &sid, &defaulted );
    return sid;
}

static DWORD enable_restore( void )
{
    HANDLE token;
    TOKEN_PRIVILEGES tp = { 1 };
    DWORD err;
    if (!OpenProcessToken( GetCurrentProcess(), TOKEN_ADJUST_PRIVILEGES | TOKEN_QUERY, &token )) return GetLastError();
    LookupPrivilegeValueW( NULL, L"SeRestorePrivilege", &tp.Privileges[0].Luid );
    tp.Privileges[0].Attributes = SE_PRIVILEGE_ENABLED;
    AdjustTokenPrivileges( token, FALSE, &tp, 0, NULL, NULL );
    err = GetLastError();
    CloseHandle( token );
    return err;
}

static const WCHAR *owner_str( HANDLE h, SE_OBJECT_TYPE type )
{
    PSECURITY_DESCRIPTOR sd = NULL;
    WCHAR *str = NULL;
    if (!GetSecurityInfo( h, type, OWNER_SECURITY_INFORMATION, NULL, NULL, NULL, NULL, &sd ))
        ConvertSecurityDescriptorToStringSecurityDescriptorW( sd, SDDL_REVISION_1, OWNER_SECURITY_INFORMATION, &str, NULL );
    return str ? str : L"-";
}

int wmain( int argc, WCHAR **argv )
{
    HKEY key;
    LONG err;

    if (argc >= 3 && !wcscmp( argv[1], L"event" ))
    {
        HANDLE ev = CreateEventW( NULL, TRUE, FALSE, NULL );
        DWORD adj = argc >= 4 ? enable_restore() : 0;
        SECURITY_DESCRIPTOR sd;
        InitializeSecurityDescriptor( &sd, SECURITY_DESCRIPTOR_REVISION );
        SetSecurityDescriptorOwner( &sd, sid_of( argv[2] ), FALSE );
        err = SetKernelObjectSecurity( ev, OWNER_SECURITY_INFORMATION, &sd ) ? 0 : GetLastError();
        printf( "EVENT %ld %ls %lu\n", err, owner_str( ev, SE_KERNEL_OBJECT ), adj );
        return 0;
    }
    if (argc < 4) return 2;
    if (!wcscmp( argv[1], L"create" ))
    {
        err = RegCreateKeyExW( root_of( argv[2] ), argv[3], 0, NULL, 0, KEY_WOW64_64KEY | KEY_READ, NULL, &key, NULL );
        if (!err) RegCloseKey( key );
        printf( "CREATE %ld\n", err );
    }
    else if (!wcscmp( argv[1], L"setowner" ) && argc >= 5)
    {
        DWORD adj = argc >= 6 ? enable_restore() : 0;
        err = RegOpenKeyExW( root_of( argv[2] ), argv[3], 0, KEY_WOW64_64KEY | WRITE_OWNER, &key );
        if (!err)
        {
            err = SetSecurityInfo( key, SE_REGISTRY_KEY, OWNER_SECURITY_INFORMATION, sid_of( argv[4] ), NULL, NULL, NULL );
            RegCloseKey( key );
        }
        printf( "SETOWNER %ld %lu\n", err, adj );
    }
    else if (!wcscmp( argv[1], L"owner" ))
    {
        err = RegOpenKeyExW( root_of( argv[2] ), argv[3], 0, KEY_WOW64_64KEY | READ_CONTROL, &key );
        printf( "OWNER %ld %ls\n", err, err ? L"-" : owner_str( key, SE_REGISTRY_KEY ) );
        if (!err) RegCloseKey( key );
    }
    else if (!wcscmp( argv[1], L"delete" ))
    {
        err = RegDeleteTreeW( root_of( argv[2] ), argv[3] );
        printf( "DELETE %ld\n", err );
    }
    else return 2;
    return 0;
}
