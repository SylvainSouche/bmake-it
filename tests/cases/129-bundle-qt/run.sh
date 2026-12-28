#!/bin/sh
# bmake bundle of a Qt program (docs/spec/95-installation-and-packaging.md): the
# tree carries Qt, its plugins and its libraries' libraries -- on macOS as an
# application filled by macdeployqt, on Windows through windeployqt, elsewhere
# copied with bin/qt.conf. The program, moved elsewhere and run with no
# environment, starts its platform plugin, finds its translation, an image
# format plugin and TLS, and loads nothing from outside the tree but the system.
# Skips (77) where Qt 6 is not there to build with.
# @impl 0f87-6b30-fe63-1b5e
set -eu
. "$BMK_TESTLIB"
ROOT=$(pwd)
fail() { echo "FAIL: $*" >&2; exit 1; }
W="$ROOT/ws"
mkdir -p "$W/Fw/app.m/src" "$W/Fw/include" "$W/Fw/libown.m/src"
printf 'PARENT_WS=\n.include <mk.workspace.mk>\n' > "$W/makefile"
printf 'PREREQS=\n.include <mk.framework.mk>\n' > "$W/Fw/makefile"
printf 'LIB=own\nLIB_SHARED=YES\nQT_MODULES=Core\n.include <mk.lib.mk>\n' > "$W/Fw/libown.m/makefile"
printf '#include <QString>\nQString own();\n' > "$W/Fw/include/own.h"
printf '#include "own.h"\nQString own() { return QStringLiteral("own library"); }\n' > "$W/Fw/libown.m/src/own.cpp"
printf 'PROG=app\nLIBS=own\nQT_MODULES=Widgets Gui Network\n.include <mk.prog.mk>\n' > "$W/Fw/app.m/makefile"
cat > "$W/Fw/app.m/src/main.cpp" <<'EOF'
#include <QApplication>
#include <QImageReader>
#include <QSslSocket>
#include <QTranslator>
#include <cstdio>
#include "own.h"
#if !defined(_WIN32) && !defined(__APPLE__)
#include <link.h>
static int show(struct dl_phdr_info *o, size_t, void *) { std::printf("loaded %s\n", o->dlpi_name); return 0; }
#endif
int main(int argc, char **argv) {
    QApplication app(argc, argv);
    QTranslator tr;
    if (tr.load(QStringLiteral("app_fr"), QCoreApplication::applicationDirPath() + QStringLiteral("/translations")))
        app.installTranslator(&tr);
    std::printf("says %s\n", qPrintable(QCoreApplication::translate("main", "hello")));
    std::printf("%s\n", qPrintable(own()));
    std::printf("platform %s\n", qPrintable(QGuiApplication::platformName()));
    std::printf("jpeg %d\n", int(QImageReader::supportedImageFormats().contains("jpeg")));
    std::printf("tls %d\n", int(QSslSocket::supportsSsl()));
#if !defined(_WIN32) && !defined(__APPLE__)
    dl_iterate_phdr(show, nullptr); // after the above, so with the plugins they loaded
#endif
    return 0;
}
EOF
cat > "$W/Fw/app.m/src/app_fr.ts" <<'EOF'
<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE TS>
<TS version="2.1" language="fr_FR">
<context><name>main</name><message><source>hello</source><translation>bonjour</translation></message></context>
</TS>
EOF
cd "$W"

# --- is there a Qt to build with? ----------------------------------------------------
if [ "$BMK_T_OS" = win ]; then
    [ "$(bmake -C Fw/app.m -V _WIN_ABI 2>/dev/null)" != cygwin ] || { echo "skip: Qt is not for the Cygwin runtime (ABI=mingw or TOOLCHAIN=msvc)" >&2; exit 77; }
    [ -n "${QT_PREFIX:-}" ] || { echo "skip: QT_PREFIX is not set" >&2; exit 77; }
else
    pkg-config --exists Qt6Core Qt6Gui Qt6Widgets Qt6Network 2>/dev/null || { echo "skip: Qt 6 is not installed here" >&2; exit 77; }
fi
bmake >"$ROOT/build.log" 2>&1 || { cat "$ROOT/build.log" >&2; fail "build"; }

STAGE="$ROOT/a stage (1)"
bundle() { # bundle <log> [<make args>]
    _log=$1; shift
    bmake "$@" bundle DESTDIR="$STAGE" PREFIX=/opt/app >"$_log" 2>&1 || {
        # a system whose Qt loads a library with a run path of its own (Debian's
        # libproxy) cannot be bundled without patchelf
        if ! command -v patchelf >/dev/null 2>&1 && grep -q 'patchelf is not installed' "$_log"; then
            echo "skip: bundling this system's Qt needs patchelf" >&2; exit 77
        fi
        cat "$_log" >&2; fail "bundle"; }
}
bundle "$ROOT/bundle.log"
bundle "$ROOT/bundle2.log"   # again, over the first
T="$STAGE/opt/app"

