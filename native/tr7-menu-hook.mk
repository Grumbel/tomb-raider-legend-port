# SPDX-FileCopyrightText: 2026 Ingo Ruhnke <grumbel@gmail.com>

# GAME selects the upstream target: TR7 (Legend) or TRAE (Anniversary).
GAME ?= TR7
TARGET ?= TR7-Menu-Hook.asi

CPPFLAGS += -D$(GAME) -DTR7_WINS -DNDEBUG
CPPFLAGS += -DIMGUI_DISABLE_WIN32_DEFAULT_CLIPBOARD_FUNCTIONS
CPPFLAGS += -DIMGUI_IMPL_WIN32_DISABLE_OPTIONAL_HELPERS -DIMGUI_IMPL_WIN32_DISABLE_IME_MESSAGES
CPPFLAGS += -D__int8=char -D__int16=short -D__int32=int
CPPFLAGS += -Isrc -Ivendor/imgui -Ivendor/imgui/backends -Ivendor/jitasm
CPPFLAGS += -Ivendor/minhook/include -Ivendor/patterns -I.windows-headers
CXXFLAGS += -std=c++17 -O2 -msse2 -fms-extensions -fno-operator-names -fpermissive
CFLAGS += -O2
LDLIBS += -ld3d9 -lcomctl32 -limm32

# ScriptDebug is registered only in the Underworld build.
hook_sources := $(filter-out src/modules/ScriptDebug.cpp,$(sort $(shell find src -name '*.cpp')))
cpp_sources := $(hook_sources) $(wildcard vendor/patterns/*.cpp vendor/imgui/*.cpp)
cpp_sources += vendor/imgui/backends/imgui_impl_win32.cpp vendor/imgui/backends/imgui_impl_dx9.cpp
c_sources := $(wildcard vendor/minhook/src/*.c) vendor/minhook/src/hde/hde32.c
objects := $(patsubst %.cpp,%.o,$(cpp_sources)) $(patsubst %.c,%.o,$(c_sources))

$(TARGET): $(objects)
	$(CXX) $(LDFLAGS) -shared -static -Wl,--no-insert-timestamp -o $@ $^ $(LDLIBS)

$(objects): | .windows-headers

# Upstream uses the Windows spelling on a case-insensitive file system.
.windows-headers:
	mkdir -p $@
	printf '#include <windows.h>\n' > $@/Windows.h
	printf '#include <commctrl.h>\n' > $@/Commctrl.h
