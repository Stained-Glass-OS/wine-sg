/* ping -t, Ctrl+Break, Ctrl+C and the exit code (patches/sg/8104; test/pingt-gate.sh).
 * Starts "ping -t 127.0.0.1" with its output in a file, sends Ctrl+Break (statistics, goes on)
 * then Ctrl+C (statistics, stops), and checks what it printed; then the exit code of a ping that
 * gets replies (0) and of one that gets none (1). */
#include <windows.h>
#include <stdio.h>
#include <string.h>

static int failures;
static void check(int ok, const char *what)
{
    printf("%s  %s\n", ok ? "PASS" : "FAIL", what);
    if (!ok) failures++;
    fflush(stdout);
}

static DWORD run(const char *cmdline, const char *out, DWORD flags, PROCESS_INFORMATION *pi_out)
{
    SECURITY_ATTRIBUTES sa = { sizeof(sa), NULL, TRUE };
    STARTUPINFOA si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    char cmd[512];
    DWORD code = 0xdead;
    HANDLE file = CreateFileA(out, GENERIC_WRITE, FILE_SHARE_READ, &sa, CREATE_ALWAYS, 0, NULL);

    si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
    si.hStdOutput = si.hStdError = file;
    strcpy(cmd, cmdline);
    if (!CreateProcessA(NULL, cmd, NULL, NULL, TRUE, flags, NULL, NULL, &si, &pi)) { CloseHandle(file); return code; }
    CloseHandle(file);
    if (pi_out) { *pi_out = pi; return 0; }
    if (WaitForSingleObject(pi.hProcess, 60000)) TerminateProcess(pi.hProcess, 1);
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hProcess); CloseHandle(pi.hThread);
    return code;
}

static char *slurp(const char *path)
{
    static char buf[16384];
    DWORD got = 0;
    HANDLE f = CreateFileA(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING, 0, NULL);
    buf[0] = 0;
    if (f == INVALID_HANDLE_VALUE) return buf;
    ReadFile(f, buf, sizeof(buf) - 1, &got, NULL);
    buf[got] = 0;
    CloseHandle(f);
    return buf;
}

static BOOL WINAPI ignore_ctrl(DWORD type)
{
    return TRUE;
}

static int count(const char *s, const char *what)
{
    int n = 0;
    while ((s = strstr(s, what))) { n++; s += strlen(what); }
    return n;
}

int main(int argc, char **argv)
{
    int icmp = !(argc > 1 && !strcmp(argv[1], "noicmp"));
    PROCESS_INFORMATION pi;
    DWORD code;
    char *out;

    /* the console must exist for console control events */
    FreeConsole();
    check(AllocConsole(), "a console of the probe's own (AllocConsole)");
    SetConsoleCtrlHandler(ignore_ctrl, TRUE);   /* the probe itself stays */

    if (run("ping -t 127.0.0.1", "pingt.txt", 0, &pi)) { check(0, "ping -t started"); goto done; }
    Sleep(3500);
    out = slurp("pingt.txt");
    check(count(out, icmp ? "Reply from 127.0.0.1" : "\r\n") >= 3, "ping -t keeps pinging (2+ echoes in 3.5 s)");
    check(strstr(out, "\r\nPinging 127.0.0.1 with 32 bytes of data:") != NULL,
          "a literal address is named once, without [address]");
    check(GenerateConsoleCtrlEvent(CTRL_BREAK_EVENT, 0), "Ctrl+Break sent");
    Sleep(2500);
    out = slurp("pingt.txt");
    check(count(out, "Ping statistics for 127.0.0.1:") == 1, "Ctrl+Break: the statistics so far");
    check(WaitForSingleObject(pi.hProcess, 0) == WAIT_TIMEOUT, "Ctrl+Break: ping goes on");
    check(GenerateConsoleCtrlEvent(CTRL_C_EVENT, 0), "Ctrl+C sent");
    if (WaitForSingleObject(pi.hProcess, 5000)) { TerminateProcess(pi.hProcess, 9); check(0, "Ctrl+C stops ping -t"); }
    else check(1, "Ctrl+C stops ping -t");
    GetExitCodeProcess(pi.hProcess, &code);
    CloseHandle(pi.hProcess); CloseHandle(pi.hThread);
    out = slurp("pingt.txt");
    printf("---\n%s---\n", out);
    check(count(out, "Ping statistics for 127.0.0.1:") == 2 && strstr(out, "Control-C"),
          "Ctrl+C: the statistics, then Control-C");
    check(strstr(out, "    Packets: Sent = ") != NULL && strstr(out, "% loss),") != NULL,
          "the statistics read as Windows' (\"    Packets: Sent = N, ... (0% loss),\")");

    if (!icmp)
    {
        printf("SKIP  replies: this network namespace allows no ICMP echo sockets (ping_group_range)\n");
        goto done;
    }
    code = run("ping -n 1 127.0.0.1", "ping1.txt", 0, NULL);
    check(code == 0, "ping -n 1 that gets a reply exits 0");
    code = run("ping -n 1 -w 500 192.0.2.1", "ping2.txt", 0, NULL);
    printf("unreachable: %s", slurp("ping2.txt"));
    check(code == 1, "ping -n 1 that gets no reply exits 1");
    code = run("ping -n 1 -i 64 -a 127.0.0.1", "ping3.txt", 0, NULL);
    check(code == 0 && strstr(slurp("ping3.txt"), "Reply from"), "ping -i TTL and -a are taken");
done:
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures;
}
