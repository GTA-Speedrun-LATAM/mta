#!/usr/bin/env python3
"""Empaqueta los scripts de cliente de cada resource en un solo archivo.

El join de MTA cuesta por archivo, no por peso: 152 archivos son ~2,5 s. Un
resource con N scripts de cliente paga N descargas; con el bundle paga una.

El bundle se genera sólo en el release (o en un `--out` para probar en local)
y se compila con el compilador oficial de MTA (`luac_mta`), así el cliente
recibe bytecode ofuscado en vez del fuente.

Uso:

    python3 scripts/bundle_scripts.py --out build/bundled
    python3 scripts/bundle_scripts.py --out build/bundled --no-compile
    python3 scripts/bundle_scripts.py --check
    python3 scripts/bundle_scripts.py --out build/bundled --only parachute

Los fuentes no se borran: el meta deja de declararlos, así que el cliente no
los descarga, pero siguen en el árbol para poder depurar.
"""

from __future__ import annotations

import argparse
import hashlib
import logging
import re
import shutil
import subprocess
import sys
import tempfile
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Callable

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT / "docker"))

from deploy_agent.paths import is_runtime  # noqa: E402  (misma fuente de verdad que el deploy)
DEFAULT_SOURCE = REPO_ROOT / "server"
DEFAULT_COMPILER = REPO_ROOT / "scripts/bin/luac_mta"
RESOURCE_ROOT = "mods/deathmatch/resources"

# Subir esto fuerza a republicar todos los bundles en el próximo release
# (el release lo compara con el del tag anterior via bundles.json).
BUNDLER_VERSION = 3

SKIP_RESOURCES = {"resourcemanager", "resourcebrowser", "webadmin", "deploy_api"}
MIN_CLIENT_SCRIPTS = 2
# Arriba de este tamaño el compilador oficial deja de funcionar offline (consulta
# a su servidor de verificación y devuelve 413). Los bundles reales rondan los
# 400 KB; el único que se pasa es [gameplay]/traffic (17 MB de datos), que se
# saltea y conserva sus scripts originales.
MAX_BUNDLE_BYTES = 1024 * 1024
BUNDLE_REL = "compiled/client_bundle.lua"

# Binario oficial de MTA (https://luac.mtasa.com/files/linux/x64/luac_mta).
# Se fija el hash para que un cambio silencioso del binario no pase inadvertido.
LUAC_SHA256 = "52d347dd54800f23c7b5db3e56ccfed5e7a9bc62e91aa49049c07c1ac77804ba"
# "s" = -s (bytecode plano, sin nombres de locales ni lineas); 1/2/3 = -e/-e2/-e3.
# MTA oficial ejecuta el formato ofuscado, asi que se usa el nivel maximo.
OBFUSCATION_LEVEL: str | int = 3

# Versiones minimas que MTA exige declarar a un resource con scripts compilados.
MIN_COMPILED_VERSIONS = {"client": "1.5.6-9.18728", "server": "1.3.4-0.00000"}

log = logging.getLogger("bundle_scripts")


_SCRIPT_TAG = re.compile(
    r"<script\b(?P<attrs>[^>]*?)(?:/>|>(?P<body>.*?)</script>)", re.S
)
_ATTR = re.compile(r"""(?P<name>[a-zA-Z_][\w:-]*)\s*=\s*(?P<quote>["'])(?P<value>.*?)(?P=quote)""")
_FILE_TAG = re.compile(r"<file\b[^>]*?/?>", re.S)


class BundleError(RuntimeError):
    """Un resource no se pudo transformar de forma segura."""


class CompileError(BundleError):
    """luac_mta fallo para un bundle puntual: el resource se deja sin bundle."""


@dataclass(frozen=True)
class BundlePlan:
    resource: str            # nombre del directorio del resource
    path: str                # ruta relativa al server root
    dir: Path                # ruta absoluta del resource
    sources: list[str]       # scripts de cliente/shared, en orden de meta
    shared: list[str]        # subconjunto con type="shared"
    cache_false: bool        # algún fuente tenía cache="false"


def count_client_files(meta_text: str) -> int:
    """Archivos que el cliente descarga: scripts client/shared + <file>."""
    clean = strip_comments(meta_text)
    scripts = [
        attrs for attrs in scan_scripts(clean) if _script_type(attrs) in ("client", "shared")
    ]
    return len(scripts) + len(_FILE_TAG.findall(clean))


