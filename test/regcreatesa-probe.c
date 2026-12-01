/* regcreatesa-probe: RegCreateKeyEx's lpSecurityAttributes (test/regcreatesa-gate.sh,
 * patches/sg/8620). Keys in the 64-bit view; ROOT is HKLM or HKCU.
 *   create ROOT KEY SDDL     RegCreateKeyExW(ROOT, KEY) with SECURITY_ATTRIBUTES{SDDL, inherit}
 *                            -> "CREATE <error> <disposition> <inheritable 0/1>"
 *   dacl ROOT KEY            the key's DACL as SDDL -> "DACL <error> <sddl>"
 *   owner ROOT KEY           the key's owner as SDDL -> "OWNER <error> <sddl>"
 *   write ROOT KEY           set a value in KEY (KEY_SET_VALUE) -> "WRITE <error>"
 *   read ROOT KEY            open KEY for KEY_READ -> "READ <error>"
 *   exists ROOT KEY          does KEY exist (opened for nothing more than READ_CONTROL... or not found)
 *                            -> "EXISTS <0/1>"
 *   delete ROOT KEY          delete KEY (and its subkeys) -> "DELETE <error>"
 *   whoami                   the token's user SID -> "USER <sid>" */
#include <windows.h>
#include <sddl.h>
#include <aclapi.h>
#include <stdio.h>

static HKEY root_of( const WCHAR *s )
{
    return !wcsicmp( s, L"HKCU" ) ? HKEY_CURRENT_USER : HKEY_LOCAL_MACHINE;
}

int wmain( int argc, WCHAR **argv )
{
    HKEY key;
    LONG err;

    if (argc >= 2 && !wcscmp( argv[1], L"whoami" ))
    {
        HANDLE token;
        char buf[256];
        DWORD len;
        WCHAR *str;
        OpenProcessToken( GetCurrentProcess(), TOKEN_QUERY, &token );
        GetTokenInformation( token, TokenUser, buf, sizeof(buf), &len );
        ConvertSidToStringSidW( ((TOKEN_USER *)buf)->User.Sid, &str );
        printf( "USER %ls\n", str );
        return 0;
    }
    if (argc < 4) return 2;
    if (!wcscmp( argv[1], L"create" ) && argc >= 5)
    {
        SECURITY_ATTRIBUTES sa = { sizeof(sa), NULL, TRUE };
        DWORD disp = 0, flags = 0;
        if (!ConvertStringSecurityDescriptorToSecurityDescriptorW( argv[4], SDDL_REVISION_1, &sa.lpSecurityDescriptor, NULL ))
        {
            printf( "SDDL %lu\n", GetLastError() );
            return 1;
        }
        err = RegCreateKeyExW( root_of( argv[2] ), argv[3], 0, NULL, 0, KEY_WOW64_64KEY | KEY_READ, &sa, &key, &disp );
        if (!err)
        {
            GetHandleInformation( key, &flags );
            RegCloseKey( key );
        }
        printf( "CREATE %ld %lu %d\n", err, disp, (flags & HANDLE_FLAG_INHERIT) ? 1 : 0 );
    }
    else if (!wcscmp( argv[1], L"dacl" ) || !wcscmp( argv[1], L"owner" ))
    {
        BOOL owner = !wcscmp( argv[1], L"owner" );
        SECURITY_INFORMATION si = owner ? OWNER_SECURITY_INFORMATION : DACL_SECURITY_INFORMATION;
        PSECURITY_DESCRIPTOR sd = NULL;
        WCHAR *str = NULL;
        err = RegOpenKeyExW( root_of( argv[2] ), argv[3], 0, KEY_WOW64_64KEY | READ_CONTROL, &key );
        if (!err)
        {
            err = GetSecurityInfo( key, SE_REGISTRY_KEY, si, NULL, NULL, NULL, NULL, &sd );
            if (!err) ConvertSecurityDescriptorToStringSecurityDescriptorW( sd, SDDL_REVISION_1, si, &str, NULL );
            RegCloseKey( key );
        }
        printf( "%s %ld %ls\n", owner ? "OWNER" : "DACL", err, str ? str : L"-" );
    }
    else if (!wcscmp( argv[1], L"write" ))
    {
        DWORD v = 1;
        err = RegOpenKeyExW( root_of( argv[2] ), argv[3], 0, KEY_WOW64_64KEY | KEY_SET_VALUE, &key );
        if (!err)
        {
            err = RegSetValueExW( key, L"Probe", 0, REG_DWORD, (BYTE *)&v, sizeof(v) );
            RegCloseKey( key );
        }
        printf( "WRITE %ld\n", err );
    }
    else if (!wcscmp( argv[1], L"read" ))
    {
        err = RegOpenKeyExW( root_of( argv[2] ), argv[3], 0, KEY_WOW64_64KEY | KEY_READ, &key );
        if (!err) RegCloseKey( key );
        printf( "READ %ld\n", err );
    }
    else if (!wcscmp( argv[1], L"exists" ))
    {
        /* the parent's subkey list: no access to the key itself is needed */
        WCHAR parent[512], *slash, name[256];
        DWORD i, n, found = 0;
        lstrcpynW( parent, argv[3], ARRAYSIZE(parent) );
        if ((slash = wcsrchr( parent, '\\' ))) *slash++ = 0;
        if (slash && !RegOpenKeyExW( root_of( argv[2] ), parent, 0, KEY_WOW64_64KEY | KEY_ENUMERATE_SUB_KEYS, &key ))
        {
            for (i = 0; n = ARRAYSIZE(name), !RegEnumKeyExW( key, i, name, &n, NULL, NULL, NULL, NULL ); i++)
                if (!wcsicmp( name, slash )) found = 1;
            RegCloseKey( key );
        }
        printf( "EXISTS %lu\n", found );
    }
    else if (!wcscmp( argv[1], L"delete" ))
    {
        err = RegDeleteTreeW( root_of( argv[2] ), argv[3] );
        printf( "DELETE %ld\n", err );
    }
    else return 2;
    return 0;
}
