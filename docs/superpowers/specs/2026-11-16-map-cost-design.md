# Map download cost estimator — design

Date: 2026-11-16
Status: approved in conversation

## Intent

An internal CLI that answers one question before we invest in converting a
downloaded map mod into an MTA resource: **how many bytes would a client have
to download for this pack, raw and gzip-compressed, given this server's nginx
configuration?**

Speedrun LATAM serves resource downloads from nginx on `22005`
(`server/logs/nginx.conf`, generated from `docker/nginx/nginx.conf.template`),
with `gzip on`, `gzip_comp_level 5`, `gzip_min_length 1024` and
`application/octet-stream` listed in `gzip_types`.

The input is a raw asset pack as downloaded from a mod site (a folder of
`.dff`, `.txd`, `.col`, audio, docs), **not** a map that already went through
the MTA map editor. The tool does not read `meta.xml` and does not assume a
resource layout.

## Goals

- Report raw bytes, gzip level-5 bytes, per-group and per-file breakdown, and
  HTTP request overhead for a directory of map assets.
- Derive compression parameters from the repo's nginx template, so the estimate
  follows the server instead of a hardcoded assumption.
- Be fast enough to run casually on a ~100 MB pack (target: a few seconds).
- Print a human table by default; `--json` for scripting.
- Keep it stdlib-only, single file, no network, no Docker.

## Non-goals

- Converting the pack into a resource, generating `meta.xml`, or placing
  objects.
- Validating that the map works in MTA (model/col limits, IDs, IDE/IPL
  correctness).
- Verdicts, thresholds, budgets, colors, or size-based exit codes. The tool
  prints numbers; the operator decides.
- Modeling playit/CDN, TLS, MTA's client cache, or incremental re-downloads.
- Including the fixed gamemode payload (`race` is ~0.62 MiB gzip per join); the
  operator can point the same tool at that directory separately.

## Anti-goals

- A tool that silently excludes files and reports an optimistic number.
- A tool that requires the map to be packaged or edited first.
- A tool whose number is a guess about nginx behavior rather than the same
  computation nginx performs.

## Constraints

- Python 3, standard library only. Same family as `scripts/build-release.py`
  and `scripts/deploy.py`.
- Read-only over the given path.
- All tool-facing strings (help, output, errors, docstring, JSON keys) in
  English.
- No credentials, no production access, no changes outside `scripts/`, `docs/`.
- The tool must not be added to `server/` (that tree ships in the release
  tarballs).

## Measured context

| Path | Files | Raw | gzip 5 |
| --- | --- | --- | --- |
| `[gamemodes]/[race]` (fixed, per join) | 204 | 1.43 MiB | 0.62 MiB |
| Heaviest existing race map (`EnCaravana`) | 8 | 12.59 MiB | 6.96 MiB |
| `[maps]/[SR]` (all SR maps) | 295 | 4.90 MiB | 2.12 MiB |
| `CadenceIsland` (reference pack) | 258 | 83.00 MiB | 43.20 MiB |

gzip level 5 over the reference pack takes ~1.1 s with streaming compression.
Savings are real: `.dff` → 38%, `.col` → 74%, `.txd` → 67% of raw.

nginx only compresses MIME types listed in `gzip_types` and only above
`gzip_min_length`, so `.dff/.txd/.col` (unknown extension → `default_type
application/octet-stream`, which is listed) compress, while `.mp3`
(`audio/mpeg`) and `.png` (`image/png`) do not. Modeling this matters: existing
race maps carry mp3 files and unmodeled compression would overstate savings.

## Approaches considered

**A. Static estimator (chosen).** Walk the directory, classify by extension,
compress each file in streaming mode with zlib level 5 (`wbits=31`, same gzip
framing nginx produces), honor `gzip_min_length` and `gzip_types` parsed from
the nginx template, add per-request overhead. ~1.1 s for 84 MB, ±1% of nginx,
no dependencies, deterministic.

**B. Real nginx harness.** Start a temporary nginx with the production config,
`curl` every file with `Accept-Encoding: gzip`, sum `Content-Length`. Exact and
drift-proof, but needs Docker/nginx, is far slower, and answers the same
question.

**C. Raw inventory only.** Sizes and counts without a compression model.
Simplest, but ignores the nginx/gzip context that motivated the tool.

