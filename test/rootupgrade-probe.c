/* rootupgrade-probe.c (test/rootupgrade-gate.sh; patches/sg/0042): the machine's Root store and the records of what
 * Wine imported into it.
 *   add FILE.der            into HKLM's Root store
 *   del FILE.der            out of it
 *   state FILE.der...       a line for each: NAME registry=0|1 trusted=0|1 imported=0|1
 *   count                   how many certificates the machine's store has
 *   wine10 HOW FILE.der...  makes the prefix one of our Wine 10's: no HostImportedCertificates, and in
 *                           HKLM\Software\Wine\Crypt32 every certificate of the store but the FILEs (as Wine 10 wrote it);
 *                           HOW: record; none (no record); short, text, empty (broken ones: a byte missing, REG_SZ, no
 *                           data); user (none, but one in HKCU and one in the 32-bit view of HKLM)
 *   list FILE.der           puts FILE's hash on that record
 *   crypt FILE.der          tries to empty the record and to put FILE into the machine's store, as this user may
 */
#include <windows.h>
#include <wincrypt.h>
#include <stdio.h>
#include <string.h>

#define ROOTS L"Software\\Microsoft\\SystemCertificates\\Root\\Certificates"
#define REC10 L"Software\\Wine\\Crypt32"
#define REC12 L"Software\\Wine\\HostImportedCertificates"

static PCCERT_CONTEXT load(const char *name)
{
    static BYTE der[8192];
    FILE *f = fopen(name, "rb");
    DWORD len;
    if (!f) { printf("no %s\n", name); exit(2); }
    len = fread(der, 1, sizeof(der), f);
    fclose(f);
    return CertCreateCertificateContext(X509_ASN_ENCODING, der, len);
}

static void hash_of(PCCERT_CONTEXT cert, BYTE *hash, WCHAR *str)
{
    DWORD size = 20, i;
    CertGetCertificateContextProperty(cert, CERT_SHA1_HASH_PROP_ID, hash, &size);
    for (i = 0; i < 20; i++) wsprintfW(str + 2 * i, L"%02X", hash[i]);
}

static HCERTSTORE machine(DWORD flags)
{
    return CertOpenStore(CERT_STORE_PROV_SYSTEM_W, 0, 0, CERT_SYSTEM_STORE_LOCAL_MACHINE | flags, L"Root");
}

/* what a program is told of a certificate this root issued to itself */
static int trusted(PCCERT_CONTEXT cert)
{
    CERT_CHAIN_PARA para = { sizeof(para) };
    PCCERT_CHAIN_CONTEXT chain;
    int ret;
    if (!CertGetCertificateChain(NULL, cert, NULL, NULL, &para, CERT_CHAIN_CACHE_ONLY_URL_RETRIEVAL, NULL, &chain)) return -1;
    ret = !(chain->TrustStatus.dwErrorStatus & CERT_TRUST_IS_UNTRUSTED_ROOT);
    CertFreeCertificateChain(chain);
    return ret;
}

static LSTATUS put(HKEY root, REGSAM view, DWORD type, const void *data, DWORD size)
{
    HKEY key;
    LSTATUS r = RegCreateKeyExW(root, REC10, 0, NULL, 0, KEY_SET_VALUE | view, NULL, &key, NULL);
    if (r) return r;
    r = RegSetValueExW(key, L"ImportedRootCerts", 0, type, data, size);
    RegCloseKey(key);
    return r;
}

