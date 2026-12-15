/* npcapsvc-probe.c (wine-sg 8468): asks the service control manager what Wireshark asks before its
 * welcome page offers capture (npf_sys_is_running): the "npcap" service, then "npf", and their
 * state; prints "state=N running=0|1" (Wireshark tests dwCurrentState & SERVICE_RUNNING). */
#include <windows.h>
#include <stdio.h>

int main(void)
{
    SC_HANDLE scm = OpenSCManagerW(NULL, NULL, 0), svc;
    SERVICE_STATUS ss;
    if (!scm) { printf("no-scm\n"); return 1; }
    svc = OpenServiceW(scm, L"npcap", SC_MANAGER_CONNECT | SERVICE_QUERY_STATUS);
    if (!svc) svc = OpenServiceW(scm, L"npf", SC_MANAGER_CONNECT | SERVICE_QUERY_STATUS);
    if (!svc) { printf("no-service\n"); return 0; }
    if (!QueryServiceStatus(svc, &ss)) { printf("no-status\n"); return 0; }
    printf("state=%lu running=%d\n", ss.dwCurrentState, (ss.dwCurrentState & SERVICE_RUNNING) ? 1 : 0);
    return 0;
}
