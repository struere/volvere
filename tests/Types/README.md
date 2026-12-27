# Type checks

`valid.luau` must type-check cleanly, and `invalid.luau` must report errors on
exactly the lines marked `-- error:`, no more and no fewer. A type error in
`src/` fails both.

Run from the repository root:

```sh
rokit install
lune run tools/typecheck.luau
```

The script needs [luau-lsp](https://github.com/JohnnyMorganz/luau-lsp) and Argon
at the versions pinned in `rokit.toml` (set `LUAU_LSP` to use a luau-lsp outside
the PATH). Rojo is not needed. On the first run it downloads Roblox's
`globalTypes.d.luau` from the same luau-lsp release into `build/typecheck/` and
checks its SHA-256.

It exits 0 on success, 1 when a fixture does not match, and 2 when it could not
run. `lune run tools/verify.luau`, the release check CI runs, includes it.

When updating luau-lsp, change the version in `rokit.toml` and
`.github/workflows/ci.yml`, the definitions hash in `tools/typecheck.luau` and the archive
hash in `.github/workflows/ci.yml`.
