// Direct2D render targets one after another (patches/sg/6274): each WIC, HWND and DC render target makes a Direct2D
// device of its own. test/d2dshadercache-gate.sh counts the shaders compiled meanwhile.
#include <windows.h>
#include <d2d1.h>
#include <wincodec.h>
#include <stdio.h>

int main()
{
    D2D1_RENDER_TARGET_PROPERTIES props = {D2D1_RENDER_TARGET_TYPE_DEFAULT,
        {DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED}, 0, 0, D2D1_RENDER_TARGET_USAGE_NONE,
        D2D1_FEATURE_LEVEL_DEFAULT};
    IWICImagingFactory *wic = NULL;
    ID2D1Factory *factory = NULL;
    int made = 0, i;
    HWND hwnd;

    CoInitialize(NULL);
    CoCreateInstance(CLSID_WICImagingFactory, NULL, CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&wic));
    D2D1CreateFactory(D2D1_FACTORY_TYPE_SINGLE_THREADED, __uuidof(ID2D1Factory), NULL, (void **)&factory);
    if (!wic || !factory) { printf("no factory\n"); return 1; }
    hwnd = CreateWindowA("static", "x", WS_POPUP | WS_VISIBLE, 0, 0, 64, 64, 0, 0, 0, 0);
    for (i = 0; i < 9; i++)
    {
        ID2D1RenderTarget *target = NULL;
        HRESULT hr = E_FAIL;

        if (i % 3 == 0)
        {
            IWICBitmap *bitmap = NULL;
            wic->CreateBitmap(64, 64, GUID_WICPixelFormat32bppPBGRA, WICBitmapCacheOnLoad, &bitmap);
            if (bitmap) { hr = factory->CreateWicBitmapRenderTarget(bitmap, &props, &target); bitmap->Release(); }
        }
        else if (i % 3 == 1)
        {
            D2D1_HWND_RENDER_TARGET_PROPERTIES hp = {hwnd, {64, 64}, D2D1_PRESENT_OPTIONS_IMMEDIATELY};
            hr = factory->CreateHwndRenderTarget(&props, &hp, (ID2D1HwndRenderTarget **)&target);
        }
        else
        {
            ID2D1DCRenderTarget *dc_target = NULL;
            RECT rect = {0, 0, 64, 64};
            if (SUCCEEDED(hr = factory->CreateDCRenderTarget(&props, &dc_target)))
                hr = dc_target->BindDC(GetDC(hwnd), &rect);
            target = dc_target;
        }
        if (SUCCEEDED(hr) && target)
        {
            D2D1_COLOR_F white = {1, 1, 1, 1};
            D2D1_RECT_F rect = {8, 8, 40, 40};
            ID2D1SolidColorBrush *brush = NULL;

            target->BeginDraw();
            target->CreateSolidColorBrush(&white, NULL, &brush);
            if (brush) { target->FillRectangle(&rect, brush); brush->Release(); }
            hr = target->EndDraw(NULL, NULL);
        }
        if (SUCCEEDED(hr)) made++;
        else printf("target %d: hr %#lx\n", i, (unsigned long)hr);
        if (target) target->Release();
    }
    printf("TARGETS %d\n", made);
    return 0;
}
