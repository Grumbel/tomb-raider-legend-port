// SPDX-FileCopyrightText: 2026 Ingo Ruhnke <grumbel@gmail.com>

#define COBJMACROS
#include <windows.h>
#include <d3d9.h>
void WINAPI probe(void)
{
    IDirect3D9 *d3d = Direct3DCreate9(D3D_SDK_VERSION);
    if (!d3d) ExitProcess(1);
    D3DPRESENT_PARAMETERS p = {0};
    p.Windowed = TRUE;
    p.BackBufferWidth = 2;
    p.BackBufferHeight = 2;
    p.BackBufferFormat = D3DFMT_X8R8G8B8;
    p.SwapEffect = D3DSWAPEFFECT_DISCARD;
    IDirect3DDevice9 *device = NULL;
    if (FAILED(IDirect3D9_CreateDevice(d3d, 0, D3DDEVTYPE_HAL, NULL,
        D3DCREATE_SOFTWARE_VERTEXPROCESSING, &p, &device))) ExitProcess(2);
    p.BackBufferWidth = 480;
    p.BackBufferHeight = 320;
    IDirect3DSwapChain9 *chain = NULL;
    if (FAILED(IDirect3DDevice9_CreateAdditionalSwapChain(device, &p, &chain))) ExitProcess(3);
    IDirect3DSurface9 *buffer = NULL;
    if (FAILED(IDirect3DSwapChain9_GetBackBuffer(chain, 0, D3DBACKBUFFER_TYPE_MONO, &buffer))) ExitProcess(4);
    D3DSURFACE_DESC desc;
    if (FAILED(IDirect3DSurface9_GetDesc(buffer, &desc)) || desc.Width != 480 || desc.Height != 320) ExitProcess(5);
    if (FAILED(IDirect3DDevice9_SetRenderTarget(device, 0, buffer))) ExitProcess(6);
    if (FAILED(IDirect3DDevice9_Clear(device, 0, NULL, D3DCLEAR_TARGET, 0xff369955, 1.0f, 0))) ExitProcess(7);
    if (FAILED(IDirect3DSwapChain9_Present(chain, NULL, NULL, NULL, NULL, 0))) ExitProcess(8);
    IDirect3DSurface9_Release(buffer);
    IDirect3DSwapChain9_Release(chain);
    ExitProcess(0);
}
