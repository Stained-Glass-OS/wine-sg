/* test/netcreds-gate.sh (patches/sg/8332): a computer that lists its shares to no guest.
 * "none": \\SERVER1 enumerated with no saved credential and no window; "saved": the same after a
 * credential for SERVER1 is saved in Credential Manager. Prints each share, then "count N". */
#define COBJMACROS
#include <windows.h>
#include <wincred.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <stdio.h>

int wmain(int argc, WCHAR **argv)
{
    ITEMIDLIST *pidl, *c; IShellFolder *desk, *f; IEnumIDList *e; STRRET s; WCHAR name[MAX_PATH];
    unsigned int n = 0;
    HRESULT hr;

    if (argc > 1 && !wcscmp(argv[1], L"saved"))
    {
        static WCHAR password[] = L"Win pass|1!";
        CREDENTIALW cred = { 0 };
        cred.Type = CRED_TYPE_DOMAIN_PASSWORD;
        cred.TargetName = (WCHAR *)L"SERVER1";
        cred.UserName = (WCHAR *)L"SERVER1\\winuser";
        cred.CredentialBlob = (BYTE *)password;
        cred.CredentialBlobSize = lstrlenW(password) * sizeof(WCHAR);
        cred.Persist = CRED_PERSIST_ENTERPRISE;
        printf("saved %d\n", CredWriteW(&cred, 0));
    }
    CoInitialize(NULL);
    SHGetDesktopFolder(&desk);
    if (FAILED(hr = SHParseDisplayName(L"\\\\SERVER1", NULL, &pidl, 0, NULL))) { printf("parse %08lx\n", hr); return 1; }
    if (FAILED(hr = IShellFolder_BindToObject(desk, pidl, NULL, &IID_IShellFolder, (void **)&f))) { printf("bind %08lx\n", hr); return 1; }
    if ((hr = IShellFolder_EnumObjects(f, NULL, SHCONTF_FOLDERS | SHCONTF_NONFOLDERS, &e)) != S_OK) { printf("enum %08lx\n", hr); return 1; }
    while (IEnumIDList_Next(e, 1, &c, NULL) == S_OK)
    {
        IShellFolder_GetDisplayNameOf(f, c, SHGDN_FORPARSING, &s); StrRetToBufW(&s, c, name, MAX_PATH);
        printf("share %ls\n", name);
        n++;
    }
    printf("count %u\n", n);
    return 0;
}
