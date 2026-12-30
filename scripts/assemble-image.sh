#!/usr/bin/env bash
set -euo pipefail

# Inject prebuilt kenzok8 .apk packages into an ImmortalWrt 25.12 ImageBuilder
# and produce the final UEFI squashfs combined image.

mkdir -p "$6"
IB_ARCHIVE="$(realpath "$1")"
BASE_MANIFEST="$(realpath "$2")"
APKS_DIR="$(realpath "$3")"
LOCK_JSON="$(realpath "$4")"
FILES_DIR="$(realpath "$5")"
OUT_DIR="$(realpath "$6")"

[ -f "$IB_ARCHIVE" ] || { echo "ERROR: ImageBuilder archive missing: $IB_ARCHIVE" >&2; exit 1; }
[ -f "$BASE_MANIFEST" ] || { echo "ERROR: base.manifest missing: $BASE_MANIFEST" >&2; exit 1; }
[ -d "$FILES_DIR" ] && [ -f "$FILES_DIR/etc/mywrt-release" ] || {
  echo "ERROR: files overlay missing $FILES_DIR/etc/mywrt-release" >&2
  exit 1
}

WORK_DIR="$(mktemp -d)"
trap 'rm -rf "$WORK_DIR"' EXIT

echo "==> Extracting ImageBuilder: $IB_ARCHIVE"
case "$IB_ARCHIVE" in
  *.tar.zst) tar --zstd -xf "$IB_ARCHIVE" -C "$WORK_DIR" ;;
  *.tar.xz)  tar -xJf "$IB_ARCHIVE" -C "$WORK_DIR" ;;
  *.tar.gz)  tar -xzf "$IB_ARCHIVE" -C "$WORK_DIR" ;;
  *) echo "ERROR: unsupported ImageBuilder archive format: $IB_ARCHIVE" >&2; exit 1 ;;
esac

IB_DIR="$(find "$WORK_DIR" -mindepth 1 -maxdepth 1 -type d | head -n 1)"
[ -n "$IB_DIR" ] && [ -f "$IB_DIR/Makefile" ] || { echo "ERROR: invalid ImageBuilder dir" >&2; exit 1; }

echo "==> Copying verified kenzok8 .apk packages into ImageBuilder packages/..."
mkdir -p "$IB_DIR/packages"
if [ -n "${EXTRA_STAGE1_APKS_DIR:-}" ] && [ -d "${EXTRA_STAGE1_APKS_DIR}" ]; then
  find "$EXTRA_STAGE1_APKS_DIR" -type f -name '*.apk' -exec cp -f {} "$IB_DIR/packages/" \;
fi
cp -f "$APKS_DIR"/*.apk "$IB_DIR/packages/"
rm -f "$IB_DIR/packages/packages.adb"

# Force offline package resolution against the standalone local packages/ directory so
# brand-new upstream tags (not yet synced to downloads.immortalwrt.org CDN) never fail
# with wget 404 during ImageBuilder assembly. (Target router /etc/apk/repositories.d/
# comes from base-files.apk and remains untouched.)
: > "$IB_DIR/repositories"
: > "$IB_DIR/repositories.conf" 2>/dev/null || true

# Disable signature check ONLY in the ImageBuilder's local build config so apk
# passes --allow-untrusted when indexing/installing third-party kenzok8 .apk files
# that fetch-kenzok8-apks.py already SHA256-verified. Target /etc/apk/keys stays intact.
if grep -q '^CONFIG_SIGNATURE_CHECK=y$' "$IB_DIR/.config"; then
  sed -i 's/^CONFIG_SIGNATURE_CHECK=y$/# CONFIG_SIGNATURE_CHECK is not set/' "$IB_DIR/.config"
fi

# Lock partition layout explicitly inside ImageBuilder config as well
sed -i 's/^CONFIG_TARGET_KERNEL_PARTSIZE=.*/CONFIG_TARGET_KERNEL_PARTSIZE=128/' "$IB_DIR/.config"
sed -i 's/^CONFIG_TARGET_ROOTFS_PARTSIZE=.*/CONFIG_TARGET_ROOTFS_PARTSIZE=1024/' "$IB_DIR/.config"
sed -i 's/^# CONFIG_GRUB_EFI_IMAGES is not set$/CONFIG_GRUB_EFI_IMAGES=y/' "$IB_DIR/.config"

