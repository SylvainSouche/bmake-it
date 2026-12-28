#!/bin/sh
# bundle-runtime.sh <macos|linux|bsd|win> <tree> [<search dir>...]
# `bmake bundle` (bundle-target-adds-third-party-runtime-req), after install:
# carry into <tree> every library its programs and libraries load that the
# system does not provide, and point them at the copies, so the tree runs on a
# machine without them. <search dir>s are where the build's own libraries are.
#   macOS  copied to lib/, references made @rpath/<name>, ad-hoc signed again
#   ELF    copied to lib/ (for a bundle, install links with $ORIGIN run paths
#          first, and DT_RPATH, which also serves what the libraries load)
#   win    DLLs copied to bin/, beside the programs
# A tree that uses Qt also gets Qt's plugins:
#   macOS  the tree becomes <tree>/<name>.app, filled by macdeployqt
#   ELF    lib/plugins/ and bin/qt.conf, copied here
#   win    windeployqt
# Read from the environment:
#   BUNDLE_SYSTEM_LIBS  names (shell patterns) left to the system besides the
#                       defaults; BUNDLE_LIBS: carried even if those leave them
#   APP_NAME APP_PROGRAM APP_ID APP_VERSION APP_ICON   the macOS .app
#   BMK_QT_PREFIX (win: the kit), BMK_QT_PLUGINS (ELF), BMK_MACDEPLOYQT
# What it carries is listed, with where it came from, in $BMK_BUNDLE_RECORD, and
# is copied from there again on the next run.
# A library the program opens itself at run time (dlopen, its own plugins) is in
# no import list: it is not seen here.
# @impl 0f87-6b30-fe63-1b5e
set -eu
platform=$1; root=$2; shift 2
work=$(mktemp -d "${TMPDIR:-/tmp}/bmk-bundle.XXXXXX")
trap 'rm -rf "$work"' EXIT
trap 'exit 129' HUP; trap 'exit 130' INT; trap 'exit 143' TERM
: > "$work/queue"; : > "$work/changed"; : > "$work/carried"; : > "$work/dirs"
for d in "$@"; do [ -d "$d" ] && printf '%s\n' "$d" >> "$work/dirs"; done
# MSVC's redistributable runtime, beside the compiler that was used
if [ -n "${BMK_MSVC_BIN:-}" ]; then
    bin=$(printf '%s' "$BMK_MSVC_BIN" | tr '\\' /)
    command -v cygpath >/dev/null 2>&1 && bin=$(cygpath -u "$bin")
    for d in "$bin"/../../../../../../Redist/MSVC/*/"${bin##*/}"/Microsoft.VC*.CRT; do
        [ -d "$d" ] && printf '%s\n' "$d" >> "$work/dirs"
    done
fi
record=${BMK_BUNDLE_RECORD:-}
bindir=$root/bin; libdir=$root/lib; app=""

