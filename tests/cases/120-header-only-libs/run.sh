#!/bin/sh
# header-only-import-in-libs-req: a LIBS= entry may name a header-only import
# (IMPORT_LIB=none). Reported from draftpad: LIBS=<header-only> stopped the
# link ("library ... has not been built yet", for a library that never exists),
# and without LIBS= nothing built the import before its consumer (module order
# is read from LIBS=), so a clean workspace build died on a missing header.
# Now the entry orders the import first, brings its headers, and links nothing.
# Case 74 keeps showing that the form without LIBS= still resolves.
# Every layout is built twice: in a plain directory, and in one whose name has a
# space, parentheses, an apostrophe, an ampersand and a hash sign in it (the
# staged headers, the marker and the library paths are all under it).
# @impl 0f87-6b19-7a31-3030
set -eu
. "$BMK_TESTLIB"
ROOT=$(pwd)
fail() { echo "FAIL: $*" >&2; exit 1; }
runs() { # runs <bin> -> its output (a Windows DLL is found through PATH)
    with_libdir "$(prog_libdir "$1")" "$1"
}
FAKE="$ROOT/fake/fakepkg"

# A header-only package: a .pc file whose Libs: names a library that exists
# nowhere, so that anything trying to link it fails.
mkdir -p "$FAKE/include/glm" "$FAKE/lib/pkgconfig"
cat > "$FAKE/include/glm/glm.hpp" <<'HEOF'
#ifndef GLM_HPP
#define GLM_HPP
static inline int glm_version(void) { return 1; }
#endif
HEOF
cat > "$FAKE/lib/pkgconfig/glm.pc" <<PEOF
prefix=$FAKE
includedir=\${prefix}/include
libdir=\${prefix}/lib

Name: glm
Description: fake header-only test package
Version: 1.0.3
Cflags: -I\${includedir}
Libs: -L\${libdir} -lglm-does-not-exist-3f8a2b
PEOF
export PKG_CONFIG_PATH="$FAKE/lib/pkgconfig"

glm_module() { # glm_module <dir>
    mkdir -p "$1"
    printf 'LIB=glm\nIMPORT=pkg:glm\nIMPORT_LIB=none\nIMPORT_HEADERS=glm\n.include <mk.lib.mk>\n' > "$1/makefile"
}
app_module() { # app_module <dir> <LIBS>
    mkdir -p "$1/src"
    printf 'PROG=app\nLIBS=%s\n.include <mk.prog.mk>\n' "$2" > "$1/makefile"
    printf '#include <stdio.h>\n#include "glm/glm.hpp"\nint main(void) { printf("%%d\\n", glm_version()); return 0; }\n' > "$1/src/main.c"
}
ws_makefile() { printf 'PARENT_WS=\n.include "mk.workspace.mk"\n' > "$1/makefile"; }
fw_makefile() { printf 'PREREQS=%s\n.include <mk.framework.mk>\n' "$2" > "$1/makefile"; }

