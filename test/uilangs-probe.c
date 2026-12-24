/* Preferred UI languages are kept and used (patches/sg/1644).
 *
 * Set{Process,Thread}PreferredUILanguages kept nothing and every Get* call
 * returned the UI language ("returning a dummy value"); GetThreadUILanguage
 * and SetThreadUILanguage were stubs. Now the thread's and process's lists
 * are kept, the merge flags build the list the resource loader uses, the
 * user's list comes from the MUI override, the language list or the Linux
 * LANGUAGE list, and resources are loaded in the thread's or process's
 * preferred language (LoadString, FindResource).
 *
 * What the rows expect comes from (named beside each row corrected for Wine 12):
 *  [T] Wine's kernel32 locale tests, which are run on Windows
 *      (dlls/kernel32/tests/locale.c, test_GetThreadPreferredUILanguages)
 *  [G] learn.microsoft.com, GetThreadPreferredUILanguages
 *  [P] learn.microsoft.com, SetProcessPreferredUILanguages
 *  [S] learn.microsoft.com, SetThreadPreferredUILanguages
 *  [M] learn.microsoft.com, User Interface Language Management
 * Rows without a mark keep what Wine 10.0 with 1644 did.
 */
#include <windows.h>
#include <stdio.h>
#include <string.h>

static int failures;

static void check(int ok, const char *what)
{
    printf("%s  %s\n", ok ? "PASS" : "FAIL", what);
    fflush(stdout);
    if (!ok) failures++;
}

/* a double-null list as "a,b,c" */
static void flat(const WCHAR *list, char *out)
{
    out[0] = 0;
    for (; *list; list += wcslen(list) + 1)
    {
        if (out[0]) strcat(out, ",");
        WideCharToMultiByte(CP_ACP, 0, list, -1, out + strlen(out), 64, NULL, NULL);
    }
}

typedef BOOL (WINAPI *get_t)(DWORD, ULONG *, WCHAR *, ULONG *);
typedef BOOL (WINAPI *set_t)(DWORD, const WCHAR *, ULONG *);

static get_t pGetThread, pGetProcess, pGetUser;
static set_t pSetThread, pSetProcess;

static const char *get(get_t f, DWORD flags, ULONG *count)
{
    static char out[512];
    WCHAR buf[256];
    ULONG size = 256;
    *count = 0xdead;
    if (!f(flags, count, buf, &size)) { sprintf(out, "error %lu", GetLastError()); return out; }
    flat(buf, out);
    return out;
}

static const char *string1(void)
{
    static char out[64];
    WCHAR buf[64];
    if (!LoadStringW(GetModuleHandleW(NULL), 1, buf, 64)) return "(none)";
    WideCharToMultiByte(CP_ACP, 0, buf, -1, out, 64, NULL, NULL);
    return out;
}

static DWORD WINAPI other_thread(void *arg)
{
    ULONG count;
    strcpy(arg, get(pGetThread, MUI_LANGUAGE_NAME, &count));
    return 0;
}

