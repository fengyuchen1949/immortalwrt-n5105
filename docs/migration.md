# 从 iStoreOS 25.12.6 迁移到自建 ImmortalWrt 25.12 指南

> [!WARNING]
> 当前 iStoreOS 磁盘（`nvme0n1`，128GB SM2263XT）的布局为：
> - `p1` (128MB, `/boot`)
> - `p2` (256MB, `/rom`)
> - `p3` (2GB, `/overlay`)
> - `p4` (116.9GB, `/ext_overlay` — **存放全部 Docker、HomeAssistant、`/docker/`、`/ext_overlay/upper/opt/open-box` 等数据**)
>
> **严禁直接往整块 `/dev/nvme0n1` 写镜像覆盖分区表而不做备份！**

---

## 第一步：完整备份原机器关键数据（到电脑或 NAS）

在原 iStoreOS 上打包并拷出（**不要传到公开 GitHub**）：

1. **系统配置与定时任务**
   ```sh
   tar czf /tmp/istoreos-etc-backup.tar.gz \
     /etc/config \
     /etc/crontabs \
     /etc/dropbear \
     /etc/vlmcsd \
     /root/.ssh 2>/dev/null
   ```
   （重点留存：`network`、`dhcp`（17 条静态租约）、`firewall`、`wireguard`/`wg0`、`lucky.daji`、`sidestore_loopback`、`vlmcsd`、`ap_modem`）
2. **业务数据（来自 `nvme0n1p4`）**
   - `/ext_overlay/Configs/HomeAssistant`（及 `_container-backup`）
   - `/docker/`（`freegame-watch`、`gc-stock-watch`、`github-daily-stars`、`lionkey-ota`、`mqtt-security-watch`、`napcat`、`vps-deal-watch` 等；可顺手清理 `*.removed_*`）
   - `/opt/open-box`（如果以后还打算保留做备用）与 `/opt/xkcptun`
   - 重要 Docker 容器的 `compose` 文件或启动参数记录（`docker inspect` 导出一份，升级后重建容器更干净；如需要直接保留 `flatnas`、`qinglong`、`qd`、`mosquitto`、`bark`、`libretv` 数据卷，请逐一备份对应 volume/bind mount）

---

## 第二步：准备新分区布局（只需做这一次）

建议目标布局（与 `configs/n5105.config` 严格一致）：

- `nvme0n1p1`：`128 MB`（FAT，`/boot`，UEFI/GRUB）
- `nvme0n1p2`：`1024 MB`（SquashFS + Overlay，系统根分区）
- `nvme0n1p3`：剩余约 `118 GB`（`ext4`，按 **UUID** 挂载到 `/mnt/data`）

操作方式（推荐用 U 盘启动盘进 PE / Ubuntu Live / ImmortalWrt 临时 U 盘）：
1. 把 `immortalwrt-x86-64-generic-squashfs-combined-efi.img.gz` 解压并 `dd` 写入 `/dev/nvme0n1`。
2. 用 `sgdisk -e /dev/nvme0n1` 修复 GPT 备份表到磁盘末尾。
3. 用 `parted /dev/nvme0n1` 或 `fdisk /dev/nvme0n1` 在 `p2` 之后新建 `p3` 占满剩余空间，并执行 `mkfs.ext4 -L data /dev/nvme0n1p3`。
4. 记下 `blkid /dev/nvme0n1p3` 输出的 `UUID`。

---

## 第三步：首刷启动与恢复基础业务

1. 拔掉 U 盘，UEFI 启动进入新 ImmortalWrt（默认 `192.168.1.1`）。
2. **不要直接整包导入 iStoreOS 的 `sysupgrade` 备份！** 手动参考备份的文本恢复：
   - LAN IP 改回 `192.168.2.1/24`、PPPoE 拨号、IPv6、17 条 DHCP 静态租约
   - 访问光猫的 `vap_wan`：在 `eth0` 上新建静态接口 `192.168.1.110/24`（不设默认网关），加入 `wan` 防火墙区域（替代原 `ap_modem`）
   - WireGuard `wg0`（`10.200.200.1/24`，UDP `51820`）加入 `lan` 区域
   - `sidestore_loopback`（已内置，确认启用，`10.7.0.1`、`br-lan` + `wg0`）
3. 挂载 `/mnt/data`（必须用 UUID）：
   在 LuCI → 系统 → 挂载点（或 `/etc/config/fstab`）将 `nvme0n1p3` 的 UUID 挂载到 `/mnt/data` 并启用。
4. 恢复数据到 `/mnt/data/`：
   - `/mnt/data/docker`（在 Docker 设置里把 `data_root` 指向 `/mnt/data/docker`）
   - `/mnt/data/docker-apps`（原 `/docker/` 下的各项目目录；相应修改 crontab 路径）
   - `/mnt/data/Configs/HomeAssistant`
   - `/mnt/data/backups`（给 `mywrt-ota` 升级前自动备份使用）
5. 按需恢复 `lucky` 配置、`vlmcsd` 和 `crontab`（`lan-wake`、`napcat`、`mqtt-security-watch`）。
6. **只启用一套透明代理**（例如 `openwrt-clashoo` + `openwrt-tower`），并将 `10.7.0.1` 加入直连/绕过列表。

---

## 以后每一次升级

完成上述一次性迁移后，以后官方发 `v25.12.x` 新版本：
1. GitHub Actions 会自动编译发布新 Release。
2. 你只需在 **LuCI → 系统 → 在线更新**（或 SSH 执行 `mywrt-ota upgrade`）点一下，就会自动校验、备份配置、原地刷写 `p1`/`p2`，**`p3`（`/mnt/data`）里的所有 Docker 和数据纹丝不动**。
