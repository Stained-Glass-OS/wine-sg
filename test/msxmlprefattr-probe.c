/* msxmlprefattr-gate.sh's probe (3068): setAttributeNode with an attribute
 * made by createNode(NODE_ATTRIBUTE, "p:a", uri) keeps its namespace, so
 * getQualifiedItem / removeQualifiedItem find it by local name + uri
 * (Windows.Data.Xml.Dom SetAttributeNS). Prints "NAME VALUE" lines. */
#define COBJMACROS
#include <windows.h>
#include <initguid.h>
#include <msxml6.h>
#include <stdio.h>

static void oneline(BSTR s)
{
    WCHAR *r, *w;
    if (!s) return;
    for (r = w = s; *r; r++) if (*r != '\r' && *r != '\n' && *r != '\t') *w++ = *r;
    *w = 0;
}

int wmain(void)
{
    IXMLDOMDocument2 *d = NULL, *d2 = NULL;
    IXMLDOMElement *root = NULL;
    IXMLDOMNode *n = NULL, *found = NULL, *removed = NULL;
    IXMLDOMAttribute *attr = NULL, *old = NULL;
    IXMLDOMNamedNodeMap *map = NULL;
    VARIANT_BOOL ok = VARIANT_FALSE;
    VARIANT type;
    BSTR xml = NULL, s = NULL;
    long len = -1;
    HRESULT hr;

    CoInitialize(NULL);
    CoCreateInstance(&CLSID_DOMDocument60, NULL, CLSCTX_INPROC_SERVER, &IID_IXMLDOMDocument2, (void **)&d);
    IXMLDOMDocument2_loadXML(d, SysAllocString(L"<root/>"), &ok);
    printf("loaded %d\n", ok == VARIANT_TRUE);
    IXMLDOMDocument2_get_documentElement(d, &root);

    V_VT(&type) = VT_I4; V_I4(&type) = NODE_ATTRIBUTE;
    hr = IXMLDOMDocument2_createNode(d, type, SysAllocString(L"p:a"), SysAllocString(L"urn:x"), &n);
    printf("created %d\n", hr == S_OK && n);
    IXMLDOMNode_QueryInterface(n, &IID_IXMLDOMAttribute, (void **)&attr);
    IXMLDOMAttribute_put_nodeValue(attr, (V_VT(&type) = VT_BSTR, V_BSTR(&type) = SysAllocString(L"v"), type));
    hr = IXMLDOMElement_setAttributeNode(root, attr, &old);
    printf("set %d\n", hr == S_OK);

    IXMLDOMElement_get_attributes(root, &map);
    hr = IXMLDOMNamedNodeMap_getQualifiedItem(map, SysAllocString(L"a"), SysAllocString(L"urn:x"), &found);
    printf("qualified_found %d\n", hr == S_OK && found);
    if (found)
    {
        IXMLDOMNode_get_namespaceURI(found, &s);
        printf("found_uri %ls\n", s ? s : L"(none)");
        IXMLDOMNode_get_nodeName(found, &s);
        printf("found_name %ls\n", s ? s : L"(none)");
    }
    found = NULL;
    hr = IXMLDOMNamedNodeMap_getQualifiedItem(map, SysAllocString(L"a"), SysAllocString(L"urn:other"), &found);
    printf("other_uri_found %d\n", hr == S_OK && found);

    IXMLDOMElement_get_xml(root, &xml);
    oneline(xml);
    printf("xml %ls\n", xml ? xml : L"(none)");

    /* the xml reloads with the attribute in its namespace */
    CoCreateInstance(&CLSID_DOMDocument60, NULL, CLSCTX_INPROC_SERVER, &IID_IXMLDOMDocument2, (void **)&d2);
    ok = VARIANT_FALSE;
    IXMLDOMDocument2_loadXML(d2, xml, &ok);
    printf("reloaded %d\n", ok == VARIANT_TRUE);
    if (ok == VARIANT_TRUE)
    {
        IXMLDOMElement *r2 = NULL;
        IXMLDOMNamedNodeMap *m2 = NULL;
        IXMLDOMNode *f2 = NULL;
        IXMLDOMDocument2_get_documentElement(d2, &r2);
        IXMLDOMElement_get_attributes(r2, &m2);
        hr = IXMLDOMNamedNodeMap_getQualifiedItem(m2, SysAllocString(L"a"), SysAllocString(L"urn:x"), &f2);
        printf("reloaded_found %d\n", hr == S_OK && f2);
    }

    hr = IXMLDOMNamedNodeMap_removeQualifiedItem(map, SysAllocString(L"a"), SysAllocString(L"urn:x"), &removed);
    printf("removed %d\n", hr == S_OK && removed);
    found = NULL;
    hr = IXMLDOMNamedNodeMap_getQualifiedItem(map, SysAllocString(L"a"), SysAllocString(L"urn:x"), &found);
    printf("gone %d\n", hr == S_FALSE && !found);
    return 0;
}
