#include "Skew.h"

#include "instance/Instances.h"
#include "game/Game.h"

Skew::Skew()
{
	UpdateLayout();
}

void Skew::ToggleSkew() const noexcept
{
	auto tracker = Game::GetGameTracker();

	// Ignore if there's no player instance
	if (tracker->playerInstance == nullptr)
	{
		return;
	}

	tracker->cheatMode = !tracker->cheatMode;

#ifndef TR8
	INSTANCE_Post(tracker->playerInstance, 1048592, tracker->cheatMode);
#else
	INSTANCE_Post(tracker->playerInstance, 12, tracker->cheatMode);
#endif
}

void Skew::Process(UINT msg, WPARAM wParam, LPARAM lParam) const noexcept
{
	auto player = Game::GetPlayerInstance();
	auto tracker = Game::GetGameTracker();

	auto speed = m_speed.GetValue() * tracker->timeMult;

#ifdef TR7_WINS
	// WINS passes PC scan codes in the Win32 key messages. These two
	// physical keys are the same on QWERTY and AZERTY keyboards.
	const auto key = (lParam >> 16) & 0xff;
	const bool up = key == 0x10;
	const bool down = key == 0x2c;
#else
	const bool up = wParam == (m_isAzerty ? 'A' : 'Q');
	const bool down = wParam == (m_isAzerty ? 'W' : 'Z');
#endif

	if (msg == WM_KEYDOWN && up)
	{
		player->position.z += speed;
	}

	if (msg == WM_KEYDOWN && down)
	{
		player->position.z -= speed;
	}
}

void Skew::OnInput(HWND hWnd, UINT msg, WPARAM wParam, LPARAM lParam)
{
	if (msg == WM_KEYUP && wParam == VK_F2)
	{
		ToggleSkew();
	}

	if (msg == WM_INPUTLANGCHANGE)
	{
		UpdateLayout();
	}

	auto tracker = Game::GetGameTracker();

	if (tracker->cheatMode)
	{
		Process(msg, wParam, lParam);
	}
}

void Skew::UpdateLayout() noexcept
{
#ifndef TR7_WINS
	auto layout = GetKeyboardLayout(0);
	auto id = LOWORD(layout);

	m_isAzerty = id == 2060 || id == 1036;
#endif
}