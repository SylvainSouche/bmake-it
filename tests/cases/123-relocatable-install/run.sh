#!/bin/sh
# bmake install (docs/spec/40-cli-reference.md, "install"): a relocatable install.
# Programs and shared libraries are relinked with run paths relative to
# themselves -- no build-tree path reaches an installed binary -- so the installed
# tree runs once moved elsewhere and with the workspace gone; on Windows the DLLs
# go into bin/, next to the programs. The runtime part by default; headers,
# static libraries and link names with INSTALL_DEV=yes; build-internal files
# never. Two frameworks installing one header name is an error; installing
# before building is an error. In a plain directory and in one with a space,
# parentheses, an apostrophe, an ampersand and a hash, into a DESTDIR and a
# PREFIX with spaces.
# @impl 0f87-6b1a-8ca1-0e3b
set -eu
. "$BMK_TESTLIB"
ROOT=$(pwd)
fail() { echo "FAIL: $*" >&2; exit 1; }
has() { [ -e "$1" ] || [ -L "$1" ] || fail "$T: $1 was not installed"; }
hasnt() { [ ! -e "$1" ] && [ ! -L "$1" ] || fail "$T: $1 was installed and should not be"; }

# runpaths <file>: the run paths written in a binary, one per line (none on Windows)
runpaths() {
    case $BMK_T_OS in
        macos) otool -l "$1" | awk '$1 == "cmd" { c = $2 } c == "LC_RPATH" && $1 == "path" { print $2 }' ;;
        win)   : ;;
        *)     readelf -d "$1" | sed -n 's/.*(R[UN]*PATH).*\[\(.*\)\]/\1/p' | tr ':' '\n' ;;
    esac
}

