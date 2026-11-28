# Comfy Desktop for NixOS

A community Nix flake that wraps the official **Comfy Desktop Linux x86_64 AppImage** with `appimageTools.wrapType2` and a Bubblewrap home-directory allowlist.

This project is not affiliated with or endorsed by Comfy-Org.

> **Status: experimental.** The package has been assembled from the upstream AppImage and Nixpkgs' FHS/AppImage helpers. It still needs testing on more NixOS systems and GPUs. Please report build/runtime issues with the relevant command output.

## Features

- Packages the official Linux AppImage using Nixpkgs `appimageTools.wrapType2`.
- Keeps the real `$HOME` path inside the app instead of presenting a synthetic home directory.
- Hides the rest of `/home` and re-mounts only selected directories at their original absolute paths.
- Keeps the desktop session available: Wayland, D-Bus, `/run`, `/dev`, GPU driver paths and network access are not deliberately isolated.
- Supplies a CA bundle for SSL clients and common Python/Node/Git/curl tooling.
- Includes a native build toolchain for custom nodes that compile C/C++ extensions.
- Installs a desktop entry and attempts to extract the application icon from the AppImage.

## Requirements

- Nix with flakes enabled.
- NixOS or another Linux distribution using Nixpkgs' Bubblewrap-based `buildFHSEnv`.
- `x86_64-linux`.

The flake follows `nixos-unstable` because `appimageTools` is an unstable Nixpkgs API. This source bundle does not include a generated `flake.lock` because Nix is not available in the packaging environment. Before publishing, run `nix flake lock` and commit the resulting `flake.lock` so everyone resolves the same Nixpkgs revision.

## Run or build

```bash
# Run directly
nix run .#comfy-desktop

# Build the package
nix build .#comfy-desktop

# Run the built result
./result/bin/comfy-desktop

# Install into the current user's Nix profile
nix profile install .#comfy-desktop
```

The package can also be consumed from another flake:

```nix
{
  inputs.comfy-desktop.url = "github:therabug/comfy-desktop-nix";

  # In your NixOS configuration:
  # environment.systemPackages = [
  #   comfy-desktop.packages.${pkgs.system}.comfy-desktop
  # ];
}
```

Or import the provided NixOS module:

```nix
{
  imports = [ inputs.comfy-desktop.nixosModules.default ];
  programs.comfy-desktop.enable = true;
}
```

The flake also exports `overlays.default` if you prefer to add the package to your own package set.

## Filesystem access model

The app receives the real host home path (for example `/home/alice`). It does **not** get a fake `/comfy-home` path. During Bubblewrap setup, `/home` is replaced with a temporary filesystem and only the allowed directories are bind-mounted from the host at their original absolute paths.

### Read/write paths

| Host path | Purpose |
|---|---|
| `~/ComfyUI-Installs` | Default ComfyUI installation location; existing installs remain at their original path. |
| `~/ComfyUI-Shared` | Optional shared models/assets folder. |
| `~/.local/share/comfy-desktop-sandbox` | Persistent app-specific config/data/cache/state used by this package and earlier revisions. Any older `ComfyUI-Installs` directory stored inside this legacy folder remains accessible here. |
| `~/.config/Comfy Desktop` | Existing upstream Electron user-data config, when present. |
| `~/.config/comfyui-desktop-2` | Existing upstream app settings and onboarding state (`settings.json`, `first-launch-completed`), when present. |

### Read-only paths

| Host path | Purpose |
|---|---|
| `~/Downloads` | Import and drag/drop source files. |
| `~/Documents` | Import and drag/drop source files. |
| `~/Pictures` | Import and drag/drop source files. |

Other home-directory entries are not mounted back into the sandbox. The package also excludes `/root`, `/mnt`, `/media`, `/srv`, `/boot`, `/opt` and `/var` from the FHS environment's automatic top-level bind mounts.

To allow another folder, edit the `homeMounts` list in `pkgs/comfy-desktop.nix`. Use `access = "ro"` for an input-only folder or `access = "rw"` only when the app must modify its contents. The path is relative to `$HOME` and is mounted back at that same absolute path.

The launcher creates `~/ComfyUI-Installs`, `~/ComfyUI-Shared` and the app-specific data directories if they do not already exist. Older installs created while a previous package revision used `/comfy-home` may physically live under `~/.local/share/comfy-desktop-sandbox/ComfyUI-Installs`; those files remain mounted, but Comfy Desktop may need **Add Existing Installation** to register that old path again.

### File picker and drag/drop

