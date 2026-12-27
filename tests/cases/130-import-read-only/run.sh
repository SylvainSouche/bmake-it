#!/bin/sh
# import-staging-req: a package's files may be read-only -- FreeBSD's base
# libraries are -- and a copy keeps that mode. A library found both through a
# link (libro.so -> libro.so.1) and under its own name was copied twice, the
# second copy refused ("Permission denied": OpenSSL, FreeBSD, 2026-12-27).
# Staging again over the read-only copies was refused too, and where the shell
# did not stop on it the module silently kept the old files.
# @impl 0f87-6b31-231e-579c
set -eu
. "$BMK_TESTLIB"
ROOT=$(pwd)
fail() { echo "FAIL: $*" >&2; exit 1; }
PKG="$ROOT/pkg"; W="$ROOT/ws"
mkdir -p pkg/lib/pkgconfig pkg/bin pkg/include
mkdir -p "$W/Fw/libro.m" "$W/Fw/app.m/src"
printf 'PARENT_WS=\n.include <mk.workspace.mk>\n' > "$W/makefile"
printf 'PREREQS=\n.include <mk.framework.mk>\n' > "$W/Fw/makefile"
printf 'PROG=probe\n.include <mk.prog.mk>\n' > "$W/Fw/libro.m/makefile"
cd "$W"
cc=$(bmake -C Fw/libro.m -V '${CC}')
msvc=no
[ "$BMK_T_OS" != win ] || msvc=$(bmake -C Fw/libro.m -V _BMK_MSVC_ABI 2>/dev/null)

# --- the package, every file of it read-only ----------------------------------------
build_pkg() { # build_pkg <version>: what ro() returns and the header says
    rm -f "$PKG"/include/* "$PKG"/lib/libro* "$PKG"/bin/*
    printf 'int ro(void);\n#define RO_VERSION %s\n' "$1" > "$PKG/include/ro.h"
    echo "int ro(void) { return $1; }" > "$ROOT/ro.c"
    {
        case $BMK_T_OS in
            macos)
                $cc -dynamiclib "$ROOT/ro.c" -o "$PKG/lib/libro.1.dylib" -install_name @rpath/libro.1.dylib &&
                ln -s libro.1.dylib "$PKG/lib/libro.dylib" ;;
            win)
                if [ "$msvc" = yes ]; then
                    $cc -c "$ROOT/ro.c" -o "$ROOT/ro.obj" && fake_ar "$PKG/lib/libro.a" "$ROOT/ro.obj"
                else
                    # a DLL named unlike its import library, in bin/, as mingw-w64 packages have it
                    $cc -shared "$ROOT/ro.c" -o "$PKG/bin/ro-1.dll" -Wl,--out-implib,"$PKG/lib/libro.dll.a"
                fi ;;
            *)
                $cc -shared -fPIC "$ROOT/ro.c" -o "$PKG/lib/libro.so.1" -Wl,-soname,libro.so.1 &&
                ln -s libro.so.1 "$PKG/lib/libro.so" ;;
        esac
    } > "$ROOT/pkg.log" 2>&1 || { cat "$ROOT/pkg.log" >&2; fail "could not make the package"; }
    for f in "$PKG"/include/* "$PKG"/lib/libro* "$PKG"/bin/*; do
        [ -f "$f" ] && [ ! -L "$f" ] && chmod a-w "$f"
        :
    done
}
build_pkg 7
cat > "$PKG/lib/pkgconfig/ro.pc" <<PC
prefix=$PKG
includedir=$PKG/include
libdir=$PKG/lib

Name: ro
Description: test package with read-only files
Version: 1
Cflags: -I$PKG/include
Libs: -L$PKG/lib -lro
PC
export PKG_CONFIG_PATH="$PKG/lib/pkgconfig"

printf 'LIB=ro\nIMPORT=pkg:ro\nIMPORT_HEADERS=ro.h\n.include <mk.lib.mk>\n' > Fw/libro.m/makefile
printf 'PROG=app\nLIBS=ro\n.include <mk.prog.mk>\n' > Fw/app.m/makefile
printf '#include <stdio.h>\n#include "ro.h"\nint main(void) { printf("got %%d\\n", ro()); return 0; }\n' > Fw/app.m/src/main.c

build() { # build <version expected> <what this staging is>
    bmake > "$ROOT/build.log" 2>&1 || { cat "$ROOT/build.log" >&2; fail "$2: the build"; }
    # a refused copy that did not stop the build is as wrong
    ! grep -q 'Permission denied' "$ROOT/build.log" || { cat "$ROOT/build.log" >&2; fail "$2: a copy was refused"; }
    bin=$(find Fw/build -type f -name "$(prog_name app)" | head -1)
    out=$(with_libdir "$(prog_libdir "$bin")" "$bin")
    [ "$out" = "got $1" ] || fail "$2: the program said [$out], expected [got $1]"
}
build 7 "first staging"

staged=$(find Fw/libro.m/build -name .stage-out | head -1)
[ -n "$staged" ] || fail "no record of the staged files"

# The package is replaced, and one staged file removed so that the module stages
# anew while every other read-only copy is still there.
again() { # again <version> <awk pattern of the staged file to remove> <what>
    gone=$(awk "$2 { print; exit }" "$staged")
    [ -n "$gone" ] || fail "$3: nothing staged matches $2: $(cat "$staged")"
    build_pkg "$1"
    rm -f "$gone"
    build "$1" "$3"
    [ -e "$gone" ] || fail "$3: $gone was not staged again"
    header=$(awk '/\/ro\.h$/ { print; exit }' "$staged")
    grep -q "RO_VERSION $1" "$header" || fail "$3: the staged header is the old one"
}
again 8 '/\/ro\.h$/' "staging over the library"
again 9 '!/\.h$/' "staging over the header"

echo "import-read-only OK"
