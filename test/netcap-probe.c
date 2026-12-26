/* netcap-probe.c (wine-sg 8464, ledger i1517): packet capture through wpcap, as Npcap's
 * administrators-only mode has it.
 *   netcap-probe.exe IFACE [COUNT]
 * Finds the adapter whose description is IFACE (Wine names it after the Linux interface), opens it
 * the way dumpcap does (pcap_create, snap length, promiscuous, a 250 ms read timeout,
 * pcap_activate), filters "udp port 9" and reads until COUNT (default 3) packets came or 15 s
 * passed. Prints activate=RC, err=... (when refused), timeouts=N (reads that came back empty
 * after the read timeout), packets=N, nonblock=RC/N, nonblockslowest=MS, stats=RC/N. */
#include <windows.h>
#include <stdio.h>
#include <string.h>

struct pcap_if { struct pcap_if *next; char *name, *description; void *addresses; unsigned int flags; };
struct timeval32 { long tv_sec, tv_usec; };
struct pcap_pkthdr { struct timeval32 ts; unsigned int caplen, len; };
struct bpf_program { unsigned int bf_len; void *bf_insns; };
struct pcap_stat { unsigned int ps_recv, ps_drop, ps_ifdrop, ps_capt, ps_sent, ps_netdrop; };
typedef void pcap_t;

#define FN(ret, name, args) static ret (__cdecl *p_##name) args
FN(int, pcap_findalldevs, (struct pcap_if **, char *));
FN(pcap_t *, pcap_create, (const char *, char *));
FN(int, pcap_set_snaplen, (pcap_t *, int));
FN(int, pcap_set_promisc, (pcap_t *, int));
FN(int, pcap_set_timeout, (pcap_t *, int));
FN(int, pcap_activate, (pcap_t *));
FN(char *, pcap_geterr, (pcap_t *));
FN(int, pcap_compile, (pcap_t *, struct bpf_program *, const char *, int, unsigned int));
FN(int, pcap_setfilter, (pcap_t *, struct bpf_program *));
FN(int, pcap_next_ex, (pcap_t *, struct pcap_pkthdr **, const unsigned char **));
FN(int, pcap_setnonblock, (pcap_t *, int, char *));
FN(int, pcap_stats, (pcap_t *, struct pcap_stat *));
FN(void, pcap_close, (pcap_t *));

int main(int argc, char **argv)
{
    HMODULE dll = LoadLibraryA("wpcap.dll");
    struct pcap_if *devs = NULL, *d;
    char err[512] = "";
    pcap_t *p;
    struct bpf_program prog;
    struct pcap_pkthdr *hdr;
    const unsigned char *data;
    struct pcap_stat st;
    int want = argc > 2 ? atoi(argv[2]) : 3, got = 0, timeouts = 0, r;
    DWORD start;

    if (argc < 2 || !dll) { printf("no wpcap\n"); return 2; }
#define LOAD(name) p_##name = (void *)GetProcAddress(dll, #name)
    LOAD(pcap_findalldevs); LOAD(pcap_create); LOAD(pcap_set_snaplen); LOAD(pcap_set_promisc);
    LOAD(pcap_set_timeout); LOAD(pcap_activate); LOAD(pcap_geterr); LOAD(pcap_compile);
    LOAD(pcap_setfilter); LOAD(pcap_next_ex); LOAD(pcap_setnonblock); LOAD(pcap_stats); LOAD(pcap_close);
    if (p_pcap_findalldevs(&devs, err)) { printf("findalldevs failed: %s\n", err); return 1; }
    for (d = devs; d; d = d->next) if (d->description && !strcmp(d->description, argv[1])) break;
    if (!d) { printf("no adapter %s\n", argv[1]); return 1; }
    printf("adapter=%s\n", d->name);
    if (!(p = p_pcap_create(d->name, err))) { printf("create failed: %s\n", err); return 1; }
    p_pcap_set_snaplen(p, 65535);
    p_pcap_set_promisc(p, 1);
    p_pcap_set_timeout(p, 250);
    r = p_pcap_activate(p);
    printf("activate=%d\n", r);
    if (r < 0) { printf("err=%s\n", p_pcap_geterr(p)); p_pcap_close(p); return 0; }
    if (p_pcap_compile(p, &prog, "udp port 9", 1, 0xffffff00) || p_pcap_setfilter(p, &prog))
    { printf("filter failed: %s\n", p_pcap_geterr(p)); p_pcap_close(p); return 1; }
    start = GetTickCount();
    while (got < want && GetTickCount() - start < 15000)
    {
        r = p_pcap_next_ex(p, &hdr, &data);
        if (r == 1)
        {
            got++;
            if (hdr->caplen < 42 || data[23] != 17 || data[36] != 0 || data[37] != 9) printf("not udp port 9!\n");
        }
        else if (r == 0) timeouts++;
        else { printf("next_ex=%d err=%s\n", r, p_pcap_geterr(p)); break; }
    }
    printf("timeouts=%d\npackets=%d\n", timeouts > 0, got);
    r = p_pcap_setnonblock(p, 1, err);
    start = GetTickCount();
    got = 0;
    while (GetTickCount() - start < 50) if (p_pcap_next_ex(p, &hdr, &data) == 0) got++;
    printf("nonblock=%d/%d\n", r, got > 1);
    /* half a second more: the slowest non-blocking read (a read that waited for the next packet the
     * filter keeps takes up to the 150 ms between them) */
    {
        DWORD slowest = 0, t0, d;
        start = GetTickCount();
        while (GetTickCount() - start < 500)
        {
            t0 = GetTickCount();
            p_pcap_next_ex(p, &hdr, &data);
            if ((d = GetTickCount() - t0) > slowest) slowest = d;
        }
        printf("nonblockslowest=%lu\n", (unsigned long)slowest);
    }
    memset(&st, 0, sizeof(st));
    r = p_pcap_stats(p, &st);
    printf("stats=%d/%d (%u)\n", r, st.ps_recv >= (unsigned int)want, st.ps_recv);
    p_pcap_close(p);
    return 0;
}