layouts() { # layouts <directory> <tag>: the four trees under <directory>
    B=$1; T=$2
    mkdir -p "$B"

    # --- same framework: LIBS=glm on a clean workspace, nothing built by hand ----
    mkdir -p "$B/one/Fw"; ws_makefile "$B/one"; fw_makefile "$B/one/Fw" ""
    glm_module "$B/one/Fw/libglm.m"
    app_module "$B/one/Fw/app.m" glm        # app.m sorts before libglm.m: only LIBS= orders them
    ( cd "$B/one" && bmake >"$ROOT/$T-one.log" 2>&1 ) || { cat "$ROOT/$T-one.log" >&2; fail "$T: LIBS= naming a header-only import must build"; }
    if grep -q "has not been built yet\|-lglm" "$ROOT/$T-one.log"; then cat "$ROOT/$T-one.log" >&2; fail "$T: a header-only import must not be linked or searched for"; fi
    bin=$(find "$B/one" -type f -name "$(prog_name app)" | head -1)
    [ -n "$bin" ] || fail "$T: no program (same framework)"
    [ "$(runs "$bin")" = 1 ] || fail "$T: the program (same framework) printed the wrong thing"
    grep "building module" "$ROOT/$T-one.log" | sed -n 1p | grep -q libglm.m || { cat "$ROOT/$T-one.log" >&2; fail "$T: libglm.m must be built before app.m"; }
    ( cd "$B/one" && bmake >"$ROOT/$T-one2.log" 2>&1 ) || { cat "$ROOT/$T-one2.log" >&2; fail "$T: the second build failed"; }

    # --- another framework, reached through PREREQS= -----------------------------
    mkdir -p "$B/two/Ext" "$B/two/Fw"; ws_makefile "$B/two"; fw_makefile "$B/two/Ext" ""; fw_makefile "$B/two/Fw" Ext
    glm_module "$B/two/Ext/libglm.m"
    app_module "$B/two/Fw/app.m" glm
    ( cd "$B/two" && bmake >"$ROOT/$T-two.log" 2>&1 ) || { cat "$ROOT/$T-two.log" >&2; fail "$T: a header-only import in a PREREQS= framework must build"; }
    bin=$(find "$B/two/Fw" -type f -name "$(prog_name app)" | head -1)
    [ -n "$bin" ] || fail "$T: no program (PREREQS=)"
    [ "$(runs "$bin")" = 1 ] || fail "$T: the program (PREREQS=) printed the wrong thing"

    # --- a library whose LIBS= names it, and a program that links that library ---
    mkdir -p "$B/three/Fw/libfoo.m/src" "$B/three/Fw/include" "$B/three/Fw/app.m/src"
    ws_makefile "$B/three"; fw_makefile "$B/three/Fw" ""
    glm_module "$B/three/Fw/libglm.m"
    printf 'LIB=foo\nLIB_SHARED=YES\nSHLIB_MAJOR=1\nLIBS=glm\n.include <mk.lib.mk>\n' > "$B/three/Fw/libfoo.m/makefile"
    printf 'int foo(void);\n' > "$B/three/Fw/include/foo.h"
    printf '#include "glm/glm.hpp"\n#include "foo.h"\nint foo(void) { return glm_version() + 1; }\n' > "$B/three/Fw/libfoo.m/src/foo.c"
    printf 'PROG=app\nLIBS=foo glm\n.include <mk.prog.mk>\n' > "$B/three/Fw/app.m/makefile"
    printf '#include <stdio.h>\n#include "foo.h"\nint main(void) { printf("%%d\\n", foo()); return 0; }\n' > "$B/three/Fw/app.m/src/main.c"
    ( cd "$B/three" && bmake >"$ROOT/$T-three.log" 2>&1 ) || { cat "$ROOT/$T-three.log" >&2; fail "$T: a library and a program naming a header-only import must build"; }
    bin=$(find "$B/three" -type f -name "$(prog_name app)" | head -1)
    [ -n "$bin" ] || fail "$T: no program (library)"
    _dll=$(find "$B/three" -type f -name '*foo*.dll' | head -1)
    ( [ -z "$_dll" ] || PATH="$(dirname "$_dll"):$PATH"
      [ "$(runs "$bin")" = 2 ] ) || fail "$T: the program (library) printed the wrong thing"

    # --- a library that really is missing is still said, not skipped -------------
    mkdir -p "$B/four/Fw/app.m/src"; ws_makefile "$B/four"; fw_makefile "$B/four/Fw" ""
    printf 'PROG=app\nLIBS=nosuchlib\n.include <mk.prog.mk>\n' > "$B/four/Fw/app.m/makefile"
    printf 'int main(void) { return 0; }\n' > "$B/four/Fw/app.m/src/main.c"
    rc=0; ( cd "$B/four/Fw/app.m" && bmake >"$ROOT/$T-four.log" 2>&1 ) || rc=$?
    [ "$rc" != 0 ] || { cat "$ROOT/$T-four.log" >&2; fail "$T: a missing library in LIBS= must still stop the link"; }
    grep -q "prerequisite library nosuchlib (from LIBS=) has not been built yet" "$ROOT/$T-four.log" || { cat "$ROOT/$T-four.log" >&2; fail "$T: the missing library was not named"; }
}

layouts "$ROOT/plain" plain
layouts "$ROOT/sp dir (1) & co's #x" special

echo "header-only-libs OK"
