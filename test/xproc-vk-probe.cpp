// A process renders into another process's child window through Vulkan
// (patches/sg/0586): Chromium's GPU process draws into the browser's child
// window. "host" makes a window with a child and, after the render process
// has presented, prints the child's centre pixel; "render HWND" presents red
// into that child with Direct3D 11 (DXVK: Vulkan). "host frame": the top-level
// gains a caption after the other process has presented (Opera's "Quit
// Opera?" dialog) and prints where its client area now is, for the gate to
// compare with the other process's X window. "host race": the caption comes
// while the other process is making its surface (the gate widens that moment
// with WINE_SG_FOREIGN_CLIENT_DELAY_MS).
#include <windows.h>
#include <d3d11_1.h>
#include <dxgi1_2.h>
#include <cstdio>
#include <cstdlib>

static int render(HWND child, int frames = 60);
static DWORD WINAPI self_render(void *arg) { return render((HWND)arg); }

int main(int argc, char **argv)
{
    if (argc > 1 && !strcmp(argv[1], "host"))
    {
        WNDCLASSA wc = {}; wc.lpfnWndProc = DefWindowProcA; wc.lpszClassName = "XprocHost";
        wc.hbrBackground = (HBRUSH)GetStockObject(WHITE_BRUSH);
        RegisterClassA(&wc);
        /* "loses": as "race", but the window has a caption and loses it: its client area moves to 0,0 */
        bool loses = argc > 2 && !strcmp(argv[2], "loses");
        const DWORD plain = WS_POPUP | WS_VISIBLE, framed = WS_POPUP | WS_VISIBLE | WS_CAPTION | WS_SYSMENU;
        HWND top = CreateWindowA("XprocHost", "xproc", loses ? framed : plain, 100, 100, 300, 300, 0, 0, 0, 0);
        /* "lone" and "still": a top-level with no child window (a dialog) */
        bool lone = loses || argc > 2 && (!strcmp(argv[2], "lone") || !strcmp(argv[2], "still"));
        HWND child = lone ? 0 : CreateWindowA("XprocHost", "", WS_CHILD | WS_VISIBLE, 50, 50, 200, 200, top, 0, 0, 0);
        char cmd[512];
        /* "host top": render into the top-level itself (Chromium draws there
         * when it has no DirectComposition); otherwise into its child */
        bool race = loses || argc > 2 && !strcmp(argv[2], "race");
        /* "still": the other process presents for a second only, before the caption comes (its last
         * frame must still move with the client area, as DWM shows it on Windows) */
        bool still = argc > 2 && !strcmp(argv[2], "still");
        bool frame = (argc > 2 && !strcmp(argv[2], "frame")) || race || still || lone;
        HANDLE making = CreateEventA(NULL, TRUE, FALSE, "XprocMakingSurface");
        HWND target = (argc > 2 && (strstr(argv[2], "top") || frame)) ? top : child;
        snprintf(cmd, sizeof(cmd), "\"%s\" render %p%s", argv[0], (void *)target, still ? " short" : frame ? " long" : "");
        STARTUPINFOA si = { sizeof(si) }; PROCESS_INFORMATION pi = {};
        if (argc > 2 && !strncmp(argv[2], "self", 4))   /* the control: the same process renders */
            pi.hProcess = CreateThread(NULL, 0, self_render, target, 0, NULL);
        else if (!CreateProcessA(NULL, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi)) { printf("xproc=FAIL spawn\n"); return 1; }
        DWORD t0 = GetTickCount();
        COLORREF c = 0; bool red = false;
        if (race && WaitForSingleObject(making, 10000) == WAIT_OBJECT_0) Sleep(300);
        while (!race && GetTickCount() - t0 < (frame ? 3000u : 8000u))   /* Xvfb shows no Vulkan surface: frame waits less */
        {
            MSG msg;
            while (PeekMessageA(&msg, 0, 0, 0, PM_REMOVE)) DispatchMessageA(&msg);
            HDC dc = GetDC(NULL); c = GetPixel(dc, 250, 250); ReleaseDC(NULL, dc);
            if (GetRValue(c) > 200 && GetGValue(c) < 60 && GetBValue(c) < 60) { red = true; break; }
            if (WaitForSingleObject(pi.hProcess, 50) == WAIT_OBJECT_0) break;
        }
        if (still) Sleep(2500);   /* the other process has presented its last frame */
        if (frame)
        {
            RECT wr; POINT o = { 0, 0 };
            SetWindowLongA(top, GWL_STYLE, loses ? plain : framed);
            SetWindowPos(top, 0, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_FRAMECHANGED);
            GetWindowRect(top, &wr); ClientToScreen(top, &o);
            printf("frame red=%d offset=%ld,%ld\n", red, o.x - wr.left, o.y - wr.top); fflush(stdout);
            for (DWORD t1 = GetTickCount(); GetTickCount() - t1 < (race ? 6000u : 4000u); Sleep(20))
            {
                MSG msg;
                while (PeekMessageA(&msg, 0, 0, 0, PM_REMOVE)) DispatchMessageA(&msg);
            }
            /* where the other process's frame is drawn now: in the client area, not over the caption
             * (on an X server that shows Vulkan surfaces: 0 0 when nothing red is seen at all) */
            {
                HDC dc = GetDC(NULL);
                COLORREF in = GetPixel(dc, o.x + 20, o.y + 4), cap = GetPixel(dc, o.x + 20, wr.top + (o.y - wr.top) / 2);
                ReleaseDC(NULL, dc);
                #define IS_RED(x) (GetRValue(x) > 200 && GetGValue(x) < 60 && GetBValue(x) < 60)
                #define IS_GREEN(x) (GetGValue(x) > 200 && GetRValue(x) < 60 && GetBValue(x) < 60)
                /* client=1: the frame's top (its green band) is at the client area's top;
                 * caption=1: the frame is drawn over the caption */
                printf("drawn client=%d caption=%d\n", IS_GREEN(in) ? 1 : 0, IS_RED(cap) || IS_GREEN(cap) ? 1 : 0); fflush(stdout);
            }
            TerminateProcess(pi.hProcess, 0);
            return 0;
        }
        DWORD code = 0; WaitForSingleObject(pi.hProcess, 5000);
        if (!GetExitCodeProcess(pi.hProcess, &code)) GetExitCodeThread(pi.hProcess, &code);
        printf(red ? "xproc=ok %06lx render=%lu\n" : "xproc=FAIL pixel %06lx render=%lu\n", c, code);
        return red ? 0 : 1;
    }
    if (argc > 2 && !strcmp(argv[1], "render"))
        return render((HWND)(ULONG_PTR)strtoull(argv[2], NULL, 16), argc > 3 && !strcmp(argv[3], "long") ? 200 : argc > 3 && !strcmp(argv[3], "short") ? 20 : 60);
    return 4;
}

