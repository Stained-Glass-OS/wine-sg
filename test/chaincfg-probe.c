/* test/chaincfg-gate.sh's probe (8552): CertCreateCertificateChainEngine takes Windows 7's
 * CERT_CHAIN_ENGINE_CONFIG (with dwExclusiveFlags), as programs built with the Windows SDK, mingw or
 * Rust's windows-sys pass it, and honours its exclusive root.
 *   Size=<n> <ok 0|1> <error>   for the sizes Windows knows and a wrong one
 *   ExclusiveTrusted=0|1         a self-signed certificate in hExclusiveRoot chains to a trusted root
 * SPDX-License-Identifier: LGPL-2.1-or-later */
#include <windows.h>
#include <wincrypt.h>
#include <stddef.h>
#include <stdio.h>

int main( void )
{
    CERT_CHAIN_ENGINE_CONFIG config;
    HCERTCHAINENGINE engine;
    DWORD sizes[4], i;
    BYTE name_buf[256];
    CERT_NAME_BLOB name = { sizeof(name_buf), name_buf };
    PCCERT_CONTEXT cert;
    HCERTSTORE root;
    CERT_CHAIN_PARA para = { sizeof(para) };
    PCCERT_CHAIN_CONTEXT chain;

    setvbuf( stdout, NULL, _IONBF, 0 );
    sizes[0] = offsetof(CERT_CHAIN_ENGINE_CONFIG, hExclusiveRoot);           /* before Windows 7 */
    sizes[1] = offsetof(CERT_CHAIN_ENGINE_CONFIG, dwExclusiveFlags);         /* Wine's old size */
    sizes[2] = sizeof(CERT_CHAIN_ENGINE_CONFIG);                             /* Windows 7's */
    sizes[3] = 12;                                                           /* none */
    for (i = 0; i < 4; i++)
    {
        BOOL ok;
        memset( &config, 0, sizeof(config) );
        config.cbSize = sizes[i];
        SetLastError( 0xdeadbeef );
        ok = CertCreateCertificateChainEngine( &config, &engine );
        printf( "Size=%lu %d %#lx\n", sizes[i], ok, ok ? 0 : GetLastError() );
        if (ok) CertFreeCertificateChainEngine( engine );
    }

    if (!CertStrToNameA( X509_ASN_ENCODING, "CN=SG chaincfg test", CERT_X500_NAME_STR, NULL, name_buf, &name.cbData, NULL ))
        return 1;
    if (!(cert = CertCreateSelfSignCertificate( 0, &name, 0, NULL, NULL, NULL, NULL, NULL ))) return 1;
    root = CertOpenStore( CERT_STORE_PROV_MEMORY, 0, 0, 0, NULL );
    CertAddCertificateContextToStore( root, cert, CERT_STORE_ADD_ALWAYS, NULL );
    memset( &config, 0, sizeof(config) );
    config.cbSize = sizeof(config);
    config.hExclusiveRoot = root;
    if (!CertCreateCertificateChainEngine( &config, &engine )) { printf( "ExclusiveTrusted=0 (no engine)\n" ); return 0; }
    if (CertGetCertificateChain( engine, cert, NULL, NULL, &para, 0, NULL, &chain ))
    {
        printf( "ExclusiveTrusted=%d\n", !(chain->TrustStatus.dwErrorStatus & CERT_TRUST_IS_UNTRUSTED_ROOT) );
        CertFreeCertificateChain( chain );
    }
    CertFreeCertificateChainEngine( engine );
    return 0;
}