def strip_comments(meta_text: str) -> str:
    """Saca bloques <!-- ... --> para no confundir scripts comentados."""
    return re.sub(r"<!--.*?-->", "", meta_text, flags=re.S)


def scan_scripts(meta_text: str) -> list[dict[str, str]]:
    """Scripts declarados, en orden. Tolerante a metas con prefijos (edf:)."""
    found: list[dict[str, str]] = []
    for match in _SCRIPT_TAG.finditer(strip_comments(meta_text)):
        attrs = {
            item.group("name").lower(): item.group("value")
            for item in _ATTR.finditer(match.group("attrs"))
        }
        if attrs.get("src", "").strip():
            found.append(attrs)
    return found


def _script_type(attrs: dict[str, str]) -> str:
    return (attrs.get("type") or "server").strip().lower()


def plan_resource(resource_dir: Path, *, server_root: Path | None = None) -> BundlePlan | None:
    """Devuelve el plan de bundle, o None si el resource no se toca."""
    if resource_dir.name in SKIP_RESOURCES:
        return None
    meta_path = resource_dir / "meta.xml"
    if not meta_path.is_file():
        return None
    meta_text = meta_path.read_text(encoding="utf-8-sig", errors="replace")

    selected = [
        attrs for attrs in scan_scripts(meta_text) if _script_type(attrs) in ("client", "shared")
    ]
    if len(selected) < MIN_CLIENT_SCRIPTS:
        return None

    sources: list[str] = []
    shared: list[str] = []
    cache_false = False
    for attrs in selected:
        src = (attrs.get("src") or "").strip().replace("\\", "/")
        if "*" in src or "?" in src:
            log.warning("%s: script con comodin %r, se saltea el resource", resource_dir.name, src)
            return None
        if not (resource_dir / src).is_file():
            raise BundleError(f"{resource_dir.name}: no existe el script declarado {src!r}")
        sources.append(src)
        if _script_type(attrs) == "shared":
            shared.append(src)
        if (attrs.get("cache") or "").strip().lower() in {"false", "0", "no"}:
            cache_false = True

    base = server_root or resource_dir.parent
    try:
        rel = resource_dir.relative_to(base).as_posix()
    except ValueError:
        rel = resource_dir.name
    return BundlePlan(
        resource=resource_dir.name,
        path=rel,
        dir=resource_dir,
        sources=sources,
        shared=shared,
        cache_false=cache_false,
    )


def render_bundle(
    plan: BundlePlan, read: Callable[[str], str] | None = None
) -> str:
    """Texto del bundle. Determinístico: mismo source, mismos bytes."""
    if read is None:
        def read(rel: str) -> str:  # noqa: F811 - lector por defecto
            return (plan.dir / rel).read_text(encoding="utf-8-sig")

    parts = [
        "-- Generado por scripts/bundle_scripts.py. No editar a mano.",
        f"-- Bundle de cliente del resource '{plan.resource}' ({len(plan.sources)} scripts).",
        "-- Cada fuente va en su propia funcion: un `return` de tope de archivo",
        "-- (los modulos que devuelven una tabla) corta solo ese archivo y no el",
        "-- resto del bundle, como pasaba con un bloque `do ... end`.",
        "",
    ]
    for index, rel in enumerate(plan.sources, start=1):
        body = read(rel).replace("\r\n", "\n").rstrip("\n")
        parts.append(f"-- #src: {rel}")
        parts.append(f"local function __srcload_{index}(...)")
        parts.append(body)
        parts.append("end")
        parts.append(f"__srcload_{index}(...)")
        parts.append("")
    return "\n".join(parts).rstrip("\n") + "\n"


_SCRIPT_RE = r'<script\b[^>]*\bsrc="(?P<src>[^"]+)"[^>]*>.*?</script>'


