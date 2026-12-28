#!/bin/sh
# bmake bundle (docs/spec/95-installation-and-packaging.md): install, plus the
# third-party libraries the programs load. Two shared libraries are built outside
# the workspace, third loading third2; the workspace imports only the first. The
# bundle carries both, and runs once moved, with the packages and the workspace
# gone. A rebuilt package replaces the copy of an earlier bundle; a library
# named in BUNDLE_SYSTEM_LIBS stays out; bundle without DESTDIR installs nothing.
# @impl 0f87-6b30-fe63-1b5e
set -eu
. "$BMK_TESTLIB"
ROOT=$(pwd)
fail() { echo "FAIL: $*" >&2; exit 1; }
EXT="$ROOT/ext"; W="$ROOT/ws"
mkdir -p ext/src ext/lib/pkgconfig ext/bin ext/include
mkdir -p "$W/Fw/libthird.m" "$W/Fw/libown.m/src" "$W/Fw/app.m/src" "$W/Fw/include"
printf 'PARENT_WS=\n.include <mk.workspace.mk>\n' > "$W/makefile"
printf 'PREREQS=\n.include <mk.framework.mk>\n' > "$W/Fw/makefile"
cd "$W"
# MSVC output: the third party to carry is the compiler's own runtime
if [ "$BMK_T_OS" = win ] && [ "$(bmake -C Fw -V _BMK_MSVC_ABI 2>/dev/null)" = yes ]; then
    rm -rf Fw/libthird.m
    printf 'LIB=own\nLIB_SHARED=YES\n.include <mk.lib.mk>\n' > Fw/libown.m/makefile
    printf 'int own(void);\n' > Fw/include/own.h
    printf '#include "own.h"\nint own(void) { return 43; }\n' > Fw/libown.m/src/own.c
    printf 'PROG=app\nLIBS=own\n.include <mk.prog.mk>\n' > Fw/app.m/makefile
    printf '#include <stdio.h>\n#include "own.h"\nint main(void) { printf("got %%d\\n", own()); return 0; }\n' > Fw/app.m/src/main.c
    _sys=$(cygpath -S)
    msvc_bundle() { # msvc_bundle <stage name>: build, bundle, run from plain Windows
        { bmake clean && bmake; } >"$ROOT/build.log" 2>&1 || { cat "$ROOT/build.log" >&2; fail "build"; }
        bmake bundle DESTDIR="$ROOT/$1" PREFIX=/opt/app >"$ROOT/bundle.log" 2>&1 || { cat "$ROOT/bundle.log" >&2; fail "bundle"; }
        B="$ROOT/$1/opt/app/bin"
        _out=$(cd "$B" && PATH="$_sys" "$_sys/cmd.exe" /c app.exe 2>&1 | tr -d '\r') || :
        [ "$_out" = 'got 43' ] || fail "the bundle said [$_out]"
    }
    # by default cl links its runtime into the program: nothing to carry
    msvc_bundle stage
    ! ls "$B" | grep -qi '^vcruntime' || fail "a runtime DLL was carried for a statically linked runtime: $(ls "$B")"
    # with /MD the program loads it
    for m in libown app; do
        sed 's|^\.include|CFLAGS+=/MD\n.include|' "Fw/$m.m/makefile" > "$ROOT/mk.tmp" && cp "$ROOT/mk.tmp" "Fw/$m.m/makefile"
    done
    msvc_bundle stage_md
    ls "$B" | grep -qi '^vcruntime140.*\.dll$' || { cat "$ROOT/bundle.log" >&2; fail "the MSVC runtime was not carried: $(ls "$B")"; }
    grep -i 'bundle: vcruntime' "$ROOT/bundle.log"
    echo "bundle (msvc) OK"
    exit 0
fi
printf 'PROG=probe\n.include <mk.prog.mk>\n' > Fw/libthird.m/makefile
cc=$(bmake -C Fw/libthird.m -V '${CC}')

