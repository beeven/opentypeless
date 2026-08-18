#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 || $# -gt 2 || ! -f "$1" ]]; then
  echo "Usage: $0 <AppImage path> [--require-bundled-libc]" >&2
  exit 2
fi

require_bundled_libc=false
if [[ $# -eq 2 ]]; then
  if [[ "$2" != "--require-bundled-libc" ]]; then
    echo "Unknown option: $2" >&2
    exit 2
  fi
  require_bundled_libc=true
fi

appimage_directory="$(cd "$(dirname "$1")" && pwd)"
appimage_path="$appimage_directory/$(basename "$1")"
extract_root="$(mktemp -d)"
trap 'rm -rf -- "$extract_root"' EXIT
cd "$extract_root"

"$appimage_path" --appimage-extract >/dev/null
bundled_wayland_client="$(
  find squashfs-root \( -type f -o -type l \) \
    -name 'libwayland-client.so*' -print -quit
)"
if [[ -n "$bundled_wayland_client" ]]; then
  echo "AppImage bundles $bundled_wayland_client; this conflicts with host EGL Wayland drivers." >&2
  exit 1
fi

if [[ "$require_bundled_libc" == true ]]; then
  compat_root="squashfs-root/runtime/compat"
  bundled_libc="$(
    find "$compat_root" \( -type f -o -type l \) \
      -name 'libc.so.6' -print -quit 2>/dev/null || true
  )"
  bundled_loader="$(
    find "$compat_root" \( -type f -o -type l \) \
      \( -name 'ld-linux*.so*' -o -name 'ld-*.so*' \) -print -quit 2>/dev/null || true
  )"

  if [[ -z "$bundled_libc" || -z "$bundled_loader" ]]; then
    echo "AppImage is missing the appimage-builder glibc compatibility runtime." >&2
    exit 1
  fi

  if [[ ! -f squashfs-root/AppRun.env ]] || \
    ! grep -q '^APPDIR_LIBC_VERSION=' squashfs-root/AppRun.env; then
    echo "AppImage AppRun is not configured to select the bundled glibc." >&2
    exit 1
  fi

  if ! strings "$bundled_libc" | grep -Fxq 'GLIBC_2.30'; then
    echo "Bundled libc does not provide the GLIBC_2.30 symbol version." >&2
    exit 1
  fi
fi