def rewrite_meta(meta_text: str, plan: BundlePlan) -> str:
    """Quita los scripts elegidos y agrega un solo <script> del bundle.

    Trabaja línea por línea para no reformatear el meta. Si el `<script>` de un
    fuente no está entero en una línea (o no se pudo identificar), falla: es
    preferible abortar el release antes que publicar un meta corrupto.
    """
    wanted = set(plan.sources)
    # Un mismo archivo puede estar declarado como server Y como client (race lo
    # hace con _common.lua): el <script> de server no se toca nunca.
    server_srcs = {
        attrs["src"].strip()
        for attrs in scan_scripts(meta_text)
        if _script_type(attrs) == "server"
    }
    lines = meta_text.splitlines(keepends=True)
    out: list[str] = []
    insert_at: int | None = None
    handled: set[str] = set()

    in_comment = False
    for line in lines:
        # Se busca el <script> en el texto sin comentarios de esa línea; un
        # comentario en línea (<!-- ... -->) no debe ocultar un tag real.
        if in_comment:
            end = line.find("-->")
            if end == -1:
                out.append(line)
                continue
            visible = line[end + 3 :]
            in_comment = False
        else:
            visible = line
            start = line.find("<!--")
            if start != -1:
                end = line.find("-->", start)
                if end == -1:
                    in_comment = True
                    visible = line[:start]
                else:
                    visible = line[:start] + line[end + 3 :]
        match = _SCRIPT_TAG.search(visible)
        if not match:
            out.append(line)
            continue
        attrs = {
            item.group("name").lower(): item.group("value")
            for item in _ATTR.finditer(match.group("attrs"))
        }
        src = (attrs.get("src") or "").strip()
        kind = (attrs.get("type") or "server").strip().lower()
        if src not in wanted or kind not in ("client", "shared"):
            out.append(line)
            continue
        if insert_at is None:
            insert_at = len(out)
        handled.add(src)
        if src in plan.shared and src not in server_srcs:
            # El server lo sigue necesitando; el cliente lo recibe por el bundle.
            out.append(
                re.sub(r"type\s*=\s*([\"'])shared\1", 'type="server"', line, count=1)
            )
        # client puro, o shared que ya estaba como server: se descarta

    final_servers = {
        attrs["src"].strip()
        for attrs in scan_scripts("".join(out))
        if _script_type(attrs) == "server"
    }
    lost_servers = sorted(server_srcs - final_servers)
    if lost_servers:
        raise BundleError(
            f"{plan.resource}: se perderían scripts de servidor {lost_servers}"
        )

    missing = sorted(wanted - handled)
    if missing:
        raise BundleError(
            f"{plan.resource}: no se pudieron reescribir los <script> de {missing} "
            "(¿están en varias líneas?)"
        )
    if insert_at is None:
        raise BundleError(f"{plan.resource}: sin posición para insertar el bundle")

    attribute = ' cache="false"' if plan.cache_false else ""
    bundle_line = f'    <script src="{BUNDLE_REL}" type="client"{attribute}></script>\n'
    out.insert(insert_at, bundle_line)
    return "".join(out)


def _version_key(version: str) -> tuple[int, ...]:
    return tuple(int(part) for part in re.findall(r"\d+", version))


def require_min_client(meta_text: str) -> str:
    """Declara en el meta las versiones minimas para bytecode, sin bajar mayores."""
    for match in re.finditer(r"<!--.*?-->|<min_mta_version\b[^>]*>", meta_text, re.S):
        if match.group(0).startswith("<!--"):
            continue
        tag = match.group(0)
        for side, minimum in MIN_COMPILED_VERSIONS.items():
            found = re.search(rf"""\b{side}\s*=\s*(["'])(.*?)\1""", tag)
            if found is None:
                tag = tag.replace(
                    "<min_mta_version", f'<min_mta_version {side}="{minimum}"', 1
                )
            elif _version_key(found.group(2)) < _version_key(minimum):
                tag = tag[: found.start(2)] + minimum + tag[found.end(2) :]
        return meta_text[: match.start()] + tag + meta_text[match.end() :]

    newline = "\r\n" if "\r\n" in meta_text else "\n"
    end = meta_text.rindex("</meta>")
    attributes = " ".join(f'{side}="{v}"' for side, v in MIN_COMPILED_VERSIONS.items())
    line = f"    <min_mta_version {attributes} />{newline}"
    return meta_text[:end] + line + meta_text[end:]


def _compiler_hash(compiler: Path) -> str:
    return hashlib.sha256(compiler.read_bytes()).hexdigest()


def ensure_compiler(compiler: Path) -> None:
    """Valida el binario. Es un error de configuracion: corta el proceso."""
    if not compiler.is_file():
        raise BundleError(f"no se encontro luac_mta en {compiler}")
    digest = _compiler_hash(compiler)
    if compiler.resolve() == DEFAULT_COMPILER.resolve() and digest != LUAC_SHA256:
        raise BundleError(
            f"{compiler} no coincide con el hash esperado ({digest}); "
            "actualizá LUAC_SHA256 si la actualización es intencional"
        )