fail() { echo "error: bundle: $*" >&2; exit 1; }
magic() { od -An -tx1 -N4 "$1" 2>/dev/null | tr -d ' \n'; }
named() { # named <name> <pattern>...: does <name> match one of the shell patterns
    _n=$1; shift
    set -f
    for _p in "$@"; do case $_n in $_p) set +f; return 0 ;; esac; done
    set +f; return 1
}
wanted() { named "$1" ${BUNDLE_LIBS:-}; }
left() { named "$1" ${BUNDLE_SYSTEM_LIBS:-}; }
find_in_dirs() { # find_in_dirs <name>: the first search dir holding it
    while IFS= read -r _d; do
        [ -f "$_d/$1" ] && { printf '%s\n' "$_d/$1"; return 0; }
    done < "$work/dirs"
    return 1
}
is_binary() { # a program or shared library of this platform
    [ -f "$1" ] && [ ! -h "$1" ] || return 1
    case $platform in
        win) case $1 in *.[Ee][Xx][Ee]|*.[Dd][Ll][Ll]) return 0 ;; esac; return 1 ;;
        macos) case $(magic "$1") in cffaedfe|cefaedfe|cafebabe) return 0 ;; esac; return 1 ;;
        *) [ "$(magic "$1")" = 7f454c46 ] ;;
    esac
}
queue_add() { grep -qxF "$1" "$work/queue" || printf '%s\n' "$1" >> "$work/queue"; }
queue_dir() { for _f in "$1"/*; do is_binary "$_f" && queue_add "$_f"; done; return 0; }
queue_tree() {
    find "$1" -type f > "$work/found"
    while IFS= read -r _f <&4; do is_binary "$_f" && queue_add "$_f"; done 4< "$work/found"
    return 0
}
origin_of() { awk -F '\t' -v f="$1" '$1 == f { s = $2 } END { print s }' "$work/carried"; }
carry() { # carry <source> <destination>: copy the file itself, note it, queue it
    mkdir -p "$(dirname "$2")"
    cp "$1" "$2.bmk-new" && chmod u+w "$2.bmk-new" && mv -f "$2.bmk-new" "$2"
    queue_add "$2"
    printf '%s\t%s\n' "$2" "$1" >> "$work/carried"
    echo "===> bundle: ${2##*/} (from $1)"
    [ "$platform" != macos ] || {
        install_name_tool -id "@rpath/${2##*/}" "$2" 2>/dev/null
        printf '%s\n' "$2" >> "$work/changed"
    }
}
merge() { # move what <from> holds into <to>
    mkdir -p "$2"
    for _e in "$1"/* "$1"/.[!.]*; do
        [ -e "$_e" ] || [ -h "$_e" ] || continue
        if [ -d "$_e" ] && [ ! -h "$_e" ]; then merge "$_e" "$2/${_e##*/}"; else mv -f "$_e" "$2/"; fi
    done
    rmdir "$1" 2>/dev/null || :
}

# ---------------------------------------------------------------- what is Qt's
qt_dep() { # qt_dep <file>: the first Qt library it loads, as the platform names it
    case $platform in
        macos) otool -L "$1" | sed -n 's/^[[:space:]]\{1,\}\(.*\) (compatibility version .*$/\1/p' |
                   grep -E '(^|/)Qt[A-Za-z0-9]*\.framework/|/libQt[0-9][^/]*\.dylib$' | head -n 1 ;;
        win)   "$objdump" -p "$1" 2>/dev/null | sed -n 's/^[[:space:]]*DLL Name: \(Qt[0-9].*\)$/\1/p' | tr -d '\r' | head -n 1 ;;
        *)     ldd "$1" 2>/dev/null | sed -n 's/^.* => \(\/[^ ]*\/libQt[0-9][A-Za-z0-9]*\.so[^ \/]*\).*$/\1/p' | head -n 1 ;;
    esac
}