# --- the two third-party libraries --------------------------------------------------
echo 'int third2(void) { return 40; }' > "$EXT/src/third2.c"
printf 'int third2(void);\nint third(void) { return third2() + 2; }\n' > "$EXT/src/third.c"
echo 'int third(void);' > "$EXT/include/third.h"
third_ldflags=""
build_ext() {
    case $BMK_T_OS in
        macos)
            # third2 by @rpath, third by its full path: both forms must be followed
            $cc -dynamiclib "$EXT/src/third2.c" -o "$EXT/lib/libthird2.dylib" -install_name @rpath/libthird2.dylib &&
            $cc -dynamiclib "$EXT/src/third.c" -o "$EXT/lib/libthird.dylib" -install_name "$EXT/lib/libthird.dylib" \
                -Wl,-rpath,@loader_path -L"$EXT/lib" -lthird2 ;;
        win)
            $cc -shared "$EXT/src/third2.c" -o "$EXT/bin/zthird2.dll" -Wl,--out-implib,"$EXT/lib/libthird2.dll.a" &&
            $cc -shared "$EXT/src/third.c" -o "$EXT/bin/zthird.dll" -Wl,--out-implib,"$EXT/lib/libthird.dll.a" \
                -L"$EXT/lib" -lthird2 ;;
        *)
            $cc -shared -fPIC "$EXT/src/third2.c" -o "$EXT/lib/libthird2.so" -Wl,-soname,libthird2.so &&
            $cc -shared -fPIC "$EXT/src/third.c" -o "$EXT/lib/libthird.so" -Wl,-soname,libthird.so -L"$EXT/lib" -lthird2 \
                $third_ldflags ;;
    esac
}
build_ext > "$ROOT/ext.log" 2>&1 || { cat "$ROOT/ext.log" >&2; fail "could not make the packages"; }
cat > "$EXT/lib/pkgconfig/third.pc" <<EOF
prefix=$EXT
includedir=$EXT/include
libdir=$EXT/lib

Name: third
Description: test package outside the workspace
Version: 1
Cflags: -I$EXT/include
Libs: -L$EXT/lib -lthird
EOF
export PKG_CONFIG_PATH="$EXT/lib/pkgconfig"
# where a system keeps its libraries, the loader needs no help; here it does
case $BMK_T_OS in
    macos) : ;;
    win)   PATH="$EXT/bin:$PATH"; export PATH ;;
    *)     LD_LIBRARY_PATH="$EXT/lib"; export LD_LIBRARY_PATH ;;
esac

# --- the workspace ------------------------------------------------------------------
printf 'LIB=third\nIMPORT=pkg:third\nIMPORT_HEADERS=third.h\n.include <mk.lib.mk>\n' > Fw/libthird.m/makefile
printf 'LIB=own\nLIB_SHARED=YES\nLIBS=third\n.include <mk.lib.mk>\n' > Fw/libown.m/makefile
printf 'int own(void);\n' > Fw/include/own.h
printf '#include "third.h"\n#include "own.h"\nint own(void) { return third() + 1; }\n' > Fw/libown.m/src/own.c
printf 'PROG=app\nLIBS=own third\n.include <mk.prog.mk>\n' > Fw/app.m/makefile
printf '#include <stdio.h>\n#include "own.h"\nint main(void) { printf("got %%d\\n", own()); return 0; }\n' > Fw/app.m/src/main.c
bmake >"$ROOT/build.log" 2>&1 || { cat "$ROOT/build.log" >&2; fail "build"; }

# --- refused before anything is installed -------------------------------------------
if bmake bundle >"$ROOT/nodest.log" 2>&1; then fail "bundle without DESTDIR"; fi
grep -q 'needs DESTDIR=' "$ROOT/nodest.log" || { cat "$ROOT/nodest.log" >&2; fail "no message without DESTDIR"; }
! grep -q '===> installed' "$ROOT/nodest.log" || fail "installed without DESTDIR"

# NetBSD looks for what a library loads on that library's own run path only: a
# package without one needs patchelf, and without it the bundle is refused. The
# rest of the case then uses a package that looks beside itself.
if [ "$(uname -s)" = NetBSD ] && ! command -v patchelf >/dev/null 2>&1; then
    if bmake bundle DESTDIR="$ROOT/refused" PREFIX=/opt/app >"$ROOT/refused.log" 2>&1; then
        fail "a library that cannot find the one beside it, no patchelf, and no refusal"
    fi
    grep -q 'patchelf is not installed' "$ROOT/refused.log" || { cat "$ROOT/refused.log" >&2; fail "the refusal does not name patchelf"; }
    third_ldflags='-Wl,-z,origin -Wl,-rpath,$ORIGIN'
    build_ext > "$ROOT/ext.log" 2>&1 || { cat "$ROOT/ext.log" >&2; fail "could not rebuild the packages"; }
