#!/usr/bin/env python3
"""Generate version.json, sha256sums, and release-notes.md for GitHub Releases & mywrt-ota."""

import argparse
import hashlib
import json
from pathlib import Path


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while True:
            chunk = f.read(1024 * 1024)
            if not chunk:
                break
            h.update(chunk)
    return h.hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--dist-dir", required=True)
    ap.add_argument("--version", required=True)
    ap.add_argument("--upstream-tag", required=True)
    ap.add_argument("--upstream-commit", required=True)
    ap.add_argument("--build-date", required=True)
    ap.add_argument("--repo", required=True)
    ap.add_argument("--image-name", required=True)
    ap.add_argument("--lock-json", required=True)
    ap.add_argument("--kernel-partsize-mb", type=int, default=128)
    ap.add_argument("--rootfs-partsize-mb", type=int, default=1024)
    ap.add_argument("--mode", default="full", choices=["full", "fast-refresh"])
    args = ap.parse_args()

    dist = Path(args.dist_dir)
    img_path = dist / args.image_name
    if not img_path.is_file():
        raise FileNotFoundError(f"Image not found: {img_path}")

    img_sha = sha256_file(img_path)
    lock = json.loads(Path(args.lock_json).read_text(encoding="utf-8"))

    # Write sha256sums for all release payload files
    sum_lines = [f"{img_sha}  {args.image_name}"]
    for extra in sorted(dist.glob("immortalwrt-imagebuilder-*.tar.zst")):
        sum_lines.append(f"{sha256_file(extra)}  {extra.name}")
    (dist / "sha256sums").write_text("\n".join(sum_lines) + "\n", encoding="utf-8")

    dl_base = f"https://github.com/{args.repo}/releases/download/{args.version}"
    manifest = {
        "version": args.version,
        "mode": args.mode,
        "upstream_repo": "immortalwrt/immortalwrt",
        "upstream_tag": args.upstream_tag,
        "upstream_commit": args.upstream_commit,
        "build_date": args.build_date,
        "target": "x86/64",
        "profile": "generic",
        "boot_mode": "UEFI",
        "image_name": args.image_name,
        "image_size_bytes": img_path.stat().st_size,
        "image_sha256": img_sha,
        "image_url": f"{dl_base}/{args.image_name}",
        "sha256sums_url": f"{dl_base}/sha256sums",
        "kernel_partsize_mb": args.kernel_partsize_mb,
        "rootfs_partsize_mb": args.rootfs_partsize_mb,
        "kenzok8_packages": lock.get("items", []),
    }
    (dist / "version.json").write_text(
        json.dumps(manifest, indent=2, ensure_ascii=False) + "\n", encoding="utf-8"
    )

    lines = [
        f"## ImmortalWrt N5105 `{args.version}`",
        "",
        f"- **上游版本**：`immortalwrt/immortalwrt` `{args.upstream_tag}` (`{args.upstream_commit}`)",
        f"- **构建模式**：`{args.mode}`",
        f"- **构建时间**：`{args.build_date}`",
        f"- **目标平台**：`x86/64`（UEFI / SquashFS / BTF + eBPF + XDP）",
        f"- **固定分区指纹**：`boot={args.kernel_partsize_mb}MB` / `rootfs={args.rootfs_partsize_mb}MB`",
        f"- **镜像校验（SHA256）**：`{img_sha}`",
        "",
        "### 预装 kenzok8 插件版本（默认禁用，按需启用）",
        "",
        "| 仓库 | Release Tag | 包名 | APK 文件 |",
        "| :--- | :--- | :--- | :--- |",
    ]
    for item in lock.get("items", []):
        lines.append(
            f"| `{item['repo']}` | `{item['release_tag']}` | `{item['package']}` | `{item['asset']}` |"
        )
    lines.extend(
        [
            "",
            "### 在线更新",
            "",
            "在路由器 LuCI「系统 → 在线更新」点击检查并升级，或 SSH 执行：`mywrt-ota upgrade`。",
        ]
    )
    (dist / "release-notes.md").write_text("\n".join(lines) + "\n", encoding="utf-8")
    print(f"==> Generated version.json, sha256sums, and release-notes.md in {dist}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