# ---------------------------------------------------------------- macOS
rpaths_of() { otool -l "$1" | sed -n '/cmd LC_RPATH$/,/ path /s/^ *path \(.*\) (offset [0-9]*)$/\1/p'; }
macos_one() { # macos_one <file>
    f=$1; from=$(origin_of "$f"); from=${from%/*}
    id=$(otool -D "$f" | sed 1d)
    otool -L "$f" | sed -n 's/^[[:space:]]\{1,\}\(.*\) (compatibility version .*$/\1/p' > "$work/deps"
    rpaths_of "$f" > "$work/rpaths"
    while IFS= read -r d <&3; do
        [ "$d" = "$id" ] && continue
        case $d in /usr/lib/*|/System/*) continue ;; esac
        # already in the tree, as macdeployqt and install write it
        case $d in
            @executable_path/*) [ -e "$bindir/${d#@executable_path/}" ] && continue ;;
            @rpath/*) [ -e "$libdir/${d#@rpath/}" ] && continue ;;
            @loader_path/*) [ -e "${f%/*}/${d#@loader_path/}" ] && continue ;;
        esac
        name=${d##*/}
        left "$name" && continue
        case $d in *.framework/*) fail "${f##*/} loads the framework $d, and of the frameworks bundle carries only Qt's" ;; esac
        if [ ! -f "$libdir/$name" ]; then
            src=""
            case $d in
                /*) [ -f "$d" ] && src=$d ;;
                @loader_path/*) [ -n "$from" ] && [ -f "$from/${d#@loader_path/}" ] && src=$from/${d#@loader_path/} ;;
                @rpath/*)
                    while IFS= read -r r; do
                        case $r in @loader_path*) r=$from${r#@loader_path} ;; esac
                        [ -f "$r/${d#@rpath/}" ] && { src=$r/${d#@rpath/}; break; }
                    done < "$work/rpaths" ;;
            esac
            [ -n "$src" ] || src=$(find_in_dirs "$name") || fail "${f##*/} loads $d, which is not found"
            carry "$src" "$libdir/$name"
        fi
        if [ "$d" != "@rpath/$name" ]; then
            install_name_tool -change "$d" "@rpath/$name" "$f" 2>"$work/err" ||
                fail "cannot point ${f##*/} at the bundled $name: $(cat "$work/err")"
            printf '%s\n' "$f" >> "$work/changed"
        fi
    done 3< "$work/deps"
    # no run path into this machine: it would load from there instead of the tree
    while IFS= read -r r <&3; do
        case $r in
            @*) ;;
            *) install_name_tool -delete_rpath "$r" "$f" 2>/dev/null && printf '%s\n' "$f" >> "$work/changed" ;;
        esac
    done 3< "$work/rpaths"
    case $f in
        "$libdir"/*) want=@loader_path ;;
        *) want=@executable_path/../${libdir##*/} ;;
    esac
    if grep -q "^@rpath/" "$work/deps" || grep -qxF "$f" "$work/changed"; then
        grep -qxF "$want" "$work/rpaths" || { install_name_tool -add_rpath "$want" "$f" 2>/dev/null && printf '%s\n' "$f" >> "$work/changed"; }
    fi
}
macos_sign() { # a changed Mach-O must be signed again; as a new file (a new inode)
    sort -u "$work/changed" > "$work/sign"
    while IFS= read -r f <&3; do
        case $f in
            *.framework/*) codesign -f -s - "${f%%.framework/*}.framework" 2>"$work/err" ;;
            *) cp -p "$f" "$f.bmk-new" && codesign -f -s - "$f.bmk-new" 2>"$work/err" && mv -f "$f.bmk-new" "$f" ;;
        esac || fail "cannot sign ${f##*/} again: $(cat "$work/err")"
    done 3< "$work/sign"
    [ -z "$app" ] || codesign -f -s - "$app" 2>"$work/err" || fail "cannot sign ${app##*/}: $(cat "$work/err")"
}
xml() { printf '%s' "$1" | sed 's/&/\&amp;/g; s/</\&lt;/g; s/>/\&gt;/g'; }
plist_string() { printf '  <key>%s</key><string>%s</string>\n' "$1" "$(xml "$2")"; }
deploy_macos() { # <tree>/bin and lib become <tree>/<name>.app, then macdeployqt
    qtlib=""
    case $qtdep in
        @rpath/*) for r in $(rpaths_of "$qtbin"); do [ -e "$r/${qtdep#@rpath/}" ] && qtlib=$r; done ;;
        */Qt*.framework/*) qtlib=${qtdep%%/Qt*.framework/*} ;;
        *) qtlib=${qtdep%/*} ;;
    esac
    tool=${BMK_MACDEPLOYQT:-}
    [ -n "$tool" ] || tool=${qtlib%/lib}/bin/macdeployqt
    [ -x "$tool" ] || tool=$(command -v macdeployqt) ||
        fail "the program uses Qt, and macdeployqt is not found (looked in ${qtlib%/lib}/bin and PATH): it comes with Qt, or name it with BMK_MACDEPLOYQT="
    count=0; progs=""; qtprogs=""; nqt=0
    for p in "$root"/bin/*; do
        is_binary "$p" || continue
        count=$((count + 1)); progs="$progs ${p##*/}"; one=${p##*/}
        [ -z "$(qt_dep "$p")" ] || { nqt=$((nqt + 1)); qtprogs=${p##*/}; }
    done
    main=${APP_PROGRAM:-}
    if [ -z "$main" ]; then
        if [ "$count" = 1 ]; then main=$one
        elif [ "$nqt" = 1 ]; then main=$qtprogs
        else fail "a macOS application has one main program, and this tree has several ($progs ): name it with APP_PROGRAM="
        fi
    fi
    [ -f "$root/bin/$main" ] || fail "APP_PROGRAM=$main is not among the installed programs ($progs )"
    name=${APP_NAME:-$main}
    case $name in */*) fail "APP_NAME=$name cannot hold a /" ;; esac
    app=$root/$name.app
    c=$app/Contents
    mkdir -p "$c/MacOS" "$c/Frameworks" "$c/Resources"
    # programs into MacOS; what is beside them that is no code (translations)
    # into Resources, with a link where the program looks for it
    for e in "$root"/bin/*; do
        [ -e "$e" ] || [ -h "$e" ] || continue
        if [ -d "$e" ] && [ ! -h "$e" ]; then
            merge "$e" "$c/Resources/${e##*/}"
            [ -e "$c/MacOS/${e##*/}" ] || ln -s "../Resources/${e##*/}" "$c/MacOS/${e##*/}"
        else
            mv -f "$e" "$c/MacOS/"
        fi
    done
    rmdir "$root/bin" 2>/dev/null || :
    for e in "$root"/lib/*.dylib; do
        [ -e "$e" ] || [ -h "$e" ] || continue
        mv -f "$e" "$c/Frameworks/"
    done
    rmdir "$root/lib" 2>/dev/null || :
    # the programs look for their libraries where those now are
    for p in $progs; do
        ! install_name_tool -rpath @executable_path/../lib @executable_path/../Frameworks "$c/MacOS/$p" 2>/dev/null ||
            printf '%s\n' "$c/MacOS/$p" >> "$work/changed"
    done
    [ ! -d "$root/share" ] || merge "$root/share" "$c/share"
    icon=""
    if [ -n "${APP_ICON:-}" ]; then
        [ -f "$APP_ICON" ] || fail "APP_ICON=$APP_ICON is not there"
        icon=${APP_ICON##*/}; cp "$APP_ICON" "$c/Resources/$icon"
    fi
    version=${APP_VERSION:-1.0}
    ident=${APP_ID:-local.$(printf '%s' "$name" | tr -c 'A-Za-z0-9.-' '-')}
    {
        echo '<?xml version="1.0" encoding="UTF-8"?>'
        echo '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
        echo '<plist version="1.0"><dict>'
        plist_string CFBundleExecutable "$main"
        plist_string CFBundleIdentifier "$ident"
        plist_string CFBundleName "$name"
        plist_string CFBundlePackageType APPL
        plist_string CFBundleShortVersionString "$version"
        plist_string CFBundleVersion "$version"
        [ -z "$icon" ] || plist_string CFBundleIconFile "$icon"
        echo '  <key>NSHighResolutionCapable</key><true/>'
        echo '</dict></plist>'
    } > "$c/Info.plist"
    # Qt looks for its plugins where this says; not every macdeployqt writes it
    printf '[Paths]\nPlugins = PlugIns\n' > "$c/Resources/qt.conf"
    set -- "$app" -always-overwrite "-libpath=$c/Frameworks"
    for p in $progs; do
        [ "$p" = "$main" ] || set -- "$@" "-executable=$c/MacOS/$p"
    done
    "$tool" "$@" > "$work/deploy" 2>&1 || { cat "$work/deploy" >&2; fail "$tool failed"; }
    grep '^ERROR:' "$work/deploy" >&2 && fail "$tool reported errors"
    echo "===> bundle: Qt deployed by $tool into ${app##*/}"
    bindir=$c/MacOS; libdir=$c/Frameworks
    : > "$work/queue"
    queue_tree "$c"
}

