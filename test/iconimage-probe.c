/* test/iconimage-gate.sh (patches/sg/8328; ledger i1424): IShellItemImageFactory::GetImage of a file's
 * icon (SIIGBF_ICONONLY, and the icon fallback when the type has no thumbnail) is the icon, not an empty
 * bitmap. For each path: "PATH size N flags F: hr ... alpha>0 A nonzero Z".
 *   iconimage-probe.exe PATH... */
#define COBJMACROS
#define INITGUID
#include <windows.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <stdio.h>
static void one(const WCHAR *path, int sz, SIIGBF fl)
{
    IShellItemImageFactory *f = NULL; HBITMAP hb = NULL; BITMAP bm = {0}; HRESULT hr;
    SIZE s = { sz, sz };
    hr = SHCreateItemFromParsingName(path, NULL, &IID_IShellItemImageFactory, (void **)&f);
    if (FAILED(hr)) { printf("%ls: create %08lx\n", path, hr); return; }
    hr = IShellItemImageFactory_GetImage(f, s, fl, &hb);
    if (hb) GetObjectW(hb, sizeof(bm), &bm);
    int alpha = 0, nonzero = 0;
    if (hb && bm.bmBits && bm.bmBitsPixel == 32)
        for (int i = 0; i < bm.bmWidth * abs(bm.bmHeight); i++) { DWORD p = ((DWORD *)bm.bmBits)[i]; if (p >> 24) alpha++; if (p) nonzero++; }
    printf("%ls size %d flags %x: hr %08lx bmp %ldx%ld bpp %d bits %p alpha>0 %d nonzero %d\n", path, sz, fl, hr, bm.bmWidth, bm.bmHeight, bm.bmBitsPixel, bm.bmBits, alpha, nonzero);
    if (hb) DeleteObject(hb);
    IShellItemImageFactory_Release(f);
}
int wmain(int argc, WCHAR **argv)
{
    CoInitialize(NULL);
    for (int i = 1; i < argc; i++) { one(argv[i], 64, SIIGBF_ICONONLY); one(argv[i], 32, SIIGBF_ICONONLY); one(argv[i], 48, SIIGBF_BIGGERSIZEOK); }
    return 0;
}
