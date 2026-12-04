#!/usr/bin/env python3
"""Lista los commits de upstream que todavía no se revisaron, según upstream.json.

Uso: python3 scripts/upstream-diff.py <ruta-del-clon> [--ref origin/develop]
Haz `git fetch` en el clon antes. Al incorporar cambios, actualiza `base`;
los commits que se descartan a propósito van en `skipped`.
"""
import argparse
import json
import subprocess
from pathlib import Path

MANIFEST = Path(__file__).with_name("upstream.json")


def pending_commits(upstream_dir: str, ref: str, component: dict) -> list[tuple[str, str]]:
    log = subprocess.check_output(
        ["git", "-C", upstream_dir, "log", "--no-merges", "--format=%H %s",
         f"{component['base']}..{ref}", "--", f":(literal){component['upstream']}"],
        text=True,
    )
    pending = []
    for line in log.splitlines():
        sha, _, subject = line.partition(" ")
        if not any(sha.startswith(skipped) for skipped in component.get("skipped", [])):
            pending.append((sha[:9], subject))
    return pending


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("upstream_dir")
    parser.add_argument("--ref")
    args = parser.parse_args()
    manifest = json.loads(MANIFEST.read_text())
    ref = args.ref or f"origin/{manifest['branch']}"
    for name, component in manifest["components"].items():
        pending = pending_commits(args.upstream_dir, ref, component)
        print(f"{name}: {'al día' if not pending else f'{len(pending)} pendientes'}")
        for sha, subject in pending:
            print(f"  {sha} {subject}")


if __name__ == "__main__":
    main()
