#!/usr/bin/env bash
set -euo pipefail

CONFIG_FILE="${1:?Usage: verify-config.sh <openwrt/.config>}"

[ -f "$CONFIG_FILE" ] || { echo "ERROR: config not found: $CONFIG_FILE" >&2; exit 1; }

REQUIRED_Y=(
  CONFIG_TARGET_x86_64
  CONFIG_GRUB_EFI_IMAGES
  CONFIG_TARGET_ROOTFS_SQUASHFS
  CONFIG_IB
  CONFIG_IB_STANDALONE
  CONFIG_CCACHE
  CONFIG_KERNEL_DEBUG_INFO
  CONFIG_KERNEL_DEBUG_INFO_BTF
  CONFIG_KERNEL_DEBUG_INFO_BTF_MODULES
  CONFIG_KERNEL_BPF_EVENTS
  CONFIG_KERNEL_CGROUP_BPF
  CONFIG_KERNEL_XDP_SOCKETS
  CONFIG_PACKAGE_intel-microcode
  CONFIG_PACKAGE_kmod-igc
  CONFIG_PACKAGE_kmod-nvme
  CONFIG_PACKAGE_kmod-fs-ext4
  CONFIG_PACKAGE_kmod-fs-vfat
  CONFIG_PACKAGE_zram-swap
  CONFIG_PACKAGE_dnsmasq-full
  CONFIG_PACKAGE_firewall4
  CONFIG_PACKAGE_kmod-nft-tproxy
  CONFIG_PACKAGE_kmod-nft-socket
  CONFIG_PACKAGE_kmod-nft-queue
  CONFIG_PACKAGE_kmod-sched-bpf
  CONFIG_PACKAGE_kmod-veth
  CONFIG_PACKAGE_kmod-tun
  CONFIG_PACKAGE_kmod-dummy
  CONFIG_PACKAGE_kmod-xdp-sockets-diag
  CONFIG_PACKAGE_kmod-wireguard
  CONFIG_PACKAGE_dockerd
  CONFIG_PACKAGE_lucky
  CONFIG_PACKAGE_luci-app-lucky
  CONFIG_PACKAGE_luci-app-sidestore-loopback
  CONFIG_PACKAGE_luci-app-mywrt-ota
  CONFIG_PACKAGE_yq
  CONFIG_PACKAGE_sqlite3-cli
  CONFIG_PACKAGE_flock
  CONFIG_PACKAGE_v2ray-geoip
  CONFIG_PACKAGE_v2ray-geosite
)

FAILED=0
for sym in "${REQUIRED_Y[@]}"; do
  if ! grep -q "^${sym}=y$" "$CONFIG_FILE"; then
    echo "MISSING (=y): $sym" >&2
    FAILED=1
  fi
done

for kv in "CONFIG_TARGET_KERNEL_PARTSIZE=128" "CONFIG_TARGET_ROOTFS_PARTSIZE=1024"; do
  if ! grep -q "^${kv}$" "$CONFIG_FILE"; then
    echo "MISMATCH: expected $kv" >&2
    FAILED=1
  fi
done

if grep -qE "^CONFIG_PACKAGE_.*sriov.*=y$" "$CONFIG_FILE"; then
  echo "UNEXPECTED: i915_sriov package must remain excluded" >&2
  FAILED=1
fi

if [ "$FAILED" -ne 0 ]; then
  echo "ERROR: verify-config.sh failed." >&2
  exit 1
fi

echo "==> verify-config.sh passed (${#REQUIRED_Y[@]} required options + partition lock verified)."
