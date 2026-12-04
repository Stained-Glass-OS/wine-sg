/* test/dllicon-gate.sh (patches/sg/8342): a .dll's icon (dllfile DefaultIcon = shell32 154, our page
 * with a cog) is not the blank file. Compares SHGetFileInfo's small icon for ".dll" (by attributes)
 * and for a real .dll with shell32's resources 154 and 1. */
#include <windows.h>
#include <shellapi.h>
#include <stdio.h>

static unsigned int icon_hash(HICON icon, int size)
{
    BITMAPINFO bi = {{ sizeof(BITMAPINFOHEADER), size, -size, 1, 32, BI_RGB }};
    DWORD *bits;
    unsigned int h = 2166136261u;
    int i;
    HDC dc = CreateCompatibleDC(0);
    HBITMAP bm = CreateDIBSection(dc, &bi, DIB_RGB_COLORS, (void **)&bits, 0, 0);

    SelectObject(dc, bm);
    for (i = 0; i < size * size; i++) bits[i] = 0x00ff00ff;
    DrawIconEx(dc, 0, 0, icon, size, size, 0, 0, DI_NORMAL);
    for (i = 0; i < size * size; i++) h = (h ^ (bits[i] & 0xf0f0f0)) * 16777619u;
    DeleteDC(dc);
    DeleteObject(bm);
    return h;
}

static unsigned int file_hash(const WCHAR *path, UINT extra, int size)
{
    SHFILEINFOW fi = { 0 };
    unsigned int h = 0;
    if (SHGetFileInfoW(path, FILE_ATTRIBUTE_NORMAL, &fi, sizeof(fi), SHGFI_ICON | SHGFI_SMALLICON | extra) && fi.hIcon)
    {
        h = icon_hash(fi.hIcon, size);
        DestroyIcon(fi.hIcon);
    }
    return h;
}

int main(void)
{
    WCHAR dll[MAX_PATH];
    HMODULE shell32 = LoadLibraryW(L"shell32.dll");
    int size = GetSystemMetrics(SM_CXSMICON);
    HICON lib = LoadImageW(shell32, MAKEINTRESOURCEW(154), IMAGE_ICON, size, size, 0);
    HICON blank = LoadImageW(shell32, MAKEINTRESOURCEW(1), IMAGE_ICON, size, size, 0);
    unsigned int hlib = lib ? icon_hash(lib, size) : 0, hblank = blank ? icon_hash(blank, size) : 1;
    unsigned int htype, hfile;
    int ok;

    GetSystemDirectoryW(dll, MAX_PATH);
    lstrcatW(dll, L"\\version.dll");
    htype = file_hash(L".dll", SHGFI_USEFILEATTRIBUTES, size);
    hfile = file_hash(dll, 0, size);
    printf("library %08x blank %08x .dll %08x version.dll %08x\n", hlib, hblank, htype, hfile);
    printf("%s  shell32's library icon (154) is not the blank file\n", hlib != hblank ? "PASS" : "FAIL");
    printf("%s  .dll by attributes has the library icon\n", htype == hlib ? "PASS" : "FAIL");
    printf("%s  a real .dll has the library icon\n", hfile == hlib ? "PASS" : "FAIL");
    ok = hlib != hblank && htype == hlib && hfile == hlib;
    printf("RESULT: %s\n", ok ? "PASS" : "FAIL");
    return 0;
}
