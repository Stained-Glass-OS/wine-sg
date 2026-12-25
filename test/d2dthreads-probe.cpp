/* d2dthreads-probe.exe [SECONDS]: one Direct3D 11 device drawn to by several threads through a multi-threaded Direct2D
 * factory, while the program looks at its own Direct3D state under ID3D11Multithread. Built by test/d2dthreads-gate.sh. */
#include <windows.h>
#include <d3d11.h>
#include <d2d1_1.h>
#include <stdio.h>
struct Mt : IUnknown
{
    virtual void STDMETHODCALLTYPE Enter() = 0; virtual void STDMETHODCALLTYPE Leave() = 0;
    virtual BOOL STDMETHODCALLTYPE SetMultithreadProtected( BOOL ) = 0; virtual BOOL STDMETHODCALLTYPE GetMultithreadProtected() = 0;
};
static const GUID iid_mt = { 0x9b7e4e00, 0x342c, 0x4106, { 0xa1, 0x9f, 0x4f, 0x27, 0x04, 0xf6, 0x89, 0xf0 } };
static volatile LONG stop, foreign, looks, draws, copies, errors;
static ID3D11Device *dev; static ID3D11DeviceContext *ctx; static Mt *mt; static ID3D11RenderTargetView *mine; static ID2D1Device *d2d;
static LONG WINAPI crash( EXCEPTION_POINTERS *e )
{
    printf( "crash %08lx draws=%ld copies=%ld\n", e->ExceptionRecord->ExceptionCode, draws, copies ); fflush( stdout );
    TerminateProcess( GetCurrentProcess(), 3 ); return 0;
}
static ID3D11Texture2D *texture( UINT size )
{
    D3D11_TEXTURE2D_DESC d = { size, size, 1, 1, DXGI_FORMAT_B8G8R8A8_UNORM, { 1, 0 }, D3D11_USAGE_DEFAULT, D3D11_BIND_RENDER_TARGET | D3D11_BIND_SHADER_RESOURCE, 0, 0 };
    ID3D11Texture2D *t = NULL; dev->CreateTexture2D( &d, NULL, &t ); return t;
}
/* a painter: its own device context, target, bitmap and brush */
static DWORD WINAPI paint( void * )
{
    static DWORD bits[64 * 64];
    ID2D1DeviceContext *dc; ID3D11Texture2D *t = texture( 128 ); IDXGISurface *s; ID2D1Bitmap1 *target; ID2D1Bitmap *bmp; ID2D1SolidColorBrush *b;
    D2D1_BITMAP_PROPERTIES1 p = { { DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED }, 96, 96, D2D1_BITMAP_OPTIONS_TARGET | D2D1_BITMAP_OPTIONS_CANNOT_DRAW, NULL };
    D2D1_BITMAP_PROPERTIES q = { { DXGI_FORMAT_B8G8R8A8_UNORM, D2D1_ALPHA_MODE_PREMULTIPLIED }, 96, 96 };
    D2D1_SIZE_U size = { 64, 64 }; D2D1_COLOR_F c = { 1, 0, 0, 1 }; D2D1_RECT_F r = { 10, 10, 90, 90 };
    if (FAILED(d2d->CreateDeviceContext( D2D1_DEVICE_CONTEXT_OPTIONS_NONE, &dc ))) { InterlockedIncrement( &errors ); return 0; }
    t->QueryInterface( __uuidof(IDXGISurface), (void **)&s );
    if (FAILED(dc->CreateBitmapFromDxgiSurface( s, &p, &target ))) { InterlockedIncrement( &errors ); return 0; }
    dc->SetTarget( target ); dc->CreateBitmap( size, bits, 256, &q, &bmp ); dc->CreateSolidColorBrush( &c, NULL, &b );
    while (!stop)
    {
        dc->BeginDraw(); dc->Clear( &c );
        for (int i = 0; i < 20; i++)
        {
            dc->FillRectangle( &r, b ); dc->DrawBitmap( bmp, &r, 0.5f, D2D1_BITMAP_INTERPOLATION_MODE_LINEAR, NULL );
            if (!(i % 4)) { bmp->CopyFromMemory( NULL, bits, 256 ); InterlockedIncrement( &copies ); }
            InterlockedIncrement( &draws );
        }
        if (FAILED(dc->EndDraw())) InterlockedIncrement( &errors );
    }
    return 0;
}
/* the program's own Direct3D, under the lock Direct3D offers: its render target must be there each time it looks */
static DWORD WINAPI look( void * )
{
    while (!stop)
    {
        ID3D11RenderTargetView *v = NULL;
        mt->Enter(); ctx->OMGetRenderTargets( 1, &v, NULL ); mt->Leave();
        InterlockedIncrement( &looks ); if (v != mine) InterlockedIncrement( &foreign );
        if (v) v->Release();
        Sleep( 0 );
    }
    return 0;
}
static BOOL factory_device( D2D1_FACTORY_TYPE type, ID2D1Device **out )
{
    ID2D1Factory1 *f; IDXGIDevice *x;
    if (FAILED(D2D1CreateFactory( type, __uuidof(ID2D1Factory1), NULL, (void **)&f ))) return FALSE;
    dev->QueryInterface( __uuidof(IDXGIDevice), (void **)&x );
    return SUCCEEDED(f->CreateDevice( x, out ));
}
static BOOL make()
{
    if (FAILED(D3D11CreateDevice( NULL, D3D_DRIVER_TYPE_HARDWARE, NULL, D3D11_CREATE_DEVICE_BGRA_SUPPORT, NULL, 0, D3D11_SDK_VERSION, &dev, NULL, &ctx ))) return FALSE;
    return SUCCEEDED(ctx->QueryInterface( iid_mt, (void **)&mt ));
}
int main( int argc, char **argv )
{
    HANDLE h[4]; ID2D1Device *d;
    SetUnhandledExceptionFilter( crash );
    if (!make()) { printf( "SKIP no Direct3D 11 device\n" ); return 77; }
    if (!factory_device( D2D1_FACTORY_TYPE_SINGLE_THREADED, &d )) { printf( "SKIP no Direct2D device\n" ); return 77; }
    BOOL st = mt->GetMultithreadProtected();
    if (!make() || !factory_device( D2D1_FACTORY_TYPE_MULTI_THREADED, &d2d )) return 1;
    printf( "protected mt=%d st=%d\n", mt->GetMultithreadProtected(), st ); fflush( stdout );
    mt->SetMultithreadProtected( TRUE );     /* a program that shares its device does so itself */
    dev->CreateRenderTargetView( texture( 32 ), NULL, &mine ); ctx->OMSetRenderTargets( 1, &mine, NULL );
    for (int i = 0; i < 3; i++) h[i] = CreateThread( NULL, 0, paint, NULL, 0, NULL );
    h[3] = CreateThread( NULL, 0, look, NULL, 0, NULL );
    Sleep( (argc > 1 ? atoi( argv[1] ) : 12) * 1000 ); stop = 1;
    if (WaitForMultipleObjects( 4, h, TRUE, 20000 ) == WAIT_TIMEOUT) { printf( "stuck draws=%ld\n", draws ); fflush( stdout ); TerminateProcess( GetCurrentProcess(), 4 ); }
    printf( "done looks=%ld foreign=%ld draws=%ld copies=%ld errors=%ld\n", looks, foreign, draws, copies, errors ); fflush( stdout );
    TerminateProcess( GetCurrentProcess(), 0 ); return 0;
}
