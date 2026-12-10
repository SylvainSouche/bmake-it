#!/bin/sh
# qt-mk-mechanism-req for a LIBRARY. QT_MODULES= used to be read by program
# modules only: in a LIB= module it was ignored, and the build died on a missing
# Qt header, without a word about Qt. Now a library gets Qt's flags, moc and the
# other generators, and the Qt libraries it needs are recorded in its .linkdeps,
# so the modules that link it need no QT_MODULES= of their own unless they see Qt
# headers. Two libraries: counter (shared, a Q_OBJECT class in its public header),
# engine (static, Qt only inside it); and two programs: app (QT_MODULES=, uses
# both) and plain (no QT_MODULES=, uses engine only). Each in a plain directory
# and in one with a space, parentheses, an apostrophe, an ampersand and a hash.
# Qt is not on every machine: the same up-front checks and skips as case 119.
# @impl 0f87-6b19-e122-2aea
set -eu
. "$BMK_TESTLIB"
ROOT=$(pwd)
fail() { echo "FAIL: $*" >&2; exit 1; }
said() { grep -qE "$2" "$1" || { echo "the message for $3 is missing or unclear (wanted /$2/):" >&2; cat "$1" >&2; exit 1; }; }

# --- is Qt usable here? (as case 119) -------------------------------------------------
mkdir -p probe/Fw/libp.m/src
printf 'PARENT_WS=\n.include "mk.workspace.mk"\n' > probe/makefile
printf 'PREREQS=\n.include <mk.framework.mk>\n' > probe/Fw/makefile
printf 'LIB=p\nQT_MODULES=Core\n.include <mk.lib.mk>\n' > probe/Fw/libp.m/makefile
printf '#include <QString>\nint p(void) { return QString("1").toInt(); }\n' > probe/Fw/libp.m/src/p.cpp
if [ "$BMK_T_OS" = win ]; then
    abi=$(cd probe/Fw/libp.m && bmake -V _WIN_ABI 2>/dev/null || true)
    if [ "$abi" = cygwin ]; then
        rc=0; ( cd probe/Fw/libp.m && bmake >"$ROOT/cyg.log" 2>&1 ) || rc=$?
        [ $rc != 0 ] || fail "Qt for the Cygwin runtime must be refused, in a library too"
        said cyg.log "not supported for the Cygwin runtime.*ABI=mingw" "the Cygwin runtime"
        echo "skip: Qt is refused for the Cygwin runtime, as it should be" >&2; exit 77
    fi
    if [ -z "${QT_PREFIX:-}" ]; then
        rc=0; ( cd probe/Fw/libp.m && bmake >"$ROOT/noprefix.log" 2>&1 ) || rc=$?
        [ $rc != 0 ] || fail "no QT_PREFIX on Windows must stop a library build"
        said noprefix.log "QT_PREFIX is not set.*QT_PREFIX=" "a missing QT_PREFIX"
        echo "skip: no Qt kit: QT_PREFIX is not set" >&2; exit 77
    fi
else
    if [ "$(uname -s)" = FreeBSD ] && [ "$(cd probe/Fw/libp.m && bmake -V TOOLCHAIN 2>/dev/null)" = gcc ]; then
        rc=0; ( cd probe/Fw/libp.m && bmake >"$ROOT/fbsd.log" 2>&1 ) || rc=$?
        [ $rc != 0 ] || fail "Qt with TOOLCHAIN=gcc on FreeBSD must be refused, in a library too"
        said fbsd.log "cannot be built with TOOLCHAIN=gcc on FreeBSD" "gcc on FreeBSD"
        echo "skip: Qt is refused with TOOLCHAIN=gcc on FreeBSD, as it should be" >&2; exit 77
    fi
    if ! command -v pkg-config >/dev/null 2>&1 || ! pkg-config --exists Qt6Core 2>/dev/null; then
        rc=0; ( cd probe/Fw/libp.m && bmake >"$ROOT/noqt.log" 2>&1 ) || rc=$?
        [ $rc != 0 ] || fail "a missing Qt must stop a library build too"
        said noqt.log "QT_MODULES=.*(Qt6[A-Za-z]+ .*not found via|is not installed)" "a missing Qt"
        echo "skip: Qt 6 is not installed here" >&2; exit 77
    fi
fi

runs() { # runs <bin> <dir>: its output; Qt's DLLs and the libraries' are on PATH (Windows has no run path)
    _p=$PATH
    [ "$BMK_T_OS" = win ] && _p="$(cygpath -u "$QT_PREFIX")/bin:$_p"
    _dirs=$(find "$2" -type f -name '*.dll' 2>/dev/null | while IFS= read -r f; do dirname "$f"; done | sort -u)
    _oifs=$IFS; IFS='
'
    for _d in $_dirs; do _p="$_d:$_p"; done
    IFS=$_oifs
    ( PATH=$_p; QT_QPA_PLATFORM=offscreen; export QT_QPA_PLATFORM; with_libdir "$(prog_libdir "$1")" "$1" )
}

