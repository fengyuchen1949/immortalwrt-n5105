#!/usr/bin/env python3
"""Download latest x86_64 .apk packages from kenzok8 GitHub Releases with SHA256 verification."""

import argparse
import hashlib
import json
import os
import re
import sys
import urllib.request
from pathlib import Path


def gh_headers(accept: str = "application/vnd.github+json") -> dict:
    headers = {"User-Agent": "immortalwrt-n5105-builder/1.0", "Accept": accept}
    token = os.environ.get("GITHUB_TOKEN") or os.environ.get("GH_TOKEN")
    if token:
        headers["Authorization"] = f"Bearer {token}"
    return headers


def fetch_json(url: str) -> dict:
    req = urllib.request.Request(url, headers=gh_headers())
    with urllib.request.urlopen(req, timeout=30) as resp:
        return json.loads(resp.read().decode("utf-8"))


def download_file(url: str, dest: Path) -> str:
    req = urllib.request.Request(url, headers=gh_headers("application/octet-stream"))
    h = hashlib.sha256()
    with urllib.request.urlopen(req, timeout=180) as resp, dest.open("wb") as f:
        while True:
            chunk = resp.read(1024 * 1024)
            if not chunk:
                break
            f.write(chunk)
            h.update(chunk)
    return h.hexdigest()


def parse_checksums(text: str) -> dict:
    sums = {}
    for line in text.splitlines():
        line = line.strip()
        if not line:
            continue
        parts = line.split()
        if len(parts) >= 2 and re.fullmatch(r"[0-9a-fA-F]{64}", parts[0]):
            fname = parts[1].lstrip("*").removeprefix("./")
            sums[fname] = parts[0].lower()
    return sums


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", required=True, help="Path to configs/kenzok8-apks.json")
    ap.add_argument("--out-dir", required=True, help="Directory to save downloaded .apk files")
    ap.add_argument("--lock-out", required=True, help="Path to write kenzok8-lock.json")
    args = ap.parse_args()

    cfg = json.loads(Path(args.config).read_text(encoding="utf-8"))
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)

    lock = {"arch": cfg["arch"], "items": []}

    for entry in cfg["packages"]:
        repo = entry["repo"]
        rel_spec = entry.get("release", "latest")
        api_url = (
            f"https://api.github.com/repos/{repo}/releases/latest"
            if rel_spec == "latest"
            else f"https://api.github.com/repos/{repo}/releases/tags/{rel_spec}"
        )
        print(f"==> Resolving {repo} ({rel_spec})...")
        rel = fetch_json(api_url)
        tag = rel["tag_name"]
        assets = rel.get("assets", [])

        checksums = {}
        cs_name = entry.get("checksum_asset")
        if cs_name:
            cs_asset = next((a for a in assets if a["name"] == cs_name), None)
            if not cs_asset:
                raise RuntimeError(f"{repo}@{tag}: checksum asset '{cs_name}' not found")
            cs_path = out_dir / f".{entry['name']}-{cs_name}"
            download_file(cs_asset["browser_download_url"], cs_path)
            checksums = parse_checksums(cs_path.read_text(encoding="utf-8", errors="replace"))
            cs_path.unlink(missing_ok=True)

        for spec in entry["assets"]:
            rx = re.compile(spec["pattern"])
            matches = [a for a in assets if rx.match(a["name"])]
            if len(matches) != 1:
                names = [a["name"] for a in assets]
                raise RuntimeError(
                    f"{repo}@{tag}: pattern {spec['pattern']!r} matched {len(matches)} assets "
                    f"(expected 1). Candidates: {[n for n in names if 'x86_64' in n]}"
                )
            asset = matches[0]
            fname = asset["name"]
            dest = out_dir / fname
            actual_sha = download_file(asset["browser_download_url"], dest)

            verified = []
            if fname in checksums:
                if actual_sha != checksums[fname]:
                    raise RuntimeError(
                        f"{repo}@{tag} {fname}: SHA256 mismatch vs {cs_name} "
                        f"(expected {checksums[fname]}, got {actual_sha})"
                    )
                verified.append(cs_name)

            api_digest = asset.get("digest") or ""
            if api_digest.startswith("sha256:"):
                expected_api = api_digest.split(":", 1)[1].lower()
                if actual_sha != expected_api:
                    raise RuntimeError(
                        f"{repo}@{tag} {fname}: SHA256 mismatch vs GitHub digest "
                        f"(expected {expected_api}, got {actual_sha})"
                    )
                verified.append("github-digest")

            print(
                f"    OK {fname} ({dest.stat().st_size} bytes, sha256={actual_sha[:12]}..., "
                f"verified={','.join(verified) or 'none'})"
            )
            lock["items"].append(
                {
                    "source": entry["name"],
                    "repo": repo,
                    "release_tag": tag,
                    "package": spec["package"],
                    "asset": fname,
                    "sha256": actual_sha,
                    "verified_by": verified,
                }
            )

    lock_path = Path(args.lock_out)
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    lock_path.write_text(json.dumps(lock, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(f"==> Downloaded {len(lock['items'])} apk packages. Lock saved to {lock_path}.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
