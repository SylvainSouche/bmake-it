# Bmake It — 40: `make` CLI Reference

Status: DRAFT, synthesized from confirmed `project-model/req/` objects.

## Target selection

```
make TARGET=freebsd TARGET_ARCH=amd64 TOOLCHAIN=gcc
```

- **`TARGET=`** (OS) and **`TARGET_ARCH=`** (architecture) — reuse real
  BSD make's own cross-build variable names, matching FreeBSD's own
  cross-build convention, rather than inventing new ones
  (`REQ-target-selection-uses-bmake-native-vars-req`). Unspecified =
  current host.
- **`TOOLCHAIN=`** (`gcc`|`llvm`|`msvc`; `llvm` is the clang/lld toolchain, there is no `clang`) — new, project-specific (no BSD-make-
  native equivalent exists). Unspecified = `llvm` (the default)
  (`REQ-toolchain-cli-variable-req`). Setting it `.include`s a dedicated
  `mk.toolchain.<name>.mk`, which sets the underlying `CC`/`CXX`/`LD`/
  `AR`/`AS` as a coherent bundle — following the same role-specific-
  include pattern as `mk.workspace.mk`/`mk.framework.mk`/`mk.prog.mk`/
  `mk.lib.mk` (`REQ-toolchain-triggers-dedicated-mk-file-req`). These
  underlying variables remain individually overridable afterward via
  ordinary make variable precedence, for mixed setups (e.g. clang + GNU
  `ld`).
- **`ABI=`** — only where a target has more than one runtime: Linux
  `glibc` (default) or `musl`; Windows `msvc`, `mingw` or `cygwin`. On a
  Windows (Cygwin) host `TOOLCHAIN=llvm` or `gcc` alone gives Cygwin output,
  `ABI=mingw` mingw-w64, and `TOOLCHAIN=llvm ABI=msvc` the MSVC runtime
  with clang (`clang-cl`, `lld-link`), as `TOOLCHAIN=msvc` does with
  `cl.exe` (`REQ-clang-msvc-toolchain-req`). An ABI the target or the
  toolchain cannot produce is an error (`ABI=msvc` with gcc, `ABI=mingw`
  for Linux).

Together these variables determine the full compound target key
(`10-directory-layout.md`). Which host can build which target with which
toolchain, what a cross build needs and how it is tested:
`29-cross-platform-builds.md`.

## Sanitizers

```
make all SANITIZE=address,undefined
make test SANITIZE=address
```

**`SANITIZE=<name>[,<name>...]`** selects compiler/linker sanitizer
instrumentation (`address`, `undefined`, `thread`, `memory`, `leak`) —
a plain compile/link-flag concern via the shared `CFLAGS`/`CXXFLAGS`/
`LDFLAGS`, so it composes with both `run` and `test` without either
target needing its own sanitizer-specific logic
(`REQ-sanitizer-support-req`).

  An unknown name is an error that lists the toolchains that exist and says which
  one a common alias means (`clang` is `llvm`, `gnu` is `gcc`, `cl` is `msvc`)
  (`unknown-toolchain-names-valid-ones-req`).
- **Mutual exclusion**: `address`, `thread`, and `memory` instrument the
  runtime in incompatible ways — at most one of the three. Combining any
  two fails loudly at parse time (`SANITIZE=address,thread` → an
  explicit `.error`, not a cryptic compiler/linker failure). `undefined`
  and `leak` compose freely with any of them.
- **Toolchain limits, documented not silently degraded**: gcc/clang on
  Linux/macOS/BSD have full support. MSVC supports `address` only —
  requesting anything else under `TOOLCHAIN=msvc` fails loudly with the
  same discipline. mingw/Cygwin gcc support is real but patchy
  per-sanitizer; not blocked, not guaranteed.
