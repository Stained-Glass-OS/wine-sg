/* test/mydocpath-gate.sh (patches/sg/8344): a folder's own path has no trailing backslash. */
#define COBJMACROS
#include <windows.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <stdio.h>

int main(void)
{
    WCHAR want[MAX_PATH], got[MAX_PATH], root[MAX_PATH] = L"", self[MAX_PATH] = L"";
    LPITEMIDLIST pidl;
    IShellFolder *desktop, *win;
    STRRET sr;
    int ok1, ok2, ok3;

    CoInitialize(NULL);
    SHGetFolderPathW(NULL, CSIDL_PERSONAL, NULL, 0, want);
    got[0] = 0;
    if (SUCCEEDED(SHGetSpecialFolderLocation(NULL, CSIDL_PERSONAL, &pidl))) SHGetPathFromIDListW(pidl, got);
    if (SUCCEEDED(SHParseDisplayName(L"C:\\", NULL, &pidl, 0, NULL))) SHGetPathFromIDListW(pidl, root);
    SHGetDesktopFolder(&desktop);
    if (SUCCEEDED(SHParseDisplayName(L"C:\\windows", NULL, &pidl, 0, NULL)) &&
        SUCCEEDED(IShellFolder_BindToObject(desktop, pidl, NULL, &IID_IShellFolder, (void **)&win)))
    {
        ITEMIDLIST empty = { { 0 } };
        WCHAR *s;
        if (SUCCEEDED(IShellFolder_GetDisplayNameOf(win, &empty, SHGDN_FORPARSING, &sr)) &&
            SUCCEEDED(StrRetToStrW(&sr, &empty, &s))) { lstrcpynW(self, s, MAX_PATH); CoTaskMemFree(s); }
    }
    printf("documents '%ls' (SHGetFolderPath '%ls'); root '%ls'; C:\\windows itself '%ls'\n", got, want, root, self);
    ok1 = !lstrcmpiW(got, want);
    ok2 = !lstrcmpiW(root, L"C:\\");
    ok3 = !lstrcmpiW(self, L"C:\\windows");
    printf("%s  My Documents' item gives the folder's path, no trailing backslash\n", ok1 ? "PASS" : "FAIL");
    printf("%s  a drive's root keeps its backslash\n", ok2 ? "PASS" : "FAIL");
    printf("%s  a folder's own parsing name has no trailing backslash\n", ok3 ? "PASS" : "FAIL");
    printf("RESULT: %s\n", ok1 && ok2 && ok3 ? "PASS" : "FAIL");
    return 0;
}
