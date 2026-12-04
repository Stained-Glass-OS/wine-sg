/* test/exeicon-gate.sh (patches/sg/8340): the icon of a program with no icon of its own. Compares
 * the pixels of SHGetFileInfo's small icon for this (icon-less) probe with shell32's application
 * icon (resource 3) and its blank file (resource 1). */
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

int main(void)
{
    WCHAR self[MAX_PATH];
    SHFILEINFOW fi = { 0 };
    HMODULE shell32 = LoadLibraryW(L"shell32.dll");
    int size = GetSystemMetrics(SM_CXSMICON);
    HICON app = LoadImageW(shell32, MAKEINTRESOURCEW(3), IMAGE_ICON, size, size, 0);
    HICON blank = LoadImageW(shell32, MAKEINTRESOURCEW(1), IMAGE_ICON, size, size, 0);
    unsigned int happ = app ? icon_hash(app, size) : 0, hblank = blank ? icon_hash(blank, size) : 1, hexe = 2, htype = 3;

    GetModuleFileNameW(NULL, self, MAX_PATH);
    if (SHGetFileInfoW(self, 0, &fi, sizeof(fi), SHGFI_ICON | SHGFI_SMALLICON) && fi.hIcon)
        hexe = icon_hash(fi.hIcon, size);
    memset(&fi, 0, sizeof(fi));
    if (SHGetFileInfoW(L".exe", FILE_ATTRIBUTE_NORMAL, &fi, sizeof(fi), SHGFI_ICON | SHGFI_SMALLICON | SHGFI_USEFILEATTRIBUTES) && fi.hIcon)
        htype = icon_hash(fi.hIcon, size);
    printf("exe %08x type %08x application %08x blank %08x\n", hexe, htype, happ, hblank);
    printf("%s  a program without an icon shows the application icon\n", hexe == happ ? "PASS" : "FAIL");
    printf("%s  not the blank file\n", hexe != hblank ? "PASS" : "FAIL");
    printf("%s  the .exe type asked by its attributes alone is the application icon\n", htype == happ ? "PASS" : "FAIL");
    printf("RESULT: %s\n", hexe == happ && hexe != hblank && htype == happ ? "PASS" : "FAIL");
    return 0;
}
