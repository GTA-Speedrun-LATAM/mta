#!/usr/bin/env python3
"""Provisiona R2 para descargas de resources. Idempotente.

Crea (si faltan):
  1. bucket R2
  2. custom domain del bucket
  3. deshabilita el dominio managed (r2.dev)
  4. cache rule del hostname: cache everything, TTL respect origin

Credenciales por entorno, nunca por argumentos:
  CF_R2_TOKEN      token con permiso R2 (cfat_)
  CF_ZONE_TOKEN    token con permiso de zona (cache rules)
  CF_ACCOUNT_ID
  CF_ZONE_ID
  R2_BUCKET
  R2_HOSTNAME      ej. files.<dominio>
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import urllib.error
import urllib.request

API = "https://api.cloudflare.com/client/v4"
RULE_DESCRIPTION = "r2-files cache everything"


class ApiError(RuntimeError):
    pass


class Cloudflare:
    def __init__(self, token: str):
        if not token:
            raise ApiError("token vacio")
        self.token = token

    def request(self, method: str, path: str, body: dict | None = None) -> tuple[int, dict]:
        data = json.dumps(body).encode("utf-8") if body is not None else None
        req = urllib.request.Request(API + path, data=data, method=method)
        req.add_header("Authorization", f"Bearer {self.token}")
        req.add_header("Content-Type", "application/json")
        try:
            with urllib.request.urlopen(req, timeout=30) as response:
                return response.status, json.loads(response.read() or b"{}")
        except urllib.error.HTTPError as exc:
            try:
                return exc.code, json.loads(exc.read() or b"{}")
            except json.JSONDecodeError:
                return exc.code, {}

    def expect(self, method: str, path: str, body: dict | None = None) -> dict:
        status, payload = self.request(method, path, body)
        if status >= 400 or not payload.get("success", False):
            raise ApiError(
                f"{method} {path} -> {status} "
                f"{json.dumps(payload.get('errors', payload))[:400]}"
            )
        return payload


def env(name: str) -> str:
    value = os.environ.get(name, "").strip()
    if not value:
        raise ApiError(f"falta {name}")
    return value


def bucket_exists(api: Cloudflare, account: str, bucket: str) -> bool:
    payload = api.expect("GET", f"/accounts/{account}/r2/buckets")
    result = payload.get("result") or {}
    names = {item.get("name") for item in result.get("buckets", [])}
    return bucket in names


def ensure_bucket(api: Cloudflare, account: str, bucket: str, dry: bool) -> bool:
    if bucket_exists(api, account, bucket):
        print(f"[ok] bucket {bucket}")
        return False
    if dry:
        print(f"[dry] crearia bucket {bucket}")
        return True
    api.expect("POST", f"/accounts/{account}/r2/buckets", {"name": bucket})
    print(f"[new] bucket {bucket}")
    return True


def custom_domain_state(api: Cloudflare, account: str, bucket: str) -> list[dict]:
    status, payload = api.request(
        "GET", f"/accounts/{account}/r2/buckets/{bucket}/domains/custom"
    )
    if status == 404:
        return []
    if status >= 400 or not payload.get("success", False):
        raise ApiError(f"GET domains/custom -> {status} {payload.get('errors')}")
    return (payload.get("result") or {}).get("domains", []) or []


def ensure_custom_domain(
    api: Cloudflare, account: str, bucket: str, zone: str, host: str, dry: bool
) -> bool:
    for domain in custom_domain_state(api, account, bucket):
        if domain.get("domain") == host and domain.get("enabled"):
            print(f"[ok] custom domain {host}")
            return False
    if dry:
        print(f"[dry] adjuntaria custom domain {host}")
        return True
    api.expect(
        "POST",
        f"/accounts/{account}/r2/buckets/{bucket}/domains/custom",
        {"domain": host, "zoneId": zone, "enabled": True},
    )
    print(f"[new] custom domain {host}")
    return True


def disable_managed(api: Cloudflare, account: str, bucket: str, dry: bool) -> bool:
    status, payload = api.request(
        "GET", f"/accounts/{account}/r2/buckets/{bucket}/domains/managed"
    )
    enabled = False
    if status < 400 and payload.get("success"):
        enabled = bool((payload.get("result") or {}).get("enabled"))
    if not enabled:
        print("[ok] r2.dev deshabilitado")
        return False
    if dry:
        print("[dry] deshabilitaria r2.dev")
        return True
    api.expect(
        "PUT",
        f"/accounts/{account}/r2/buckets/{bucket}/domains/managed",
        {"enabled": False},
    )
    print("[new] r2.dev deshabilitado")
    return True


def cache_rule_desired(host: str) -> dict:
    return {
        "description": RULE_DESCRIPTION,
        "enabled": True,
        "expression": f'(http.host eq "{host}")',
        "action": "set_cache_settings",
        "action_parameters": {
            "cache": True,
            "edge_ttl": {"mode": "respect_origin"},
            "browser_ttl": {"mode": "respect_origin"},
        },
    }


def ensure_cache_rule(api: Cloudflare, zone: str, host: str, dry: bool) -> bool:
    path = f"/zones/{zone}/rulesets/phases/http_request_cache_settings/entrypoint"
    status, payload = api.request("GET", path)
    if status == 404:
        rules: list[dict] = []
    elif status >= 400 or not payload.get("success", False):
        raise ApiError(f"GET cache entrypoint -> {status} {payload.get('errors')}")
    else:
        rules = list((payload.get("result") or {}).get("rules", []) or [])

    desired = cache_rule_desired(host)
    # Una sola regla administrada: descarta cualquier r2-files previa, aunque
    # apunte a otro host, y agrega la del host actual.
    kept = [rule for rule in rules if rule.get("description") != RULE_DESCRIPTION]
    existing = len(kept) != len(rules)
    same = any(rule == desired for rule in rules)
    if same:
        print("[ok] cache rule")
        return False
    if dry:
        print(f"[dry] {'actualizaria' if existing else 'crearia'} cache rule para {host}")
        return True
    api.expect("PUT", path, {"rules": kept + [desired]})
    print("[new] cache rule")
    return True


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    try:
        account = env("CF_ACCOUNT_ID")
        zone = env("CF_ZONE_ID")
        bucket = env("R2_BUCKET")
        host = env("R2_HOSTNAME")
        r2 = Cloudflare(env("CF_R2_TOKEN"))
        zone_api = Cloudflare(env("CF_ZONE_TOKEN"))

        changed = False
        changed |= ensure_bucket(r2, account, bucket, args.dry_run)
        changed |= ensure_custom_domain(r2, account, bucket, zone, host, args.dry_run)
        changed |= disable_managed(r2, account, bucket, args.dry_run)
        changed |= ensure_cache_rule(zone_api, zone, host, args.dry_run)

        print("\nrollback:")
        print(f"  DELETE /accounts/{account}/r2/buckets/{bucket}/domains/custom/{host}")
        print(f"  DELETE /accounts/{account}/r2/buckets/{bucket}")
        print(
            f"  PUT    /zones/{zone}/rulesets/phases/"
            "http_request_cache_settings/entrypoint  (quitar la regla r2-files)"
        )
        print("cambios" if changed else "sin cambios")
        return 0
    except ApiError as exc:
        print(f"error: {exc}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())