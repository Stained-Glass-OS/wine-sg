/* SPDX-License-Identifier: LGPL-2.1-or-later */
/* Opens a capture on the first interface wpcap.dll lists and says how that went. */
#include <windows.h>
#include <stdio.h>
struct pif { struct pif *next; char *name; char *description; void *addresses; unsigned flags; };
int main(void)
{
    HMODULE m = LoadLibraryA("wpcap.dll");
    void *(*open_live)(const char *, int, int, int, char *);
    int (*findalldevs)(struct pif **, char *);
    struct pif *devs = NULL;
    char err[512] = "";
    void *p;
    if (!m) { printf("no wpcap.dll (%lu)\n", GetLastError()); return 2; }
    open_live = (void *)GetProcAddress(m, "pcap_open_live");
    findalldevs = (void *)GetProcAddress(m, "pcap_findalldevs");
    if (!open_live || !findalldevs) { printf("no pcap functions\n"); return 2; }
    if (findalldevs(&devs, err) || !devs) { printf("no devices: %s\n", err); return 2; }
    p = open_live(devs->name, 65535, 0, 100, err);
    printf("%s %s\n", p ? "opened" : "refused:", err);
    return p ? 0 : 1;
}