- **`undefined` is fatal on first hit**: UndefinedBehaviorSanitizer's own
  default is to log a diagnostic and keep running, which would let a
  real bug sit unnoticed in stderr while `test` reports "passed" —
  found empirically. `SANITIZE=undefined` therefore also sets
  `-fno-sanitize-recover=undefined`, so a violation aborts the process
  (matching AddressSanitizer's own default behavior) rather than being
  silently survivable.
- **Workspace/framework scope**: `SANITIZE=` set at the workspace or
  framework level is forwarded through the recursive `all`/`test`
  targets to every module — not just when invoked directly inside a
  module directory. See `80-unit-testing.md` for the `test` recursion
  and dashboard specifically. Note the same rebuild caveat as any other
  flag change — see "Rebuild before testing" there.

## Debug/release and extra compile flags

No new abstraction — everything here reuses BSD make's own native
variables directly, appended via `+=` in a module's makefile:

- **Debug vs. release**: `DEBUG_FLAGS` (conventionally `-g`) and an
  optimization-level flags variable (exact name — `COPTFLAGS` vs.
  `CFLAGS`-family — pending the same empirical `bsd.*.mk` check as the
  caching mechanism). No `MODE=debug|release` wrapper
  (`REQ-debug-release-via-native-bsd-flags-req`). Consistent with
  `REQ-variant-out-of-scope-for-dirtree`: switching variant and
  rebuilding overwrites the existing target output in place, no separate
  directory.
- **Extra compile/link options**: `CFLAGS`, `CXXFLAGS`, `LDFLAGS`,
  `YFLAGS`, `LFLAGS` — BSD make's own native variables, unchanged. No
  `LOCAL_*FLAGS`-style wrapper macros the way real `mkmk` had
  (`REQ-flags-reuse-bsd-native-vars-req`).
- **`CXXSTD=<std>`** (default `c++17`): C++ language standard, a new,
  project-specific macro (there is no BSD-make-native concept of a
  language-standard selector). Translated per-toolchain — `-std=<std>`
  for gcc/clang, `/std:<std>` for msvc — but the *value* itself is
  unaffected by the optimization-flags question above, which remains
  separately unresolved (`REQ-cxxstd-macro-req`).
- **`OPENMP=yes\|no`** (default `no`): real `-fopenmp` compiler
  acceptance is probed before use, not assumed — a compiler that can't
  actually provide it fails at parse time with a clear message, not an
  opaque error deep in the build (`REQ-openmp-macro-req`).

## `make` targets

| Target | Behavior |
|---|---|
| (default) | Fused compile+link build of the current directory's scope (module/framework/workspace) for the selected target |
| `clean` | Removes the current/selected target's `build/<KEY>/` subtree only, by default. `TARGET=all` is a special value that wipes `build/` output for *every* target at once (`REQ-clean-target-scope-req`) |
| `run` | `bmake run PROGRAM=<name> [ARGS="<args>"]` runs **any** program through the build environment, from any directory of the workspace (it walks up to the root): a built program, or `sh` for an interactive subshell with that environment. Does not build. See below (`run-build-environment-req`, `run-shell-keeps-environment-req`) |
| `install` | `bmake install DESTDIR=<staging-root> PREFIX=<final-path> [INSTALL_DEV=yes]`, from a workspace, framework or module. Each module installs its own products: programs and shared libraries relinked with run paths relative to themselves (`$ORIGIN`, `@executable_path`, `@loader_path`), so the installed tree is relocatable; on Windows DLLs go into `bin/`. Runtime part by default, headers and static/import libraries with `INSTALL_DEV=yes`, build-internal files never. Requires the target to already be built — does not implicitly trigger a build (`REQ-install-requires-prebuilt-target-req`). See `95-installation-and-packaging.md` |
| `bundle` | `bmake bundle DESTDIR=<absolute staging directory> PREFIX=<prefix>`: `install`, then the third-party libraries the installed programs load are carried beside them, so the tree runs on a machine without them; Qt with its plugins (on macOS as `<name>.app`). See `95-installation-and-packaging.md` (`REQ-bundle-target-adds-third-party-runtime-req`) |
| `pkg`, `deb`, `rpm`, `msi` | Binary packaging targets. Each stages `distrib/<KEY>/` by internally invoking the equivalent of `install DESTDIR=distrib/<KEY>` (reusing the install mechanism, not a separate copy step — `REQ-packaging-invokes-install-into-distrib-req`), then builds the actual package artifact from that staged tree. One named target per format, not a single parameterized target (`REQ-packaging-per-format-targets-req`) |
| `port` | **Categorically different** from the binary-package targets above: produces a source-based BSD-ports-style recipe (port `Makefile`, `distinfo`, patches, `pkg-plist`) for the ports system to fetch and build itself — no pre-built binary is staged or embedded (`REQ-port-target-is-source-recipe-not-binary-package-req`). Exact generation mechanism is deferred to a later phase (`REQ-make-port-deferred-req`) |
| `add-prereq FW=<name>` | Convenience target: appends `<name>` to the current framework's `PREREQS=`. Pure text-editing convenience, does **not** resolve or search for anything (distinct from the rejected `mkGetPreq`/`mkCopyPreq`) (`REQ-add-prereq-add-parent-convenience-targets-req`) |
| `add-parent WS=<abs-path>` | Convenience target: appends `<abs-path>` to the workspace's `PARENT_WS=` |
| `docs` | Generates Doxygen documentation — just the enclosing framework from within a framework, or every framework plus a workspace aggregation page from the workspace root (`REQ-doc-generation-invocation-scope-req`). See `70-documentation-generation.md` |
| `test` | Builds and runs this module's (or, at framework/workspace scope, every module's) declared `TESTS_CXX=`/`TESTS_C=`/`TESTS_SH=` tests via Kyua; writes a JUnit XML report; exits non-zero on any failure (`REQ-unit-test-feature-for-built-software-req`). See `80-unit-testing.md` For a target the build host cannot run, the tests run on the runner named by `TEST_RUNNER.<os>-<arch>` (see `80-unit-testing.md`, "Cross targets"); with none named it stops before building. |


