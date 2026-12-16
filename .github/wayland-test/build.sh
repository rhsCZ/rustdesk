set -euo pipefail
url=https://github.com/rustdesk/rustdesk/releases/download/1.5.5/rustdesk-1.5.5-x86_64.deb
curl -fsSL --retry 3 "$url" -o "$RUNNER_TEMP/base.deb"
echo "351ad84e10042e061170287ef5332c9fd8d2c8a41596441ea1fefbc452f4f26f  $RUNNER_TEMP/base.deb" | sha256sum -c -
dpkg-deb -x "$RUNNER_TEMP/base.deb" "$RUNNER_TEMP/deb"
pkg="$(dirname "$(find "$RUNNER_TEMP/deb" -name libflutter_linux_gtk.so -print -quit)")/.."
ls "$pkg/lib"
flutter precache --linux
cd flutter
flutter pub get --enforce-lockfile
cd linux
engine="$FLUTTER_ROOT/bin/cache/artifacts/engine/linux-x64-release"
ls "$engine"
ls flutter/ephemeral/.plugin_symlinks
includes=()
for dir in flutter/ephemeral/.plugin_symlinks/*/linux/include; do includes+=("-I$dir"); done
protocol=/usr/share/wayland-protocols/unstable/keyboard-shortcuts-inhibit/keyboard-shortcuts-inhibit-unstable-v1.xml
wayland-scanner client-header "$protocol" keyboard-shortcuts-inhibit-unstable-v1-client-protocol.h
wayland-scanner private-code "$protocol" protocol.c
gcc -c protocol.c
# A process-local test stub makes GTK see an EGL driver with zero matching configs.
# It is only linked into the two fault-test binaries. Xwayland uses GLX.
cat > no-config.cc <<'CPP'
#include <epoxy/egl.h>
#include <cstdio>
static EGLBoolean no_match(EGLDisplay, const EGLint*, EGLConfig*, EGLint, EGLint* n) {
  *n = 0;
  fputs("EGL test: no matching config\n", stderr);
  return EGL_TRUE;
}
__attribute__((constructor)) static void fail_config() { epoxy_eglChooseConfig = no_match; }
CPP
git show ef2179ea044f90a36126b4b73949512cb20ff801:flutter/linux/my_application.cc > before.cc
for kind in before after normal; do
  dest="$RUNNER_TEMP/$kind"
  mkdir -p "$dest"
  cp -a "$pkg/lib" "$pkg/data" "$dest/"
  app=my_application.cc
  extra=no-config.cc
  if [[ $kind == before ]]; then app=before.cc; fi
  if [[ $kind == normal ]]; then extra=''; fi
  g++ -O2 -std=c++14 -Wall -Werror -DHAS_KEYBOARD_SHORTCUTS_INHIBIT '-DAPPLICATION_ID="com.carriez.flutter_hbb"' \
    -I. -I"$engine" "${includes[@]}" -o "$dest/rustdesk" main.cc "$app" wayland_shortcuts_inhibit.cc bump_mouse.cc bump_mouse_x11.cc flutter/generated_plugin_registrant.cc protocol.o $extra \
    -L"$dest/lib" -Wl,-rpath,'$ORIGIN/lib' -lflutter_linux_gtk "$dest"/lib/lib*plugin.so -ldl $(pkg-config --cflags --libs gtk+-3.0 wayland-client epoxy)
  if ldd "$dest/rustdesk" "$dest/lib/librustdesk.so" | grep 'not found'; then exit 1; fi
done