layout() { # layout <directory> <tag>
    B=$1; T=$2
    W="$B/ws"
    mkdir -p "$W/Base/libbase.m/src" "$W/Base/libstat.m/src" "$W/Base/include" "$W/Base/share/common" \
             "$W/App/libmid.m/src" "$W/App/app.m/src" "$W/App/include"
    printf 'PARENT_WS=\n.include <mk.workspace.mk>\n' > "$W/makefile"
    printf 'PREREQS=\n.include <mk.framework.mk>\n' > "$W/Base/makefile"
    printf 'LIB=base\nLIB_SHARED=YES\nSHLIB_MAJOR=1\n.include <mk.lib.mk>\n' > "$W/Base/libbase.m/makefile"
    printf 'int base(void);\nint stat_value(void);\n' > "$W/Base/include/base.h"
    printf '#include "base.h"\nint base(void) { return 4; }\n' > "$W/Base/libbase.m/src/base.c"
    printf 'LIB=stat\nLIB_SHARED=NO\n.include <mk.lib.mk>\n' > "$W/Base/libstat.m/makefile"
    printf '#include "base.h"\nint stat_value(void) { return 2; }\n' > "$W/Base/libstat.m/src/stat.c"
    printf 'some data\n' > "$W/Base/share/common/data.txt"
    printf 'PREREQS=Base\n.include <mk.framework.mk>\n' > "$W/App/makefile"
    # mid is a shared library linking base: the installed mid finds base beside it
    printf 'LIB=mid\nLIB_SHARED=YES\nSHLIB_MAJOR=2\nLIBS=base\n.include <mk.lib.mk>\n' > "$W/App/libmid.m/makefile"
    printf 'int mid(void);\n' > "$W/App/include/mid.h"
    printf '#include "base.h"\n#include "mid.h"\nint mid(void) { return base() * 10; }\n' > "$W/App/libmid.m/src/mid.c"
    printf 'PROG=app\nLIBS=mid base stat\n.include <mk.prog.mk>\n' > "$W/App/app.m/makefile"
    printf '#include <stdio.h>\n#include "base.h"\n#include "mid.h"\nint main(void) { printf("%%d\\n", mid() + base() + stat_value()); return 0; }\n' > "$W/App/app.m/src/main.c"

    # before the build: refused
    rc=0; ( cd "$W" && bmake install DESTDIR="$B/early" >"$ROOT/$T-early.log" 2>&1 ) || rc=$?
    [ $rc != 0 ] || fail "$T: install before the build should fail"
    grep -q "build first" "$ROOT/$T-early.log" || { cat "$ROOT/$T-early.log" >&2; fail "$T: the refusal does not say to build first"; }

    ( cd "$W" && bmake >"$ROOT/$T-build.log" 2>&1 ) || { tail -20 "$ROOT/$T-build.log" >&2; fail "$T: the workspace did not build"; }

    # --- the runtime part ------------------------------------------------------
    D="$B/dest dir"; P="/opt/my app"
    ( cd "$W" && bmake install DESTDIR="$D" PREFIX="$P" >"$ROOT/$T-install.log" 2>&1 ) || { cat "$ROOT/$T-install.log" >&2; fail "$T: install failed"; }
    R="$D$P"
    app=$R/bin/$(prog_name app)
    has "$app"; has "$R/share/data.txt"
    if [ "$BMK_T_OS" = win ]; then
        has "$R/bin/base.dll"; has "$R/bin/mid.dll"
    else
        has "$R/lib/$(shared_lib base 1)"; has "$R/lib/$(shared_lib mid 2)"
        hasnt "$R/lib/$(shared_lib base)"
    fi
    hasnt "$R/include"
    [ -z "$(find "$R" -name '*.a' -o -name '*.linkdeps' -o -name '*.lib' -o -name '.*')" ] || { find "$R" >&2; fail "$T: a development or build-internal file was installed"; }

    # no build-tree path in an installed binary: only relative run paths
    for f in "$app" "$R/lib/$(shared_lib base 1)" "$R/lib/$(shared_lib mid 2)"; do
        [ -f "$f" ] || continue
        for p in $(runpaths "$f"); do
            case $p in
                @executable_path/*|@loader_path|@loader_path/*|'$ORIGIN'|'$ORIGIN'/*) ;;
                *) fail "$T: $(basename "$f") has the run path $p, which is not relative to it" ;;
            esac
        done
    done

    # moved elsewhere, with the workspace gone: it still runs
    mv "$D" "$B/moved"; mv "$W" "$B/ws.gone"
    out=$(run_prog "$B/moved$P/bin/$(prog_name app)") || { echo "$out" >&2; mv "$B/ws.gone" "$W"; fail "$T: the installed program does not run once moved and with the workspace gone"; }
    mv "$B/ws.gone" "$W"
    [ "$out" = 46 ] || fail "$T: the installed program printed '$out', not 46"

    # --- the development part --------------------------------------------------
    D2="$B/dev"
    ( cd "$W" && bmake install DESTDIR="$D2" INSTALL_DEV=yes >"$ROOT/$T-dev.log" 2>&1 ) || { cat "$ROOT/$T-dev.log" >&2; fail "$T: install INSTALL_DEV=yes failed"; }
    R2="$D2/usr/local"
    has "$R2/include/base.h"; has "$R2/include/mid.h"
    has "$R2/lib/$(static_lib stat)"
    if [ "$BMK_T_OS" = win ]; then
        [ -n "$(find "$R2/lib" -name 'base.lib' -o -name 'libbase.dll.a' -o -name 'libbase.a')" ] || fail "$T: no import library for base"
    else
        has "$R2/lib/$(shared_lib base)"
    fi
    [ -z "$(find "$R2" -name '*.linkdeps' -o -name '.*')" ] || fail "$T: a build-internal file was installed"

    # --- two frameworks, one header name: refused --------------------------------
    printf 'int clash(void);\n' > "$W/Base/include/clash.h"; printf 'int clash(void);\n' > "$W/App/include/clash.h"
    rc=0; ( cd "$W" && bmake install DESTDIR="$B/clash" INSTALL_DEV=yes >"$ROOT/$T-clash.log" 2>&1 ) || rc=$?
    [ $rc != 0 ] || fail "$T: two frameworks installing clash.h should fail"
    grep -q "clash.h of App: Base installs one with the same name" "$ROOT/$T-clash.log" || { cat "$ROOT/$T-clash.log" >&2; fail "$T: the header clash is not explained"; }
    rm -f "$W/Base/include/clash.h" "$W/App/include/clash.h"
}

layout "$ROOT/plain" plain
layout "$ROOT/sp dir (1) & co's #x" special
echo "relocatable install OK"
