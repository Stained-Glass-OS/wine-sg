/* camconsent-probe: opens a camera that is not there, through Media Foundation
 * and through DirectShow, and prints how each was refused (test/camconsent-gate.sh,
 * patch 8503). It never names a real camera: the symbolic link is made up and
 * the DirectShow index is 99, so a host's webcam is never opened.
 *
 *   MF <hresult> DSHOW <hresult>
 */
#define COBJMACROS
#include <windows.h>
#include <initguid.h>
#include <mfapi.h>
#include <mfidl.h>
#include <dshow.h>
#include <stdio.h>

DEFINE_GUID(SG_MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE, 0xc60ac5fe, 0x252a, 0x478f, 0xa0, 0xef, 0xbc, 0x8f, 0xa5, 0xf7, 0xca, 0xd3);
DEFINE_GUID(SG_VIDCAP_GUID, 0x8ac3587a, 0x4ae7, 0x42d8, 0x99, 0xe0, 0x0a, 0x60, 0x13, 0xee, 0xf9, 0x0f);
DEFINE_GUID(SG_VIDCAP_LINK, 0x58f0aad8, 0x22bf, 0x4f8a, 0xbb, 0x3d, 0xd2, 0xc4, 0x97, 0x8c, 0x6e, 0x2f);
DEFINE_GUID(SG_CLSID_VfwCapture, 0x1b544c22, 0xfd0b, 0x11ce, 0x8c, 0x63, 0x00, 0xaa, 0x00, 0x44, 0xb5, 0x1e);

/* a property bag holding VFWIndex 99 */
static HRESULT WINAPI bag_qi(IPropertyBag *b, REFIID r, void **o) { *o = b; return S_OK; }
static ULONG WINAPI bag_ref(IPropertyBag *b) { return 1; }
static HRESULT WINAPI bag_read(IPropertyBag *b, LPCOLESTR name, VARIANT *v, IErrorLog *e)
{
    if (wcscmp(name, L"VFWIndex")) return E_INVALIDARG;
    V_VT(v) = VT_I4; V_I4(v) = 99; return S_OK;
}
static HRESULT WINAPI bag_write(IPropertyBag *b, LPCOLESTR n, VARIANT *v) { return E_NOTIMPL; }
static IPropertyBagVtbl bag_vtbl = { bag_qi, bag_ref, bag_ref, bag_read, bag_write };
static IPropertyBag bag = { &bag_vtbl };

int main(void)
{
    IMFAttributes *attr;
    IMFMediaSource *src = NULL;
    IPersistPropertyBag *ppb = NULL;
    HRESULT mf, ds;

    CoInitializeEx(NULL, COINIT_MULTITHREADED);
    MFStartup(MF_VERSION, 0);
    MFCreateAttributes(&attr, 2);
    IMFAttributes_SetGUID(attr, &SG_MF_DEVSOURCE_ATTRIBUTE_SOURCE_TYPE, &SG_VIDCAP_GUID);
    IMFAttributes_SetString(attr, &SG_VIDCAP_LINK, L"\\\\?\\sg-gate-no-such-camera");
    mf = MFCreateDeviceSource(attr, &src);
    ds = CoCreateInstance(&SG_CLSID_VfwCapture, NULL, CLSCTX_INPROC_SERVER, &IID_IPersistPropertyBag, (void **)&ppb);
    if (SUCCEEDED(ds)) ds = IPersistPropertyBag_Load(ppb, &bag, NULL);
    printf("MF %08lx DSHOW %08lx\n", (unsigned long)mf, (unsigned long)ds);
    return 0;
}
