#!/bin/sh
# qt-mk-mechanism-req, qt-development-without-plumbing-req,
# qt-progressive-test-harness-req. examples/qtedit is a small Qt program (a text
# editor: GUI, signals and slots, a worker thread, translations, a file
# dialog's open and save, clipboard, print, https). This builds it with
# mk.qt.mk -- no qmake, no CMake -- and runs its own self test, headless.
#
# Qt is not on every machine. A platform that cannot build it is told so
# BEFORE the build, in words that say what to install or set: the case checks
# that message, then skips (77) saying why, so a skip is never silent.
# @impl 0f87-6b19-5ecd-f007
set -eu
. "$BMK_TESTLIB"
EX="$BMK_MKDIR/../examples/qtedit"
[ -d "$EX/Edit/qtedit.m" ] || { echo "skip: no examples/qtedit in this tree" >&2; exit 77; }

mods="Core Gui Widgets Network PrintSupport"
ROOT=$(pwd)
rm -rf ws && mkdir ws && ( cd "$EX" && tar -cf - --exclude build . ) | ( cd ws && tar -xf - )
cd ws/Edit/qtedit.m

# A message that explains must name what is wrong and the way out.
said() { # said <log> <pattern> <what>
    grep -qE "$2" "$1" || { echo "the message for $3 is missing or unclear (wanted /$2/):" >&2; cat "$1" >&2; exit 1; }
}

# --- where is Qt? -------------------------------------------------------------------
qt_ok=yes; why=""
if [ "$BMK_T_OS" = win ]; then
    abi=$(bmake -V _WIN_ABI 2>/dev/null || true)
    if [ "$abi" = cygwin ]; then
        rc=0; bmake >cyg.log 2>&1 || rc=$?
        [ $rc != 0 ] || { echo "Qt for the Cygwin runtime must be refused" >&2; exit 1; }
        said cyg.log "not supported for the Cygwin runtime.*ABI=mingw" "the Cygwin runtime"
        echo "skip: Qt is refused for the Cygwin runtime, as it should be: use ABI=mingw or TOOLCHAIN=msvc" >&2; exit 77
    fi
    if [ -z "${QT_PREFIX:-}" ]; then
        rc=0; bmake >noprefix.log 2>&1 || rc=$?
        [ $rc != 0 ] || { echo "no QT_PREFIX on Windows must stop the build" >&2; exit 1; }
        said noprefix.log "QT_PREFIX is not set.*QT_PREFIX=" "a missing QT_PREFIX"
        echo "skip: no Qt kit: QT_PREFIX is not set (the folder of an unpacked Qt 6 kit, bin include lib)" >&2; exit 77
    fi
else
    # FreeBSD's Qt is built with libc++: gcc (libstdc++) is refused before the build.
    if [ "$(uname -s)" = FreeBSD ] && [ "$(bmake -V TOOLCHAIN 2>/dev/null)" = gcc ]; then
        rc=0; bmake >fbsdgcc.log 2>&1 || rc=$?
        [ $rc != 0 ] || { echo "Qt with TOOLCHAIN=gcc on FreeBSD must be refused" >&2; exit 1; }
        said fbsdgcc.log "cannot be built with TOOLCHAIN=gcc on FreeBSD.*libc\+\+.*TOOLCHAIN=llvm" "gcc on FreeBSD"
        echo "skip: Qt is refused with TOOLCHAIN=gcc on FreeBSD, as it should be (its Qt is built with libc++): use TOOLCHAIN=llvm" >&2; exit 77
    fi
    if ! command -v pkg-config >/dev/null 2>&1 || ! pkg-config --exists $(for m in $mods; do printf 'Qt6%s ' $m; done) 2>/dev/null; then
        rc=0; bmake >noqt.log 2>&1 || rc=$?
        [ $rc != 0 ] || { echo "a missing Qt must stop the build" >&2; exit 1; }
        said noqt.log "QT_MODULES=.*(Qt6[A-Za-z]+ .*not found via|is not installed)" "a missing Qt"
        echo "skip: Qt 6 ($mods) is not installed here (pkg-config does not know it)" >&2; exit 77
    fi
fi

# --- build --------------------------------------------------------------------------
bmake >build.log 2>&1 || { cat build.log >&2; exit 1; }
exe=$(find_prog build qtedit)
[ -n "$exe" ] || { echo "qtedit was not built" >&2; cat build.log >&2; exit 1; }
bindir=$(dirname "$exe")
for l in fr de; do [ -s "$bindir/translations/qtedit_$l.qm" ] || { echo "translations/qtedit_$l.qm was not made" >&2; exit 1; }; done
obj=$(find build -type d -name obj | head -1)
for g in ui_UrlDialog.h moc_MainWindow.cpp qrc_resources.cpp; do [ -f "$obj/$g" ] || { echo "$g was not generated" >&2; exit 1; }; done

# --- nothing changed: no Qt tool runs again --------------------------------------
tools='(^|[ /])(moc|uic|rcc|lrelease)(-qt6)?(\.exe)? '
bmake >again.log 2>&1
if grep -qE "$tools" again.log; then echo "a rebuild with nothing changed ran a Qt tool:" >&2; cat again.log >&2; exit 1; fi

