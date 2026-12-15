/* tokenclaims-probe: the claim and device-group classes of
 * GetTokenInformation (8387), for test/tokenclaims-gate.sh. .NET's
 * WindowsIdentity.Claims asks for TokenUserClaimAttributes,
 * TokenDeviceClaimAttributes, TokenDeviceGroups and
 * TokenRestrictedDeviceGroups; Wine answered ERROR_INVALID_FUNCTION and .NET
 * threw a SecurityException ("Invalid function": Bulk Crap Uninstaller never
 * started). A token of this machine's own logon has no claims and no device
 * groups: each is an empty list. Prints name=value lines.
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <stdio.h>

static void check(HANDLE token, TOKEN_INFORMATION_CLASS cls, const char *name, int groups)
{
    BYTE buf[256];
    DWORD len = 0, err;
    BOOL ok;

    SetLastError(0xdeadbeef);
    ok = GetTokenInformation(token, cls, NULL, 0, &len);
    err = GetLastError();
    printf("%s_size=%d (%d %lu %lu)\n", name, !ok && err == ERROR_INSUFFICIENT_BUFFER && len && len <= sizeof(buf), ok, err, len);
    memset(buf, 0xcc, sizeof(buf));
    ok = GetTokenInformation(token, cls, buf, sizeof(buf), &len);
    err = GetLastError();
    if (groups)
        printf("%s_empty=%d (%d %lu count %lu)\n", name, ok && ((TOKEN_GROUPS *)buf)->GroupCount == 0, ok, ok ? 0 : err,
               ((TOKEN_GROUPS *)buf)->GroupCount);
    else
    {
        CLAIM_SECURITY_ATTRIBUTES_INFORMATION *c = (CLAIM_SECURITY_ATTRIBUTES_INFORMATION *)buf;
        printf("%s_empty=%d (%d %lu version %u count %lu)\n", name, ok && c->Version == 1 && c->AttributeCount == 0,
               ok, ok ? 0 : err, c->Version, c->AttributeCount);
    }
}

int main(void)
{
    HANDLE token;
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token)) { printf("token=0\n"); return 1; }
    check(token, TokenUserClaimAttributes, "userclaims", 0);
    check(token, TokenDeviceClaimAttributes, "deviceclaims", 0);
    check(token, TokenDeviceGroups, "devicegroups", 1);
    check(token, TokenRestrictedDeviceGroups, "restricteddevicegroups", 1);
    printf("done=1\n");
    return 0;
}
