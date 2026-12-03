/* test/drivetype-gate.sh (patches/sg/8325; ledger i1418): a drive's type name.
 * Prints "typename: X" (SHGetFileInfo SHGFI_TYPENAME of C:\), "thispc: X" (This PC's Type column for
 * C:, IShellFolder2::GetDetailsOf column 1), and "folder: X" (SHGFI_TYPENAME of C:\windows, unchanged). */
#define COBJMACROS
#include <windows.h>
#include <shlobj.h>
#include <shlwapi.h>
#include <stdio.h>

int main(void)
{
    SHFILEINFOW sfi = { 0 };
    IShellFolder *desktop, *mycomp;
    IShellFolder2 *mycomp2;
    LPITEMIDLIST pidl_mycomp, pidl_c;
    SHELLDETAILS sd;
    WCHAR buf[MAX_PATH] = L"?";

    CoInitialize(NULL);
    SHGetFileInfoW(L"C:\\", 0, &sfi, sizeof(sfi), SHGFI_TYPENAME);
    printf("typename: %ls\n", sfi.szTypeName);
    memset(&sfi, 0, sizeof(sfi));
    SHGetFileInfoW(L"C:\\windows", 0, &sfi, sizeof(sfi), SHGFI_TYPENAME);
    printf("folder: %ls\n", sfi.szTypeName);

    SHGetDesktopFolder(&desktop);
    SHGetSpecialFolderLocation(NULL, CSIDL_DRIVES, &pidl_mycomp);
    IShellFolder_BindToObject(desktop, pidl_mycomp, NULL, &IID_IShellFolder, (void **)&mycomp);
    IShellFolder_ParseDisplayName(mycomp, NULL, NULL, (WCHAR *)L"C:\\", NULL, &pidl_c, NULL);
    IShellFolder_QueryInterface(mycomp, &IID_IShellFolder2, (void **)&mycomp2);
    if (SUCCEEDED(IShellFolder2_GetDetailsOf(mycomp2, pidl_c, 1, &sd))) StrRetToBufW(&sd.str, pidl_c, buf, MAX_PATH);
    printf("thispc: %ls\n", buf);
    fflush(stdout);
    return 0;
}
