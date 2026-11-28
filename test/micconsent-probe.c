/* micconsent-probe: records from the default microphone through WASAPI for a
 * second and prints what came (test/micconsent-gate.sh, patch 8502):
 *
 *   PEAK <largest sample> SILENT <buffers flagged AUDCLNT_BUFFERFLAGS_SILENT> OF <buffers>
 */
#define COBJMACROS
#include <windows.h>
#include <initguid.h>
#include <mmdeviceapi.h>
#include <audioclient.h>
#include <stdio.h>

DEFINE_GUID(SG_CLSID_MMDeviceEnumerator, 0xbcde0395, 0xe52f, 0x467c, 0x8e, 0x3d, 0xc4, 0x57, 0x92, 0x91, 0x69, 0x2e);
DEFINE_GUID(SG_IID_IMMDeviceEnumerator, 0xa95664d2, 0x9614, 0x4f35, 0xa7, 0x46, 0xde, 0x8d, 0xb6, 0x36, 0x17, 0xe6);
DEFINE_GUID(SG_IID_IAudioClient, 0x1cb9ad4c, 0xdbfa, 0x4c32, 0xb1, 0x78, 0xc2, 0xf5, 0x68, 0xa7, 0x03, 0xb2);
DEFINE_GUID(SG_IID_IAudioCaptureClient, 0xc8adbd64, 0xe71e, 0x48a0, 0xa4, 0xde, 0x18, 0x5c, 0x39, 0x5c, 0xd3, 0x17);

int main(void)
{
    IMMDeviceEnumerator *en;
    IMMDevice *dev;
    IAudioClient *client;
    IAudioCaptureClient *cap;
    WAVEFORMATEX *fmt;
    HRESULT hr;
    DWORD start;
    int peak = 0, silent = 0, total = 0;

    CoInitializeEx(NULL, COINIT_MULTITHREADED);
    if (FAILED(hr = CoCreateInstance(&SG_CLSID_MMDeviceEnumerator, NULL, CLSCTX_ALL, &SG_IID_IMMDeviceEnumerator, (void **)&en)) ||
        FAILED(hr = IMMDeviceEnumerator_GetDefaultAudioEndpoint(en, eCapture, eConsole, &dev)) ||
        FAILED(hr = IMMDevice_Activate(dev, &SG_IID_IAudioClient, CLSCTX_ALL, NULL, (void **)&client)) ||
        FAILED(hr = IAudioClient_GetMixFormat(client, &fmt)))
    {
        printf("ERROR %08lx\n", hr);
        return 1;
    }
    if (FAILED(hr = IAudioClient_Initialize(client, AUDCLNT_SHAREMODE_SHARED, 0, 2000000, 0, fmt, NULL)) ||
        FAILED(hr = IAudioClient_GetService(client, &SG_IID_IAudioCaptureClient, (void **)&cap)) ||
        FAILED(hr = IAudioClient_Start(client)))
    {
        printf("ERROR init %08lx\n", hr);
        return 1;
    }
    start = GetTickCount();
    while (GetTickCount() - start < 1500)
    {
        BYTE *data;
        UINT32 frames, i;
        DWORD flags;
        Sleep(20);
        while (IAudioCaptureClient_GetBuffer(cap, &data, &frames, &flags, NULL, NULL) == S_OK)
        {
            total++;
            if (flags & AUDCLNT_BUFFERFLAGS_SILENT) silent++;
            for (i = 0; i < frames * fmt->nChannels; i++)
            {
                int v;
                if (fmt->wBitsPerSample == 32) v = (int)(((float *)data)[i] * 32767.0f);
                else v = ((short *)data)[i];
                if (v < 0) v = -v;
                if (v > peak) peak = v;
            }
            IAudioCaptureClient_ReleaseBuffer(cap, frames);
        }
    }
    printf("PEAK %d SILENT %d OF %d\n", peak, silent, total);
    return 0;
}