# ---------------------------------------------------------------- ELF
elf_system() { # elf_system <name> <path>
    wanted "$1" && return 1
    left "$1" && return 0
    # graphics drivers belong to the machine that draws, on every system
    named "$1" 'libGL.so*' 'libEGL.so*' 'libGLX.so*' 'libGLdispatch.so*' 'libOpenGL.so*' 'libGLESv2.so*' \
        'libdrm.so*' 'libgbm.so*' 'libvulkan.so*' && return 0
    if [ "$platform" = bsd ]; then
        case $2 in /lib/*|/usr/lib/*|/libexec/*|/usr/libexec/*) return 0 ;; esac
        return 1
    fi
    # Linux has one directory for both: the C library, the compiler's runtime,
    # fonts, sound and display stay there too.
    named "$1" 'ld-linux*' 'ld-musl*' 'libc.so*' 'libc.musl*' 'libm.so*' 'libdl.so*' 'libpthread.so*' 'librt.so*' \
        'libresolv.so*' 'libutil.so*' 'libnsl.so*' 'libanl.so*' 'libgcc_s.so*' 'libstdc++.so*' \
        'libX11.so*' 'libX11-xcb.so*' 'libxcb.so*' 'libwayland-client.so*' 'libasound.so*' \
        'libfontconfig.so*' 'libfreetype.so*' 'libharfbuzz.so*'
}
# NetBSD's ldd names a library as the linker was told: -lfoo.1 => /x/libfoo.so.1.
# The name the loader looks for is that file's.
elf_name() { # elf_name <name as ldd says it> <path>
    case $1 in -l*) ;; *) printf '%s\n' "$1"; return 0 ;; esac
    case $2 in "not found"*) ;; *) printf '%s\n' "${2##*/}"; return 0 ;; esac
    _l=${1#-l}
    if find_in_dirs "lib$_l.so" >/dev/null; then printf 'lib%s.so\n' "$_l"; return 0; fi
    case $_l in
        *.[0-9]*) printf 'lib%s.so.%s\n' "${_l%.*}" "${_l##*.}" ;;
        *) printf 'lib%s.so\n' "$_l" ;;
    esac
}
elf_one() {
    f=$1
    ldd "$f" > "$work/ldd" 2>"$work/err" || {
        grep -q 'not a dynamic executable' "$work/ldd" "$work/err" && return 0
        fail "ldd cannot read ${f##*/}: $(cat "$work/err")"; }
    sed -n 's/^[[:space:]]*\([^[:space:]]*\) => \(.*\)$/\1	\2/p' "$work/ldd" | sed 's/ (0x[0-9a-f]*)$//' > "$work/deps"
    while IFS='	' read -r name path <&3; do
        name=$(elf_name "$name" "$path")
        case $path in
            "$root"/*) continue ;;
            "not found"*)
                [ -f "$libdir/$name" ] && continue
                left "$name" && continue
                path=$(find_in_dirs "$name") || fail "${f##*/} loads $name, which is not found" ;;
            *) elf_system "$name" "$path" && continue ;;
        esac
        [ -f "$libdir/$name" ] || carry "$path" "$libdir/$name"
    done 3< "$work/deps"
    # A carried file whose own run path does not lead to the tree would not find
    # the other copies.
    case $f in "$libdir"/*) ;; *) return 0 ;; esac
    [ -n "$(origin_of "$f")" ] || return 0
    command -v readelf >/dev/null 2>&1 || return 0
    readelf -d "$f" > "$work/dyn" 2>/dev/null || return 0
    if [ "$(uname -s)" = NetBSD ]; then
        # what a library loads is looked for on its own run path, never the program's
        rp=$(sed -n 's/.*(R[UN]*PATH).*\[\(.*\)\]$/\1/p' "$work/dyn" | head -n 1)
        case ":$rp" in *':$ORIGIN'*) return 0 ;; esac
        sibling=""
        for n in $(sed -n 's/.*(NEEDED).*\[\(.*\)\]$/\1/p' "$work/dyn"); do
            [ ! -f "$libdir/$n" ] || sibling=$n
        done
        [ -n "$sibling" ] || return 0
        why="${f##*/} loads $sibling, carried beside it, which NetBSD looks for only on ${f##*/}'s own run path"
    else
        rp=$(sed -n 's/.*(RUNPATH).*\[\(.*\)\]$/\1/p' "$work/dyn")
        [ -n "$rp" ] || return 0
        case ":$rp" in *':$ORIGIN'*) return 0 ;; esac
        why="${f##*/} has a run path of its own ($rp), so what it loads is not looked for beside it"
    fi
    command -v patchelf >/dev/null 2>&1 || fail "$why, and patchelf is not installed to change it"
    case $f in "$libdir"/plugins/*) patchelf --set-rpath '$ORIGIN/../..' "$f" ;; *) patchelf --set-rpath '$ORIGIN' "$f" ;; esac
}
elf_plugins() { # Qt opens these itself: no import list names them
    v=${qtdep##*/libQt}; v=${v%%[!0-9]*}
    cats=""
    [ ! -f "$libdir/libQt${v}Gui.so.$v" ] ||
        cats="platforms platforminputcontexts platformthemes imageformats iconengines generic styles egldeviceintegrations xcbglintegrations wayland-decoration-client wayland-graphics-integration-client wayland-shell-integration"
    [ ! -f "$libdir/libQt${v}Network.so.$v" ] || cats="$cats tls networkinformation"
    [ ! -f "$libdir/libQt${v}Sql.so.$v" ] || cats="$cats sqldrivers"
    [ ! -f "$libdir/libQt${v}Multimedia.so.$v" ] || cats="$cats multimedia"
    mkdir -p "$root/bin"
    printf '[Paths]\nPrefix = ..\nPlugins = lib/plugins\n' > "$root/bin/qt.conf"
    [ -n "$cats" ] || return 0
    pdir=${BMK_QT_PLUGINS:-}
    if [ -z "$pdir" ]; then
        q=${qtdep%/*}
        for d in "$q/qt$v/plugins" "$q/plugins" "$q/../plugins"; do
            [ -d "$d" ] && { pdir=$d; break; }
        done
    fi
    [ -n "$pdir" ] && [ -d "$pdir" ] || fail "Qt's plugins are not found beside ${qtdep%/*}: name their directory with QT_PLUGINS_DIR="
    for cat in $cats; do
        for p in "$pdir/$cat"/*.so; do
            [ -f "$p" ] || continue
            # the GTK theme would drag in the whole of GTK
            case ${p##*/} in libqgtk*) continue ;; esac
            left "${p##*/}" && continue
            if ldd "$p" 2>/dev/null | grep -q '=> not found'; then
                echo "===> bundle: Qt plugin $cat/${p##*/} left out: a library it loads is not on this machine"
                continue
            fi
            carry "$p" "$libdir/plugins/$cat/${p##*/}"
        done
    done
}

