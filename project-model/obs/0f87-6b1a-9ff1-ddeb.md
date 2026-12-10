---
schema_version: 2
id: 0f87-6b1a-9ff1-ddeb
alias: copy-up-overwrites-binary-in-place-obs
type: obs
status: recorded
origin: Claude, 2026-12-10: draftpad's rebuilt GUI, run from the workspace's build/<KEY>/bin, was killed at once (exit 137, no output)
created: 2026-12-10
generator: model.py/2.4.0
checksum: 45bcd89fc427
---

# copy-up wrote each file with cp -a onto the existing one, keeping its inode: on macOS a rebuilt program that had been run before is then killed at exec (the kernel keeps the old code signature for that file), and a library or program in use is rewritten under the process using it

The module's own copy ran (new file from the linker); the framework and workspace copies did not. Workaround was rm then build. Found with draftpad, 2026-12-10.
