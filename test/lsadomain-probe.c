/* lsadomain-probe.c (patches/sg/8801): what the LSA says about the domain of a computer in a workgroup, as
 * Windows says it, and Cygwin/MSYS2's reading of it. cygwin's uinfo.cc takes the computer for a domain
 * controller when PolicyDnsDomainInformation's SID equals the account domain's, and then maps local accounts as
 * foreign ("STAINED-GLASS+alice", uid 0xfe5007d0). The gate points SG_SMB_CONF at a stand-in smb.conf whose
 * workgroup is SGTESTGRP. */
#include <windows.h>
#include <ntsecapi.h>
#include <lm.h>
#include <dsgetdc.h>
#include <stdio.h>

#ifndef STATUS_SUCCESS
#define STATUS_SUCCESS ((NTSTATUS)0)
#endif

static int failures;
#define CHECK(c, ...) do { if (c) printf("ok    "); else { printf("FAIL  "); failures++; } printf(__VA_ARGS__); printf("\n"); } while (0)

static int ustr_eq(const LSA_UNICODE_STRING *u, const WCHAR *s)
{
    int n = lstrlenW(s);
    return u->Buffer && u->Length == n * sizeof(WCHAR) && !_wcsnicmp(u->Buffer, s, n);
}

int main(void)
{
    LSA_OBJECT_ATTRIBUTES attrs = { sizeof(attrs) };
    POLICY_DNS_DOMAIN_INFO *dns = NULL;
    POLICY_PRIMARY_DOMAIN_INFO *primary = NULL;
    POLICY_ACCOUNT_DOMAIN_INFO *account = NULL;
    DOMAIN_CONTROLLER_INFOW *dc = NULL;
    WCHAR computer[MAX_COMPUTERNAME_LENGTH + 1], name[256], dom[256], *join = NULL;
    DWORD size = ARRAYSIZE(computer), nlen = ARRAYSIZE(name), dlen = ARRAYSIZE(dom), ret;
    NETSETUP_JOIN_STATUS jtype;
    SID_NAME_USE use;
    BYTE tokbuf[512];
    TOKEN_USER *tu = (TOKEN_USER *)tokbuf;
    HANDLE token;
    LSA_HANDLE lsa;
    NTSTATUS status;
    int is_dc, member;

    GetComputerNameW(computer, &size);
    status = LsaOpenPolicy(NULL, &attrs, POLICY_VIEW_LOCAL_INFORMATION, &lsa);
    CHECK(status == STATUS_SUCCESS, "LsaOpenPolicy 0x%08lx", status);
    if (status) { printf("RESULT: FAIL\n"); return 1; }

    status = LsaQueryInformationPolicy(lsa, PolicyDnsDomainInformation, (void **)&dns);
    CHECK(status == STATUS_SUCCESS && dns, "PolicyDnsDomainInformation 0x%08lx", status);
    status = LsaQueryInformationPolicy(lsa, PolicyPrimaryDomainInformation, (void **)&primary);
    CHECK(status == STATUS_SUCCESS && primary, "PolicyPrimaryDomainInformation 0x%08lx", status);
    status = LsaQueryInformationPolicy(lsa, PolicyAccountDomainInformation, (void **)&account);
    CHECK(status == STATUS_SUCCESS && account, "PolicyAccountDomainInformation 0x%08lx", status);
    if (!dns || !primary || !account) { printf("RESULT: FAIL\n"); return 1; }

    CHECK(!dns->Sid, "DNS domain information: no domain SID (a workgroup computer)");
    CHECK(!dns->DnsDomainName.Length && !dns->DnsForestName.Length, "DNS domain information: no DNS domain or forest name");
    CHECK(ustr_eq(&dns->Name, L"SGTESTGRP"), "DNS domain information: the name is the workgroup's (%.*ls)",
          (int)(dns->Name.Length / sizeof(WCHAR)), dns->Name.Buffer ? dns->Name.Buffer : L"");
    CHECK(!primary->Sid, "primary domain: no SID");
    CHECK(ustr_eq(&primary->Name, L"SGTESTGRP"), "primary domain: the workgroup's name (%.*ls)",
          (int)(primary->Name.Length / sizeof(WCHAR)), primary->Name.Buffer ? primary->Name.Buffer : L"");
    CHECK(account->DomainSid && ustr_eq(&account->DomainName, computer), "account domain: the computer's, with a SID");

    ret = NetGetJoinInformation(NULL, &join, &jtype);
    CHECK(ret == NERR_Success && jtype == NetSetupWorkgroupName && join && ustr_eq(&primary->Name, join),
          "NetGetJoinInformation names the same workgroup");
    if (join) NetApiBufferFree(join);

    ret = DsGetDcNameW(NULL, NULL, NULL, NULL, 0, &dc);
    CHECK(ret == ERROR_NO_SUCH_DOMAIN, "DsGetDcName with no domain: ERROR_NO_SUCH_DOMAIN (%lu)", ret);
    if (!ret && dc) NetApiBufferFree(dc);

    /* cygwin uinfo.cc cygheap_domain_info::init and fetch_account_from_windows */
    is_dc = dns->Sid && account->DomainSid && EqualSid(dns->Sid, account->DomainSid);
    member = dns->Sid != NULL;
    CHECK(!is_dc, "Cygwin's test: not a domain controller");
    CHECK(!member, "Cygwin's test: not a domain member");
    OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token);
    GetTokenInformation(token, TokenUser, tokbuf, sizeof(tokbuf), &size);
    CloseHandle(token);
    CHECK(LookupAccountSidW(NULL, tu->User.Sid, name, &nlen, dom, &dlen, &use) && use == SidTypeUser,
          "LookupAccountSid of this user (%ls\\%ls)", dom, name);
    CHECK(!is_dc && ustr_eq(&account->DomainName, dom),
          "Cygwin's test: the user is a local account (its domain is the account domain)");

    LsaFreeMemory(dns); LsaFreeMemory(primary); LsaFreeMemory(account);
    LsaClose(lsa);
    printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
    return failures != 0;
}
