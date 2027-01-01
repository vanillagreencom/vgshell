{
  description = "VGS, a desktop shell for Hyprland on Quickshell";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
  # The kendex command Jarvis requires, kendex's own flake package (D126).
  # Its nixpkgs stays its own: kendex builds with a newer rustc than a
  # followed nixpkgs may carry.
  inputs.kendex.url = "github:vanillagreencom/kendex";

  outputs = { self, nixpkgs, kendex }:
    let
      inherit (nixpkgs) lib;
      systems = [ "x86_64-linux" "aarch64-linux" ];
      engineSource = ./packaging/arch/vgshell-quickshell/quickshell-source.sh;
      enginePin = name:
        let
          prefix = "_engine_${name}=";
          lines = lib.splitString "\n" (builtins.readFile engineSource);
        in lib.removePrefix prefix (lib.findSingle (lib.hasPrefix prefix)
          (throw "Quickshell source pin is missing: ${name}")
          (throw "Quickshell source pin is duplicated: ${name}") lines);
      engineRevision = enginePin "revision";
      forAllSystems = f: lib.genAttrs systems (system: f (nixpkgs.legacyPackages.${system}.extend (final: prev: {
        kendex-cli = kendex.packages.${system}.kendex-cli;
        quickshell = prev.quickshell.overrideAttrs (old: {
          pname = "vgshell-quickshell";
          version = "0.3.2.r7.g2b4501a";
          src = final.runCommand "quickshell-${engineRevision}.tar" {
            outputHash = enginePin "sha256";
            outputHashAlgo = "sha256";
            outputHashMode = "flat";
            nativeBuildInputs = [ final.gitMinimal ];
            GIT_SSL_CAINFO = "${final.cacert}/etc/ssl/certs/ca-bundle.crt";
            impureEnvVars = lib.fetchers.proxyImpureEnvVars;
          } ''bash ${engineSource} "$out"'';
          patches = [
            ./packaging/arch/vgshell-quickshell/vgs-989-deletelater.patch
            ./packaging/arch/vgshell-quickshell/vgs-1109-log-filter-mutex.patch
            ./packaging/arch/vgshell-quickshell/vgs-1993-managed-process-lifetime.patch
            ./packaging/arch/vgshell-quickshell/vgs-1129-fileview-read.patch
            ./packaging/arch/vgshell-quickshell/vgs-2641-presentation-feedback.patch
          ];
          cmakeFlags = builtins.filter (flag: !(lib.hasPrefix "-DDISTRIBUTOR" flag) && !(lib.hasPrefix "-DGIT_REVISION" flag)) old.cmakeFlags ++ [
            (lib.cmakeFeature "GIT_REVISION" engineRevision)
          ];
          # The unstructured cmakeFlags environment splits spaces. Keep the
          # distributor as one argument through CMake's supported shell array.
          preConfigure = (old.preConfigure or "") + ''
            cmakeFlagsArray+=("-DDISTRIBUTOR=VGS 5 (package: vgshell-quickshell)")
          '';
        });
      })));

      # Only required packages enter the runtime PATH. The shared recipe
      # check holds this closure to the manifests and runtime libraries.
      runtimePackages = pkgs: [
        pkgs.greetd
        # The locked glibc recipe puts getent in its own output.
        pkgs.glibc.getent
        pkgs.bash
        pkgs.bubblewrap
        pkgs.coreutils
        pkgs.curl
        pkgs.dbus
        pkgs.fd
        pkgs.ffmpeg
        pkgs.file
        pkgs.fontconfig
        pkgs.fzf
        pkgs.gawk
        pkgs.git
        pkgs.glib
        pkgs.gpu-screen-recorder
        pkgs.grim
        pkgs.gum
        pkgs.hyprland
        pkgs.imagemagick
        pkgs.iproute2
        pkgs.kendex-cli
        pkgs.less
        pkgs.libnotify
        pkgs.libsecret
        pkgs.libxkbcommon
        pkgs.mise
        pkgs.networkmanager
        pkgs.nodejs
        pkgs.pipewire
        pkgs.playerctl
        pkgs.procps
        pkgs.pulseaudio
        pkgs.python3
        pkgs.qrencode
        pkgs.rclone
        pkgs.quickshell
        pkgs.gnused
        pkgs.slurp
        pkgs.systemd
        pkgs.tesseract
        pkgs.util-linux
        pkgs.wireplumber
        pkgs.wl-clipboard
        pkgs.wtype
        pkgs.xdg-terminal-exec
        pkgs.xdg-utils
        pkgs.xkeyboard_config
      ];
      # The session supplies its own hyprctl. Keep Hyprland in the closure
      # without overriding the compositor's client on PATH.
      runtimePath = pkgs: lib.makeBinPath (builtins.filter (package: package != pkgs.hyprland) (runtimePackages pkgs));
    in
    {
      packages = forAllSystems (pkgs: {
        quickshell = pkgs.quickshell;
        default = pkgs.stdenvNoCC.mkDerivation {
          pname = "vgshell";
          version = lib.fileContents ./VERSION;
          src = self;

          nativeBuildInputs = [ pkgs.python3 ];
          # The interpreters fixup writes into the runtime tree's
          # `#!/usr/bin/env` and `#!/bin/bash` lines.
          buildInputs = [ pkgs.bash pkgs.nodejs pkgs.python3 pkgs.libxkbcommon pkgs.xkeyboard_config ];

          dontConfigure = true;
          dontBuild = true;

          # The shared installer writes the same tree every channel ships, and
          # $out/bin/vgshell stays its plain link. Hyprland's exec and a
          # single-instance terminal start vgshell and vgshell-tui without the
          # caller's environment, so each bash entry point under bin/ sets the
          # runtime PATH itself: one line after its leading comment block,
          # which the usage text is read from. The line prefixes the runtime
          # path as one unit, and leaves a PATH that already holds it alone.
          installPhase = ''
            runHook preInstall
            DESTDIR= PREFIX=$out bash packaging/install-system.sh
            substituteInPlace $out/share/vgshell/bin/lib/xkb-keys.py \
              --replace-fail 'SYSTEM_XKB_ROOT = "/usr/share/X11/xkb"' 'SYSTEM_XKB_ROOT = "${pkgs.xkeyboard_config}/share/X11/xkb"' \
              --replace-fail 'SYSTEM_XKB_LIBRARY = "libxkbcommon.so.0"' 'SYSTEM_XKB_LIBRARY = "${pkgs.libxkbcommon}/lib/libxkbcommon.so.0"'
            substituteInPlace $out/share/vgshell/shell/plugins/vgs.keyboard/Service.qml \
              --replace-fail '"/usr/share/X11/xkb/rules/evdev.xml"' '"${pkgs.xkeyboard_config}/share/X11/xkb/rules/evdev.xml"'
            substituteInPlace $out/share/vgshell/shell/plugins/vgs.capture/helper/capture.py \
              --replace-fail 'NOTICE_GIO_LIBRARY = "libgio-2.0.so.0"' 'NOTICE_GIO_LIBRARY = "${pkgs.glib.out}/lib/libgio-2.0.so.0"' \
              --replace-fail 'NOTICE_GOBJECT_LIBRARY = "libgobject-2.0.so.0"' 'NOTICE_GOBJECT_LIBRARY = "${pkgs.glib.out}/lib/libgobject-2.0.so.0"' \
              --replace-fail 'NOTICE_GLIB_LIBRARY = "libglib-2.0.so.0"' 'NOTICE_GLIB_LIBRARY = "${pkgs.glib.out}/lib/libglib-2.0.so.0"'
            substituteInPlace $out/share/vgshell/shell/plugins/vgs.network/bin/hotspot \
              --replace-fail 'GIO_LIBRARY = "libgio-2.0.so.0"' 'GIO_LIBRARY = "${pkgs.glib.out}/lib/libgio-2.0.so.0"'
            line='case :$PATH: in *:${runtimePath pkgs}:*) ;; *) PATH=${runtimePath pkgs}''${PATH:+:$PATH} ;; esac; export PATH # vgs-nix-path'
            for entry in $out/share/vgshell/bin/*; do
              [[ -f $entry && ! -L $entry ]] || continue
              case "$(head -n 1 "$entry")" in
                '#!/usr/bin/env bash' | '#!/bin/bash') ;;
                *) continue ;;
              esac
              awk -v line="$line" 'NR > 1 && !done && !/^#/ { print line; done = 1 } { print } END { if (!done) print line }' "$entry" >"$entry.nix-path"
              cat "$entry.nix-path" >"$entry"
              rm "$entry.nix-path"
            done
            for entry in vgshell vgshell-tui; do
              grep -qF '# vgs-nix-path' "$out/share/vgshell/bin/$entry" || {
                echo "flake: refused: nix-path=missing path=$out/share/vgshell/bin/$entry" >&2
                exit 1
              }
            done
            bash scripts/check-install-tree.sh "" "$out"
            runHook postInstall
          '';

          meta = {
            description = "Desktop shell for Hyprland on Quickshell";
            homepage = "https://github.com/vanillagreencom/vgshell";
            license = with lib.licenses; [ mit ofl isc asl20 cc-by-sa-40 ];
            platforms = systems;
            mainProgram = "vgshell";
          };
        };
      });

      apps = forAllSystems (pkgs: {
        default = {
          type = "app";
          program = lib.getExe self.packages.${pkgs.stdenv.hostPlatform.system}.default;
          meta.description = "Run the vgshell command";
        };
      });
    };
}