echo "==> Querying ImageBuilder default/profile packages via make info..."
IB_INFO="$(cd "$IB_DIR" && make info)"

echo "==> Building package list from Stage 1 manifest + kenzok8 lock..."
PACKAGES="$(IB_INFO="$IB_INFO" python3 - "$BASE_MANIFEST" "$LOCK_JSON" <<'PY'
import json, os, re, sys

manifest_path, lock_path = sys.argv[1], sys.argv[2]
ib_info = os.environ.get("IB_INFO", "")

pkgs = []
seen = set()
manifest_names = set()
skip = {"kernel", "dnsmasq", "wpad-basic-mbedtls"}

with open(manifest_path, "r", encoding="utf-8") as f:
    for raw in f:
        line = raw.strip()
        if not line:
            continue
        name = line.split(" - ", 1)[0].split()[0].strip()
        if not name:
            continue
        manifest_names.add(name)
        if name in skip or name in seen:
            continue
        pkgs.append(name)
        seen.add(name)

lock = json.loads(open(lock_path, "r", encoding="utf-8").read())
for item in lock["items"]:
    name = item["package"]
    if name not in seen:
        pkgs.append(name)
        seen.add(name)

# Parse Default Packages + generic profile Packages from `make info` and explicitly
# exclude (`-<pkg>`) any default package that Stage 1 deselected in n5105.config.
# Virtual/ABI-aliased base names provided by installed packages are kept untouched.
virtual_keep = {
    "kernel",
    "libc",
    "libgcc",
    "libustream-openssl",
    "libustream-mbedtls",
    "nftables",
}
ib_defaults = set()
m_def = re.search(r"^Default Packages:\s*(.+)$", ib_info, re.MULTILINE)
if m_def:
    ib_defaults.update(m_def.group(1).split())

m_prof = re.search(r"^generic:\n(?:[ \t]+.+\n)*?[ \t]+Packages:\s*(.+)$", ib_info, re.MULTILINE)
if m_prof:
    ib_defaults.update(m_prof.group(1).split())

negated = {
    "dnsmasq",
    "wpad-basic-mbedtls",
    "kmod-r8169",
    "kmod-e1000",
    "kmod-e1000e",
    "kmod-bnx2",
    "kmod-tg3",
    "kmod-i40e",
}
for dp in sorted(ib_defaults):
    if dp.startswith("-"):
        continue
    if dp not in manifest_names and dp not in virtual_keep and dp not in seen:
        negated.add(dp)

for neg in sorted(negated):
    if neg not in seen:
        pkgs.append(f"-{neg}")

print(" ".join(pkgs))
PY
)"

echo "==> Running ImageBuilder make image..."
(
  cd "$IB_DIR"
  make image \
    PROFILE="generic" \
    ROOTFS_PARTSIZE="1024" \
    PACKAGES="$PACKAGES" \
    FILES="$FILES_DIR"
)

# Verify USER_FILES actually landed in the target rootfs
ROOTFS_STAGE="$(find "$IB_DIR/build_dir" -maxdepth 3 -type d -name 'root-x86' | head -n 1 || true)"
if [ -n "$ROOTFS_STAGE" ] && [ ! -f "$ROOTFS_STAGE/etc/mywrt-release" ]; then
  echo "ERROR: /etc/mywrt-release missing from assembled rootfs ($ROOTFS_STAGE)!" >&2
  exit 1
fi

mkdir -p "$OUT_DIR"
IMG="$(find "$IB_DIR/bin/targets/x86/64" -maxdepth 1 -type f -name '*squashfs-combined-efi.img.gz' | head -n 1)"
[ -n "$IMG" ] || { echo "ERROR: expected squashfs-combined-efi.img.gz not produced" >&2; exit 1; }

TARGET_NAME="immortalwrt-x86-64-generic-squashfs-combined-efi.img.gz"
cp -f "$IMG" "$OUT_DIR/$TARGET_NAME"
gzip -t "$OUT_DIR/$TARGET_NAME"

MAN="$(find "$IB_DIR/bin/targets/x86/64" -maxdepth 1 -type f -name '*.manifest' | head -n 1)"
[ -n "$MAN" ] && cp -f "$MAN" "$OUT_DIR/final-packages.manifest" || true

echo "==> Final image ready: $OUT_DIR/$TARGET_NAME"
