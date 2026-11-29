/* sidlasterr-probe (wine-sg 8153): ConvertStringSidToSid leaves ERROR_SUCCESS on success.
 * Prints "KEY value" lines: what Node.js's MSI custom action GetLocalizedUserNames does, with
 * WiX's ExitOnLastError after each call (a GlobalFindAtom miss before it leaves 2). */
#include <windows.h>
#include <sddl.h>
#include <stdio.h>

int main(void)
{
    WCHAR user[256], dom[256];
    DWORD un = ARRAYSIZE(user), dn = ARRAYSIZE(dom);
    SID_NAME_USE use;
    PSID sid = NULL, sida = NULL;
    BOOL r;

    GlobalFindAtomW( L"WcaVerboseLogging" );
    printf( "atom-miss %lu\n", GetLastError() );
    r = ConvertStringSidToSidW( L"S-1-5-11", &sid );
    printf( "convert-w %d %lu\n", r, GetLastError() );
    SetLastError( 1234 );
    r = ConvertStringSidToSidA( "S-1-5-32-544", &sida );
    printf( "convert-a %d %lu\n", r, GetLastError() );
    SetLastError( 1234 );
    r = ConvertStringSidToSidW( L"S-1-5-X", &sida );
    printf( "convert-bad %d %lu\n", r, GetLastError() );
    SetLastError( 1234 );
    r = LookupAccountSidW( NULL, sid, user, &un, dom, &dn, &use );
    printf( "lookup %d %lu %ls\n", r, GetLastError(), user );
    return 0;
}
