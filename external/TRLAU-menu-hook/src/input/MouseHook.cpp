#include <Windows.h>
#include <MinHook.h>

#include "MouseHook.h"

#ifdef TR7_WINS
static void (WINAPI* s_SetMenuPointerMode)(BOOL);
static BOOL (WINAPI* s_GetMenuPointer)(POINT*);

void MouseHook::Init() noexcept
{
	const HMODULE user32 = GetModuleHandleA("user32.dll");
	s_SetMenuPointerMode = reinterpret_cast<decltype(s_SetMenuPointerMode)>(
		GetProcAddress(user32, "WinsSetMenuPointerMode"));
	s_GetMenuPointer = reinterpret_cast<decltype(s_GetMenuPointer)>(
		GetProcAddress(user32, "WinsGetMenuPointer"));
}

void MouseHook::DisableCursorLock(bool disable) noexcept
{
	if (s_SetMenuPointerMode)
		s_SetMenuPointerMode(disable);
}
bool MouseHook::GetPosition(POINT& point) noexcept
{
	return s_GetMenuPointer && s_GetMenuPointer(&point);
}
#else
static bool s_disabled;
static BOOL(WINAPI* s_SetCursorPos)(int, int);

BOOL WINAPI SetCursorPosHook(int X, int Y)
{
	if (s_disabled)
	{
		return TRUE;
	}

	return s_SetCursorPos(X, Y);
}

void MouseHook::Init() noexcept
{
	MH_CreateHookApi(L"user32", "SetCursorPos", SetCursorPosHook, (void**)&s_SetCursorPos);
	MH_EnableHook(MH_ALL_HOOKS);
}

void MouseHook::DisableCursorLock(bool disable) noexcept
{
	s_disabled = disable;
}
#endif