fi

# --- bundle --------------------------------------------------------------------------
STAGE="$ROOT/a stage (1)"
bundle() { # bundle <log> [<make args>]
    _log=$1; shift
    bmake "$@" bundle DESTDIR="$STAGE" PREFIX=/opt/app >"$_log" 2>&1 || { cat "$_log" >&2; fail "bundle"; }
}
bundle "$ROOT/bundle.log"
T="$STAGE/opt/app"
case $BMK_T_OS in
    macos) L="$T/lib"; third=libthird.dylib; third2=libthird2.dylib ;;
    win)   L="$T/bin"; third=zthird.dll; third2=zthird2.dll ;;
    *)     L="$T/lib"; third=libthird.so; third2=libthird2.so ;;
esac
[ -f "$L/$third" ] && [ -f "$L/$third2" ] || { cat "$ROOT/bundle.log" >&2; fail "not carried: $(ls -R "$T")"; }
[ ! -e "$T/include" ] || fail "bundle installed headers"

# moved elsewhere, nothing of the environment, packages out of the way
runs() { # runs <expected output>
    rm -rf "$ROOT/moved"; cp -R "$T" "$ROOT/moved"
    mv "$EXT" "$EXT.away"; mv "$W/Fw/build" "$W/Fw/build.away"; mv "$W/build" "$W/build.away"
    if [ "$BMK_T_OS" = win ]; then
        # from plain Windows, as on a machine without Cygwin: under a Cygwin
        # shell, a second cygwin1.dll beside the program does not start
        _sys=$(cygpath -S)
        _out=$(cd "$ROOT/moved/bin" && PATH="$_sys" "$_sys/cmd.exe" /c app.exe 2>&1 | tr -d '\r') || :
    else
        _out=$(env -i "$ROOT/moved/bin/app" 2>&1) || :
    fi
    mv "$EXT.away" "$EXT"; mv "$W/Fw/build.away" "$W/Fw/build"; mv "$W/build.away" "$W/build"
    [ "$_out" = "$1" ] || fail "the moved bundle said [$_out], expected [$1]"
}
runs 'got 43'
case $BMK_T_OS in
    macos)
        for f in "$T"/bin/* "$T"/lib/*; do
            ! otool -L "$f" | sed 1d | grep -qF "$EXT" || fail "$f still names the package directory"
            codesign -v "$f" 2>/dev/null || fail "$f is not signed"
        done ;;
esac

# --- a rebuilt package replaces the old copy ------------------------------------------
echo 'int third2(void) { return 50; }' > "$EXT/src/third2.c"
build_ext > "$ROOT/ext.log" 2>&1 || { cat "$ROOT/ext.log" >&2; fail "could not rebuild the packages"; }
bundle "$ROOT/bundle2.log"
runs 'got 53'

# --- left to the system on request ----------------------------------------------------
STAGE="$ROOT/stage2"; T="$STAGE/opt/app"
bundle "$ROOT/bundle3.log" BUNDLE_SYSTEM_LIBS="*third2*"
L="$T/${L##*/}"
[ -f "$L/$third" ] || fail "third not carried with third2 left out"
[ ! -e "$L/$third2" ] || fail "BUNDLE_SYSTEM_LIBS did not leave third2 out"

# --- from a module: its program, and the workspace's own library it loads ---------------
STAGE="$ROOT/stage3"; T="$STAGE/opt/app"
# On ELF the workspace's library keeps the run path of its build, which only
# patchelf can change: without it the module's bundle is refused, and says why.
case $BMK_T_OS in
    macos|win) : ;;
    *) if ! command -v patchelf >/dev/null 2>&1; then
           if ( cd Fw/app.m && bmake bundle DESTDIR="$STAGE" PREFIX=/opt/app >"$ROOT/bundle4.log" 2>&1 ); then
               fail "a library with a run path of its own, no patchelf, and no refusal"
           fi
           grep -q 'patchelf is not installed' "$ROOT/bundle4.log" || { cat "$ROOT/bundle4.log" >&2; fail "the refusal does not name patchelf"; }
           echo "bundle OK (without patchelf, the module's bundle is refused)"
           exit 0
       fi ;;
esac
( cd Fw/app.m && bundle "$ROOT/bundle4.log" )
runs 'got 53'

echo "bundle OK"