# --- one thing changed: one tool runs (the clock ticks in whole seconds) ----------
sleep 1; touch src/qtedit_fr.ts; bmake >ts.log 2>&1
grep -qE "lrelease" ts.log || { echo "editing a .ts did not run lrelease" >&2; cat ts.log >&2; exit 1; }
if grep -qE "(^|[ /])(moc|uic|rcc)(\.exe)? " ts.log; then echo "editing a .ts ran moc, uic or rcc" >&2; cat ts.log >&2; exit 1; fi
sleep 1; touch src/UrlDialog.ui; bmake >ui.log 2>&1
grep -qE "(^|[ /])uic(\.exe)? " ui.log || { echo "editing a .ui did not run uic" >&2; cat ui.log >&2; exit 1; }
sleep 1; touch include/TextStatsWorker.h; bmake >moc.log 2>&1
grep -q "moc_TextStatsWorker" moc.log || { echo "editing a Q_OBJECT header did not run moc for it" >&2; cat moc.log >&2; exit 1; }
if grep -q "moc_MainWindow" moc.log && grep -qE "moc_MainWindow\.cpp -o|moc .*MainWindow\.h" moc.log; then echo "editing one header ran moc for another" >&2; exit 1; fi
sleep 1; touch src/help.txt; bmake >qrc.log 2>&1
grep -qE "(^|[ /])rcc(\.exe)? " qrc.log || { echo "editing a file named in the .qrc did not run rcc" >&2; cat qrc.log >&2; exit 1; }

# --- QT_TRANSLATIONS_DIR says where the .qm files go (the objects stay as built)
bmake QT_TRANSLATIONS_DIR=share/qtedit/translations >trdir.log 2>&1 || { cat trdir.log >&2; exit 1; }
for l in fr de; do
    [ -s "$(dirname "$bindir")/share/qtedit/translations/qtedit_$l.qm" ] || { echo "QT_TRANSLATIONS_DIR=share/qtedit/translations did not put qtedit_$l.qm there" >&2; cat trdir.log >&2; exit 1; }
done
abs="$ROOT/qm-abs"
bmake QT_TRANSLATIONS_DIR="$abs" >trabs.log 2>&1 || { cat trabs.log >&2; exit 1; }
[ -s "$abs/qtedit_fr.qm" ] || { echo "an absolute QT_TRANSLATIONS_DIR was not used" >&2; cat trabs.log >&2; exit 1; }

# --- a wrong Qt version is said, not guessed ---------------------------------------
if [ "$BMK_T_OS" != win ]; then
    rc=0; bmake QT_VERSION=7 >v7.log 2>&1 || rc=$?
    [ $rc != 0 ] || { echo "QT_VERSION=7 must stop the build" >&2; exit 1; }
    said v7.log "Qt7Core.*not found via.*QT_VERSION=7" "a Qt version that is not installed"
fi

# --- the program's own self test, headless -----------------------------------------
# (a certificate for the https checks, when openssl can make one)
cert=""; key=""
if command -v openssl >/dev/null 2>&1 &&
   openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj "/CN=qtedit test" \
       -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" -keyout "$ROOT/key.pem" -out "$ROOT/cert.pem" >/dev/null 2>&1; then
    cert=$ROOT/cert.pem; key=$ROOT/key.pem
    if [ "$BMK_T_OS" = win ]; then cert=$(cygpath -m "$cert"); key=$(cygpath -m "$key"); fi
fi
if [ "$BMK_T_OS" = win ]; then
    # the program finds Qt's DLLs through PATH; the TLS test server needs the
    # OpenSSL backend (Schannel cannot serve from a PEM key), when its DLLs are there
    PATH="$(cygpath -u "$QT_PREFIX")/bin:$PATH"
    for d in $(echo "$PATH" | tr ':' ' '); do
        [ -f "$d/libssl-3-x64.dll" ] && { export QT_TLS_BACKEND=openssl; break; }
    done
fi
export QT_QPA_PLATFORM=offscreen
rc=0
run_prog "$exe" --selftest --lang fr ${cert:+--cert "$cert" --key "$key"} >self.log 2>&1 || rc=$?
cat self.log
[ $rc = 0 ] || { echo "the self test failed (exit $rc)" >&2; exit 1; }
grep -qE " 0 failed" self.log || { echo "the self test reports failures" >&2; exit 1; }
grep -q "found by: next to the program" self.log || { echo "the translations folder beside the program was not used" >&2; exit 1; }
grep -qE "^[0-9]+ passed" self.log

# --- installed (relocatable-install-dec): the relinked program and its translations,
# moved elsewhere, run their self test and find the translations beside the program
dest="$ROOT/inst dir"
bmake QT_TRANSLATIONS_DIR=bin/translations >rebuild.log 2>&1 || { cat rebuild.log >&2; exit 1; }
bmake install DESTDIR="$dest" PREFIX=/opt/qtedit >install.log 2>&1 || { cat install.log >&2; exit 1; }
iexe="$dest/opt/qtedit/bin/$(prog_name qtedit)"
[ -f "$iexe" ] || { echo "qtedit was not installed" >&2; cat install.log >&2; exit 1; }
for l in fr de; do [ -s "$dest/opt/qtedit/bin/translations/qtedit_$l.qm" ] || { echo "translations/qtedit_$l.qm was not installed" >&2; exit 1; }; done
mv "$dest" "$ROOT/moved qtedit"
rc=0
run_prog "$ROOT/moved qtedit/opt/qtedit/bin/$(prog_name qtedit)" --selftest --lang fr >iself.log 2>&1 || rc=$?
[ $rc = 0 ] || { cat iself.log >&2; echo "the installed qtedit's self test failed (exit $rc)" >&2; exit 1; }
grep -q "found by: next to the program" iself.log || { cat iself.log >&2; echo "the installed qtedit did not find its translations beside it" >&2; exit 1; }
echo "installed qtedit OK"