Chosen: A. B remains a possible `--verify` mode later if the config is ever in
doubt.

## Design decisions

**One input mode.** A positional directory path. Everything on disk is counted.
There is no `meta.xml` mode, no resource detection, no editor assumption.

**No silent exclusions.** The default report includes every file. Files are
grouped by extension (models, textures, collision, audio, scripts, other) so
documentation or IDE/IPL noise is visible in `other` instead of vanishing.
`--exclude GLOB` (repeatable, matched against both the relative path and the
basename) is the only way to drop files, and the report prints how many files
and bytes it dropped.

**nginx as the source of truth.** `gzip`, `gzip_comp_level`, `gzip_min_length`
and `gzip_types` are parsed from `docker/nginx/nginx.conf.template` (overridable
with `--nginx-conf`). If the file is missing or unparsable, the tool warns on
stderr and falls back to the repo's current values — it never silently assumes
"no gzip" or "gzip everything". `text/html` is always added, matching nginx.

**MIME by extension.** An embedded subset of nginx's `mime.types` covers the
extensions that matter (text, image, audio, video, archives); unknown
extensions resolve to `application/octet-stream`, which is what nginx does via
`default_type`. Extension matching is case-insensitive.

**Per-request overhead.** Each served file is one HTTP request. Default 300
bytes per file, `--overhead` to change. It is reported separately and included
in the `wire` total.

**Units and speeds.** Raw/gzip totals in bytes internally, auto-formatted
(B/KiB/MiB/GiB) in text. Download time at 10, 25 and 50 Mbps by default
(`--speed` repeatable). `wire = gzip_total + overhead`.

**Output shape (text):**

```
Path: CadenceIsland · 258 files

group      ext             files       raw      gzip5    ratio
models     dff               247   44.2 MiB   16.9 MiB     38%
textures   txd                 1   33.0 MiB   22.1 MiB     67%
collision  col                 5    5.8 MiB    4.3 MiB     74%
other      txt ide ipl         5    0.1 MiB    0.03 MiB    46%
--------------------------------------------------------------
total                        258   83.0 MiB   43.2 MiB     52%

requests: 258 × 300 B = 0.07 MiB
wire: 43.3 MiB   raw: 83.0 MiB
10 Mbps ≈ 35 s · 25 Mbps ≈ 14 s · 50 Mbps ≈ 7 s

largest files
  34.6 MiB → 22.1 MiB   gta3.img/zzpcad.txd
```

**JSON keys** (bytes as integers): `path`, `nginx` (`config`, `gzip`, `level`,
`min_length`, `types`), `files` (`count`, `excluded`, `skipped`), `groups`
(`group`, `extensions`, `files`, `raw`, `gzip`, `ratio`), `totals` (`raw`,
`gzip`, `overhead`, `wire`), `download_seconds` (keyed by speed string),
`largest` (`path`, `raw`, `gzip`, `mime`), `excluded` (`path`, `bytes`),
`skipped` (`path`, `reason`).

**Exit codes.** 0 success, 1 runtime error (path missing, not a directory),
2 argparse usage error. Never a size-based code.

**CLI.**

```
scripts/map-cost.py PATH [--json] [--nginx-conf PATH] [--exclude GLOB]...
                    [--overhead BYTES] [--speed MBPS]... [--top N]
```

Defaults: nginx conf `docker/nginx/nginx.conf.template` resolved from the repo
root, `--overhead 300`, `--speed 10 --speed 25 --speed 50`, `--top 10`.

**Robustness.** Symlinks are not followed for directories; broken symlinks are
skipped and counted in `skipped` with a reason. Empty directories render zeros.
Non-ASCII and bracketed names (the repo has `[maps]`) are rendered as-is.

## Documentation

`docs/map-cost.md` in English: usage, what is measured, assumptions (nginx
gzip, MTA client caching, resource rename forcing a full re-download), one
example run. A short Spanish pointer in `docs/development.md` matching that
file's language.

## Left to the builder

Column widths and exact padding; internal helper names beyond the ones the
plan pins; the embedded MIME table's breadth (must cover the extensions listed
in the plan); whether to sort groups by raw bytes descending (yes) and how to
display zero-byte files.