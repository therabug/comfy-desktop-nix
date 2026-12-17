{pkgs}: let
  lib = pkgs.lib;

  pname = "comfy-desktop";
  version = "1.2.2";

  src = pkgs.fetchurl {
    url = "https://dl.todesktop.com/241130tqe9q3y/linux/appimage/x64";
    hash = "sha256-AElst6GQ0XJ4nkNRmpHbrZGqgRHIFCfk5TWLUNM1Dtw=";
  };

  appimageContents = pkgs.appimageTools.extract {
    inherit pname version src;
  };

  # Directories from $HOME that the sandbox exposes.  After /home is replaced
  # with a tmpfs, each entry is bind-mounted at its original absolute path so
  # the app sees the real $HOME and real file paths.
  homeMounts = [
    {
      path = "ComfyUI-Installs";
      access = "rw";
      required = true;
    }
    {
      path = "ComfyUI-Shared";
      access = "rw";
      required = true;
    }
    {
      path = ".local/share/comfy-desktop-sandbox";
      access = "rw";
      required = true;
    }
    {
      path = ".config/Comfy Desktop";
      access = "rw";
      required = false;
    }
    {
      path = ".config/comfyui-desktop-2";
      access = "rw";
      required = false;
    }
    {
      path = "Downloads";
      access = "ro";
      required = false;
    }
    {
      path = "Documents";
      access = "ro";
      required = false;
    }
    {
      path = "Pictures";
      access = "ro";
      required = false;
    }
  ];

  # Pick the correct bwrap bind flag for a mount entry.
  bindFlagFor = entry:
    if entry.access == "ro"
    then
      (
        if entry.required
        then "--ro-bind"
        else "--ro-bind-try"
      )
    else
      (
        if entry.required
        then "--bind"
        else "--bind-try"
      );

  # Bwrap arguments that replace /home with a tmpfs and selectively re-mount
  # only the allowed directories.  --bind source paths always refer to the
  # HOST filesystem, so this works even after --tmpfs /home hides the real
  # /home inside the mount namespace.
  homeBwrapArgs =
    # 1. Hide /home, recreate essential skeleton directories
    [
      "--tmpfs /home"
      ''--dir "$HOME"''
      ''--dir "$HOME/.config"''
      ''--dir "$HOME/.local"''
      ''--dir "$HOME/.local/share"''
      ''--dir "$HOME/.cache"''
      ''--dir "$HOME/.local/state"''
    ]
    # 2. Create mount points and bind each allowed directory
    ++ lib.concatMap (entry: [
      ''--dir "$HOME/${entry.path}"''
      ''${bindFlagFor entry} "$HOME/${entry.path}" "$HOME/${entry.path}"''
    ])
    homeMounts
    # 3. Working directory and environment
    ++ [
      ''--chdir "$HOME"''
      ''--setenv HOME "$HOME"''
      ''--setenv PWD "$HOME"''
      ''--setenv XDG_CONFIG_HOME "$XDG_CONFIG_HOME"''
      ''--setenv XDG_DATA_HOME "$XDG_DATA_HOME"''
      ''--setenv XDG_CACHE_HOME "$XDG_CACHE_HOME"''
      ''--setenv XDG_STATE_HOME "$XDG_STATE_HOME"''
    ];

  wrappedApp = pkgs.appimageTools.wrapType2 {
    pname = "${pname}-wrapped";
    inherit version src;

    # Native tools for custom-node builds.  No system Python is injected so
    # the managed Python/PyTorch environment is not shadowed.
    extraPkgs = fhsPkgs:
      with fhsPkgs; [
        cacert
        curl
        git
        openssl

        gcc
        clang
        llvmPackages.llvm
        llvmPackages.libclang
        binutils
        gnumake
        cmake
        ninja
        pkg-config

        stdenv.cc.cc.lib
        zlib
        libffi
        ffmpeg
        libGL

        alsa-lib
        pulseaudio

        at-spi2-core
        libnotify
      ];

    unsharePid = true;
    privateTmp = true;
    chdirToPwd = false;

    # Hide top-level host paths the app does not need.
    extraPreBwrapCmds = ''
      ignored+=( /root /mnt /media /srv /boot /opt /var )
    '';

    extraBwrapArgs = homeBwrapArgs;

    profile = ''
      # GPU driver libraries
      export LD_LIBRARY_PATH="/run/opengl-driver/lib''${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

      # CA bundle for Electron, Node, Git, curl, Python, uv
      export SSL_CERT_FILE="${pkgs.cacert}/etc/ssl/certs/ca-bundle.crt"
      export NIX_SSL_CERT_FILE="$SSL_CERT_FILE"
      export REQUESTS_CA_BUNDLE="$SSL_CERT_FILE"
      export CURL_CA_BUNDLE="$SSL_CERT_FILE"
      export GIT_SSL_CAINFO="$SSL_CERT_FILE"
      export PIP_CERT="$SSL_CERT_FILE"
      export NODE_EXTRA_CA_CERTS="$SSL_CERT_FILE"
      export UV_SYSTEM_CERTS=1

      # Default compilers for native extensions
      export CC=gcc
      export CXX=g++
    '';

    extraInstallCommands = ''
      icon="$(
        ${pkgs.findutils}/bin/find -L ${appimageContents} \
          -type f -iname '*comfy*.png' -print -quit
      )"

      if [ -n "$icon" ]; then
        extension="''${icon##*.}"
        install -Dm644 "$icon" \
          "$out/share/icons/hicolor/512x512/apps/comfy-desktop.$extension"
      elif [ -f "${appimageContents}/.DirIcon" ]; then
        install -Dm644 "${appimageContents}/.DirIcon" \
          "$out/share/icons/hicolor/512x512/apps/comfy-desktop.png"
      else
        echo "warning: no icon found in the AppImage" >&2
      fi
    '';

    meta = {
      description = "Official Comfy Desktop AppImage with a home-directory allowlist";
      homepage = "https://www.comfy.org";
      platforms = ["x86_64-linux"];
      mainProgram = "${pname}-wrapped";
    };
  };

  launcher = pkgs.writeShellScriptBin pname ''
    set -euo pipefail

    APP_DATA="$HOME/.local/share/comfy-desktop-sandbox"

    ${pkgs.coreutils}/bin/mkdir -p \
      "$HOME/ComfyUI-Installs" \
      "$HOME/ComfyUI-Shared" \
      "$APP_DATA/config" \
      "$APP_DATA/data" \
      "$APP_DATA/cache" \
      "$APP_DATA/state"

    # Use whichever config location was set up first.
    if [[ -d "$APP_DATA/config/Comfy Desktop" || -d "$APP_DATA/config/comfyui-desktop-2" ]]; then
      export XDG_CONFIG_HOME="$APP_DATA/config"
    elif [[ -d "$HOME/.config/Comfy Desktop" || -d "$HOME/.config/comfyui-desktop-2" ]]; then
      ${pkgs.coreutils}/bin/mkdir -p \
        "$HOME/.config/Comfy Desktop" \
        "$HOME/.config/comfyui-desktop-2"
      export XDG_CONFIG_HOME="$HOME/.config"
    else
      export XDG_CONFIG_HOME="$APP_DATA/config"
    fi

    export XDG_DATA_HOME="$APP_DATA/data"
    export XDG_CACHE_HOME="$APP_DATA/cache"
    export XDG_STATE_HOME="$APP_DATA/state"

    exec ${wrappedApp}/bin/${pname}-wrapped --no-sandbox "$@"
  '';

  desktopItem = pkgs.makeDesktopItem {
    name = pname;
    desktopName = "Comfy Desktop";
    comment = "Comfy Desktop for NixOS";
    exec = "${launcher}/bin/${pname} %U";
    icon = "comfy-desktop";
    categories = ["Graphics" "Utility"];
    terminal = false;
  };
in
  pkgs.symlinkJoin {
    name = "${pname}-${version}";
    paths = [wrappedApp launcher desktopItem];

    meta = {
      description = "Comfy Desktop for NixOS (x86_64)";
      homepage = "https://www.comfy.org";
      mainProgram = pname;
      platforms = ["x86_64-linux"];
    };
  }
