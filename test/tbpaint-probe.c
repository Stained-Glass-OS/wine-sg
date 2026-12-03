/* test/tbpaint-gate.sh (patches/sg/8329; ledger i1422): a parent invalidates its trackbar from the
 * trackbar's NM_CUSTOMDRAW (as MPC-BE's dark volume slider does at every item) and runs a 50 ms timer.
 * Prints "timers N paints P" for 1.5 s of the message loop. */
#include <windows.h>
#include <commctrl.h>
#include <stdio.h>

static HWND tb;
static LONG timers, paints, notifies;
static WNDPROC tb_proc;

static LRESULT CALLBACK tb_sub(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_PAINT) paints++;
    return CallWindowProcW(tb_proc, hwnd, msg, wp, lp);
}

static LRESULT CALLBACK parent_proc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_TIMER) { timers++; return 0; }
    if (msg == WM_NOTIFY && ((NMHDR *)lp)->code == NM_CUSTOMDRAW && ((NMHDR *)lp)->hwndFrom == tb)
    {
        NMCUSTOMDRAW *cd = (NMCUSTOMDRAW *)lp;
        notifies++;
        if (cd->dwDrawStage == CDDS_PREPAINT) return CDRF_NOTIFYITEMDRAW;
        if (cd->dwDrawStage == CDDS_ITEMPREPAINT)
        {
            RECT rc;
            GetClientRect(tb, &rc);
            InvalidateRect(tb, &rc, TRUE);   /* as MPC-BE's CVolumeCtrl::OnNMCustomdraw */
        }
        return CDRF_DODEFAULT;
    }
    return DefWindowProcW(hwnd, msg, wp, lp);
}

int main(void)
{
    INITCOMMONCONTROLSEX icc = { sizeof(icc), ICC_BAR_CLASSES };
    WNDCLASSW wc = { 0 };
    HWND parent;
    DWORD end;
    MSG msg;

    InitCommonControlsEx(&icc);
    wc.lpfnWndProc = parent_proc;
    wc.lpszClassName = L"tbpaint";
    wc.hbrBackground = (HBRUSH)(COLOR_WINDOW + 1);
    RegisterClassW(&wc);
    parent = CreateWindowW(L"tbpaint", L"tbpaint", WS_OVERLAPPEDWINDOW | WS_VISIBLE, 50, 50, 300, 120, 0, 0, 0, 0);
    tb = CreateWindowW(TRACKBAR_CLASSW, L"", WS_CHILD | WS_VISIBLE | TBS_NOTICKS | TBS_HORZ, 10, 10, 200, 30, parent, (HMENU)1, 0, 0);
    tb_proc = (WNDPROC)SetWindowLongPtrW(tb, GWLP_WNDPROC, (LONG_PTR)tb_sub);
    UpdateWindow(parent);
    SetTimer(parent, 1, 50, NULL);
    end = GetTickCount() + 1500;
    while ((int)(end - GetTickCount()) > 0 && GetMessageW(&msg, 0, 0, 0))
    {
        TranslateMessage(&msg);
        DispatchMessageW(&msg);
    }
    KillTimer(parent, 1);
    printf("timers %ld paints %ld notifies %ld\n", timers, paints, notifies);
    fflush(stdout);
    return 0;
}