def compile_file(
    text: str,
    target: Path,
    *,
    compiler: Path,
    cache_dir: Path | None = None,
    level: str | int = OBFUSCATION_LEVEL,
) -> None:
    """Compila el bundle con luac_mta y escribe el bytecode.

    La salida del compilador no es determinística, así que se cachea por hash
    del fuente: si el código no cambió, se reusa el bytecode anterior y el
    cliente no re-descarga el archivo.
    """
    if not compiler.is_file():
        raise BundleError(f"no se encontro luac_mta en {compiler}")
    digest = _compiler_hash(compiler)
    if compiler.resolve() == DEFAULT_COMPILER.resolve() and digest != LUAC_SHA256:
        raise BundleError(
            f"{compiler} no coincide con el hash esperado ({digest}); "
            "actualizá LUAC_SHA256 si la actualización es intencional"
        )

    data = text.encode("utf-8")
    level_flag = "-s" if str(level).lower() in {"s", "0"} else f"-e{level}"
    key = hashlib.sha256(
        data + b"\0" + level_flag.encode("ascii") + b"\0" + digest.encode("ascii")
    ).hexdigest()
    target.parent.mkdir(parents=True, exist_ok=True)

    if cache_dir is not None:
        cached = cache_dir / f"{key}.luac"
        if cached.is_file():
            target.write_bytes(cached.read_bytes())
            return

    with tempfile.TemporaryDirectory(prefix="luac-") as tmp:
        source = Path(tmp) / "bundle.lua"
        source.write_bytes(data)
        output = Path(tmp) / "bundle.luac"
        process = subprocess.run(
            [str(compiler), level_flag, "-o", str(output), str(source)],
            capture_output=True,
            text=True,
        )
        if process.returncode != 0 or not output.is_file():
            detail = (process.stderr or process.stdout or "").strip()[:400]
            raise CompileError(f"luac_mta fallo ({process.returncode}): {detail}")
        payload = output.read_bytes()

    target.write_bytes(payload)
    if cache_dir is not None:
        cache_dir.mkdir(parents=True, exist_ok=True)
        (cache_dir / f"{key}.luac").write_bytes(payload)


def _copy_without_runtime(source: Path, out: Path) -> None:
    """Copia el árbol salteando datos de runtime (cache, logs, DB, engine)."""
    for path in sorted(source.rglob("*")):
        rel = path.relative_to(source).as_posix()
        if is_runtime(rel):
            continue
        target = out / rel
        if path.is_dir():
            target.mkdir(parents=True, exist_ok=True)
        else:
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, target)


def iter_resources(root: Path) -> list[Path]:
    base = root / RESOURCE_ROOT
    found: list[Path] = []
    for meta in sorted(base.rglob("meta.xml")):
        found.append(meta.parent)
    return found