# moved elsewhere, the workspace's build out of the way
check_output() { # check_output <file>
    for want in 'says bonjour' 'own library' 'jpeg 1' 'tls 1'; do
        grep -qx "$want" "$1" || { grep -v '^dyld' "$1" >&2; fail "expected [$want] from the bundled program"; }
    done
}
rm -rf "$ROOT/moved"; cp -R "$T" "$ROOT/moved"
M=$(cd "$ROOT/moved" && pwd -P)
mv "$W/Fw/build" "$W/Fw/build.away"; mv "$W/build" "$W/build.away"
case $BMK_T_OS in
    macos)
        A="$M/app.app"
        [ -f "$A/Contents/Info.plist" ] && [ -x "$A/Contents/MacOS/app" ] || fail "no application: $(ls -R "$M" | head -20)"
        plutil -lint "$A/Contents/Info.plist" >/dev/null || fail "Info.plist is not a property list"
        codesign --verify --deep --strict "$A" || fail "the application's signature does not verify"
        env -i QT_MAC_DISABLE_FOREGROUND_APPLICATION_TRANSFORM=1 DYLD_PRINT_LIBRARIES=1 "$A/Contents/MacOS/app" >"$ROOT/run.txt" 2>&1 ||
            { grep -v '^dyld' "$ROOT/run.txt" >&2; fail "the bundled application failed"; }
        check_output "$ROOT/run.txt"
        grep -qx 'platform cocoa' "$ROOT/run.txt" || fail "not the cocoa platform plugin"
        out=$(sed -n 's/^dyld\[[0-9]*\]: <[^>]*> //p' "$ROOT/run.txt" | grep -vE "^($A/|/usr/lib/|/System/|/Library/Apple/)" || :)
        [ -z "$out" ] || fail "loaded from outside the application: $out" ;;
    win)
        _sys=$(cygpath -S)
        (cd "$M/bin" && PATH="$_sys" "$_sys/cmd.exe" /c app.exe 2>&1 | tr -d '\r') >"$ROOT/run.txt" || :
        check_output "$ROOT/run.txt"
        grep -qx 'platform windows' "$ROOT/run.txt" || fail "not the windows platform plugin" ;;
    *)
        [ -f "$M/bin/qt.conf" ] && [ -f "$M/lib/plugins/platforms/libqoffscreen.so" ] || fail "no qt.conf or no plugins: $(ls -R "$M" | head -30)"
        env -i QT_QPA_PLATFORM=offscreen "$M/bin/app" >"$ROOT/run.txt" 2>&1 || { cat "$ROOT/run.txt" >&2; fail "the bundled program failed"; }
        check_output "$ROOT/run.txt"
        # what was loaded, plugins included, is from the tree or the base system
        out=$(sed -n 's/^loaded \(\/.*\)$/\1/p' "$ROOT/run.txt" | grep -v "^$M/" | grep -E '^/usr/local/|/libQt' |
            grep -vE '/lib(GL|GLX|GLdispatch|GLESv2|EGL|OpenGL|drm|gbm|vulkan)[^/]*$' || :) # the machine's own
        [ -z "$out" ] || fail "loaded from outside the tree: $out"
        grep -q "^loaded $M/.*libqoffscreen" "$ROOT/run.txt" || fail "the platform plugin was not the tree's own"
        # and nothing in the tree needs a library it lacks, loaded or not
        for f in "$M/bin/app" "$M"/lib/*.so* "$M"/lib/plugins/*/*.so; do
            for n in $(readelf -d "$f" | sed -n 's/.*(NEEDED).*\[\(.*\)\]$/\1/p'); do
                [ -f "$M/lib/$n" ] && continue
                case $n in
                    libGL*|libEGL*|libOpenGL*|libdrm*|libgbm*|libvulkan*) continue ;;
                    libQt*) fail "${f#$M/} needs $n, which is not in the tree" ;;
                esac
                [ "$(uname -s)" != FreeBSD ] || [ -f "/lib/$n" ] || [ -f "/usr/lib/$n" ] ||
                    fail "${f#$M/} needs $n, which is neither in the tree nor in the base system"
            done
        done ;;
esac
mv "$W/Fw/build.away" "$W/Fw/build"; mv "$W/build.away" "$W/build"

# --- macOS: an application has one program, and its name can be chosen ---------------
if [ "$BMK_T_OS" = macos ]; then
    mkdir -p Fw/tool.m/src
    printf 'PROG=tool\nQT_MODULES=Core\n.include <mk.prog.mk>\n' > Fw/tool.m/makefile
    printf 'int main() { return 0; }\n' > Fw/tool.m/src/main.cpp
    bmake >"$ROOT/build2.log" 2>&1 || { cat "$ROOT/build2.log" >&2; fail "build of the second program"; }
    STAGE="$ROOT/stage2"
    if bmake bundle DESTDIR="$STAGE" PREFIX=/opt/app >"$ROOT/two.log" 2>&1; then fail "two programs and no APP_PROGRAM"; fi
    grep -q 'APP_PROGRAM=' "$ROOT/two.log" || { cat "$ROOT/two.log" >&2; fail "the two-program message"; }
    STAGE="$ROOT/stage3"
    bundle "$ROOT/named.log" APP_PROGRAM=app APP_NAME="My App" APP_ID=org.example.mine APP_VERSION=2.1
    A="$STAGE/opt/app/My App.app"
    [ -x "$A/Contents/MacOS/app" ] && [ -x "$A/Contents/MacOS/tool" ] || fail "the named application's programs"
    grep -q '<string>org.example.mine</string>' "$A/Contents/Info.plist" && grep -q '<string>2.1</string>' "$A/Contents/Info.plist" ||
        fail "Info.plist does not carry APP_ID and APP_VERSION"
    codesign --verify --deep --strict "$A" || fail "the named application's signature does not verify"
fi

echo "bundle of a Qt program OK"
