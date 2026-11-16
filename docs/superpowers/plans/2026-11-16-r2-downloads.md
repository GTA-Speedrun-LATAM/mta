# R2 downloads — Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Servir `http-client-files` desde Cloudflare R2 con edge cache y retirar nginx/playit del camino de descargas en producción.

**Architecture:** URL estable `https://files.<dominio>`. El deploy agent, tras verify, sincroniza el árbol de `http-client-files/` a R2 (manifest sha256, pre-gzip, `Cache-Control` por extensión, purge por prefijo). Cache Rule del hostname cachea todo en edge. `DOWNLOAD_BACKEND` gatea nginx.

**Tech Stack:** Python 3 (deploy agent), boto3 (S3/R2), Cloudflare API (custom domain, cache rules, purge), bash (entrypoint), Docker.

**Spec:** `docs/superpowers/specs/2026-11-16-r2-downloads-design.md`

## Global Constraints

- Sin secretos, tokens, IDs ni dominio real en el repo. Usar `<dominio>` y variables de entorno.
- Bytes en R2 idénticos a `http-client-files` (validación CRC del cliente).
- `.lua` = `application/octet-stream`. Pre-gzip solo tipos comprimibles, `Content-Encoding: gzip`.
- `HTTP_DOWNLOAD_URL` sin trailing slash.
- Cambios de infra con backup, rollback y verificación.
- Tests del gamemode (Node) no se tocan.

## Review Focus

- Un file borrado del resource debe desaparecer de R2 (si no, 404 en cliente no ocurre, pero stale key queda).
- Manifest desactualizado no debe re-subir todo el bucket (comparación por sha256).
- Purge no debe pasar de 30 prefijos por request (batch).
- Sin credenciales R2 el agente no debe romper el deploy (backend nginx).
- Un fallo de sync no debe dejar el deploy reportado como `done`.

---

### Task 1: Provisionar infra Cloudflare

**Files:**
- Create: `scripts/provision-r2.py`
- Create: `docs/r2.md`

**Interfaces:**
- Consumes: env `CF_API_TOKEN`, `CF_ACCOUNT_ID`, `CF_ZONE_ID`, `R2_BUCKET`, `R2_HOSTNAME`, `R2_PUBLIC_URL`.
- Produces: script idempotente; imprime rollback.

- [ ] **Step 1: Implementar `provision-r2.py`** con submódulos `bucket_ensure()`, `custom_domain_ensure()`, `managed_domain_disable()`, `cache_rule_ensure()`. Sin dependencias externas (urllib).
- [ ] **Step 2: Dry-run** con `--dry-run`: imprimir acciones sin ejecutar.
- [ ] **Step 3: Ejecutar** contra la cuenta; verificar `GET /r2/buckets` lista el bucket y el dominio resuelve.
- [ ] **Step 4: Commit** `feat(scripts): provision r2 bucket and edge cache`.
- [ ] **Step 5: Documentar** en `docs/r2.md` (placeholders) el setup y rollback.

### Task 2: Config del agente

**Files:**
- Modify: `docker/deploy_agent/config.py`

**Interfaces:**
- Produces fields: `download_backend: str`, `r2_account_id`, `r2_bucket`, `r2_access_key_id`, `r2_secret_access_key`, `r2_endpoint`, `cf_zone_id`, `cf_api_token`, `download_url: str`, `r2_manifest_path: Path`, `http_client_files: Path`.
- `r2_enabled` property: `download_backend == "r2"` and creds present.

- [ ] **Step 1: Test** `tests/test_config_r2.py`: defaults y derivación de endpoint/URL.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implementar** campos y propiedad.
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit.**

### Task 3: Módulo de sync R2

**Files:**
- Create: `docker/deploy_agent/r2.py`
- Create: `docker/deploy_agent/tests/test_r2.py`