# ---------------------------------------------------------------- Windows
win_system() { # win_system <name, lower case>
    wanted "$1" && return 1
    left "$1" && return 0
    case $1 in
        api-ms-win-*|ext-ms-*) return 0 ;;
        vcruntime*|msvcp*|vcomp*|vccorlib*|concrt*|ucrtbased*|msvcr[0-9]*) return 1 ;;
    esac
    [ -f "$sys32/$1" ]
}
win_one() {
    f=$1
    "$objdump" -p "$f" > "$work/pe" 2>"$work/err" || fail "$objdump cannot read ${f##*/}: $(cat "$work/err")"
    sed -n 's/^[[:space:]]*DLL Name: //p' "$work/pe" | tr -d '\r' > "$work/deps"
    while IFS= read -r name <&3; do
        low=$(printf '%s' "$name" | tr '[:upper:]' '[:lower:]')
        [ -f "$root/bin/$name" ] && continue
        win_system "$low" && continue
        src=$(find_in_dirs "$name") || src=$(command -v "$name" 2>/dev/null) || src=""
        [ -n "$src" ] || { [ -f "$sys32/$low" ] && src=$sys32/$low; }
        [ -n "$src" ] || fail "${f##*/} loads $name, which is not found"
        carry "$src" "$root/bin/$name"
    done 3< "$work/deps"
}
deploy_win() { # windeployqt: Qt's DLLs and plugins beside the programs
    tool=""
    if [ -n "${BMK_QT_PREFIX:-}" ]; then
        p=$(cygpath -u "$BMK_QT_PREFIX")
        [ ! -x "$p/bin/windeployqt.exe" ] || tool=$p/bin/windeployqt.exe
    fi
    [ -n "$tool" ] || tool=$(command -v windeployqt6) || tool=$(command -v windeployqt) ||
        fail "the program uses Qt, and windeployqt is not found: give the Qt kit's folder as QT_PREFIX=, the one the build used"
    set --; config=--release
    while IFS= read -r f <&3; do
        [ -n "$(qt_dep "$f")" ] || continue
        set -- "$@" "$(cygpath -w "$f")"
        "$objdump" -p "$f" | grep -qiE 'DLL Name: Qt[0-9]Cored\.dll' && config=--debug
    done 3< "$work/queue"
    # Release or debug is said: windeployqt can take a release program built by
    # MSVC for a debug one. The compiler's runtime comes from the compiler used.
    PATH="${tool%/*}:$PATH" "$tool" "$config" --no-compiler-runtime --force --dir "$(cygpath -w "$root/bin")" "$@" \
        > "$work/deploy" 2>&1 || { cat "$work/deploy" >&2; fail "$tool failed"; }
    echo "===> bundle: Qt deployed by $tool"
    queue_tree "$root/bin"
}

