# immortalwrt-n5105

专为 **Techvision TVI7309X（Intel Celeron N5105 / 4× Intel I226-V / UEFI / 128GB NVMe / 4GB RAM）** 定制的 **ImmortalWrt `v25.12.x`** 固件配方仓库。

不直接 Fork 源码改核心文件，而是通过 **GitHub Actions 自动追踪官方 `v25.12.x` Release Tag → 编译带满血 BTF/eBPF/XDP 的精简底座 → 注入 6 个 `kenzok8` 最新 `x86_64.apk` → 发布 Release + `version.json` → 路由器端一键安全 OTA**。

---

## 内置特性

- **精确硬件精简**：仅保留 `kmod-igc`（4× I226-V）、`kmod-nvme`、`kmod-ata-ahci`、`intel-microcode`、`lm-sensors`、`smartmontools`、`zram-swap` 等，**剔除 `i915_sriov` 及全部无用无线/AMD/博通/瑞昱/WWAN/SAS 驱动**。
  - `i915_sriov` 是给虚拟化宿主（PVE/ESXi）切分核显 vGPU 直通给虚拟机用的；裸机软路由完全用不到。
  - 如未来在 Docker 中运行视频硬解（Jellyfin/Frigate），取消 `configs/n5105.config` 中 `kmod-drm-i915` 相关注释即可。
- **满血 eBPF / BTF / XDP 内核底座**：原生开启 `CONFIG_KERNEL_DEBUG_INFO_BTF=y`、`BTF_MODULES`、`BPF_EVENTS`、`CGROUP_BPF`、`XDP_SOCKETS`、`kmod-sched-bpf`、`kmod-veth`、`kmod-tun`、`kmod-nft-tproxy/socket/queue`，无需再打 `vmlinux-btf` 补丁。
- **全部预装 6 个 kenzok8 插件（默认关闭，按需启用）**：
  - `openwrt-honk` + `HonkLoom`（Rust eBPF + 苹果风面板）
  - `openwrt-daede`（`dae` + `daed` + `luci-app-daede`）
  - `openwrt-clashoo`（`mihomo` + `sing-box` 双内核 + 中文包）
  - `openwrt-tower`（本地隐私订阅与规则工作台）
  - `openwrt-usque`（Cloudflare WARP MASQUE 客户端）
  - **首刷防冲突保护**：`99-mywrt-defaults` 会在首次启动时禁用上述服务，避免多套透明代理抢 `53` 端口 / eBPF / TUN。OTA 升级保留 `/etc/mywrt-initialized`，不会覆盖你已选定的启用状态。
- **常用业务与自建包**：
  - `docker` / `dockerd` / `docker-compose` / `luci-app-dockerman`
  - `wireguard` / `luci-proto-wireguard`、`dnsmasq-full`、`vlmcsd`、`etherwake`、`lucky` / `luci-app-lucky`、`luci-theme-argon`、`luci-app-diskman`、`luci-app-cpufreq`
  - `luci-app-sidestore-loopback`（从原 iStoreOS 1.0.0-r2 完整移植，位于 `packages/`）
  - `luci-app-mywrt-ota`（自建极简 OTA：命令行 `mywrt-ota` + LuCI「系统 → 在线更新」）
- **固定分区布局保护**：锁定 `p1 = 128 MB (/boot)`、`p2 = 1024 MB (rootfs)`，把 `p3` 留给独立数据盘 `/mnt/data`。OTA 客户端会强校验分区尺寸指纹，不匹配直接拒绝刷写。

---

## 快速开始

### 1. 推送到你的 GitHub 仓库（Public / Private 均可）

仓库本身**不包含任何密码、PPPoE 账号、公网 IP、WireGuard 私钥或订阅链接**。

```bash
git init
git add .
git commit -m "chore: initial immortalwrt-n5105 recipe"
git branch -M main
git remote add origin https://github.com/<你的用户名>/immortalwrt-n5105.git
git push -u origin main
```