**Interfaces:**
- Consumes: `Config`.
- Produces:
  - `ttl_for(path: str) -> int`
  - `should_gzip(path: str) -> bool`
  - `content_type(path: str) -> str`
  - `cache_control(path: str) -> str`
  - `key_for(rel: str) -> str`
  - `plan_sync(root: Path, manifest: dict) -> dict` con `added/modified/deleted/changed_prefixes`
  - `sync(cfg: Config) -> SyncResult` (`ok`, `uploaded`, `deleted`, `purged`, `error`)

- [ ] **Step 1: Tests** de `ttl_for` (dff=1 año, png=30 días, lua=1 h, desconocido=1 día), `should_gzip` (lua sí, dff no), `content_type` (.lua octet-stream), `key_for` (posix), `plan_sync` (added/modified/deleted/prefixes).
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implementar** funciones puras + `sync` (boto3 lazy import, ThreadPool, delete batch 1000, purge batch 30, manifest atómico).
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit.**

### Task 4: Hook en el agente

**Files:**
- Modify: `docker/deploy_agent/agent.py:642-679` (`_finish_verify`), `:681-713` (`maybe_boot_verify`)

**Interfaces:**
- Consumes: `r2.sync(cfg)`.
- Produces: status `done` incluye `result.sync`; fallo → `failed` con `E_SYNC`.

- [ ] **Step 1: Test** `tests/test_agent_sync_hook.py` con `r2.sync` mockeado: ok → `done`, error → `failed`.
- [ ] **Step 2: Run** → FAIL.
- [ ] **Step 3: Implementar** hook en `_finish_verify` (solo si `r2_enabled`) y best-effort en `maybe_boot_verify`.
- [ ] **Step 4: Run** → PASS.
- [ ] **Step 5: Commit.**

### Task 5: Entrypoint + Dockerfile

**Files:**
- Modify: `docker/entrypoint.sh:102-119`
- Modify: `docker/Dockerfile:8-28`
- Modify: `compose.yaml` (default `DOWNLOAD_BACKEND=nginx`)

- [ ] **Step 1: Gate** nginx por `DOWNLOAD_BACKEND != r2`.
- [ ] **Step 2: Dockerfile** instala `boto3`.
- [ ] **Step 3: Build local** `docker compose build` → OK.
- [ ] **Step 4: Commit.**

### Task 6: Egg

**Files:**
- Modify: `pterodactyl/egg-speedrun-latam.json`

- [ ] **Step 1: Agregar** variables `DOWNLOAD_BACKEND`, `R2_ACCOUNT_ID`, `R2_BUCKET`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY` (oculta), `CF_ZONE_ID`, `CF_API_TOKEN` (oculta).
- [ ] **Step 2: Validar JSON** `python3 -m json.tool`.
- [ ] **Step 3: Commit.**

### Task 7: Docs

**Files:**
- Modify: `AGENTS.md`, `docs/deployment.md`, `docs/development.md`, `pterodactyl/README.md`

- [ ] **Step 1: Actualizar** topología (R2 dentro, playit fuera), variables, cutover, rollback.
- [ ] **Step 2: Commit.**

### Task 8: Verificación local

- [ ] **Step 1: Tests** `cd docker/deploy_agent && python3 -m unittest discover -s tests -v` → PASS.
- [ ] **Step 2: compose** `DOWNLOAD_BACKEND=nginx` sigue sirviendo `curl -I http://127.0.0.1:22005/...` → 200.
- [ ] **Step 3: Sync de prueba** con bucket de prueba y `DEPLOY_AGENT=1` en copia del volumen → manifest correcto, purge batch.

### Task 9: Prod (egg + instancia + cutover)

- [ ] **Step 1: Backup** egg, config server, `ip rule`, config playit/túnel.
- [ ] **Step 2: Egg en panel** + valores de instancia (secrets) vía panel/Application API.
- [ ] **Step 3: Reinstall** (cambia `docker/**`) + `power restart`.
- [ ] **Step 4: Deploy tag** → sync R2; verificar CRC, `CF-Cache-Status: HIT`, baseline.
- [ ] **Step 5: Retirar descargas viejas** (playit/túnel `cdn`), ip rule 51, allocation 22005.
- [ ] **Step 6: Verificar** jugadores, masterlist, `wg show`.