int main(int argc, char **argv)
{
    HMODULE k32 = GetModuleHandleA("kernel32.dll");
    char other[512];
    const char *s;
    ULONG count, size;
    WCHAR buf[64];
    HANDLE thread;
    HKEY key;
    BOOL ok;
    char cmd[MAX_PATH + 32];
    STARTUPINFOA si = { sizeof(si) };
    PROCESS_INFORMATION pi;
    DWORD code;

    pGetThread  = (void *)GetProcAddress(k32, "GetThreadPreferredUILanguages");
    pGetProcess = (void *)GetProcAddress(k32, "GetProcessPreferredUILanguages");
    pGetUser    = (void *)GetProcAddress(k32, "GetUserPreferredUILanguages");
    pSetThread  = (void *)GetProcAddress(k32, "SetThreadPreferredUILanguages");
    pSetProcess = (void *)GetProcAddress(k32, "SetProcessPreferredUILanguages");

    if (argc > 1 && !strcmp(argv[1], "user"))
    {
        /* the user's list, as the gate set it up */
        s = get(pGetUser, MUI_LANGUAGE_NAME, &count);
        printf("user: %s\n", s);
        check(argc > 2 && !strcmp(s, argv[2]), "GetUserPreferredUILanguages: the expected list");
        if (argc <= 3) printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
        return failures != 0;
    }

    s = get(pGetUser, MUI_LANGUAGE_NAME, &count);
    printf("user: %s\n", s);
    check(!strcmp(s, "en-US"), "the user's list is the UI language (en-US here)");
    check(!strcmp(string1(), "Hello"), "a string loads in the user's language");

    size = 0;
    ok = pGetProcess(MUI_LANGUAGE_NAME, &count, NULL, &size);
    check(ok && count == 0 && size == 2, "no process languages at first: an empty list (count 0, size 2)");

    ok = pSetProcess(MUI_LANGUAGE_NAME, L"de-DE\0fr-FR\0", &count);
    check(ok && count == 2, "SetProcessPreferredUILanguages keeps two");
    s = get(pGetProcess, MUI_LANGUAGE_NAME, &count);
    check(!strcmp(s, "de-DE,fr-FR") && count == 2, "GetProcessPreferredUILanguages reads them back");
    s = get(pGetProcess, MUI_LANGUAGE_ID, &count);
    check(!strcmp(s, "0407,040C"), "... also as ids");
    s = get(pGetThread, MUI_LANGUAGE_NAME, &count);
    /* [G] "The default flag is MUI_MERGE_USER_FALLBACK": the thread's, the process's, the user's, the system default */
    check(!strcmp(s, "de-DE,fr-FR,en-US"), "a thread without its own sees the process's, then the user's");
    check(!strcmp(string1(), "Hallo"), "a string loads in the process's preferred language");

    ok = pSetThread(MUI_LANGUAGE_ID, L"0411\0", &count);
    check(ok && count == 1, "SetThreadPreferredUILanguages(ja-JP)");
    s = get(pGetThread, MUI_LANGUAGE_NAME | MUI_THREAD_LANGUAGES, &count);
    check(!strcmp(s, "ja-JP"), "MUI_THREAD_LANGUAGES: the thread's alone");
    s = get(pGetThread, MUI_LANGUAGE_NAME, &count);
    /* [G] the same default */
    check(!strcmp(s, "ja-JP,de-DE,fr-FR,en-US"), "no merge flags: merged as with MUI_MERGE_USER_FALLBACK");
    s = get(pGetThread, MUI_LANGUAGE_NAME | MUI_MERGE_USER_FALLBACK, &count);
    printf("merged: %s\n", s);
    check(!strncmp(s, "ja-JP,de-DE,fr-FR,en-US", 23), "MUI_MERGE_USER_FALLBACK: thread, process, user, system");
    s = get(pGetThread, MUI_LANGUAGE_NAME | MUI_MERGE_USER_FALLBACK | MUI_MERGE_SYSTEM_FALLBACK, &count);
    printf("with fallbacks: %s\n", s);
    check(!strncmp(s, "ja-JP,ja,de-DE,de,fr-FR,fr,en-US,en", 35), "MUI_UI_FALLBACK adds the neutral languages");
    check(!strcmp(string1(), "Konnichiwa"), "a string loads in the thread's preferred language");
    check(GetThreadUILanguage() == 0x0411, "GetThreadUILanguage: the thread's first");

    thread = CreateThread(NULL, 0, other_thread, other, 0, NULL);
    WaitForSingleObject(thread, 5000);
    /* [G] the same default */
    check(!strcmp(other, "de-DE,fr-FR,en-US"), "another thread does not see this thread's list");

    check(SetThreadUILanguage(0x040c) == 0x040c && GetThreadUILanguage() == 0x040c, "SetThreadUILanguage sets the thread's");
    s = get(pGetThread, MUI_LANGUAGE_NAME | MUI_THREAD_LANGUAGES, &count);
    check(!strcmp(s, "fr-FR"), "... as its preferred list");
    check(!strcmp(string1(), "Hallo"), "fr-FR has no strings: the process's de-DE next");

    /* [G] MUI_MERGE_SYSTEM_FALLBACK "can be used only in combination with MUI_MERGE_USER_FALLBACK" */
    SetLastError(0xdeadbeef);
    size = 0;
    ok = pGetThread(MUI_LANGUAGE_NAME | MUI_MERGE_SYSTEM_FALLBACK, &count, NULL, &size);
    check(!ok && GetLastError() == ERROR_INVALID_PARAMETER, "MUI_MERGE_SYSTEM_FALLBACK alone is refused");

    /* [S] with a filtering flag "the function succeeds, but does not reset the thread preferred languages" */
    ok = pSetThread(MUI_CONSOLE_FILTER, NULL, NULL);
    s = get(pGetThread, MUI_LANGUAGE_NAME | MUI_THREAD_LANGUAGES, &count);
    check(ok && !strcmp(s, "fr-FR"), "setting the console filter keeps the thread's list");

    /* [T] a NULL list succeeds and leaves the thread's count alone; the list is empty then */
    count = 0xdead;
    ok = pSetThread(0, NULL, &count);
    check(ok && count == 0xdead, "a NULL list clears the thread's (the count is not written)");
    s = get(pGetThread, MUI_LANGUAGE_NAME | MUI_THREAD_LANGUAGES, &count);
    check(!s[0] && count == 0, "... which is empty then");
    /* [P] an empty process list: "the function succeeds and sets 0 in the pulNumLanguages parameter" */
    count = 0xdead;
    ok = pSetProcess(MUI_LANGUAGE_NAME, NULL, &count);
    check(ok && count == 0, "... and the process's (count 0)");
    s = get(pGetThread, MUI_LANGUAGE_NAME, &count);
    check(!strcmp(s, "en-US"), "then the user's list again");
    check(!strcmp(string1(), "Hello"), "and the user's strings");

    /* [P] "If there are more than five languages in the buffer, the function only sets the first five valid languages"
     * ([T] shows the same for a thread) */
    ok = pSetProcess(MUI_LANGUAGE_NAME, L"en-US\0xx-NOPE\0de-DE\0fr-FR\0it-IT\0es-ES\0ja-JP\0", &count);
    check(ok && count == 5, "of six languages the first five valid ones are set");
    s = get(pGetProcess, MUI_LANGUAGE_NAME, &count);
    check(!strcmp(s, "en-US,de-DE,fr-FR,it-IT,es-ES") && count == 5, "... and read back");
    /* [P] "if the languages specified for the process are not valid, the function succeeds and sets 0 in the
     * pulNumLanguages parameter" */
    count = 0xdead;
    ok = pSetProcess(MUI_LANGUAGE_NAME, L"xx-NOPE\0", &count);
    check(ok && count == 0, "an unknown language for the process: success, none set");
    /* [T] for a thread the same list fails with ERROR_GEN_FAILURE and leaves the count alone */
    SetLastError(0xdeadbeef);
    count = 0xdead;
    ok = pSetThread(MUI_LANGUAGE_NAME, L"xx-NOPE\0", &count);
    check(!ok && GetLastError() == ERROR_GEN_FAILURE && count == 0xdead, "... for a thread: ERROR_GEN_FAILURE");
    /* [P] the format flags: "the default is MUI_LANGUAGE_NAME" and they "are mutually exclusive" */
    ok = pSetProcess(0, L"de-DE\0", &count);
    s = get(pGetProcess, 0, &size);
    check(ok && count == 1 && !strcmp(s, "de-DE"), "without a format flag the list is names");
    SetLastError(0xdeadbeef);
    ok = pSetProcess(MUI_LANGUAGE_NAME | MUI_LANGUAGE_ID, L"de-DE\0", &count);
    check(!ok && GetLastError() == ERROR_INVALID_PARAMETER, "both format flags are refused");
    pSetProcess(0, NULL, NULL);

    /* the MUI override in the registry. [M] the user UI language, "the first language in the user preferred UI
     * languages list": "the user will have to log off and then log back on to see the effect" -- a running program
     * keeps its list; one started later has the new one */
    RegCreateKeyA(HKEY_CURRENT_USER, "Control Panel\\Desktop", &key);
    RegSetValueExW(key, L"PreferredUILanguages", 0, REG_MULTI_SZ, (const BYTE *)L"ja-JP\0", 14);
    s = get(pGetUser, MUI_LANGUAGE_NAME, &count);
    check(!strcmp(s, "en-US"), "a running program keeps the user's list when the override changes");
    check(!strcmp(string1(), "Hello"), "... and its strings");
    GetModuleFileNameA(NULL, cmd + 1, MAX_PATH);
    cmd[0] = '"';
    strcat(cmd, "\" user ja-JP child");
    code = 1;
    if (CreateProcessA(NULL, cmd, NULL, NULL, TRUE, 0, NULL, NULL, &si, &pi))
    {
        WaitForSingleObject(pi.hProcess, 30000);
        GetExitCodeProcess(pi.hProcess, &code);
    }
    check(!code, "the PreferredUILanguages override is the user's list (in a new program)");
    RegDeleteValueW(key, L"PreferredUILanguages");
    RegCloseKey(key);

    memset(buf, 0, sizeof(buf));
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