# ---------------------------------------------------------------- the tree
case $platform in
    macos) walk=macos_one
           command -v install_name_tool >/dev/null 2>&1 || fail "install_name_tool is not installed (Xcode command line tools)" ;;
    linux|bsd) walk=elf_one
           command -v ldd >/dev/null 2>&1 || fail "ldd is not installed" ;;
    win)   walk=win_one
           objdump=${BMK_OBJDUMP:-objdump}
           command -v "$objdump" >/dev/null 2>&1 || fail "$objdump is not installed, and is needed to read what a program loads (binutils)"
           command -v cygpath >/dev/null 2>&1 || fail "a Windows bundle is made on a Windows host"
           sys32=$(cygpath -S) ;;
    *) fail "unknown platform $platform" ;;
esac

# what an earlier run carried, again from where it came: it may have changed
if [ -n "$record" ] && [ -f "$record" ]; then
    while IFS='	' read -r dest src <&3; do
        case $dest in "$root"/*) ;; *) continue ;; esac
        [ -f "$dest" ] && [ -f "$src" ] && carry "$src" "$dest"
    done 3< "$record"
fi
queue_dir "$root/bin"
queue_dir "$root/lib"
[ -s "$work/queue" ] || fail "no program or shared library under $root"

qtdep=""; qtbin=""
while IFS= read -r f <&3; do
    d=$(qt_dep "$f")
    [ -n "$d" ] || continue
    left "${d##*/}" && continue
    qtdep=$d; qtbin=$f; break
done 3< "$work/queue"
if [ -n "$qtdep" ]; then
    case $platform in
        macos) deploy_macos ;;
        win)   deploy_win ;;
    esac
fi

i=1
run_walk() {
    while f=$(sed -n "${i}p" "$work/queue"); [ -n "$f" ]; do
        $walk "$f"
        i=$((i + 1))
    done
}
run_walk
# the plugins depend on which Qt libraries were carried, and load libraries too
case $platform in
    linux|bsd) [ -z "$qtdep" ] || { elf_plugins; run_walk; } ;;
    macos) macos_sign ;;
esac
if [ -n "$record" ]; then
    mkdir -p "$(dirname "$record")"
    [ -f "$record" ] || : > "$record"
    awk -F '\t' '!seen[$1]++' "$work/carried" "$record" > "$work/record"
    cp "$work/record" "$record"
fi
n=$(awk -F '\t' '!seen[$1]++' "$work/carried" | wc -l | tr -d ' ')
if [ -n "$app" ]; then
    echo "===> bundle: $app is ready ($n files carried besides macdeployqt's)"
else
    echo "===> bundle: $n third-party files carried into $root"
fi
