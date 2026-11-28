/* PATH in an environment block, and an installer's environment change told to the shell
 * (patches/sg/8107; test/envpath-gate.sh).
 * - userenv's CreateEnvironmentBlock took every registry value in both of its passes (REG_SZ,
 *   then REG_EXPAND_SZ): PATH, appended to itself, held the system's folders twice and the
 *   user's twice -- in every program the shell started after an environment change.
 * - msi wrote the Environment table and told no one: the shell, which rebuilds its environment
 *   on WM_SETTINGCHANGE "Environment" (0749), never heard, so a Command Prompt opened after
 *   installing Node.js did not find node. Windows Installer broadcasts the change. */
#include <windows.h>
#include <msi.h>
#include <msiquery.h>
#include <userenv.h>
#include <stdio.h>
#include <string.h>

static int fails, checks;
#define CHECK(c, ...) do { checks++; if (!(c)) { fails++; printf("FAIL line %d: ", __LINE__); printf(__VA_ARGS__); printf("\n"); } else { printf("PASS  "); printf(__VA_ARGS__); printf("\n"); } } while (0)

static const char *tables[] = {
    "CREATE TABLE `Property` (`Property` CHAR(72) NOT NULL, `Value` CHAR(0) NOT NULL LOCALIZABLE PRIMARY KEY `Property`)",
    "CREATE TABLE `Directory` (`Directory` CHAR(72) NOT NULL, `Directory_Parent` CHAR(72), `DefaultDir` CHAR(255) NOT NULL LOCALIZABLE PRIMARY KEY `Directory`)",
    "CREATE TABLE `Component` (`Component` CHAR(72) NOT NULL, `ComponentId` CHAR(38), `Directory_` CHAR(72) NOT NULL, `Attributes` SHORT NOT NULL, `Condition` CHAR(255), `KeyPath` CHAR(72) PRIMARY KEY `Component`)",
    "CREATE TABLE `Feature` (`Feature` CHAR(38) NOT NULL, `Feature_Parent` CHAR(38), `Title` CHAR(64) LOCALIZABLE, `Description` CHAR(255) LOCALIZABLE, `Display` SHORT, `Level` SHORT NOT NULL, `Directory_` CHAR(72), `Attributes` SHORT NOT NULL PRIMARY KEY `Feature`)",
    "CREATE TABLE `FeatureComponents` (`Feature_` CHAR(38) NOT NULL, `Component_` CHAR(72) NOT NULL PRIMARY KEY `Feature_`, `Component_`)",
    "CREATE TABLE `Environment` (`Environment` CHAR(72) NOT NULL, `Name` CHAR(255) NOT NULL LOCALIZABLE, `Value` CHAR(255) LOCALIZABLE, `Component_` CHAR(72) NOT NULL PRIMARY KEY `Environment`)",
    "CREATE TABLE `InstallExecuteSequence` (`Action` CHAR(72) NOT NULL, `Condition` CHAR(255), `Sequence` SHORT PRIMARY KEY `Action`)",
    NULL
};