layout() { # layout <directory> <tag>
    B=$1; T=$2
    mkdir -p "$B/Fw/libcounter.m/src" "$B/Fw/include" "$B/Fw/libengine.m/src" "$B/Fw/libengine.m/include" \
             "$B/Fw/app.m/src" "$B/Fw/plain.m/src"
    printf 'PARENT_WS=\n.include "mk.workspace.mk"\n' > "$B/makefile"
    printf 'PREREQS=\n.include <mk.framework.mk>\n' > "$B/Fw/makefile"

    # counter: shared, a Q_OBJECT class in its public header
    printf 'LIB=counter\nLIB_SHARED=YES\nSHLIB_MAJOR=1\nQT_MODULES=Core\nCXXFLAGS+=-DCOUNTER_BUILDING\n.include <mk.lib.mk>\n' > "$B/Fw/libcounter.m/makefile"
    cat > "$B/Fw/include/Counter.h" <<'HEOF'
#pragma once
#include <QObject>
#if defined(_WIN32) && defined(COUNTER_BUILDING)
#  define COUNTER_API __declspec(dllexport)
#elif defined(_WIN32)
#  define COUNTER_API __declspec(dllimport)
#else
#  define COUNTER_API
#endif
class COUNTER_API Counter : public QObject {
    Q_OBJECT
public:
    int value() const;
public slots:
    void bump();
signals:
    void changed(int);
private:
    int m_v = 0;
};
HEOF
    printf '#include "Counter.h"\nint Counter::value() const { return m_v; }\nvoid Counter::bump() { ++m_v; emit changed(m_v); }\n' > "$B/Fw/libcounter.m/src/Counter.cpp"

    # engine: static, Qt only inside (its public header knows nothing of Qt)
    printf 'LIB=engine\nLIB_SHARED=NO\nQT_MODULES=Core\n.include <mk.lib.mk>\n' > "$B/Fw/libengine.m/makefile"
    printf 'int engine_run(int n);\n' > "$B/Fw/include/engine.h"
    cat > "$B/Fw/libengine.m/include/EngineImpl.h" <<'HEOF'
#pragma once
#include <QObject>
class EngineImpl : public QObject {
    Q_OBJECT
public:
    void bump() { emit changed(++m_v); }
signals:
    void changed(int);
private:
    int m_v = 0;
};
HEOF
    cat > "$B/Fw/libengine.m/src/engine.cpp" <<'HEOF'
#include "engine.h"
#include "EngineImpl.h"
int engine_run(int n) {
    EngineImpl e; int seen = 0;
    QObject::connect(&e, &EngineImpl::changed, [&seen](int v) { seen = v; });
    for (int i = 0; i < n; i++) e.bump();
    return seen;
}
HEOF
    # Counter.h and engine.h are public (the framework's include); EngineImpl.h is private

    # app: declares Qt itself (it includes Counter.h) and uses both
    printf 'PROG=app\nQT_MODULES=Core\nLIBS=counter engine\n.include <mk.prog.mk>\n' > "$B/Fw/app.m/makefile"
    printf '#include <cstdio>\n#include "Counter.h"\n#include "engine.h"\nint main(int, char **) { Counter c; c.bump(); c.bump(); std::printf("%%d\\n", engine_run(3) * 10 + c.value()); return 0; }\n' > "$B/Fw/app.m/src/main.cpp"
    # plain: no QT_MODULES=; engine's .linkdeps brings Qt to the link
    printf 'PROG=plain\nLIBS=engine\nLINK_CXX=yes\n.include <mk.prog.mk>\n' > "$B/Fw/plain.m/makefile"
    printf '#include <cstdio>\n#include "engine.h"\nint main() { std::printf("%%d\\n", engine_run(4)); return 0; }\n' > "$B/Fw/plain.m/src/main.cpp"

    ( cd "$B" && bmake >"$ROOT/$T-build.log" 2>&1 ) || { tail -30 "$ROOT/$T-build.log" >&2; fail "$T: the Qt libraries and their programs did not build"; }
    obj=$(find "$B/Fw/libcounter.m" -type d -name obj | head -1)
    [ -f "$obj/moc_Counter.cpp" ] || fail "$T: moc did not run for the shared library"
    obj=$(find "$B/Fw/libengine.m" -type d -name obj | head -1)
    [ -f "$obj/moc_EngineImpl.cpp" ] || fail "$T: moc did not run for the static library"
    ld=$(find "$B/Fw" -type f -name 'libengine.linkdeps' | head -1)
    [ -n "$ld" ] && grep -qi "Qt.*Core" "$ld" || fail "$T: the static library did not record the Qt libraries it needs ($ld)"
    bin=$(find "$B/Fw/app.m" -type f -name "$(prog_name app)" | head -1)
    [ -n "$bin" ] || fail "$T: no app"
    [ "$(runs "$bin" "$B")" = 32 ] || fail "$T: app printed the wrong thing"
    bin=$(find "$B/Fw/plain.m" -type f -name "$(prog_name plain)" | head -1)
    [ -n "$bin" ] || fail "$T: no plain"
    [ "$(runs "$bin" "$B")" = 4 ] || fail "$T: plain (no QT_MODULES=) printed the wrong thing"
    # nothing to do the second time: no Qt tool runs
    ( cd "$B" && bmake >"$ROOT/$T-again.log" 2>&1 ) || { cat "$ROOT/$T-again.log" >&2; fail "$T: the second build failed"; }
    if grep -qE "/moc |/uic |/rcc " "$ROOT/$T-again.log"; then cat "$ROOT/$T-again.log" >&2; fail "$T: a second build ran a Qt tool"; fi
}

layout "$ROOT/plainw" plain
layout "$ROOT/sp dir (1) & co's #x" special

echo "qt-library OK"
