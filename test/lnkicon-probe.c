/* test/lnkicon-gate.sh (patches/sg/8334, 8335): a shortcut's icon. Makes a shortcut to notepad.exe
 * with no icon location (as most installers' Start menu shortcuts are) and prints, for the target
 * and the shortcut: SHGetFileInfo's icon location, and the small and large icons' drawn pixels
 * (the large one of a shortcut carries the arrow overlay). */
#define COBJMACROS
#include <windows.h>
#include <shlobj.h>
#include <shellapi.h>
#include <stdio.h>

static int drawn_pixels(HICON icon, int size)
{
    BITMAPINFO bi = {{ sizeof(BITMAPINFOHEADER), size, -size, 1, 32, BI_RGB }};
    DWORD *bits;
    int i, n = 0;
    HDC dc = CreateCompatibleDC(0);
    HBITMAP bm = CreateDIBSection(dc, &bi, DIB_RGB_COLORS, (void **)&bits, 0, 0);

    SelectObject(dc, bm);
    for (i = 0; i < size * size; i++) bits[i] = 0x00ff00ff;
    DrawIconEx(dc, 0, 0, icon, size, size, 0, 0, DI_NORMAL);
    for (i = 0; i < size * size; i++) if ((bits[i] & 0xffffff) != 0xff00ff) n++;
    DeleteDC(dc);
    DeleteObject(bm);
    return n;
}

static void show(const WCHAR *path, const char *label)
{
    SHFILEINFOW fi;

    memset(&fi, 0, sizeof(fi));
    if (SHGetFileInfoW(path, 0, &fi, sizeof(fi), SHGFI_ICONLOCATION))
        printf("%s location: %ls,%d\n", label, fi.szDisplayName, fi.iIcon);
    memset(&fi, 0, sizeof(fi));
    if (SHGetFileInfoW(path, 0, &fi, sizeof(fi), SHGFI_ICON | SHGFI_SMALLICON) && fi.hIcon)
    {
        printf("%s small: %d\n", label, drawn_pixels(fi.hIcon, GetSystemMetrics(SM_CXSMICON)));
        DestroyIcon(fi.hIcon);
    }
    memset(&fi, 0, sizeof(fi));
    if (SHGetFileInfoW(path, 0, &fi, sizeof(fi), SHGFI_ICON | SHGFI_LARGEICON) && fi.hIcon)
    {
        printf("%s large: %d\n", label, drawn_pixels(fi.hIcon, GetSystemMetrics(SM_CXICON)));
        DestroyIcon(fi.hIcon);
    }
}

int main(void)
{
    IShellLinkW *link;
    IPersistFile *file;
    WCHAR lnk[MAX_PATH], target[MAX_PATH];
    HRESULT hr;

    CoInitialize(NULL);
    GetSystemDirectoryW(target, MAX_PATH);
    lstrcatW(target, L"\\notepad.exe");
    GetTempPathW(MAX_PATH, lnk);
    lstrcatW(lnk, L"lnkicon probe.lnk");
    hr = CoCreateInstance(&CLSID_ShellLink, NULL, CLSCTX_INPROC_SERVER, &IID_IShellLinkW, (void **)&link);
    if (FAILED(hr)) { printf("no shell link object %#lx\n", hr); return 1; }
    IShellLinkW_SetPath(link, target);
    IShellLinkW_QueryInterface(link, &IID_IPersistFile, (void **)&file);
    hr = IPersistFile_Save(file, lnk, TRUE);
    if (FAILED(hr)) { printf("shortcut not saved %#lx\n", hr); return 1; }
    IPersistFile_Release(file);
    IShellLinkW_Release(link);
    printf("target: %ls\n", target);
    show(target, "target");
    show(lnk, "shortcut");
    DeleteFileW(lnk);
    return 0;
}
