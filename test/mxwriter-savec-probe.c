/* mxwriter-savec-gate.sh's probe (wine-sg 1480): test/mxwriter-save-probe.js in C,
 * for builds without cscript -- what Delphi's xmldoc does to save formatted XML:
 * a SAX reader feeding an MXXMLWriter through the VB interfaces.
 * Usage: probe.exe 3.0|6.0. Prints "step: ok [value]" or "step: ERROR hr". */
#define COBJMACROS
#include <windows.h>
#include <initguid.h>
#include <msxml6.h>
#include <stdio.h>

static void step(const char *name, HRESULT hr)
{
    if (SUCCEEDED(hr)) printf("%s: ok\n", name);
    else printf("%s: ERROR %08lx\n", name, hr);
}

int wmain(int argc, WCHAR **argv)
{
    const WCHAR *ver = argc > 1 ? argv[1] : L"3.0";
    WCHAR progid[64];
    CLSID clsid;
    IVBSAXXMLReader *r = NULL;
    IMXWriter *w = NULL;
    IVBSAXContentHandler *ch = NULL;
    IUnknown *unk = NULL;
    VARIANT v;
    HRESULT hr;

    CoInitialize(NULL);
    swprintf(progid, 64, L"Msxml2.SAXXMLReader.%ls", ver);
    CLSIDFromProgID(progid, &clsid);
    hr = CoCreateInstance(&clsid, NULL, CLSCTX_INPROC_SERVER, &IID_IVBSAXXMLReader, (void **)&r);
    step("reader", hr);
    swprintf(progid, 64, L"Msxml2.MXXMLWriter.%ls", ver);
    CLSIDFromProgID(progid, &clsid);
    hr = CoCreateInstance(&clsid, NULL, CLSCTX_INPROC_SERVER, &IID_IMXWriter, (void **)&w);
    step("writer", hr);
    if (!r || !w) return 1;

    V_VT(&v) = VT_BSTR; V_BSTR(&v) = SysAllocString(L"");
    step("output = ''", IMXWriter_put_output(w, v));
    step("indent", IMXWriter_put_indent(w, VARIANT_TRUE));
    step("omitXMLDeclaration", IMXWriter_put_omitXMLDeclaration(w, VARIANT_FALSE));
    IMXWriter_QueryInterface(w, &IID_IVBSAXContentHandler, (void **)&ch);
    step("contentHandler", IVBSAXXMLReader_putref_contentHandler(r, ch));
    IMXWriter_QueryInterface(w, &IID_IUnknown, (void **)&unk);
    V_VT(&v) = VT_UNKNOWN; V_UNKNOWN(&v) = unk;
    step("lexical-handler", IVBSAXXMLReader_putProperty(r, (BSTR)L"http://xml.org/sax/properties/lexical-handler", v));
    step("declaration-handler", IVBSAXXMLReader_putProperty(r, (BSTR)L"http://xml.org/sax/properties/declaration-handler", v));
    V_VT(&v) = VT_BSTR; V_BSTR(&v) = SysAllocString(L"<a><b>x</b><!-- c --></a>");
    step("parse", IVBSAXXMLReader_parse(r, v));
    VariantInit(&v);
    hr = IMXWriter_get_output(w, &v);
    if (SUCCEEDED(hr) && V_VT(&v) == VT_BSTR)
    {
        /* line breaks as \n, the way the .js probe prints them */
        WCHAR *s = V_BSTR(&v);
        printf("output: ok ");
        for (; *s; s++)
        {
            if (*s == '\r' && s[1] == '\n') continue;
            if (*s == '\n') printf("\\n");
            else printf("%lc", *s);
        }
        printf("\n");
    }
    else
        step("output", FAILED(hr) ? hr : E_FAIL);
    return 0;
}