static const char *rows[] = {
    "INSERT INTO `Property` (`Property`, `Value`) VALUES ('ProductName', 'envpath')",
    "INSERT INTO `Property` (`Property`, `Value`) VALUES ('ProductCode', '{5C3B9E22-1111-4111-8111-111111111111}')",
    "INSERT INTO `Property` (`Property`, `Value`) VALUES ('ProductVersion', '1.0.0')",
    "INSERT INTO `Property` (`Property`, `Value`) VALUES ('ProductLanguage', '1033')",
    "INSERT INTO `Property` (`Property`, `Value`) VALUES ('Manufacturer', 'sg')",
    "INSERT INTO `Property` (`Property`, `Value`) VALUES ('UpgradeCode', '{5C3B9E22-2222-4222-8222-222222222222}')",
    "INSERT INTO `Directory` (`Directory`, `Directory_Parent`, `DefaultDir`) VALUES ('TARGETDIR', '', 'SourceDir')",
    "INSERT INTO `Component` (`Component`, `ComponentId`, `Directory_`, `Attributes`, `Condition`, `KeyPath`) VALUES ('comp', '{5C3B9E22-3333-4333-8333-333333333333}', 'TARGETDIR', 0, '', '')",
    "INSERT INTO `Feature` (`Feature`, `Feature_Parent`, `Title`, `Description`, `Display`, `Level`, `Directory_`, `Attributes`) VALUES ('feat', '', 'f', 'f', 1, 1, 'TARGETDIR', 0)",
    "INSERT INTO `FeatureComponents` (`Feature_`, `Component_`) VALUES ('feat', 'comp')",
    "INSERT INTO `InstallExecuteSequence` (`Action`, `Condition`, `Sequence`) VALUES ('CostInitialize', '', 800)",
    "INSERT INTO `InstallExecuteSequence` (`Action`, `Condition`, `Sequence`) VALUES ('FileCost', '', 900)",
    "INSERT INTO `InstallExecuteSequence` (`Action`, `Condition`, `Sequence`) VALUES ('CostFinalize', '', 1000)",
    "INSERT INTO `InstallExecuteSequence` (`Action`, `Condition`, `Sequence`) VALUES ('InstallValidate', '', 1400)",
    "INSERT INTO `InstallExecuteSequence` (`Action`, `Condition`, `Sequence`) VALUES ('InstallInitialize', '', 1500)",
    "INSERT INTO `InstallExecuteSequence` (`Action`, `Condition`, `Sequence`) VALUES ('ProcessComponents', '', 1600)",
    "INSERT INTO `Environment` (`Environment`, `Name`, `Value`, `Component_`) VALUES ('e1', '=-SGENVPATHTEST', 'hello', 'comp')",
    "INSERT INTO `InstallExecuteSequence` (`Action`, `Condition`, `Sequence`) VALUES ('RemoveEnvironmentStrings', '', 3000)",
    "INSERT INTO `InstallExecuteSequence` (`Action`, `Condition`, `Sequence`) VALUES ('WriteEnvironmentStrings', '', 5200)",
    "INSERT INTO `InstallExecuteSequence` (`Action`, `Condition`, `Sequence`) VALUES ('RegisterProduct', '', 6100)",
    "INSERT INTO `InstallExecuteSequence` (`Action`, `Condition`, `Sequence`) VALUES ('InstallFinalize', '', 6600)",
    NULL
};

static UINT sql(MSIHANDLE db, const char *q)
{
    MSIHANDLE view;
    UINT r = MsiDatabaseOpenViewA(db, q, &view);
    if (r) return r;
    r = MsiViewExecute(view, 0);
    MsiViewClose(view);
    MsiCloseHandle(view);
    return r;
}

static int build_msi(const char *path, const char *const *extra)
{
    MSIHANDLE db, si;
    UINT r;
    int i;

    DeleteFileA(path);
    r = MsiOpenDatabaseA(path, MSIDBOPEN_CREATEDIRECT, &db);
    if (r) { printf("open db %u\n", r); return 0; }
    for (i = 0; tables[i]; i++) { r = sql(db, tables[i]); if (r) printf("table %d: %u\n", i, r); }
    for (i = 0; rows[i]; i++) { r = sql(db, rows[i]); if (r) printf("row %d: %u\n", i, r); }
    for (i = 0; extra && extra[i]; i++) { r = sql(db, extra[i]); if (r) printf("extra %d: %u\n", i, r); }
    MsiDatabaseCommit(db);
    r = MsiGetSummaryInformationA(db, NULL, 20, &si);
    if (!r)
    {
        MsiSummaryInfoSetPropertyA(si, 2, VT_LPSTR, 0, NULL, "Installation Database");
        MsiSummaryInfoSetPropertyA(si, 9, VT_LPSTR, 0, NULL, "{5C3B9E22-4444-4444-8444-444444444444}");
        MsiSummaryInfoSetPropertyA(si, 7, VT_LPSTR, 0, NULL, ";1033");
        MsiSummaryInfoSetPropertyA(si, 14, VT_I4, 200, NULL, NULL);
        MsiSummaryInfoSetPropertyA(si, 15, VT_I4, 0, NULL, NULL);
        MsiSummaryInfoPersist(si);
        MsiCloseHandle(si);
    }
    MsiCloseHandle(db);
    return 1;
}

