/* spireload-probe: a running program sees what another process changes with
 * SystemParametersInfo(..., SPIF_SENDCHANGE) -- high contrast, Sticky Keys,
 * the caret's width, client area animation -- as on Windows, where they are
 * the session's (patches/sg/9361). It reads each one (Wine caches it), has a
 * second process of itself change them, pumps its messages while that one
 * announces the change (WM_SETTINGCHANGE), and reads again.
 *
 * Copyright (C) 2026 Stained Glass OS contributors
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#include <windows.h>
#include <stdio.h>

static int fails;
static void check(BOOL ok, const char *what) { printf("%s  %s\n", ok ? "PASS" : "FAIL", what); if (!ok) fails++; }

static DWORD hc(void) { HIGHCONTRASTW h = { sizeof(h) }; SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(h), &h, 0); return h.dwFlags; }
static DWORD sticky(void) { STICKYKEYS s = { sizeof(s) }; SystemParametersInfoW(SPI_GETSTICKYKEYS, sizeof(s), &s, 0); return s.dwFlags; }
static DWORD caret(void) { DWORD w = 0; SystemParametersInfoW(SPI_GETCARETWIDTH, 0, &w, 0); return w; }
static BOOL anim(void) { BOOL a = FALSE; SystemParametersInfoW(SPI_GETCLIENTAREAANIMATION, 0, &a, 0); return a; }

static void set_all(BOOL on)
{
    const UINT F = SPIF_UPDATEINIFILE | SPIF_SENDCHANGE;
    HIGHCONTRASTW h = { sizeof(h) };
    STICKYKEYS s = { sizeof(s) };
    SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(h), &h, 0);
    h.dwFlags = on ? h.dwFlags | HCF_HIGHCONTRASTON : h.dwFlags & ~HCF_HIGHCONTRASTON;
    h.lpszDefaultScheme = NULL;
    SystemParametersInfoW(SPI_SETHIGHCONTRAST, sizeof(h), &h, F);
    SystemParametersInfoW(SPI_GETSTICKYKEYS, sizeof(s), &s, 0);
    s.dwFlags = on ? s.dwFlags | SKF_STICKYKEYSON : s.dwFlags & ~SKF_STICKYKEYSON;
    SystemParametersInfoW(SPI_SETSTICKYKEYS, sizeof(s), &s, F);
    SystemParametersInfoW(SPI_SETCARETWIDTH, 0, (void *)(DWORD_PTR)(on ? 4 : 1), F);
    SystemParametersInfoW(SPI_SETCLIENTAREAANIMATION, 0, (void *)(DWORD_PTR)!on, F);
}

/* the other process, while this one keeps its windows answering */
static void other(const char *arg)
{
    char self[MAX_PATH], cmd[MAX_PATH + 16];
    STARTUPINFOA si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    MSG msg;
    GetModuleFileNameA(NULL, self, sizeof(self));
    snprintf(cmd, sizeof(cmd), "\"%s\" %s", self, arg);
    if (!CreateProcessA(self, cmd, NULL, NULL, FALSE, 0, NULL, NULL, &si, &pi)) { check(FALSE, "second process"); return; }
    while (MsgWaitForMultipleObjects(1, &pi.hProcess, FALSE, 30000, QS_ALLINPUT) == WAIT_OBJECT_0 + 1)
        while (PeekMessageW(&msg, NULL, 0, 0, PM_REMOVE)) DispatchMessageW(&msg);
    CloseHandle(pi.hProcess); CloseHandle(pi.hThread);
}

int main(int argc, char **argv)
{
    HWND w;
    DWORD h0, s0, c0;
    BOOL a0;
    if (argc > 1 && !strcmp(argv[1], "on")) { set_all(TRUE); return 0; }
    if (argc > 1 && !strcmp(argv[1], "off")) { set_all(FALSE); return 0; }
    w = CreateWindowExW(0, L"STATIC", L"spireload", WS_POPUP, 0, 0, 10, 10, NULL, NULL, NULL, NULL);
    check(w != NULL, "a top-level window (WM_SETTINGCHANGE reaches it)");
    h0 = hc(); s0 = sticky(); c0 = caret(); a0 = anim();
    printf("before: hc=%lx sticky=%lx caret=%lu anim=%d\n", h0, s0, c0, a0);
    check(!(h0 & HCF_HIGHCONTRASTON) && !(s0 & SKF_STICKYKEYSON) && c0 == 1 && a0, "starts as Windows' defaults");
    other("on");
    printf("after on: hc=%lx sticky=%lx caret=%lu anim=%d\n", hc(), sticky(), caret(), anim());
    check((hc() & HCF_HIGHCONTRASTON) != 0, "another process's SPI_SETHIGHCONTRAST is seen at once");
    check((sticky() & SKF_STICKYKEYSON) != 0, "... its SPI_SETSTICKYKEYS");
    check(caret() == 4, "... its SPI_SETCARETWIDTH");
    check(!anim(), "... its SPI_SETCLIENTAREAANIMATION");
    other("off");
    check(!(hc() & HCF_HIGHCONTRASTON) && !(sticky() & SKF_STICKYKEYSON) && caret() == 1 && anim(), "and off again");
    printf("RESULT: %s\n", fails ? "FAIL" : "PASS");
    return fails != 0;
}
