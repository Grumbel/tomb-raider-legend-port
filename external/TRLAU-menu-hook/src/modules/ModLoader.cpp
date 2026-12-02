#include <Hooking.Patterns.h>
#include <MinHook.h>

#include "ModLoader.h"
#include "util/Hooking.h"

#include "cdc/file/MultiFileSystem.h"

#include "file/FileSystem.h"
#include "file/HookFileSystem.h"
#include "file/MultiFileSystem.h"

static HookFileSystem* CreateHookFileSystem()
{
	auto fileSystem = new HookFileSystem(*(cdc::FileSystem**)GET_ADDRESS(0x10E58C0, 0x838890, 0x9CE27C));

	return fileSystem;
}

// Hooks
static bool(*s_InitPatchArchive)(const char*);
static void(*s_InitArchive)();

#ifdef TR7_WINS
static void(*s_ShutdownArchive)();
static cdc::FileSystem* s_originalFileSystem;
static HookFileSystem* s_hookFileSystem;
static MultiFileSystem* s_multiFileSystem;

static void ShutdownArchive()
{
	if (s_multiFileSystem)
	{
		// The game expects an MSVC scalar deleting destructor. Restore its
		// archive and destroy the MinGW objects within the module that owns them.
		*(cdc::FileSystem**)GET_ADDRESS(0x10E58BC, 0x83888C, 0x9CE278) = s_originalFileSystem;
		delete s_multiFileSystem;
		delete s_hookFileSystem;
		s_multiFileSystem = nullptr;
		s_hookFileSystem = nullptr;
		s_originalFileSystem = nullptr;
	}

	s_ShutdownArchive();
}
#endif

static bool InitPatchArchive(const char* name)
{
	// Let the game add the patch archive to the file system
	auto ret = s_InitPatchArchive(name);

	// Create our hook file system
	auto fileSystem = CreateHookFileSystem();

	// Add the hook file system in front of all other file systems
	auto multiFileSystem = (cdc::MultiFileSystem*)GetFS();
	multiFileSystem->Add(fileSystem, false, true);

	return ret;
}

static void InitArchive()
{
	// Let the game initialize the archive file system
	s_InitArchive();

	// Create our hook file system and multi file system
	auto fileSystem = CreateHookFileSystem();
	auto multiFileSystem = new MultiFileSystem();
	auto originalFileSystem = GetFS();

	// Add the hook and original file system
	multiFileSystem->Add(fileSystem);
	multiFileSystem->Add(originalFileSystem);

#ifdef TR7_WINS
	s_originalFileSystem = originalFileSystem;
	s_hookFileSystem = fileSystem;
	s_multiFileSystem = multiFileSystem;
#endif

	// Overwrite the original file system with ours
	*(cdc::FileSystem**)GET_ADDRESS(0x10E58BC, 0x83888C, 0x9CE278) = multiFileSystem;
}

// Initialize the mod loader and insert all hooks
ModLoader::ModLoader()
{
#if defined(TR7_WINS)
	// Only install the archive wrapper if its matching teardown is active.
	const auto shutdownArchive = (void*)GET_ADDRESS(0x45C6D0, 0x45F610, 0x000000);
	if (MH_CreateHook(shutdownArchive, ShutdownArchive, (void**)&s_ShutdownArchive) == MH_OK &&
		MH_EnableHook(shutdownArchive) == MH_OK)
	{
		MH_CreateHook((void*)GET_ADDRESS(0x45C670, 0x45F5B0, 0x473840), InitArchive, (void**)&s_InitArchive);
	}
#elif !defined(TR8)
	MH_CreateHook((void*)GET_ADDRESS(0x45C670, 0x45F5B0, 0x473840), InitArchive, (void**)&s_InitArchive);
#else
	MH_CreateHook((void*)0x478930, InitPatchArchive, (void**)&s_InitPatchArchive);
#endif

	MH_EnableHook(MH_ALL_HOOKS);
}