static int render(HWND child, int frames)
{
    {
        ID3D11Device *dev; ID3D11DeviceContext *ctx;
        if (FAILED(D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr, 0, nullptr, 0, D3D11_SDK_VERSION, &dev, nullptr, &ctx)))
            return 2;
        IDXGIDevice *dd; IDXGIAdapter *ad; IDXGIFactory2 *f;
        dev->QueryInterface(__uuidof(IDXGIDevice), (void **)&dd); dd->GetAdapter(&ad);
        ad->GetParent(__uuidof(IDXGIFactory2), (void **)&f);
        RECT cr; GetClientRect(child, &cr);
        DXGI_SWAP_CHAIN_DESC1 d = {}; d.Width = cr.right; d.Height = cr.bottom; d.Format = DXGI_FORMAT_B8G8R8A8_UNORM;
        d.SampleDesc.Count = 1; d.BufferUsage = DXGI_USAGE_RENDER_TARGET_OUTPUT; d.BufferCount = 2;
        d.SwapEffect = DXGI_SWAP_EFFECT_FLIP_DISCARD;
        IDXGISwapChain1 *sc;
        HANDLE making = OpenEventA(EVENT_MODIFY_STATE, FALSE, "XprocMakingSurface");
        if (making) SetEvent(making);
        if (FAILED(f->CreateSwapChainForHwnd(dev, child, &d, nullptr, nullptr, &sc))) return 3;
        ID3D11Texture2D *bb; ID3D11RenderTargetView *rtv;
        sc->GetBuffer(0, __uuidof(ID3D11Texture2D), (void **)&bb); dev->CreateRenderTargetView(bb, nullptr, &rtv);
        const float red[4] = { 1, 0, 0, 1 };
        /* a green band over the top 12 rows: where the frame's top is drawn shows whether it moved */
        const float green[4] = { 0, 1, 0, 1 };
        D3D11_RECT band = { 0, 0, (LONG)d.Width, 12 };
        ID3D11DeviceContext1 *ctx1 = nullptr;
        ctx->QueryInterface(__uuidof(ID3D11DeviceContext1), (void **)&ctx1);
        for (int i = 0; i < frames; i++)
        {
            ctx->OMSetRenderTargets(1, &rtv, nullptr); ctx->ClearRenderTargetView(rtv, red);
            if (ctx1) ctx1->ClearView(rtv, green, &band, 1);
            sc->Present(1, 0); Sleep(50);
        }
        if (frames == 20) Sleep(15000);   /* "short": stays, without presenting, until the host ends it */
        return 0;
    }
}
