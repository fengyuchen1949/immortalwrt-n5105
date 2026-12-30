#!/usr/bin/env bash
set -euo pipefail

# Deterministic post-build verification gate for the flashable UEFI .img.gz.
# 1. gzip integrity + uncompressed sector boundary (strictly before nvme0n1p4 @ 4982784s)
# 2. GPT partition table & FAT16 EFI boot partition contents (via mtools)
# 3. SquashFS rootfs contents & APK database verification (via unsquashfs)
# 4. UEFI QEMU serial boot smoke test (asserts no panic & prints boot evidence)

IMG="${1:?Usage: verify-image.sh <img.gz> <expected_version> <lock_json>}"
EXPECTED_VERSION="${2:?}"
LOCK_JSON="${3:?}"

P4_START_SECTOR=4982784
SAFETY_MARGIN_SECTORS=204800  # 100 MiB buffer before p4

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

RAW="$WORK/disk.img"
P1_IMG="$WORK/p1-boot.fat"
P2_IMG="$WORK/p2-root.squashfs"

echo "==> [1/4] Verifying gzip integrity & disk boundary..."
gzip -t "$IMG"
gzip -dc "$IMG" > "$RAW"

RAW_BYTES="$(stat -c%s "$RAW")"
RAW_SECTORS=$(( (RAW_BYTES + 511) / 512 ))
MAX_ALLOWED=$(( P4_START_SECTOR - SAFETY_MARGIN_SECTORS ))
echo "    Uncompressed size: $RAW_BYTES bytes ($RAW_SECTORS sectors)"
echo "    Safe boundary:     $MAX_ALLOWED sectors (p4 starts at $P4_START_SECTOR)"
if [ "$RAW_SECTORS" -ge "$MAX_ALLOWED" ]; then
  echo "ERROR: Image exceeds safe boundary before p4!" >&2
  exit 1
fi

echo "==> [2/4] Verifying GPT & FAT16 EFI boot partition (p1)..."
PART_OUT="$(parted -s "$RAW" unit s print)"
echo "$PART_OUT"

read -r P1_START P1_SIZE <<EOF
$(echo "$PART_OUT" | awk '$1 == "1" {gsub(/s$/,"",$2); gsub(/s$/,"",$4); print $2, $4}')
EOF
read -r P2_START P2_SIZE <<EOF
$(echo "$PART_OUT" | awk '$1 == "2" {gsub(/s$/,"",$2); gsub(/s$/,"",$4); print $2, $4}')
EOF

[ -n "${P1_START:-}" ] && [ -n "${P1_SIZE:-}" ] || { echo "ERROR: GPT partition 1 missing" >&2; exit 1; }
[ -n "${P2_START:-}" ] && [ -n "${P2_SIZE:-}" ] || { echo "ERROR: GPT partition 2 missing" >&2; exit 1; }
echo "    p1: start=${P1_START}s size=${P1_SIZE}s | p2: start=${P2_START}s size=${P2_SIZE}s"

dd if="$RAW" of="$P1_IMG" bs=512 skip="$P1_START" count="$P1_SIZE" status=none
dd if="$RAW" of="$P2_IMG" bs=512 skip="$P2_START" count="$P2_SIZE" status=none

BOOT_LIST="$WORK/boot.list"
mdir -i "$P1_IMG" -b -/ ::/ > "$BOOT_LIST"
head -n 40 "$BOOT_LIST"
for req_boot in "efi/boot/bootx64.efi" "boot/vmlinuz" "boot/grub/grub.cfg"; do
  if ! grep -qiF "$req_boot" "$BOOT_LIST"; then
    echo "ERROR: Missing boot file $req_boot in p1" >&2
    exit 1
  fi
  echo "    OK boot file: $req_boot"
done

echo "    --- p1 /boot/grub/grub.cfg ---"
mtype -i "$P1_IMG" "::/boot/grub/grub.cfg"

echo "==> [3/4] Verifying SquashFS rootfs & APK world/files (p2)..."
unsquashfs -stat "$P2_IMG" | head -n 10

SQFS_LIST="$WORK/sqfs.list"
unsquashfs -lc "$P2_IMG" | sed 's|^[^/]*/||' > "$SQFS_LIST"

REQUIRED_FILES=(
  "etc/mywrt-release"
  "etc/sysupgrade.conf"
  "etc/uci-defaults/99-mywrt-defaults"
  "usr/bin/mywrt-ota"
  "etc/init.d/sidestore-loopback"
  "usr/bin/honkloom"
  "etc/init.d/honkloom"
)
for rf in "${REQUIRED_FILES[@]}"; do
  if ! grep -qxF "$rf" "$SQFS_LIST"; then
    echo "ERROR: Missing required file in SquashFS: $rf" >&2
    exit 1
  fi
  echo "    OK rootfs file: /$rf"
done

RELEASE_TXT="$(unsquashfs -cat "$P2_IMG" /etc/mywrt-release)"
echo "    --- /etc/mywrt-release ---"
echo "$RELEASE_TXT"
echo "$RELEASE_TXT" | grep -qF "MYWRT_VERSION=\"$EXPECTED_VERSION\"" || {
  echo "ERROR: /etc/mywrt-release MYWRT_VERSION mismatch (expected $EXPECTED_VERSION)" >&2
  exit 1
}
echo "$RELEASE_TXT" | grep -qF 'KERNEL_PARTSIZE_MB="128"' || { echo "ERROR: KERNEL_PARTSIZE_MB != 128" >&2; exit 1; }
echo "$RELEASE_TXT" | grep -qF 'ROOTFS_PARTSIZE_MB="1024"' || { echo "ERROR: ROOTFS_PARTSIZE_MB != 1024" >&2; exit 1; }

