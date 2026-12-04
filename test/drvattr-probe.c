/* test/drvattr-gate.sh (patches/sg/8341): a drive's root asked by its attributes alone
 * (SHGFI_USEFILEATTRIBUTES, as WinDirStat asks) gets the drive's icon and type, as asked by the path. */
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>

int main(void)
{
    SHFILEINFOW real = { 0 }, attr = { 0 }, nodrive = { 0 };
    UINT fl = SHGFI_SYSICONINDEX | SHGFI_SMALLICON | SHGFI_TYPENAME;
    int ok1, ok2, ok3;

    CoInitialize(NULL);
    SHGetFileInfoW(L"C:\\", 0, &real, sizeof(real), fl);
    SHGetFileInfoW(L"C:\\", FILE_ATTRIBUTE_NORMAL, &attr, sizeof(attr), fl | SHGFI_USEFILEATTRIBUTES);
    SHGetFileInfoW(L"C:\\nothing-here.sgnone", FILE_ATTRIBUTE_NORMAL, &nodrive, sizeof(nodrive), fl | SHGFI_USEFILEATTRIBUTES);
    printf("by path: icon %d type '%ls'; by attributes: icon %d type '%ls'; a plain file: icon %d\n",
           real.iIcon, real.szTypeName, attr.iIcon, attr.szTypeName, nodrive.iIcon);
    ok1 = attr.iIcon == real.iIcon;
    ok2 = attr.iIcon != nodrive.iIcon;
    ok3 = !lstrcmpW(attr.szTypeName, real.szTypeName);
    printf("%s  C:\\ by attributes has the drive's icon\n", ok1 ? "PASS" : "FAIL");
    printf("%s  not a plain file's\n", ok2 ? "PASS" : "FAIL");
    printf("%s  and the drive's type name\n", ok3 ? "PASS" : "FAIL");
    printf("RESULT: %s\n", ok1 && ok2 && ok3 ? "PASS" : "FAIL");
    return 0;
}