推送后，到 GitHub 仓库 → **Settings → Actions → General → Workflow permissions**，勾选 **Read and write permissions**（用于自动发布 Release）。

### 2. 触发首次构建

在 GitHub → **Actions → Build ImmortalWrt N5105 → Run workflow**：
- `upstream_tag` 留空会自动拉取 `immortalwrt/immortalwrt` 最新的 `v25.12.x` 正式 tag（如 `v25.12.2`）。
- Stage 1 编译底座固件 + ImageBuilder（约 35–55 分钟，开启了 BTF 和 ccache 缓存，后续明显更快）。
- Stage 2 下载 6 个 `kenzok8` 最新的 `x86_64.apk`（有 `SHA256SUMS` 的会自动校验 SHA256），用 ImageBuilder 注入并打包出最终 UEFI 镜像。
- Release 产物包含：
  - `immortalwrt-x86-64-generic-squashfs-combined-efi.img.gz`
  - `sha256sums`
  - `version.json`（供路由器 `mywrt-ota` 检查和校验）
  - `immortalwrt-imagebuilder-x86-64.tar.zst`（用于**仅更新 kenzok8 插件**时 ~1–2 分钟极速重建！）

### 3. 自动跟进官方更新 & 极速刷新插件

- **`check-upstream.yml`** 每天北京时间 `06:00` 自动检测官方最新 `v25.12.*` tag；有新版本就自动触发 `build.yml` 发布新 Release。
- **仅更新 6 个 kenzok8 插件**（不需要等官方发新版）：手动触发 **Build ImmortalWrt N5105** 并勾选 **`fast_refresh=true`**，复用上次 Release 里的 ImageBuilder，几分钟内出新镜像。

### 4. 在线更新（OTA）

- 网页端：**LuCI → 系统 → 在线更新**
- 命令行：
  ```sh
  mywrt-ota check          # 检查最新版本并打印变更与安全状态
  mywrt-ota upgrade        # 下载 -> SHA256 & gzip 校验 -> 分区指纹校验 -> 备份配置 -> sysupgrade
  ```
- 如果国内直连 GitHub 慢，可以在 **LuCI → 系统 → 在线更新**（或 `/etc/config/mywrt_ota`）里填写下载加速前缀 `proxy_prefix`（如 `https://你的加速域名/`）。
- 如果是 **Private 私有仓库**，在 `/etc/config/mywrt_ota` 的 `github_token` 里填入只读 Fine-grained PAT（仅限本机保存，不要提交到仓库）。

---

## 注意事项

1. **首次从 iStoreOS 迁移前务必看 [docs/migration.md](docs/migration.md)**：iStoreOS 当前是 `p1+p2+p3+p4(/ext_overlay)` 布局，**第一次**需要备份数据并重建为 `p1(128M)+p2(1024M)+p3(数据盘)`；完成后以后所有 OTA 都无痛保数据。
2. **同一时间只能开启一套透明代理**：`honk`、`daede`（`dae`/`daed` 之间也互斥）、`clashoo` 三选一，且把 `10.7.0.1`（SideStore Loopback）加入直连/绕过列表。
3. **不要修改 `configs/n5105.config` 里的 `CONFIG_TARGET_KERNEL_PARTSIZE` 和 `CONFIG_TARGET_ROOTFS_PARTSIZE`**：一旦线上开始使用 `p3` 数据盘，保持这两个值永久固定才能确保 `sysupgrade` 不越界。
4. **上游 `kenzok8` 依赖核对**：如果某次 `kenzok8` 新版新增了依赖，Stage 2 的 `make image` 会在日志里明确提示缺哪个包，把它加进 `configs/n5105.config` 即可。
5. **保持精简的 `ap_modem` 替代方案**：原 iStoreOS 的 `ap_modem` 本质只是在 `eth0` 上额外配一个静态 `192.168.1.110/24` 接口（`vap_wan`）并放进 `wan` 防火墙区域，用 ImmortalWrt 原生网络配置即可，无需额外插件。
