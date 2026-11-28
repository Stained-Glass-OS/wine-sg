/* test/allservices-gate.sh's probe (8554): "NT SERVICE\ALL SERVICES" (S-1-5-80-0) both ways, and as a
 * named trustee in an ACL, as WiX's SecureObjects (MariaDB Server's MSI) uses it.
 *   Name=<0|1> <sid> <domain> <use>       LookupAccountNameW("NT SERVICE\ALL SERVICES")
 *   Bare=<0|1> <sid>                      LookupAccountNameW("ALL SERVICES")
 *   Sid=<0|1> <account> <domain> <use>    LookupAccountSidW(S-1-5-80-0)
 *   Acl=<error>                           SetEntriesInAclW with the trustee by name
 *   Other=<0|1>                           LookupAccountNameW("NT SERVICE\NoSuchThing")
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <sddl.h>
#include <aclapi.h>
#include <stdio.h>

int main( void )
{
    BYTE sid[SECURITY_MAX_SID_SIZE];
    WCHAR dom[64], acc[64], *str = NULL;
    DWORD cb = sizeof(sid), cd = 64, ca = 64, err;
    SID_NAME_USE use = 0;
    PSID s2 = NULL;
    EXPLICIT_ACCESSW ea;
    PACL acl = NULL;
    BOOL ok;

    setvbuf( stdout, NULL, _IONBF, 0 );
    ok = LookupAccountNameW( NULL, L"NT SERVICE\\ALL SERVICES", sid, &cb, dom, &cd, &use );
    if (ok) ConvertSidToStringSidW( sid, &str );
    printf( "Name=%d %ls %ls %d\n", ok, ok && str ? str : L"-", ok ? dom : L"-", use );
    cb = sizeof(sid); cd = 64;
    ok = LookupAccountNameW( NULL, L"ALL SERVICES", sid, &cb, dom, &cd, &use );
    if (str) { LocalFree( str ); str = NULL; }
    if (ok) ConvertSidToStringSidW( sid, &str );
    printf( "Bare=%d %ls\n", ok, ok && str ? str : L"-" );
    ConvertStringSidToSidW( L"S-1-5-80-0", &s2 );
    cd = 64; use = 0;
    ok = LookupAccountSidW( NULL, s2, acc, &ca, dom, &cd, &use );
    printf( "Sid=%d %ls %ls %d\n", ok, ok ? acc : L"-", ok ? dom : L"-", use );
    memset( &ea, 0, sizeof(ea) );
    ea.grfAccessPermissions = GENERIC_READ;
    ea.grfAccessMode = GRANT_ACCESS;
    ea.Trustee.TrusteeForm = TRUSTEE_IS_NAME;
    ea.Trustee.ptstrName = (WCHAR *)L"NT SERVICE\\ALL SERVICES";
    err = SetEntriesInAclW( 1, &ea, NULL, &acl );
    printf( "Acl=%lu\n", err );
    cb = sizeof(sid); cd = 64;
    ok = LookupAccountNameW( NULL, L"NT SERVICE\\NoSuchThing", sid, &cb, dom, &cd, &use );
    printf( "Other=%d\n", ok );
    return 0;
}