### Parallel builds: `-j N`

`bmake -j N` builds, tests and reports what `bmake` does
(`REQ-parallel-build-equals-serial-req`): frameworks and modules one at a time
and in order, the sources of one module compiled in parallel. It is bmake's own
jobs mode, so a command's standard error comes out on standard output, among
`--- target ---` lines: a script that captures only standard error misses the
messages. `run` ignores `-j` (see below). How it is kept equal:
`30-build-sequence.md`, "Parallel builds".

### `bmake run`: the build environment

`bmake run PROGRAM=lasviewer ARGS="--snapshot out.png -v"`; `bmake run PROGRAM=sh`
for a subshell in which the build outputs are on `PATH` and the program
arguments are typed at the prompt. `ARGS` goes through the shell, so an argument
with a space is quoted inside it: `ARGS="--title 'my scene' f.las"`.

`PROGRAM` is resolved through the environment's own `PATH`: the workspace's
`build/<KEY>/bin`, then each `PARENT_WS`'s, then the caller's `PATH` — so a
project binary shadows a system one of the same name. The environment is
**inherited, not replaced**; `run` only prepends:

| Variable | Value |
|---|---|
| `PATH` | workspace `bin`, each `PARENT_WS` `bin`, then the caller's `PATH` |
| `DYLD_LIBRARY_PATH` (macOS), `LD_LIBRARY_PATH` (elsewhere), `PATH` (Windows) | workspace `lib`, each `PARENT_WS` `lib`, then its previous value |
| `BMK_BINDIR`, `BMK_LIBDIR`, `BMK_SHAREDIR` | the colon-separated `bin`, `lib` and `share` chains |
| `BMK_TARGET`, `BMK_LIBVAR` | the target key, and the name of the library variable |