Files in `Downloads`, `Documents` and `Pictures` are mounted read-only, so the app can read them but cannot modify the originals. A file dropped from another directory may not be readable by direct path lookup. Add that directory to `homeMounts`, or use a working desktop document portal/file picker if it provides access to the selected file.

## Compatibility details

### SSL certificates

The wrapper exports the Nix `cacert` bundle through common variables including:

- `SSL_CERT_FILE`
- `REQUESTS_CA_BUNDLE`
- `CURL_CA_BUNDLE`
- `GIT_SSL_CAINFO`
- `PIP_CERT`
- `NODE_EXTRA_CA_CERTS`
- `UV_SYSTEM_CERTS`

TLS verification is **not** disabled.

### Native build dependencies

The FHS environment includes GCC/G++, Clang/LLVM, CMake, Ninja, Make, `pkg-config`, Binutils, OpenSSL, zlib, libffi and the C++ runtime. These are intended for custom nodes that need to compile native extensions.

Comfy Desktop provisions its own managed Python/PyTorch environments, so this package deliberately does not inject a system Python into the app's `PATH`. CUDA/NVCC is not bundled: custom nodes that compile CUDA code may need a CUDA Toolkit matching the PyTorch/CUDA version in the selected ComfyUI installation.

### Audio

The FHS environment includes ALSA and PulseAudio client libraries. Audio output works through the host's PulseAudio or PipeWire (via its PulseAudio compatibility layer) session, which remains accessible since `/run` is not isolated.

### Desktop and GPU integration

The package does not create a separate network namespace and does not hide `/run` or `/dev`. This is intentional for DNS, downloads, Wayland, D-Bus, audio, portals and GPU access. NixOS OpenGL driver libraries are added to `LD_LIBRARY_PATH`.

The upstream AppImage launch instructions use `--no-sandbox`; this wrapper passes that flag while relying on the outer Bubblewrap mount namespace for the filesystem view.

## Security notes

This is a **filesystem-visibility reduction**, not a hardened security boundary or a substitute for a VM/container designed for hostile code.

- `/run`, `/dev`, `/nix`, selected `/etc` compatibility files, the desktop session and the network remain available for compatibility. In particular, mounts exposed under `/run` may also remain visible.
- The app and its custom nodes run as your user. Any allowed read/write directory can be modified by the app.
- Custom nodes are executable third-party code. Only install nodes you trust.
- Upstream's `--no-sandbox` flag disables Electron/Chromium's own sandbox. Bubblewrap still provides the outer mount namespace, but this should not be described as complete isolation.

If you need strong isolation from untrusted extensions, use a disposable VM or a separately managed user account with appropriately restricted permissions.

## Updating Comfy Desktop

The package currently targets the latest tagged stable version (`1.2.2`) and uses the ToDesktop Linux AppImage channel URL:

```text
https://dl.todesktop.com/241130tqe9q3y/linux/appimage
```

The URL is a channel/latest endpoint rather than an immutable versioned artifact URL. The SRI hash in `pkgs/comfy-desktop.nix` pins the actual bytes, so a future upstream update will cause a hash mismatch until the package is updated. This is intentional: Nix must not silently accept changed bytes.

To prefetch a new hash:

```bash
nix store prefetch-file --hash-type sha256 \
  https://dl.todesktop.com/241130tqe9q3y/linux/appimage
```

Update both `version` and `hash` in `pkgs/comfy-desktop.nix`, then build and test the new package. Do not replace the hash with `lib.fakeHash` in a published revision.

## Troubleshooting

- **`bwrap: Can't chdir ...`** — this package sets `chdirToPwd = false` and explicitly starts in `$HOME`. If this returns, please report your Nixpkgs revision and the complete error.
- **Network/SSL errors** — check whether the same URL works outside the package. The wrapper sets CA-bundle variables but cannot repair a captive portal, TLS interception, an incorrect system clock or a broken network.
- **Custom-node compiler errors** — include the missing library/header name and the full build log. Add a missing native dependency to `extraPkgs` rather than installing random host packages.
- **Missing dropped file** — check whether its parent directory is listed in `homeMounts`.

## Publish your fork

After testing locally, add a lock file and create your Git repository:

```bash
nix flake lock
git init -b main
git add .
git commit -m "Initial Comfy Desktop Nix flake"
```

Then add your Git hosting remote and push the `main` branch.

## License

The Nix packaging files in this repository are MIT-licensed; see [LICENSE](./LICENSE). The downloaded Comfy Desktop AppImage is **not** relicensed by this repository. Comfy Desktop's own licensing terms apply to the upstream application; see the [upstream project](https://github.com/Comfy-Org/Comfy-Desktop).