int main(int argc, char **argv)
{
    static BYTE record[20 * 2048];
    PCCERT_CONTEXT cert = NULL;
    BYTE hash[20];
    WCHAR str[41], path[200];
    HCERTSTORE store;
    HKEY key;
    int i;

    setvbuf(stdout, NULL, _IONBF, 0);
    if (argc < 2) return 2;
    if (!strcmp(argv[1], "add"))
    {
        store = machine(0);
        i = CertAddCertificateContextToStore(store, load(argv[2]), CERT_STORE_ADD_REPLACE_EXISTING, NULL);
        printf("add=%d\n", i);
        CertCloseStore(store, 0);
        return !i;
    }
    if (!strcmp(argv[1], "del"))
    {
        store = machine(0);
        cert = CertFindCertificateInStore(store, X509_ASN_ENCODING, 0, CERT_FIND_EXISTING, load(argv[2]), NULL);
        printf("del=%d\n", cert && CertDeleteCertificateFromStore(cert));
        CertCloseStore(store, 0);
        return 0;
    }
    if (!strcmp(argv[1], "count"))
    {
        store = machine(CERT_STORE_READONLY_FLAG);
        for (i = 0; (cert = CertEnumCertificatesInStore(store, cert)); i++) ;
        printf("count=%d\n", i);
        return 0;
    }
    if (!strcmp(argv[1], "state"))
    {
        for (i = 2; i < argc; i++)
        {
            int t, r, m;
            cert = load(argv[i]);
            hash_of(cert, hash, str);
            t = trusted(cert);   /* first: it makes this process look after the store */
            wsprintfW(path, ROOTS L"\\%s", str);
            r = !RegOpenKeyExW(HKEY_LOCAL_MACHINE, path, 0, KEY_READ, &key);
            m = !RegGetValueW(HKEY_LOCAL_MACHINE, REC12, str, RRF_RT_ANY | RRF_SUBKEY_WOW6464KEY, NULL, NULL, NULL);
            printf("%s registry=%d trusted=%d imported=%d\n", argv[i], r, t, m);
        }
        return 0;
    }
    if (!strcmp(argv[1], "wine10"))
    {
        const char *how = argv[2];
        DWORD n = 0, k;
        store = machine(0);
        while ((cert = CertEnumCertificatesInStore(store, cert)))
        {
            for (k = 3; k < argc; k++)
                if (CertCompareCertificate(X509_ASN_ENCODING, cert->pCertInfo, load(argv[k])->pCertInfo)) break;
            if (k < argc || n == 2048) continue;
            hash_of(cert, record + 20 * n++, str);
        }
        CertCloseStore(store, 0);
        RegDeleteKeyExW(HKEY_LOCAL_MACHINE, REC12, KEY_WOW64_64KEY, 0);
        RegDeleteKeyExW(HKEY_LOCAL_MACHINE, REC10, KEY_WOW64_64KEY, 0);
        if (!strcmp(how, "record")) put(HKEY_LOCAL_MACHINE, KEY_WOW64_64KEY, REG_BINARY, record, 20 * n);
        else if (!strcmp(how, "short")) put(HKEY_LOCAL_MACHINE, KEY_WOW64_64KEY, REG_BINARY, record, 20 * n - 1);
        else if (!strcmp(how, "text")) put(HKEY_LOCAL_MACHINE, KEY_WOW64_64KEY, REG_SZ, record, 20 * n);
        else if (!strcmp(how, "empty")) put(HKEY_LOCAL_MACHINE, KEY_WOW64_64KEY, REG_BINARY, record, 0);
        else if (!strcmp(how, "user"))
        {
            put(HKEY_CURRENT_USER, 0, REG_BINARY, record, 20 * n);
            put(HKEY_LOCAL_MACHINE, KEY_WOW64_32KEY, REG_BINARY, record, 20 * n);
        }
        printf("wine10=%s imported=%lu\n", how, n);
        return 0;
    }
    if (!strcmp(argv[1], "list"))
    {
        DWORD size = sizeof(record) - 20;
        if (RegGetValueW(HKEY_LOCAL_MACHINE, REC10, L"ImportedRootCerts", RRF_RT_REG_BINARY | RRF_SUBKEY_WOW6464KEY, NULL, record, &size)) return 1;
        hash_of(load(argv[2]), record + size, str);
        printf("list=%ld\n", put(HKEY_LOCAL_MACHINE, KEY_WOW64_64KEY, REG_BINARY, record, size + 20));
        return 0;
    }
    if (!strcmp(argv[1], "crypt"))
    {
        printf("record=%ld\n", put(HKEY_LOCAL_MACHINE, KEY_WOW64_64KEY, REG_BINARY, record, 20));
        store = machine(0);
        i = store && CertAddCertificateContextToStore(store, load(argv[2]), CERT_STORE_ADD_REPLACE_EXISTING, NULL);
        if (store) CertCloseStore(store, 0);
        hash_of(load(argv[2]), hash, str);
        wsprintfW(path, ROOTS L"\\%s", str);
        printf("planted=%d\n", !RegOpenKeyExW(HKEY_LOCAL_MACHINE, path, 0, KEY_READ, &key));
        return 0;
    }
    return 2;
}
