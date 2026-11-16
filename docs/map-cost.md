# Map download cost estimator

`scripts/map-cost.py` answers one question before we convert a downloaded map
mod into an MTA resource: **how many bytes would a client download for this
pack, raw and gzip-compressed, with this server's nginx settings?**

The input is a raw asset pack as it comes from a mod site — a folder of `.dff`,
`.txd`, `.col`, audio and docs. The tool does not read `meta.xml`, does not
require a resource layout, and does not assume the map went through the MTA map
editor.

It prints numbers and nothing else: no verdict, no budget, no color. Whether a
pack is too heavy is the operator's call.

## Usage

```bash
./scripts/map-cost.py CadenceIsland
./scripts/map-cost.py CadenceIsland --json
./scripts/map-cost.py CadenceIsland --exclude "*.mp3" --exclude "*.txt"
./scripts/map-cost.py CadenceIsland --overhead 400 --speed 5 --speed 20 --top 20
```

| Flag | Default | Meaning |
| --- | --- | --- |
| `PATH` | — | directory with the map assets |
| `--json` | off | print JSON instead of the table |
| `--nginx-conf` | `docker/nginx/nginx.conf.template` | where the gzip settings come from |
| `--exclude GLOB` | none | skip files matching the glob (repeatable, matches path and name) |
| `--overhead BYTES` | `300` | HTTP overhead added per served file |
| `--speed MBPS` | `10 25 50` | link speeds for the estimate (repeatable) |
| `--top N` | `10` | how many of the largest files to list |

Exit codes: `0` success, `1` runtime error (path missing or not a directory),
`2` usage error. Never a size-based code.

## How the number is computed

Every file under the path is counted. Nothing is excluded silently: files are
grouped by extension (`models`, `textures`, `collision`, `audio`, `scripts`,
`other`) so documentation or `.ide`/`.ipl` noise shows up in `other` instead of
disappearing.

Compression mirrors what nginx does with this server's config:

- `gzip`, `gzip_comp_level`, `gzip_min_length` and `gzip_types` are read from
  `docker/nginx/nginx.conf.template`, so the estimate follows the server. If the
  config is missing or unreadable the tool warns and falls back to the values
  the repo ships today (on, level 5, 1024 bytes).
- The MIME type comes from the extension, with a fallback of
  `application/octet-stream` (what nginx's `default_type` gives unknown
  extensions). That is why `.dff`, `.txd` and `.col` compress — unknown
  extension, octet-stream, and octet-stream is listed in `gzip_types` — while
  `.mp3` (`audio/mpeg`) and `.png` (`image/png`) do not.
- The extension table mirrors `/etc/nginx/mime.types` from the runtime image
  (nginx 1.26.3 on Debian trixie), not a desktop nginx. Extensions that image
  does not know — `.dff`, `.txd`, `.col`, `.lua`, and also `.wav`, `.flac`,
  `.wma`, `.ttf` — fall back to octet-stream and therefore compress. `.m4a` is
  `audio/x-m4a` there, so it does not. Keep the table in sync with the image.
- `include` directives are not followed. A config with no `gzip on|off;`
  directive at all produces a stderr warning and gzip is assumed off (nginx's
  default), never silently treated as enabled.
- Unreadable files and directories are listed as `skipped` instead of aborting
  the run or disappearing from the totals.
- Files below `gzip_min_length` are never compressed; they are sent as-is.
- Compression is `zlib` level 5 with gzip framing, streamed in 256 KiB chunks,
  which is what nginx produces for a static file.

`wire = gzip + overhead`, where `overhead = 300 bytes × number of files`: MTA
fetches each client file as its own HTTP request, so a pack of 247 `.dff` files
is 247 requests.

## What it does not model

- **playit/CDN behavior.** Bytes are counted as leaving nginx; a cache hit or an
  extra layer of compression in front is not part of the number.
- **MTA client cache.** This is the first download per client. MTA caches
  resource files, so a returning player pays nothing, and a map update only
  re-downloads the files that changed.
- **Resource renames.** Renaming a resource changes its cache identity, so every
  client downloads it again in full. Do not rename maps casually.
- **Incremental updates.** The tool measures the pack as it is, not the delta
  against a previous version.
- **The gamemode payload.** `[gamemodes]/[race]` downloads on every join
  regardless of the map. Measure it separately with the same command if you want
  the full per-join cost.
- **Gameplay viability.** Model IDs, collision limits, `fastman92` settings from
  the mod's readme and IDE/IPL correctness are all out of scope.

## Example

```text
$ ./scripts/map-cost.py CadenceIsland
Path: CadenceIsland · 258 files

group        ext                      files        raw      gzip5   ratio
models       dff                        247   44.2 MiB   16.8 MiB     38%
textures     txd                          1   33.0 MiB   22.1 MiB     67%
collision    col                          5    5.8 MiB    4.2 MiB     74%
other        cs ide ipl txt               5   57.1 KiB   14.5 KiB     25%
------------------------------------------------------------------------
total                                   258   83.0 MiB   43.2 MiB     52%

requests: 258 × 300 B = 75.6 KiB
wire: 43.3 MiB   raw: 83.0 MiB
10 Mbps ≈ 36 s · 25 Mbps ≈ 15 s · 50 Mbps ≈ 7 s

largest files
  33.0 MiB → 22.1 MiB   gta3.img/zzpcad.txd
  5.1 MiB → 3.8 MiB   gta3.img/zzpcad1.col
  1.2 MiB → 507.4 KiB   gta3.img/zzpcad93.dff
  ...
```

`--json` returns the same figures with stable keys, byte integers as values,
`ratio` as a fraction (`gzip / raw`) and `download_seconds` keyed by speed
(`{"10": ..., "25": ..., "50": ...}`).

## Tests

```bash
python3 -m unittest discover -s scripts/tests -v
```