static int heard;
static LRESULT CALLBACK wndproc(HWND hwnd, UINT msg, WPARAM wp, LPARAM lp)
{
    if (msg == WM_SETTINGCHANGE && lp && !lstrcmpiW((const WCHAR *)lp, L"Environment")) heard++;
    return DefWindowProcW(hwnd, msg, wp, lp);
}

static int count_ci(const WCHAR *hay, const WCHAR *needle)
{
    int n = 0, len = lstrlenW(needle);
    for (; *hay; hay++) if (!_wcsnicmp(hay, needle, len)) n++;
    return n;
}

int main(void)
{
    WNDCLASSW cls = { 0 };
    char dir[MAX_PATH], msi[MAX_PATH], cmd[MAX_PATH + 64];
    WCHAR sys32[MAX_PATH], *env, *p, *path = NULL, buf[64];
    HANDLE tok;
    HKEY key;
    HWND hwnd;
    UINT r;
    DWORD len;

    /* the user's PATH, then the block */
    RegCreateKeyW(HKEY_CURRENT_USER, L"Environment", &key);
    RegSetValueExW(key, L"PATH", 0, REG_SZ, (const BYTE *)L"C:\\sg-user-path", sizeof(L"C:\\sg-user-path"));
    RegCloseKey(key);
    OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY | TOKEN_DUPLICATE | TOKEN_IMPERSONATE, &tok);
    CHECK(CreateEnvironmentBlock((void **)&env, tok, FALSE), "CreateEnvironmentBlock");
    for (p = env; *p; p += lstrlenW(p) + 1) if (!_wcsnicmp(p, L"PATH=", 5)) path = p + 5;
    GetSystemDirectoryW(sys32, MAX_PATH);
    lstrcatW(sys32, L";");
    printf("PATH=%ls\n", path ? path : L"(none)");
    CHECK(path && count_ci(path, sys32) == 1, "the system's folders once in PATH");
    CHECK(path && count_ci(path, L"C:\\sg-user-path") == 1, "the user's PATH once");
    len = path ? lstrlenW(path) : 0;
    CHECK(len > 16 && !lstrcmpiW(path + len - 16, L";C:\\sg-user-path"), "the user's PATH after the system's");
    DestroyEnvironmentBlock(env);

    /* an installation that writes an environment variable tells the top-level windows */
    cls.lpfnWndProc = wndproc;
    cls.lpszClassName = L"envpath";
    RegisterClassW(&cls);
    hwnd = CreateWindowW(L"envpath", L"envpath", WS_OVERLAPPED, 0, 0, 10, 10, NULL, NULL, NULL, NULL);
    CHECK(hwnd != NULL, "a top-level window to hear broadcasts");
    GetTempPathA(sizeof(dir), dir);
    strcat(dir, "envpath");
    CreateDirectoryA(dir, NULL);
    sprintf(msi, "%s\\t.msi", dir);
    CHECK(build_msi(msi, NULL), "build msi");
    sprintf(cmd, "TARGETDIR=%s REBOOT=ReallySuppress", dir);
    MsiSetInternalUI(INSTALLUILEVEL_NONE, NULL);
    r = MsiInstallProductA(msi, cmd);
    CHECK(r == ERROR_SUCCESS, "install: %u", r);
    len = sizeof(buf);
    buf[0] = 0;
    RegGetValueW(HKEY_CURRENT_USER, L"Environment", L"SGENVPATHTEST", RRF_RT_REG_SZ, NULL, buf, &len);
    CHECK(!lstrcmpW(buf, L"hello"), "the Environment table's variable is written (%ls)", buf);
    CHECK(heard >= 1, "the installation broadcast WM_SETTINGCHANGE \"Environment\" (%d)", heard);
    heard = 0;
    sprintf(cmd, "REMOVE=ALL REBOOT=ReallySuppress");
    r = MsiInstallProductA(msi, cmd);
    CHECK(r == ERROR_SUCCESS, "uninstall: %u", r);
    CHECK(heard >= 1, "the uninstallation broadcast it too (%d)", heard);
    DestroyWindow(hwnd);

    printf("checks %d fails %d\n", checks, fails);
    printf(fails ? "RESULT: FAIL\n" : "RESULT: PASS\n");
    return fails != 0;
}
