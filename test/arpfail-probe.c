/* arpfail-probe.c (wine-sg 8460, ledger i1511): an address nothing answers ARP for is not a
 * neighbour at 00:00:00:00:00:00.
 *   arpfail-probe.exe LIVE DEAD      (dotted IPv4 addresses on a local subnet)
 * SendARP(LIVE) must give the peer's MAC; SendARP(DEAD) must fail with ERROR_BAD_NET_NAME (Windows
 * Vista and later), and GetIpNetTable must list DEAD, if at all, as MIB_IPNET_TYPE_INVALID. */
#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#include <stdio.h>

static int failures;
static void check(int ok, const char *what) { printf("%s  %s\n", ok ? "PASS" : "FAIL", what); if (!ok) failures++; }

int main(int argc, char **argv)
{
    IPAddr live, dead;
    ULONG mac[2], len, size = 0, i;
    DWORD r;
    MIB_IPNETTABLE *t;
    int listed = -1;

    if (argc < 3) return 2;
    live = inet_addr(argv[1]);
    dead = inet_addr(argv[2]);

    len = 6; memset(mac, 0, sizeof(mac));
    r = SendARP(live, 0, mac, &len);
    printf("live: %lu len=%lu %02x:%02x:%02x:%02x:%02x:%02x\n", r, len, ((BYTE *)mac)[0], ((BYTE *)mac)[1],
           ((BYTE *)mac)[2], ((BYTE *)mac)[3], ((BYTE *)mac)[4], ((BYTE *)mac)[5]);
    check(r == NO_ERROR && len == 6 && (mac[0] || mac[1]), "SendARP: the computer that answers has its MAC");

    len = 6; memset(mac, 0, sizeof(mac));
    r = SendARP(dead, 0, mac, &len);
    printf("dead: %lu len=%lu %02x:%02x:%02x:%02x:%02x:%02x\n", r, len, ((BYTE *)mac)[0], ((BYTE *)mac)[1],
           ((BYTE *)mac)[2], ((BYTE *)mac)[3], ((BYTE *)mac)[4], ((BYTE *)mac)[5]);
    check(r == ERROR_BAD_NET_NAME, "SendARP: an address nothing answers for fails with ERROR_BAD_NET_NAME");

    GetIpNetTable(NULL, &size, FALSE);
    if (size && (t = HeapAlloc(GetProcessHeap(), 0, size)) && !GetIpNetTable(t, &size, FALSE))
        for (i = 0; i < t->dwNumEntries; i++)
            if (t->table[i].dwAddr == dead) listed = t->table[i].dwType;
    printf("dead listed as type %d\n", listed);
    check(listed == -1 || listed == MIB_IPNET_TYPE_INVALID, "GetIpNetTable: it is not a dynamic neighbour");
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