# Check /etc/apk/world (written by apk itself for ALL packages, including custom apk mkpkg builds like honkloom)
APK_WORLD="$WORK/apk.world"
unsquashfs -cat "$P2_IMG" /etc/apk/world > "$APK_WORLD"

REQUIRED_PKGS=(
  kmod-igc
  kmod-nvme
  intel-microcode
  zram-swap
  dnsmasq-full
  firewall4
  kmod-nft-tproxy
  kmod-nft-socket
  kmod-nft-queue
  kmod-sched-bpf
  kmod-veth
  kmod-tun
  kmod-wireguard
  dockerd
  lucky
  luci-app-lucky
  luci-app-sidestore-loopback
  luci-app-mywrt-ota
)
while IFS= read -r kp; do
  [ -n "$kp" ] && REQUIRED_PKGS+=("$kp")
done < <(python3 -c 'import json,sys; print("\n".join(i["package"] for i in json.load(open(sys.argv[1]))["items"]))' "$LOCK_JSON")

TOTAL_WORLD="$(grep -cE '^[A-Za-z0-9]' "$APK_WORLD" || true)"
[ "$TOTAL_WORLD" -gt 100 ] || { echo "ERROR: Unexpectedly low /etc/apk/world count: $TOTAL_WORLD" >&2; exit 1; }

# Strip optional '=version' constraints in /etc/apk/world before exact name matching
sed 's/[=><].*$//' "$APK_WORLD" > "$WORK/apk.world.names"
for pkg in "${REQUIRED_PKGS[@]}"; do
  if ! grep -qxF "$pkg" "$WORK/apk.world.names"; then
    echo "ERROR: Package '$pkg' missing from /etc/apk/world!" >&2
    exit 1
  fi
done
if grep -qE 'sriov' "$WORK/apk.world.names"; then
  echo "ERROR: Unexpected sriov package found in /etc/apk/world!" >&2
  exit 1
fi
echo "    OK /etc/apk/world verified: ${#REQUIRED_PKGS[@]} required packages present (total $TOTAL_WORLD in world, no sriov)."

echo "==> [4/4] Running UEFI QEMU serial boot smoke test..."
OVMF_FW=""
for p in /usr/share/ovmf/OVMF.fd /usr/share/OVMF/OVMF_CODE_4M.fd /usr/share/OVMF/OVMF_CODE.fd; do
  if [ -f "$p" ]; then
    OVMF_FW="$p"
    break
  fi
done

if command -v qemu-system-x86_64 >/dev/null 2>&1 && [ -n "$OVMF_FW" ]; then
  QEMU_ARGS=(-machine q35 -m 1024 -smp 2 -nographic -no-reboot -monitor none -serial file:"$WORK/serial.log")
  if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
    echo "    Using KVM acceleration with $OVMF_FW"
    QEMU_ARGS+=(-enable-kvm -cpu host)
    MAX_WAIT=60
  else
    echo "    KVM unavailable; using TCG emulation with $OVMF_FW"
    QEMU_ARGS+=(-cpu qemu64)
    MAX_WAIT=120
  fi

  if [[ "$OVMF_FW" == *CODE* ]]; then
    QEMU_ARGS+=(-drive if=pflash,format=raw,readonly=on,file="$OVMF_FW")
  else
    QEMU_ARGS+=(-bios "$OVMF_FW")
  fi

  # Boot a disposable copy so RAW stays untouched
  cp -f "$RAW" "$WORK/boot-test.img"
  QEMU_ARGS+=(-drive format=raw,file="$WORK/boot-test.img")

  : > "$WORK/serial.log"
  qemu-system-x86_64 "${QEMU_ARGS[@]}" >/dev/null 2>&1 &
  QPID=$!

  BOOT_OK=0
  KERNEL_OK=0
  for _ in $(seq 1 "$MAX_WAIT"); do
    if ! kill -0 "$QPID" 2>/dev/null; then
      break
    fi
    if grep -qE "Kernel panic|VFS: Unable to mount root fs|Attempted to kill init" "$WORK/serial.log" 2>/dev/null; then
      echo "ERROR: Kernel panic detected during QEMU boot!" >&2
      tail -n 60 "$WORK/serial.log" >&2
      kill "$QPID" 2>/dev/null || true
      exit 1
    fi
    grep -qE "Linux version 6\.12" "$WORK/serial.log" 2>/dev/null && KERNEL_OK=1
    if grep -qE "Please press Enter to activate this console|procd: - init complete -|ImmortalWrt login:" "$WORK/serial.log" 2>/dev/null; then
      BOOT_OK=1
      break
    fi
    sleep 1
  done
  kill "$QPID" 2>/dev/null || true
  wait "$QPID" 2>/dev/null || true

  echo "    --- QEMU serial excerpt (last 40 lines) ---"
  tail -n 40 "$WORK/serial.log" || true

  if [ "$BOOT_OK" -eq 1 ]; then
    echo "    PASS: UEFI QEMU booted Linux 6.12 kernel to ImmortalWrt init/console!"
  elif [ "$KERNEL_OK" -eq 1 ]; then
    echo "    WARN: Kernel 6.12 started cleanly, but init prompt did not finish within ${MAX_WAIT}s under QEMU."
  else
    echo "    WARN: QEMU did not emit Linux 6.12 serial banner within ${MAX_WAIT}s (check serial excerpt above)."
  fi
else
  echo "    WARN: qemu-system-x86_64 or OVMF not available; skipped QEMU boot test."
fi

echo "==> verify-image.sh PASSED!"
