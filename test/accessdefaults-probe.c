/* accessdefaults-probe: the accessibility features' settings in a new prefix are
 * Windows' defaults (wine-sg 9359): available and off, their shortcut keys on and
 * confirmed -- what Shift five times, the right Shift held, Num Lock held, Left
 * Alt+Left Shift+Num Lock and Left Alt+Left Shift+Print Screen depend on.
 *
 * Copyright (C) 2026 Stained Glass OS contributors
 * SPDX-License-Identifier: LGPL-2.1-or-later
 */
#include <windows.h>
#include <stdio.h>

static int failures;
static void ok(int cond, const char *what, unsigned long got)
{
    printf("%s  %s (got %lu)\n", cond ? "PASS" : "FAIL", what, got);
    if (!cond) failures++;
}

int main(void)
{
    STICKYKEYS sk = { sizeof(sk) };
    FILTERKEYS fk = { sizeof(fk) };
    TOGGLEKEYS tk = { sizeof(tk) };
    MOUSEKEYS mk = { sizeof(mk) };
    HIGHCONTRASTW hc = { sizeof(hc) };
    SystemParametersInfoW(SPI_GETSTICKYKEYS, sizeof(sk), &sk, 0);
    SystemParametersInfoW(SPI_GETFILTERKEYS, sizeof(fk), &fk, 0);
    SystemParametersInfoW(SPI_GETTOGGLEKEYS, sizeof(tk), &tk, 0);
    SystemParametersInfoW(SPI_GETMOUSEKEYS, sizeof(mk), &mk, 0);
    SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(hc), &hc, 0);
    ok(sk.dwFlags == 510, "Sticky Keys 510: available, Shift five times on and confirmed, sounds, indicator, not on", sk.dwFlags);
    ok(fk.dwFlags == 126, "Filter Keys 126: available, the right Shift held on and confirmed, not on", fk.dwFlags);
    ok(fk.iWaitMSec == 1000 && fk.iDelayMSec == 1000 && fk.iRepeatMSec == 500, "Filter Keys' waits: 1 s, 1 s, 0.5 s", fk.iWaitMSec);
    ok(tk.dwFlags == 62, "Toggle Keys 62: available, Num Lock held on and confirmed, not on", tk.dwFlags);
    ok(mk.dwFlags == 62 && mk.iMaxSpeed == 360 && mk.iTimeToMaxSpeed == 1000, "Mouse Keys 62, its speeds", mk.dwFlags);
    ok(hc.dwFlags == 126, "High contrast 126: available, Left Alt+Left Shift+Print Screen on and confirmed, not on", hc.dwFlags);
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
