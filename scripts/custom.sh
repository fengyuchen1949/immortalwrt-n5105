#!/usr/bin/env bash
set -euo pipefail

OPENWRT_DIR="${1:?Usage: custom.sh <openwrt_dir> <repo_root>}"
REPO_ROOT="${2:?Usage: custom.sh <openwrt_dir> <repo_root>}"

MYWRT_VERSION="${MYWRT_VERSION:-dev}"
UPSTREAM_TAG="${UPSTREAM_TAG:-v25.12.2}"
UPSTREAM_COMMIT="${UPSTREAM_COMMIT:-unknown}"
OTA_REPO="${OTA_REPO:-OWNER/immortalwrt-n5105}"
KERNEL_PARTSIZE_MB="${KERNEL_PARTSIZE_MB:-128}"
ROOTFS_PARTSIZE_MB="${ROOTFS_PARTSIZE_MB:-1024}"
IMAGE_NAME="${IMAGE_NAME:-immortalwrt-x86-64-generic-squashfs-combined-efi.img.gz}"
BUILD_DATE="${BUILD_DATE:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"

CUSTOM_PKG_DIR="$OPENWRT_DIR/package/custom"
mkdir -p "$CUSTOM_PKG_DIR"

echo "==> Copying local custom packages..."
cp -a "$REPO_ROOT/packages/." "$CUSTOM_PKG_DIR/"

echo "==> Fetching gdy666/luci-app-lucky (lucky + luci-app-lucky)..."
LUCKY_TMP="$(mktemp -d)"
trap 'rm -rf "$LUCKY_TMP"' EXIT
git clone --depth 1 --branch main https://github.com/gdy666/luci-app-lucky.git "$LUCKY_TMP/luci-app-lucky"
rm -rf "$CUSTOM_PKG_DIR/lucky" "$CUSTOM_PKG_DIR/luci-app-lucky"
cp -a "$LUCKY_TMP/luci-app-lucky/lucky" "$CUSTOM_PKG_DIR/lucky"
cp -a "$LUCKY_TMP/luci-app-lucky/luci-app-lucky" "$CUSTOM_PKG_DIR/luci-app-lucky"

echo "==> Preparing files/ overlay..."
FILES_STAGE="$REPO_ROOT/build/files-stage"
rm -rf "$FILES_STAGE"
mkdir -p "$FILES_STAGE"
cp -a "$REPO_ROOT/files/." "$FILES_STAGE/"
chmod 0755 "$FILES_STAGE/etc/uci-defaults/99-mywrt-defaults"

cat > "$FILES_STAGE/etc/mywrt-release" <<EOF
MYWRT_VERSION="$MYWRT_VERSION"
UPSTREAM_REPO="immortalwrt/immortalwrt"
UPSTREAM_TAG="$UPSTREAM_TAG"
UPSTREAM_COMMIT="$UPSTREAM_COMMIT"
BUILD_DATE="$BUILD_DATE"
OTA_REPO="$OTA_REPO"
KERNEL_PARTSIZE_MB="$KERNEL_PARTSIZE_MB"
ROOTFS_PARTSIZE_MB="$ROOTFS_PARTSIZE_MB"
TARGET_PROFILE="generic"
IMAGE_NAME="$IMAGE_NAME"
EOF

rm -rf "$OPENWRT_DIR/files"
cp -a "$FILES_STAGE" "$OPENWRT_DIR/files"

echo "==> custom.sh completed."