A program that is not found anywhere on that `PATH` is an error naming the
chain (`run` does not build). stdin and stdout pass through; a non-zero exit
status of the program fails the make and is reported as its error code. `run`
stays in bmake's serial mode under `-j`, so the program keeps the terminal.

**An interactive shell keeps the environment.** For `sh`, `dash`, `ash`, `ksh`,
`mksh`, `bash` or `zsh` started with no arguments (or only `-i`/`-l`), the shell's
own startup files — `$ENV` (usually `.shrc`) for the `sh` family, `~/.bashrc`,
`~/.zshrc` — still run, unchanged, and commonly reset `PATH`. After them the
build entries are re-asserted at the front of `PATH` and the library variable
(`scripts/run-exec.sh`; the user's files are sourced, never replaced). Limits: a
*login* shell reads `.profile` before this and is not handled; other shells get
the environment but their rc files may override it; and macOS strips
`DYLD_LIBRARY_PATH` from anything launched through a system binary such as
`/bin/sh` (a user-set value never reaches `run`, and the variable is set only in
the final `exec`), which our own programs do not need — their rpath finds the
libraries.

## Reports and CI integration

```
make all REPORT=yes                        # workspace build dashboard
make test REPORT=yes                        # workspace test dashboard
make all FAIL_FAST=yes                       # stop at the first broken module
make test TEST=hello_test FW=Hello REPORT=yes  # one test, one dashboard
make test REPORT=yes RUN_ID=ci-4821           # caller-supplied run identity
```

- **`REPORT=<yes|no>`** (default `no`): purely about the dashboard.
  `REPORT=yes` on a workspace/framework `all` builds
  `build-report/<RUN_ID>/<KEY>/index.html` (`BUILD_REPORT_DIR=`, default
  `build-report`) listing every framework/module with PASS/FAIL and a
  link to its `build.log`; on `test`, it additionally builds each
  module's HTML report and a workspace-level
  `test-report/<RUN_ID>/<KEY>/index.html` (`TEST_REPORT_DIR=`, default
  `test-report`) — see `80-unit-testing.md`. The `<KEY>` segment (the
  same compound target key as `build/<KEY>/`, `10-directory-layout.md`)
  matters: two target keys built under the *same* `RUN_ID` to correlate
  them as one CI pass (e.g. `TOOLCHAIN=llvm` then `TOOLCHAIN=gcc`, both
  `RUN_ID=ci-4821`) get their own dashboards rather than the second
  overwriting the first's. With `REPORT` unset, the run still happens
  and logs are still written (see below), just without the dashboard
  step (`REQ-build-workspace-aggregation-req-v2`,
  `REQ-test-workspace-aggregation-req`).
- **`FAIL_FAST=<yes|no>`** (default `no`): whether one module's build or
  test failure stops a workspace/framework run before every other module
  gets attempted. Default is to keep going — a build error in one module
  must not prevent the rest of the workspace from building, and a test
  failure must not prevent the rest of the suite from running, unless
  `FAIL_FAST=yes` is explicitly given. Independent of `REPORT=`: whether
  a run continues past a failure and whether a dashboard gets built from
  what happened are two separate questions. A bare single-module `bmake
  all`/`test` (not via workspace/framework recursion) is unaffected
  either way — there's nothing else to continue past
  (`fail-fast-independent-of-report`).
  A workspace/framework `all`/`test` run's own final exit code reflects
  every failure it saw, not just the last one attempted — with
  `FAIL_FAST=no`, the run still keeps going, but the overall exit is
  non-zero if *any* module/framework failed, and a summary line names
  each one (`<name> -- see <path>/build.log` or `.../test-results.xml`)
  right before the final `Stop.` With `FAIL_FAST=yes`, the run stops
  at the first failure as before, and that failure alone determines the
  exit code (`aggregation-failure-exit-code-req`).
  A framework whose `PREREQS=` names a framework that failed (or was
  itself skipped) is **skipped, not built**: it would only fail again,
  later and far noisier (a missing-header error 450 lines after the real
  `REQUIRES=` failure, in the case that prompted this). One line says
  why — `===> framework Geo skipped: prerequisite GIS failed`, plus
  `(root cause: GIS)` when the failed prerequisite was itself skipped —
  independent frameworks are still built, a skipped framework counts as
  failed for the exit status, and the final summary lists root failures
  first, skipped frameworks after (`failed-prereq-framework-skip-req`).
- **`RUN_ID=<id>`** (default: `date +%Y%m%d-%H%M%S-$$`, timestamp + PID
  — collision-safe across near-simultaneous runs without needing a
  GNU-only `date` extension like `%N`, which macOS/BSD `date` lacks):
  identifies one run's logs/reports so re-running the same arch-toolchain
  target doesn't overwrite the previous run's. Computed once and
  forwarded through the same recursive calls as `SANITIZE=`/`REPORT=`/
  `FAIL_FAST=`, so every module/framework touched by one run shares the
  same `RUN_ID`. Override it to correlate a run with an external CI's own
  build number or commit SHA — Bmake It itself stays version-control-
  blind either way (`run-history-not-overwritten-req`).
- **Where logs live**: a workspace/framework `all` always writes
  `<module>/build/<KEY>/runs/<RUN_ID>/build.log` (and a per-framework
  rollup at `<framework>/build/<KEY>/runs/<RUN_ID>/build.log`) regardless
  of `REPORT=` — console output is unchanged (`tee`'d, not replaced).
  `test` always writes `<module>/build/<KEY>/runs/<RUN_ID>/test-results.xml`
  (JUnit) regardless of `REPORT=`; Kyua's own results store
  (`~/.kyua/store/`) also has every run's raw output. `REPORT=yes` is
  what turns those into a browsable dashboard, not what creates them in
  the first place. A `runs/latest` — and, at workspace level,
  `<REPORT_DIR>/latest/<KEY>/` — is always kept as a **real copy** of
  the newest run for that key, not a symlink: Cygwin's default symlinks
  are a small text marker file, not something a native Windows web
  server or file browser resolves, so a copy is what stays servable on
  every host this project targets. Only the current key's `latest/<KEY>/`
  is replaced each run -- other keys' `latest/` entries are untouched.
- **`TEST=<name>`**, **`FW=<name>`**: narrow a `test` run to one test
  (and, at workspace level, one framework) — see `80-unit-testing.md`.
- **`clean` removes reports too**: a plain `clean` removes the current
  target key's dashboard data (`<REPORT_DIR>/*/<KEY>/`, across every
  `RUN_ID` and `latest/`) alongside `build/<KEY>/`, leaving other target
  keys' report history alone; `clean TARGET=all` removes
  `build-report/`/`test-report/` entirely, alongside `build/`/`distrib/`.
  Neither prunes by *age* — there is no retention/expiry mechanism yet
  for `runs/` history, so a long-running CI setup accumulates every run
  until something explicitly cleans it (`clean`, or by hand); a
  time-based or "keep last N" pruning target is deferred, not yet
  designed (`REQ-run-history-pruning-deferred-req`).
- **What Bmake It does not do**: fetch/pull changes from version control,
  or publish/serve the generated reports anywhere. It produces
  `build-report/`, `test-report/`, and the underlying logs as plain
  files on local disk; an external integration-manager/CI process is
  expected to own retrieving code and making those files reachable (a
  LAN site, an artifact store, whatever fits) (`CON-ci-integration-scope-boundary`).

## Discovery (no explicit listing required)

- **Workspace → frameworks**: any immediate subdirectory containing a
  `makefile` that declares `PREREQS=` is auto-discovered as a framework.
- **Framework → modules**: any immediate `*.m`-suffixed subdirectory is
  auto-discovered as a module.

Neither requires an explicit `SUBDIR=`-style list — same philosophy as
`src/` source auto-discovery (`REQ-modules-and-frameworks-auto-discovered-req`).
