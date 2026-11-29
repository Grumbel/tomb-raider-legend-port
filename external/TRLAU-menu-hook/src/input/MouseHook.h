#pragma once

#ifdef TR7_WINS
#include <windows.h>
#endif

class MouseHook
{
public:
	static void Init() noexcept;
	static void DisableCursorLock(bool disable) noexcept;
#ifdef TR7_WINS
	static bool GetPosition(POINT& point) noexcept;
#endif
};