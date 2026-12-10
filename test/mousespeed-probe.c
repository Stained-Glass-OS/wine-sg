/* mousespeed-probe [SPEED]: SPI_SETMOUSESPEED with the speed in pvParam (as Windows documents it), then
 * SPI_GETMOUSESPEED (test/mousespeed-gate.sh). SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <stdio.h>
int wmain(int argc, WCHAR **argv)
{
    UINT s = 0; DWORD t = GetTickCount();
    if (argc > 1) {
        int v = _wtoi(argv[1]);
        BOOL ok = SystemParametersInfoW(SPI_SETMOUSESPEED, 0, (void *)(INT_PTR)v, SPIF_UPDATEINIFILE | SPIF_SENDCHANGE);
        printf("set %d ok=%d took %lu ms\n", v, ok, GetTickCount() - t);
    }
    SystemParametersInfoW(SPI_GETMOUSESPEED, 0, &s, 0);
    printf("get %u\n", s);
    return 0;
}
