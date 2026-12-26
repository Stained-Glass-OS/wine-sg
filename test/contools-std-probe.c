/* contools-std-probe: runs a command line as a standard user would -- with the caller's token
 * restricted so Administrators is a deny-only group (CreateRestrictedToken, as a split token's
 * limited half has it) -- and exits with its exit code; its output goes to ours. For
 * test/contools-gate.sh: a fixed disk's label needs an administrator (patches/sg/8161). A gate's
 * own prefix runs programs with Administrators enabled (Wine's default token), so `label` alone
 * would be an administrator's. */
#include <windows.h>
#include <stdio.h>

int wmain(int argc, WCHAR **argv)
{
    SID_IDENTIFIER_AUTHORITY nt = { SECURITY_NT_AUTHORITY };
    SID_AND_ATTRIBUTES disable = { 0 };
    STARTUPINFOW si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    HANDLE token, restricted;
    WCHAR *cmd = GetCommandLineW();
    DWORD code = 99;
    BOOL quoted = FALSE;

    if (argc < 2) return 98;
    /* the command line after our own name */
    for (; *cmd && (quoted || *cmd != ' '); cmd++) if (*cmd == '"') quoted = !quoted;
    while (*cmd == ' ') cmd++;
    if (!AllocateAndInitializeSid(&nt, 2, SECURITY_BUILTIN_DOMAIN_RID, DOMAIN_ALIAS_RID_ADMINS, 0, 0, 0, 0, 0, 0, &disable.Sid))
        return 97;
    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_ALL_ACCESS, &token)) return 96;
    if (!CreateRestrictedToken(token, 0, 1, &disable, 0, NULL, 0, NULL, &restricted))
    {
        fprintf(stderr, "CreateRestrictedToken %lu\n", GetLastError());
        return 95;
    }
    si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdInput = GetStdHandle(STD_INPUT_HANDLE);
    si.hStdOutput = GetStdHandle(STD_OUTPUT_HANDLE);
    si.hStdError = GetStdHandle(STD_ERROR_HANDLE);
    if (!CreateProcessAsUserW(restricted, NULL, cmd, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi))
    {
        fprintf(stderr, "CreateProcessAsUser %lu\n", GetLastError());
        return 94;
    }
    WaitForSingleObject(pi.hProcess, INFINITE);
    GetExitCodeProcess(pi.hProcess, &code);
    return code;
}
