#!/bin/sh
# A module links libraries from SEVERAL PREREQS= frameworks. Reported from
# draftpad: the linker got the library directory of the last framework only, so a
# program linking a library of an earlier one failed at the link ("cannot find
# -lone"). The -L line named its framework through variables that were read only
# when LDFLAGS was used, after the loop, by which time they held the last
# framework's names (mk/mk.searchpaths.mk); the -I lines, which name it through
# the loop's own variable, were right. Each layout is built in a plain directory
# and in one with a space, parentheses, an apostrophe, an ampersand and a hash.
# @impl 0f87-6b19-ab3a-33b2
set -eu
. "$BMK_TESTLIB"
. "$BMK_MKDIR/../scripts/bmk-names.sh"
ROOT=$(pwd)
fail() { echo "FAIL: $*" >&2; exit 1; }
runs() { # runs <bin> <dir>: its output; every DLL under <dir> is on PATH (Windows has no run path)
    _p=$PATH
    _dirs=$(find "$2" -type f -name '*.dll' 2>/dev/null | while IFS= read -r f; do dirname "$f"; done | sort -u)
    _oifs=$IFS; IFS='
'   # a directory name has spaces: split on newlines only
    for _d in $_dirs; do _p="$_d:$_p"; done
    IFS=$_oifs
    ( PATH=$_p; runs_one "$1" )
}
runs_one() { with_libdir "$(prog_libdir "$1")" "$1"; }

fw_lib() { # fw_lib <ws dir> <framework> <lib name> <value>: a framework with one shared library
    mkdir -p "$1/$2/lib$3.m/src" "$1/$2/include"
    printf 'PREREQS=\n.include <mk.framework.mk>\n' > "$1/$2/makefile"
    printf 'LIB=%s\nLIB_SHARED=YES\nSHLIB_MAJOR=1\n.include <mk.lib.mk>\n' "$3" > "$1/$2/lib$3.m/makefile"
    printf 'int %s(void);\n' "$3" > "$1/$2/include/$3.h"
    printf '#include "%s.h"\nint %s(void) { return %s; }\n' "$3" "$3" "$4" > "$1/$2/lib$3.m/src/$3.c"
}
app_fw() { # app_fw <ws dir> <PREREQS value>: App with a program using the three libraries
    mkdir -p "$1/App/app.m/src"
    printf 'PREREQS=%s\n.include <mk.framework.mk>\n' "$2" > "$1/App/makefile"
    printf 'PROG=app\nLIBS=one two three\n.include <mk.prog.mk>\n' > "$1/App/app.m/makefile"
    printf '#include <stdio.h>\n#include "one.h"\n#include "two.h"\n#include "three.h"\nint main(void) { printf("%%d\\n", one() * 100 + two() * 10 + three()); return 0; }\n' > "$1/App/app.m/src/main.c"
}

layouts() { # layouts <directory> <tag>
    B=$1; T=$2
    # --- A: three frameworks in the workspace, the program's frameworks in each order ---
    for order in "Ext1 Ext2 Ext3" "Ext3 Ext1 Ext2"; do
        W="$B/a$(printf %s "$order" | tr -d ' ')"
        mkdir -p "$W"
        printf 'PARENT_WS=\n.include <mk.workspace.mk>\n' > "$W/makefile"
        fw_lib "$W" Ext1 one 1; fw_lib "$W" Ext2 two 2; fw_lib "$W" Ext3 three 3
        app_fw "$W" "$order"
        ( cd "$W" && bmake >"$ROOT/$T-a.log" 2>&1 ) || { tail -20 "$ROOT/$T-a.log" >&2; fail "$T: PREREQS=$order did not build"; }
        bin=$(find "$W/App" -type f -name "$(prog_name app)" | head -1)
        [ -n "$bin" ] || fail "$T: PREREQS=$order: no program"
        [ "$(runs "$bin" "$W")" = 123 ] || fail "$T: PREREQS=$order: the program did not find all three libraries"
    done
    # --- B: two of the frameworks come from a parent workspace ---
    P="$B/bparent"; C="$B/bchild"
    mkdir -p "$P" "$C"
    printf 'PARENT_WS=\n.include <mk.workspace.mk>\n' > "$P/makefile"
    fw_lib "$P" Ext1 one 1; fw_lib "$P" Ext2 two 2
    printf 'PARENT_WS=%s\n.include <mk.workspace.mk>\n' "$(bmk_wl "$P")" > "$C/makefile"
    fw_lib "$C" Ext3 three 3
    app_fw "$C" "Ext1 Ext2 Ext3"
    ( cd "$P" && bmake >"$ROOT/$T-bp.log" 2>&1 ) || { tail -20 "$ROOT/$T-bp.log" >&2; fail "$T: the parent workspace did not build"; }
    ( cd "$C" && bmake >"$ROOT/$T-b.log" 2>&1 ) || { tail -20 "$ROOT/$T-b.log" >&2; fail "$T: libraries from a parent workspace and from this one did not link"; }
    bin=$(find "$C/App" -type f -name "$(prog_name app)" | head -1)
    [ -n "$bin" ] || fail "$T: B: no program"
    [ "$(runs "$bin" "$B")" = 123 ] || fail "$T: B: the program did not find all three libraries"
}

layouts "$ROOT/plain" plain
layouts "$ROOT/sp dir (1) & co's #x" special

echo "prereqs-several-lib-dirs OK"