def transform_tree(
    source: Path,
    out: Path | None,
    *,
    compile: bool = True,
    compiler: Path | None = None,
    cache_dir: Path | None = None,
    only: set[str] | None = None,
    check: bool = False,
    level: str | int = OBFUSCATION_LEVEL,
    in_place: bool = False,
) -> dict[str, Any]:
    """Copia el árbol y aplica los bundles. Con check=True no escribe nada.

    Con in_place=True transforma `source` directamente (el release trabaja sobre
    un árbol extraído descartable).

    Si un resource no se puede transformar o su bundle no compila, se avisa y
    ese resource queda con su meta original (sin bundle). Sólo es fatal un
    problema de configuración (falta el compilador) o que falle más de la mitad.
    """
    effective_compiler = compiler or DEFAULT_COMPILER
    if compile and not check:
        ensure_compiler(effective_compiler)

    all_resources = iter_resources(source)
    prepared: list[tuple[BundlePlan, str, str]] = []
    skipped: dict[str, str] = {}
    before_total = after_total = 0
    per_resource: dict[str, list[int]] = {}

    for resource_dir in all_resources:
        if only and resource_dir.name not in only:
            continue
        meta_text = (resource_dir / "meta.xml").read_text(
            encoding="utf-8-sig", errors="replace"
        )
        before = count_client_files(meta_text)
        before_total += before
        plan = plan_resource(resource_dir, server_root=source)
        if plan is None:
            skipped[resource_dir.name] = "no aplica"
            after_total += before
            continue
        text = render_bundle(plan)
        size = len(text.encode("utf-8"))
        if size > MAX_BUNDLE_BYTES:
            log.warning(
                "%s: bundle de %d KB supera el limite de %d KB, se deja sin bundle",
                plan.resource,
                size // 1024,
                MAX_BUNDLE_BYTES // 1024,
            )
            skipped[plan.resource] = f"bundle de {size // 1024} KB"
            after_total += before
            continue
        try:
            new_meta = rewrite_meta(meta_text, plan)
        except BundleError as exc:
            log.warning("%s: no se puede reescribir el meta (%s), se deja sin bundle",
                        plan.resource, exc)
            skipped[plan.resource] = f"meta: {exc}"
            after_total += before
            continue
        prepared.append((plan, text, new_meta))
        per_resource[plan.resource] = [before, count_client_files(new_meta)]
        after_total += per_resource[plan.resource][1]

    report: dict[str, Any] = {
        "bundled": [plan.resource for plan, _, _ in prepared],
        "skipped": skipped,
        "client_scripts_before": sum(len(plan.sources) for plan, _, _ in prepared),
        "client_scripts_after": len(prepared),
        "client_files_before": before_total,
        "client_files_after": after_total,
        "per_resource": per_resource,
        "bytes": 0,
    }
    if check:
        return report

    if in_place:
        out = source
    else:
        if out is None:
            raise BundleError("falta --out")
        if out.exists():
            shutil.rmtree(out)
        _copy_without_runtime(source, out)

    applied: list[str] = []
    compile_failures = 0
    for plan, text, new_meta in prepared:
        target_dir = out / plan.path
        bundle_path = target_dir / BUNDLE_REL
        bundle_path.parent.mkdir(parents=True, exist_ok=True)
        try:
            if compile:
                compile_file(
                    text,
                    bundle_path,
                    compiler=effective_compiler,
                    cache_dir=cache_dir,
                    level=level,
                )
            else:
                bundle_path.write_text(text, encoding="utf-8")
        except CompileError as exc:
            compile_failures += 1
            log.warning("%s: %s -> se deja sin bundle", plan.resource, exc)
            skipped[plan.resource] = f"compilacion: {exc}"
            per_resource.pop(plan.resource, None)
            after_total -= count_client_files(new_meta) - count_client_files(
                (target_dir / "meta.xml").read_text(encoding="utf-8-sig", errors="replace")
            )
            bundle_path.unlink(missing_ok=True)
            continue
        if compile:
            new_meta = require_min_client(new_meta)
        (target_dir / "meta.xml").write_text(new_meta, encoding="utf-8")
        applied.append(plan.resource)
        report["bytes"] += bundle_path.stat().st_size

    if compile and applied and compile_failures > len(applied) + compile_failures:
        raise BundleError(
            f"fallo el compilador en {compile_failures} de "
            f"{len(applied) + compile_failures} bundles; revisá luac_mta"
        )

    report["bundled"] = applied
    report["client_scripts_after"] = len(applied)
    report["client_files_after"] = after_total
    return report


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", default=str(DEFAULT_SOURCE))
    parser.add_argument("--out", default=None)
    parser.add_argument("--check", action="store_true", help="sólo informar")
    parser.add_argument("--no-compile", action="store_true", help="bundle en fuente (debug)")
    parser.add_argument("--only", nargs="+", default=None, metavar="RESOURCE")
    parser.add_argument(
        "--level",
        default=str(OBFUSCATION_LEVEL),
        choices=["s", "1", "2", "3"],
        help="s = bytecode plano (-s); 1/2/3 = ofuscacion -e/-e2/-e3",
    )
    parser.add_argument("--compiler", default=str(DEFAULT_COMPILER))
    parser.add_argument("--cache-dir", default=str(REPO_ROOT / "build/luac-cache"))
    args = parser.parse_args(argv)

    logging.basicConfig(level=logging.INFO, format="%(message)s")
    try:
        report = transform_tree(
            Path(args.source),
            Path(args.out) if args.out else None,
            compile=not args.no_compile,
            compiler=Path(args.compiler),
            cache_dir=Path(args.cache_dir),
            only=set(args.only) if args.only else None,
            check=args.check,
            level=args.level,
        )
    except BundleError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1

    before = report["client_files_before"]
    after = report["client_files_after"]
    saved = before - after
    percent = (saved / before * 100) if before else 0.0
    print(
        f"bundles={len(report['bundled'])} "
        f"scripts_cliente={report['client_scripts_before']}->{report['client_scripts_after']} "
        f"bytes={report['bytes']}"
    )
    print(
        f"archivos_cliente={before}->{after} (-{saved}, {percent:.1f}% menos)"
    )
    savings = sorted(
        ((b - a, name, b, a) for name, (b, a) in report["per_resource"].items() if b > a),
        reverse=True,
    )
    for delta, name, b, a in savings[:10]:
        print(f"  {name}: {b}->{a} (-{delta})")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())