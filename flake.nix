# SPDX-FileCopyrightText: 2026 Ingo Ruhnke <grumbel@gmail.com>
{
  description = "Run Tomb Raider: Legend 1.2 and Anniversary on Linux with the native WINS loader";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
  };

  outputs = { nixpkgs, ... }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      pkgs32 = pkgs.pkgsi686Linux;
      zig = pkgs.fetchurl {
        url = "https://ziglang.org/download/0.16.0/zig-x86_64-linux-0.16.0.tar.xz";
        hash = "sha256-cOSWZKdDdLSLUebz/fv0N/Y5XUJQkFBYi9SavlK6PQA=";
      };

      winrun32 = pkgs.stdenv.mkDerivation {
        pname = "legend-winrun32";
        version = "0";
        src = ./src;
        nativeBuildInputs = [ pkgs.patchelf ];
        dontConfigure = true;
        dontPatchELF = true;
        dontStrip = true;

        buildPhase = ''
          runHook preBuild
          mkdir zig
          tar -xJf ${zig} -C zig --strip-components=1
          export ZIG_GLOBAL_CACHE_DIR="$TMPDIR/zig-global"
          export ZIG_LOCAL_CACHE_DIR="$TMPDIR/zig-local"
          printf '#include <SDL3/SDL.h>\n' > sdl3.h
          ./zig/zig translate-c -target x86-linux-gnu.2.39 -lc \
            -I ${pkgs32.sdl3.dev}/include sdl3.h > wins_sdl3_bindings.zig
          ./zig/zig build-exe winrun32.zig -target x86-linux-gnu.2.39 -mcpu=i386 \
            -O ReleaseFast -lc -dynamic --image-base 0x2000000 \
            -L ${pkgs32.sdl3.lib}/lib -lSDL3
          runHook postBuild
        '';

        installPhase = ''
          runHook preInstall
          install -Dm755 winrun32 "$out/bin/winrun32"
          patchelf --set-interpreter ${pkgs32.glibc}/lib/ld-linux.so.2 \
            --set-rpath ${pkgs.lib.makeLibraryPath [
              pkgs32.glibc
              pkgs32.libglvnd
              pkgs32.libpulseaudio
              pkgs32.openxr-loader
              pkgs32.libuuid.lib
              pkgs32.vulkan-loader
              pkgs32.sdl3.lib
            ]} \
            "$out/bin/winrun32"
          runHook postInstall
        '';
      };

      mingw32 = pkgs.pkgsCross.mingw32;
      # The menu hook's upstream builds one module per game.
      menuHookFor = { game, module }: mingw32.stdenv.mkDerivation {
        pname = "tr7-menu-hook-${pkgs.lib.toLower game}";
        version = "3892806";
        src = ./external/TRLAU-menu-hook;
        patches = [ ./native/tr7-menu-gamepad.patch ];
        buildInputs = [ mingw32.windows.mcfgthreads ];
        dontConfigure = true;
        dontStrip = true;
        enableParallelBuilding = true;
        makeFlags = [ "-f" "${./native/tr7-menu-hook.mk}" "GAME=${game}" "TARGET=${module}" ];
        installPhase = ''
          runHook preInstall
          install -Dm644 ${module} "$out/lib/${module}"
          runHook postInstall
        '';
      };
      menuHook = menuHookFor { game = "TR7"; module = "TR7-Menu-Hook.asi"; };
      menuHookAnniversary = menuHookFor { game = "TRAE"; module = "TRAE-Menu-Hook.asi"; };

      # Keep the 32-bit libdecor plugin independent of the desktop's GTK
      # module and pixbuf loader paths, which can point to 64-bit libraries.
      legendDecorations = pkgs.runCommand "legend-libdecor-plugins" {} ''
        mkdir -p "$out"
        ln -s ${pkgs32.libdecor}/lib/libdecor/plugins-1/libdecor-cairo.so "$out/"
      '';

      # GL drivers and the OpenXR runtime for the 32-bit loader, shared by the
      # launchers.
      hostEnvironment = ''
        # WINS submits GL calls on its own render thread. Mesa's GL
        # marshalling adds costly client-array uploads to this path.
        export mesa_glthread="''${mesa_glthread-false}"
        # Use the Mesa built against winrun32's glibc. The system's
        # /run/opengl-driver-32 follows the NixOS channel and can need a
        # newer glibc than this flake's (Mesa 26.3 needs GLIBC_2.43), which
        # makes every EGL/GLX/Vulkan driver fail to load.
        export LD_LIBRARY_PATH="${pkgs32.mesa}/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
        export LIBGL_DRIVERS_PATH="''${LIBGL_DRIVERS_PATH:-${pkgs32.mesa}/lib/dri}"
        export __EGL_VENDOR_LIBRARY_DIRS="''${__EGL_VENDOR_LIBRARY_DIRS:-${pkgs32.mesa}/share/glvnd/egl_vendor.d}"
        export VK_DRIVER_FILES="''${VK_DRIVER_FILES:-${pkgs32.mesa}/share/vulkan/icd.d}"
        # winrun32 is a 32-bit process. SteamVR's active_runtime.json, and an
        # XR_RUNTIME_JSON that names it, load bin/linux64/vrclient.so. The
        # loader then skips the manifest (ELFCLASS64). Use steamxr_linux32.json
        # beside that file. Its library path is relative, so the variable has
        # to name the real manifest, not the symlink in ~/.config/openxr.
        if [[ -n "''${WINS_XR:-}" && "$WINS_XR" != 0 ]]; then
          xr_dir="''${XDG_CONFIG_HOME:-$HOME/.config}/openxr/1"
          xr_manifest="''${XR_RUNTIME_JSON:-}"
          if [[ -z "$xr_manifest" && -e "$xr_dir/active_runtime.i686.json" ]]; then
            xr_manifest="$xr_dir/active_runtime.i686.json"
          elif [[ -z "$xr_manifest" && -e "$xr_dir/active_runtime.json" ]]; then
            xr_manifest="$xr_dir/active_runtime.json"
          fi
          if [[ -n "$xr_manifest" ]]; then
            runtime=$(realpath -e -- "$xr_manifest" 2>/dev/null || true)
            if [[ -n "$runtime" && -r "''${runtime%/*}/steamxr_linux32.json" ]]; then
              case "$(basename -- "$runtime")" in
                steamxr_linux64.json|active_runtime.json)
                  export XR_RUNTIME_JSON="''${runtime%/*}/steamxr_linux32.json"
                  ;;
                steamxr_linux32.json)
                  export XR_RUNTIME_JSON="$runtime"
                  ;;
              esac
            elif [[ -z "''${XR_RUNTIME_JSON:-}" && ! -e "$xr_dir/active_runtime.i686.json" ]]; then
              echo "No 32-bit OpenXR runtime found: set XR_RUNTIME_JSON or create $xr_dir/active_runtime.i686.json." >&2
            fi
          fi
        fi
      '';

      legend = pkgs.writeShellApplication {
        name = "tomb-raider-legend";
        runtimeInputs = [ pkgs.coreutils ];
        text = ''
          usage='Usage: tomb-raider-legend [OPTIONS] [GAME_DIRECTORY]'
          while (( $# )); do
            case "$1" in
              -h|--help)
                cat <<'HELP'
          Usage: tomb-raider-legend [OPTIONS] [GAME_DIRECTORY]

          Run the older Tomb Raider: Legend 1.2 PC release on Linux
          using WINS and SDL3 on Wayland or X11.

          Options:
            --fullscreen                 Cover the monitor at its current mode.
            --resolution WIDTHxHEIGHT    Set the internal render resolution.
                                          Default: 800x600. Width: 640-4096.
                                          Height: 480-4096.
            --vr                         Show a stereo virtual screen in an OpenXR
                                          headset. Set WINS_STEREO=0 for mono.
            --vr-immersive               Use the headset projection and tracking
                                          with Legend's third-person camera.
            --vr-head-tracking           Enable VR and steer the game camera
                                          with headset rotation.
            --fov DEGREES                Override the game camera's reference
                                          horizontal FOV (35-120 degrees).
            --menu-hook PATH             Load an experimental WINS build of
                                          TR7-Menu-Hook.asi. Disabled by default.
                                          Press F8 to toggle menu focus.
            -h, --help                   Show this help and exit.
            --                           End option parsing.

          GAME_DIRECTORY must contain trl.exe, binkw32.dll and the original
          game data. If omitted, it defaults to:
            ~/games/TombRaiderLegend/drive_c/Program Files/Tomb Raider - Legend

          Options are stored under ''${XDG_CONFIG_HOME:-$HOME/.config}/tomb-raider-legend.
          Saves are stored under ''${XDG_STATE_HOME:-$HOME/.local/state}/tomb-raider-legend.

          Examples:
            nix run .#legend -- --fullscreen --resolution 1920x1080
            nix run .#legend -- --menu-hook ./TR7-Menu-Hook.asi "/path/to/game"

          Build the hook with Premake's --with-wins option and the TR7
          Release configuration. See external/README.md for details.
          HELP
                exit 0
                ;;
              --menu-hook)
                if (( $# < 2 )) || [[ -z "$2" || "$2" == -* ]]; then
                  printf 'Expected a module path after --menu-hook.\n%s\n' "$usage" >&2
                  exit 2
                fi
                if ! WINS_TR7_MENU_HOOK=$(realpath -e -- "$2") || [[ ! -f "$WINS_TR7_MENU_HOOK" || ! -r "$WINS_TR7_MENU_HOOK" ]]; then
                  printf 'Cannot read menu-hook module: %s\n' "$2" >&2
                  exit 1
                fi
                export WINS_TR7_MENU_HOOK
                shift 2
                ;;
              --fullscreen)
                export WINS_FULLSCREEN=1
                shift
                ;;
              --vr|--vr-head-tracking|--vr-immersive)
                if [[ "$1" == --vr-head-tracking ]]; then
                  export WINS_XR_HEAD_TRACKING=1
                fi
                if [[ "$1" == --vr-immersive ]]; then
                  export WINS_XR_IMMERSIVE=1
                fi
                export WINS_XR=1
                export WINS_STEREO="''${WINS_STEREO-parallel}"
                shift
                ;;
              --fov)
                if (( $# < 2 )) || [[ ! "$2" =~ ^[1-9][0-9]{1,2}$ ]] ||
                    (( $2 < 35 || $2 > 120 )); then
                  printf 'Expected a FOV of 35-120 degrees.\n%s\n' "$usage" >&2
                  exit 2
                fi
                export WINS_TR7_FOV="$2"
                shift 2
                ;;
              --resolution)
                if (( $# < 2 )) || [[ -z "$2" || "$2" == -* ]]; then
                  printf 'Expected WIDTHxHEIGHT after --resolution.\n%s\n' "$usage" >&2
                  exit 2
                fi
                export WINS_TR7_RESOLUTION="$2"
                shift 2
                ;;
              --) shift; break ;;
              -*) printf 'Unknown option: %s\n%s\n' "$1" "$usage" >&2; exit 2 ;;
              *) break ;;
            esac
          done
          if (( $# > 1 )); then
            printf 'Expected at most one game directory.\n%s\n' "$usage" >&2
            exit 2
          fi

          game="''${1:-$HOME/games/TombRaiderLegend/drive_c/Program Files/Tomb Raider - Legend}"
          if ! game=$(realpath -e -- "$game") || [[ ! -d "$game" ]]; then
            echo 'Pass the directory of the older Legend 1.2 installation.' >&2
            exit 1
          fi
          if [[ ! -r "$game/trl.exe" || ! -r "$game/binkw32.dll" ]]; then
            echo "trl.exe or binkw32.dll is missing in $game" >&2
            exit 1
          fi
          read -r digest _ < <(sha256sum < "$game/trl.exe")
          if [[ "$digest" != 561622f44955e63f721ae07d9caff1fa6a79fe645e785cbf4bea0b96e2fa393e ]]; then
            echo 'This launcher requires the older Legend 1.2 executable.' >&2
            exit 1
          fi

          data="''${XDG_DATA_HOME:-$HOME/.local/share}/tomb-raider-legend"
          config="''${XDG_CONFIG_HOME:-$HOME/.config}/tomb-raider-legend"
          state="''${XDG_STATE_HOME:-$HOME/.local/state}/tomb-raider-legend"
          mkdir -p -- "$config" "$state"
          data=$(realpath -m -- "$data")
          export WINS_TR7_STATE_DIR
          WINS_TR7_STATE_DIR=$(realpath -e -- "$state")
          export LOCALAPPDATA
          LOCALAPPDATA=$(realpath -e -- "$config")

          if [[ "''${WINS_XR_IMMERSIVE:-}" == 1 ]]; then
            # Legend can save a replacement mode when the headset's adapter
            # does not advertise the previously saved desktop mode.
            desktop_config="$LOCALAPPDATA"
            LOCALAPPDATA="$desktop_config/immersive"
            mkdir -p -- "$LOCALAPPDATA"
            if [[ ! -e "$LOCALAPPDATA/.options-migrated" && -f "$desktop_config/wins_reg.bin" ]]; then
              cp -a --update=none -- "$desktop_config/wins_reg.bin" "$LOCALAPPDATA/"
            fi
          fi

          if [[ "$data" != "$LOCALAPPDATA" &&
                ! -e "$LOCALAPPDATA/.options-migrated" ]]; then
            if [[ -f "$data/wins_reg.bin" ]]; then
              cp -a --update=none -- "$data/wins_reg.bin" "$LOCALAPPDATA/"
            fi
            touch -- "$LOCALAPPDATA/.options-migrated"
          fi

          # Copy legacy saves once without replacing any saves in the new location.
          if [[ "$data" != "$WINS_TR7_STATE_DIR" &&
                ! -e "$WINS_TR7_STATE_DIR/.saves-migrated" ]]; then
            for item in autosave.dat 'Saved Games'; do
              if [[ -e "$data/$item" ]]; then
                cp -a --update=none -- "$data/$item" "$WINS_TR7_STATE_DIR/"
              fi
            done
            touch -- "$WINS_TR7_STATE_DIR/.saves-migrated"
          fi

          stage=$(mktemp -d)
          trap 'rm -rf -- "$stage"' EXIT
          for index in $(seq -w 0 50); do
            asset="bigfile.0$index"
            if [[ ! -r "$game/$asset" ]]; then
              echo "$asset is missing in $game" >&2
              exit 1
            fi
            ln -s -- "$game/$asset" "$stage/$asset"
          done
          cp -- "$game/trl.exe" "$game/binkw32.dll" "$stage/"
          shopt -s nullglob
          for movie in "$game"/*.bik; do
            ln -s -- "$movie" "$stage/"
          done

          export WINS_TR7_USE_DEFAULTS=1
          # Legend lists controllers only at startup. Keep the first XInput
          # slot available so a gamepad attached later can still be selected.
          export WINS_XINPUT_KEEP_SLOT0="''${WINS_XINPUT_KEEP_SLOT0-1}"
          export LIBDECOR_PLUGIN_DIR="''${LIBDECOR_PLUGIN_DIR:-${legendDecorations}}"
          ${hostEnvironment}
          ${winrun32}/bin/winrun32 --run --ignore-missing-imports "$stage/trl.exe"
        '';
      };
      anniversary = pkgs.writeShellApplication {
        name = "tomb-raider-anniversary";
        runtimeInputs = [ pkgs.coreutils ];
        text = ''
          usage='Usage: tomb-raider-anniversary [OPTIONS] [GAME_DIRECTORY]'
          while (( $# )); do
            case "$1" in
              -h|--help)
                cat <<'HELP'
          Usage: tomb-raider-anniversary [OPTIONS] [GAME_DIRECTORY]

          Run the Tomb Raider: Anniversary PC release on Linux using WINS
          and SDL3 on Wayland or X11.

          Options:
            --fullscreen                 Cover the monitor at its current mode.
            --resolution WIDTHxHEIGHT    Set the internal render resolution.
                                          Default: 800x600. Width: 640-4096.
                                          Height: 480-4096.
            --vr                         Show a stereo virtual screen in an OpenXR
                                          headset. Set WINS_STEREO=0 for mono.
            --vr-immersive               Use the headset projection and tracking
                                          with the game's third-person camera.
            --vr-head-tracking           Enable VR and steer the game camera
                                          with headset rotation.
            --fov DEGREES                Override the game camera's reference
                                          horizontal FOV (35-120 degrees).
            --menu-hook PATH             Load a WINS build of TRAE-Menu-Hook.asi
                                          (nix build .#menu-hook-anniversary).
                                          Press F8 to toggle menu focus.
            -h, --help                   Show this help and exit.
            --                           End option parsing.

          GAME_DIRECTORY must contain tra.exe, binkw32.dll and the original
          game data. If omitted, it defaults to:
            ~/games/TombRaiderAnniversary/drive_c/Program Files/Tomb Raider - Anniversary

          Options are stored under ''${XDG_CONFIG_HOME:-$HOME/.config}/tomb-raider-anniversary.
          Saves are stored under ''${XDG_STATE_HOME:-$HOME/.local/state}/tomb-raider-anniversary.
          HELP
                exit 0
                ;;
              --menu-hook)
                if (( $# < 2 )) || [[ -z "$2" || "$2" == -* ]]; then
                  printf 'Expected a module path after --menu-hook.\n%s\n' "$usage" >&2
                  exit 2
                fi
                if ! WINS_TR7_MENU_HOOK=$(realpath -e -- "$2") || [[ ! -f "$WINS_TR7_MENU_HOOK" || ! -r "$WINS_TR7_MENU_HOOK" ]]; then
                  printf 'Cannot read menu-hook module: %s\n' "$2" >&2
                  exit 1
                fi
                export WINS_TR7_MENU_HOOK
                shift 2
                ;;
              --fullscreen)
                export WINS_FULLSCREEN=1
                shift
                ;;
              --vr|--vr-head-tracking|--vr-immersive)
                if [[ "$1" == --vr-head-tracking ]]; then
                  export WINS_XR_HEAD_TRACKING=1
                fi
                if [[ "$1" == --vr-immersive ]]; then
                  export WINS_XR_IMMERSIVE=1
                fi
                export WINS_XR=1
                export WINS_STEREO="''${WINS_STEREO-parallel}"
                shift
                ;;
              --fov)
                if (( $# < 2 )) || [[ ! "$2" =~ ^[1-9][0-9]{1,2}$ ]] ||
                    (( $2 < 35 || $2 > 120 )); then
                  printf 'Expected a FOV of 35-120 degrees.\n%s\n' "$usage" >&2
                  exit 2
                fi
                export WINS_TR7_FOV="$2"
                shift 2
                ;;
              --resolution)
                if (( $# < 2 )) || [[ -z "$2" || "$2" == -* ]]; then
                  printf 'Expected WIDTHxHEIGHT after --resolution.\n%s\n' "$usage" >&2
                  exit 2
                fi
                export WINS_TR7_RESOLUTION="$2"
                shift 2
                ;;
              --) shift; break ;;
              -*) printf 'Unknown option: %s\n%s\n' "$1" "$usage" >&2; exit 2 ;;
              *) break ;;
            esac
          done
          if (( $# > 1 )); then
            printf 'Expected at most one game directory.\n%s\n' "$usage" >&2
            exit 2
          fi

          game="''${1:-$HOME/games/TombRaiderAnniversary/drive_c/Program Files/Tomb Raider - Anniversary}"
          if ! game=$(realpath -e -- "$game") || [[ ! -d "$game" ]]; then
            echo 'Pass the directory of the Anniversary installation.' >&2
            exit 1
          fi
          if [[ ! -r "$game/tra.exe" || ! -r "$game/binkw32.dll" ]]; then
            echo "tra.exe or binkw32.dll is missing in $game" >&2
            exit 1
          fi
          read -r digest _ < <(sha256sum < "$game/tra.exe")
          if [[ "$digest" != 2d06721da8dca05cf2fa06a21de09cedb86f661f7697daa94fd4d026b2baf06c ]]; then
            echo 'This launcher requires the Anniversary executable it was tested with.' >&2
            exit 1
          fi

          config="''${XDG_CONFIG_HOME:-$HOME/.config}/tomb-raider-anniversary"
          state="''${XDG_STATE_HOME:-$HOME/.local/state}/tomb-raider-anniversary"
          mkdir -p -- "$config" "$state"
          export WINS_TR7_STATE_DIR LOCALAPPDATA
          WINS_TR7_STATE_DIR=$(realpath -e -- "$state")
          LOCALAPPDATA=$(realpath -e -- "$config")

          stage=$(mktemp -d)
          trap 'rm -rf -- "$stage"' EXIT
          for index in $(seq -w 0 26); do
            asset="bigfile.0$index"
            if [[ ! -r "$game/$asset" ]]; then
              echo "$asset is missing in $game" >&2
              exit 1
            fi
            ln -s -- "$game/$asset" "$stage/$asset"
          done
          cp -- "$game/tra.exe" "$game/binkw32.dll" "$stage/"
          shopt -s nullglob
          for movie in "$game"/*.bik; do
            ln -s -- "$movie" "$stage/"
          done

          export WINS_TR7_USE_DEFAULTS=1
          export WINS_XINPUT_KEEP_SLOT0="''${WINS_XINPUT_KEEP_SLOT0-1}"
          export LIBDECOR_PLUGIN_DIR="''${LIBDECOR_PLUGIN_DIR:-${legendDecorations}}"
          ${hostEnvironment}
          ${winrun32}/bin/winrun32 --run --ignore-missing-imports "$stage/tra.exe"
        '';
      };
      withMenuHook = pkgs.writeShellApplication {
        name = "tomb-raider-legend-with-menu-hook";
        text = ''
          exec ${legend}/bin/tomb-raider-legend --menu-hook "${menuHook}/lib/TR7-Menu-Hook.asi" "$@"
        '';
      };
      anniversaryWithMenuHook = pkgs.writeShellApplication {
        name = "tomb-raider-anniversary-with-menu-hook";
        text = ''
          exec ${anniversary}/bin/tomb-raider-anniversary --menu-hook "${menuHookAnniversary}/lib/TRAE-Menu-Hook.asi" "$@"
        '';
      };
      # Neither game is the default: `nix run` lists the launchers.
      help = pkgs.writeShellApplication {
        name = "tomb-raider-help";
        text = ''
          cat <<'HELP'
          Tomb Raider: Legend and Anniversary for Linux (WINS loader)

          Pick a game:
            nix run .#legend                        Tomb Raider: Legend 1.2
            nix run .#anniversary                   Tomb Raider: Anniversary
            nix run .#legend-with-menu-hook         Legend with the TRLAU menu hook (F8)
            nix run .#anniversary-with-menu-hook    Anniversary with the menu hook (F8)

          Pass options after "--", for example:
            nix run .#legend -- --help
            nix run .#legend -- --fullscreen --resolution 1920x1080
            nix run .#anniversary -- --vr "/path/to/Tomb Raider - Anniversary"

          Without a game directory, the launchers look in:
            ~/games/TombRaiderLegend/drive_c/Program Files/Tomb Raider - Legend
            ~/games/TombRaiderAnniversary/drive_c/Program Files/Tomb Raider - Anniversary

          Other outputs:
            nix build .#winrun32                    the loader alone
            nix build .#menu-hook-legend            TR7-Menu-Hook.asi
            nix build .#menu-hook-anniversary       TRAE-Menu-Hook.asi
          HELP
        '';
      };
    in
    {
      packages.${system} = {
        default = help;
        inherit winrun32 legend anniversary;
        menu-hook-legend = menuHook;
        menu-hook-anniversary = menuHookAnniversary;
        legend-with-menu-hook = withMenuHook;
        anniversary-with-menu-hook = anniversaryWithMenuHook;
      };
      apps.${system} = {
        default = {
          type = "app";
          program = "${help}/bin/tomb-raider-help";
          meta.description = "List the games and how to run them";
        };
        legend = {
          type = "app";
          program = "${legend}/bin/tomb-raider-legend";
          meta.description = "Run the older Tomb Raider: Legend 1.2 installation";
        };
        anniversary = {
          type = "app";
          program = "${anniversary}/bin/tomb-raider-anniversary";
          meta.description = "Run the Tomb Raider: Anniversary installation";
        };
        legend-with-menu-hook = {
          type = "app";
          program = "${withMenuHook}/bin/tomb-raider-legend-with-menu-hook";
          meta.description = "Run Legend 1.2 with the vendored TR7 menu hook build";
        };
        anniversary-with-menu-hook = {
          type = "app";
          program = "${anniversaryWithMenuHook}/bin/tomb-raider-anniversary-with-menu-hook";
          meta.description = "Run Anniversary with the vendored TRAE menu hook build";
        };
      };
    };
}
