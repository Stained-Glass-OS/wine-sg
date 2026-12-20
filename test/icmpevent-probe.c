/* icmpevent-probe: IcmpSendEcho2Ex completed through the caller's event (no
 * APC), as WinMTR sends its pings (8384), for test/icmpevent-gate.sh.
 *
 * The request outlives the call; Windows keeps its IO_STATUS_BLOCK in the
 * caller's reply buffer, which the documentation sizes for it
 * (ICMP_ECHO_REPLY + request + 8 + IO_STATUS_BLOCK). Wine kept it in memory
 * it freed on return, and the completion wrote into the heap: WinMTR crashed
 * on its first hop. Prints name=value lines.
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <winsock2.h>
#include <windows.h>
#include <winternl.h>
#include <iphlpapi.h>
#include <icmpapi.h>
#include <stdio.h>
#include <string.h>

int main(void)
{
    char request[] = "sg-icmp";
    DWORD size = sizeof(ICMP_ECHO_REPLY) + sizeof(request) + 8 + sizeof(IO_STATUS_BLOCK), ret, err, i, n, ok = 1;
    BYTE *buf = HeapAlloc(GetProcessHeap(), 0, size + 64), *reply = buf;
    HANDLE icmp = IcmpCreateFile(), event = CreateEventW(NULL, TRUE, FALSE, NULL);
    IP_OPTION_INFORMATION opts = { 64 };
    IO_STATUS_BLOCK *iosb;
    ICMP_ECHO_REPLY *r;

    for (i = 0; i < 3; i++)
    {
        memset(buf, 0xcc, size + 64);
        ResetEvent(event);
        SetLastError(0xdeadbeef);
        ret = IcmpSendEcho2Ex(icmp, event, NULL, NULL, INADDR_ANY, htonl(INADDR_LOOPBACK), request, sizeof(request),
                              &opts, reply, size, 2000);
        err = GetLastError();
        if (i == 0) printf("pending=%d (%lu %lu)\n", !ret && err == ERROR_IO_PENDING, ret, err);
        if (WaitForSingleObject(event, 5000)) { printf("event=0\n"); ok = 0; break; }
        n = IcmpParseReplies(reply, size);
        r = (ICMP_ECHO_REPLY *)reply;
        iosb = (IO_STATUS_BLOCK *)(((ULONG_PTR)reply + size - sizeof(IO_STATUS_BLOCK)) & ~(ULONG_PTR)(sizeof(void *) - 1));
        if (i == 0)
        {
            printf("parsed=%d (%lu, status %lu)\n", n == 1 && r->Status == IP_SUCCESS, n, n ? r->Status : 0);
            printf("iosb_in_reply=%d (status %#lx info %lu)\n", iosb->Status == 0 && iosb->Information > 0
                   && iosb->Information <= (ULONG_PTR)((BYTE *)iosb - reply), iosb->Status, (ULONG)iosb->Information);
        }
        for (n = size; n < size + 64; n++) if (buf[n] != 0xcc) { ok = 0; break; }
    }
    printf("nothing_past_reply=%d\n", ok);
    printf("heap_ok=%d\n", HeapValidate(GetProcessHeap(), 0, NULL) != 0);
    IcmpCloseHandle(icmp);
    printf("done=1\n");
    return 0;
}
