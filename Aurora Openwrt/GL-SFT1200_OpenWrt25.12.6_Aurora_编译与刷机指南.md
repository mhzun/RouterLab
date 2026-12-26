# GL.iNet GL-SFT1200 (Opal) — OpenWrt 25.12.6 纯净官方 + Aurora 主题 v1.4.0

从**官方 OpenWrt v25.12.6** 出发，为 GL.iNet GL-SFT1200（矽昌 SF19A28 / SF19A2890）移植设备支持并内置 **Aurora 主题 v1.4.0** 的完整编译环境与固件产物。

- 编译机：`192.168.3.128`（Kali GNU/Linux 2026.1，8 核 / 19 GB 内存 / 79 GB 磁盘）
- 源码树：`/home/kali/ow-upstream`，git 分支 `feature/gl-sft1200-aurora`，提交 `beb9038`，标签 `v25.12.6-sft1200-aurora`
- 编译用户：`kali`（**不可用 root**，见「六、踩过的坑」）
- 目标：`siflower/sf19a2890` → `glinet_gl-sft1200`，mipsel_24kc_24kf，musl，squashfs + UBI/NAND
- 固件自报版本：`DISTRIB_RELEASE='25.12.6'`，`DISTRIB_DESCRIPTION='OpenWrt 25.12.6 r33311-981c978eff'`
- **base MAC 已在 DTS 里写死为 `02:00:00:00:00:00`**（校园网 MAC 认证用，换法见「USB与MAC改写说明.md」）

---

## 一、交付产物（`firmware/` 目录）

| 文件 | 大小 | SHA256 |
|---|---|---|
| `openwrt-25.12.6-siflower-sf19a2890-glinet_gl-sft1200-squashfs-sysupgrade.tar` | 19.6 MB | `0d1cbe90c12659d4bd3daa87c332ba0eb3beff4a962eeca688909332eb6b8610` |
| `openwrt-25.12.6-siflower-sf19a2890-glinet_gl-sft1200-squashfs-factory.img` | 22.2 MB | `1c54b145ddf3bb897abd36b5a236c50f57a1ae17c8651ced52aff13db9fb0c4e` |
| `luci-theme-aurora-1.4.0-r20260920.apk` | 185 KB | `a4abdf5644bbfe87ea82f81f192ba2063626cd0a0f7f016c67c6378729d5c9b5` |
| `openwrt-25.12.6-...-glinet_gl-sft1200.manifest` | 9.6 KB | 包清单（334 个包） |
| `version.buildinfo` | 18 B | `r33311-981c978eff` |
| `SHA256SUMS` | — | 上述校验值 |

镜像内已核验：
- Aurora 主题 `/www/luci-static/aurora`（416 KB）+ `menu-aurora.js` / `router-aurora.js`，首启脚本 `/etc/uci-defaults/30_luci-theme-aurora` 自动写入 `luci.themes.Aurora=/luci-static/aurora`
- 回退主题 `/www/luci-static/bootstrap`（含 bootstrap-dark / bootstrap-light）
- 简体中文语言包 `/usr/lib/lua/luci/i18n/*.zh-cn.lmo`
- 矽昌 WiFi 驱动 `startcore.ko` / `sf16a18_rf.ko` / `sf16a18_fmac.ko`（6.12.112）+ 射频固件 ini/bin
- MaxLinear GSW1xx 交换机驱动（`CONFIG_NET_DSA_MXL_GSW1XX=y`，已编入内核）、`intel-xway.ko`（GSW150 PHY）
- 板级逻辑：`/etc/board.d/02_network` 的 `glinet,gl-sft1200` LAN/WAN 划分、`/lib/upgrade/platform.sh` 的 NAND 升级流程
- **无任何个人信息残留**（旧版的 MAC / 密码 / 手机名等一律未带入；"vivo"、"king" 的命中经核查为 CA 证书、usb.ids、busybox 二进制与英文单词误报）

---

## 二、官方 25.12.6 到底缺什么（本次移植的核心结论）

官方 v25.12.6 **已经有** `target/linux/siflower` 平台（SF19A2890 SoC），但只支持 Siflower 自家 EVB 评估板。要编出能用的 GL-SFT1200 固件，官方树缺三样：

1. **GL-SFT1200 板级设备**：DTS、镜像 profile（128 MB NAND → `factory.img` + `sysupgrade.tar`）、LAN/WAN 划分、NAND 升级脚本。
2. **矽昌 WiFi 驱动**：官方树完全没有 `sf_smac`（startcore / sf16a18_rf / sf16a18_fmac）。
3. **交换芯片驱动**：该机的 GSW140/GSW150 交换机需要 MaxLinear GSW1xx DSA 驱动。官方 25.12.6 内核（6.12.112 + OpenWrt 的 6.18/6.19 backport）只保留了 Lantiq XRX200/XRX300 的 `lantiq_gswip`，**没有** `maxlinear,gsw140` 的支持 —— 这部分只能从社区 fork 引入。

因此本次移植在官方 tag 之上净增 **362 个文件 / 450586 行**（其中绝大部分是 DSA 补丁集与 Aurora 主题的打包资源），核心改动：

| 类别 | 内容 |
|---|---|
| 设备 DTS | `dts/sf19a2890.dtsi`、`dts/sf19a2890_glinet_gl-sft1200.dts`（双频 WiFi、GDMA、iramrst 等）+ **`&gmac` 上写死 base MAC `02:00:00:00:00:00`**（校园网 MAC 认证，见下） |
| 镜像 profile | `image/sf19a2890.mk` 新增 `Device/glinet_gl-sft1200`（`IMAGE_SIZE=122880k`、`BLOCKSIZE=128k`、`PAGESIZE=2048`） |
| 目标属性 / 配置 | `sf19a2890/target.mk`（`FEATURES += nand small_flash`）、`sf19a2890/config-6.12`（DMA/HNAT/I2C/UBI/UBIFS/PL330 等）、`generic/config-6.12`（启用 GSW1xx 与 ZRAM/NFQUEUE） |
| 板级脚本 | `base-files/etc/board.d/02_network`、`base-files/lib/upgrade/platform.sh`、`base-files/etc/uci-defaults/99_gl-sft1200-wifi` |
| 驱动文件 | `files-6.12/.../dwmac-sf19a2890.c`（HNAT 接入）、`dwmac-sf19a2890-hnat.c/.h`、`reset-sf19a2890-periph.c`（GDMA 非安全态 tie-off） |
| 内核补丁（板级） | 16 个：`021/022/023/025`（FCS strip、tc_setup、HNAT 卸载、RX checksum）+ `030–040`（stmmac 6.14/7.x 优化）+ `912`（GL-SFT1200 GSW150 变体识别） |
| 内核补丁（通用） | **43 个 backport-6.12 + 5 个 pending-6.12**：lantiq_gswip 6.18/6.19 系列（644–686，含"移入专属目录"与 **MaxLinear GSW1xx 驱动**）、GSW150 支持、802.1Q tagger 等 |
| kmod 定义 | `package/kernel/linux/modules/netdevices.mk` 增加 `kmod-dsa-lantiq-gswip-common`、`kmod-dsa-mxl-gsw1xx` |
| WiFi 驱动 | `package/kernel/sf_smac`（9.5 MB，含 GL-SFT1200 单 PA/LNA 射频表） |
| 主题 | `package/luci-theme-aurora` = Aurora v1.4.0（GitHub `eamonxg/luci-theme-aurora` tag `v1.4.0`） |

> 补丁来源：社区 fork `kjansik/openwrt-for-sft1200`（Codeberg）。官方 25.12.6 自带的 17 个 siflower 补丁与该 fork **完全一致**，移植的 48 个为 fork 独有且编号无冲突；`783-01` 采用 fork 版本以匹配"驱动移入 `drivers/net/dsa/lantiq/`"后的上下文。

### base MAC 写死（校园网 MAC 认证用）

该机出厂 MAC 存在 NAND `factory` 分区偏移 0（设备树 nvmem 单元 `macaddr_factory_0`），**运行时改不了源头**。因此本版在板级 DTS 的 `&gmac` 上直接写死：

```dts
&gmac {
    nvmem-cells = <&macaddr_factory_0>, <&rgmii_delay_factory_b2>;
    nvmem-cell-names = "mac-address", "rgmii-delay";
    /* base-mac (campus MAC auth): edit this line to change the whole chain --
     * GMAC=base, switch ports derive base+N (wan=+0, lan1=+1, lan2=+2, cpu=+5)
     */
    mac-address = [02 00 00 00 00 00];
};
```

依据（均已在源码里核实）：
- `net/core/of_net.c` 的 `of_get_mac_address()` **先查 `"mac-address"` 属性，查到就返回并跳过 nvmem 路径** → 属性覆盖工厂分区值；
- `drivers/net/ethernet/stmicro/stmmac/stmmac_platform.c:431` 正是用 `of_get_mac_address(np, mac)` 给 GMAC（CPU 口）取址 → base 生效；
- 编译出的 DTB 已验证带属性：`soc/ethernet@10800000  mac-address = 02:00:00:00:00:00`。

换 MAC：在编译机上一条命令，改完自动增量重编（约 5-12 分钟，只重编内核 DT + 镜像）。

```bash
ssh -i ~/.ssh/router_king_rsa root@192.168.3.128
/root/set-base-mac.sh AA:BB:CC:DD:EE:FF      # 脚本也随交付提供 set-base-mac.sh
```

各口 MAC 预期（以设备上 `ip link show` 实测为准）：
GMAC/CPU = `base`，交换芯片 `wan = base+0`（**校园网认证看的就是它**）、`lan1 = base+1`、`lan2 = base+2`、`cpu = base+5`。

> 无线侧的 MAC 不受这段 DTS 影响（`sf_smac` 走自己的 ini），要改无线 MAC 用 `USB与MAC改写说明.md` 里的方案。

### 有意**未**携带的旧版内容

按「纯净官方」要求，本版不含上一版固件里的个性化内容：king 品牌标识与 `files/` 覆盖、`ua2f` 私有包、Argon 主题、openclash/mihomo 等第三方包。LuCI 只保留官方组件（含 `luci-theme-bootstrap` 作回退主题）与简体中文语言包。

---

## 三、配置要点

```
CONFIG_TARGET_siflower=y
CONFIG_TARGET_siflower_sf19a2890=y
CONFIG_TARGET_siflower_sf19a2890_DEVICE_glinet_gl-sft1200=y
CONFIG_TARGET_ARCH_PACKAGES="mipsel_24kc_24kf"
CONFIG_PACKAGE_luci=y             CONFIG_PACKAGE_luci-base=y
CONFIG_PACKAGE_luci-mod-status=y  CONFIG_PACKAGE_luci-theme-bootstrap=y
CONFIG_PACKAGE_luci-theme-aurora=y    CONFIG_LUCI_LANG_zh_Hans=y
CONFIG_PACKAGE_kmod-sf_smac=y     CONFIG_PACKAGE_wpad-basic-mbedtls=y
CONFIG_PACKAGE_kmod-dsa-mxl-gsw1xx=y
```
内核：OpenWrt 25.12.6 → Linux **6.12.112**（与官方一致）。

Aurora 的 uci-defaults 只在**首次安装**（`PKG_UPGRADE != 1`）时写主题配置，所以从旧固件 sysupgrade 升级不会覆盖你已有的主题设置；若升级后想切到 Aurora，手动执行：

```bash
uci set luci.themes.Aurora=/luci-static/aurora
uci set luci.main.mediaurlbase=/luci-static/aurora
uci commit luci
/etc/init.d/uhttpd restart
```

---

## 四、刷机

### 4.1 从正在运行的 OpenWrt 升级（推荐）
```bash
# 路由器上先备份
sysupgrade -b /tmp/backup.tar.gz

# 上传并校验
cd /tmp
scp <你的电脑>:"G:\File\Project\路由器\Aurora Openwrt\firmware\openwrt-25.12.6-*-squashfs-sysupgrade.tar" .
sha256sum -c SHA256SUMS

# 保留配置升级
sysupgrade -u /tmp/openwrt-25.12.6-siflower-sf19a2890-glinet_gl-sft1200-squashfs-sysupgrade.tar
```

### 4.2 从 GL.iNet 原厂固件刷入
`factory.img` 需经 U-Boot recovery 写入 NAND，**会清空全部数据**，仅用于原厂固件首次转 OpenWrt。

### 4.3 升级后自检
```bash
cat /etc/openwrt_release          # 应显示 OpenWrt 25.12.6
ubus call system board             # 应显示 glinet_gl-sft1200
ip -br addr                         # br-lan 应有 lan1/lan2
uci show luci.themes                # 应有 Aurora=/luci-static/aurora
```

---

## 五、Aurora 出问题时切回 Bootstrap

```bash
uci set luci.themes.Bootstrap=/luci-static/bootstrap
uci delete luci.themes.Aurora
uci commit luci
/etc/init.d/uhttpd restart
```
也可在 LuCI 界面：系统 → 语言和风格 → 主题 → Bootstrap。系统自带的 `bootstrap-dark` / `bootstrap-light` 也可用。

---

## 六、踩过的坑（复现时注意）

1. **不能以 root 编译**：GNU tar 1.35 的 configure 明确拒绝 root（`you should not run configure as root`），会以 `ERROR: tools/tar failed to build` 报错。已改为用 `kali` 用户编译。
2. **feeds 目录结构**：`./scripts/feeds update -a` 会在 `feeds/<name>` 生成工作副本；手工只建 `feeds/<name>.git` 会导致 `package/feeds/` 为空。GitHub 在该机偶发 TLS reset，可用 `https://ghproxy.net/` 前缀兜底。
3. **包扫描缓存**：新增 `package/xxx` 后若 `feeds/luci/luci.mk` 当时还不存在，扫描会失败并被缓存，表现为"配置里没有这个包"。补齐 feeds 后需清理 `tmp/info/.files-packageinfo*` 并重跑 `make defconfig`。
4. **DSA 驱动布局**：官方 25.12.6 内核已把 Lantiq GSWIP 移到 `drivers/net/dsa/lantiq_gswip.c`（扁平），而 MaxLinear GSW1xx 驱动在 `drivers/net/dsa/lantiq/` 子目录，需配套搬入 648（移目录）与 679–686（新增 GSW1xx 驱动）整条补丁链。
5. **913/912 补丁上下文**：`912`（GL-SFT1200 GSW150 识别）依赖 644–686 之后的目录结构，必须与该系列一起搬入，否则补丁无法 apply。

---

## 七、编译机上保留的东西

| 路径 | 内容 |
|---|---|
| `/home/kali/ow-upstream/` | 本次官方 v25.12.6 + 移植 + Aurora 的源码树（git 提交 `6049365`，tag `v25.12.6-sft1200-aurora`），16 GB |
| `/home/kali/release/` | 本次固件产物与 SHA256SUMS |
| `/root/openwrt-backup/` | 旧 fork 树的 `.config`、`files/`、`package/`（argon/ua2f/sf_smac）、`target/linux/siflower`、`src.tar.gz`（源码 tarball）、上一版固件 `artifacts/king-*.img|tar` |
| `/home/kali/openwrt-build/openwrt/` | 旧 fork 源码树（已删 build_dir/staging_dir/tmp，源码与 .config 保留） |
| `/home/kali/build-logs/` | 本次全部构建日志（build4.log 为成功那次） |

复现命令：

```bash
ssh -i ~/.ssh/router_king_rsa root@192.168.3.128
su - kali
cd /home/kali/ow-upstream
make -j8            # 约 35 分钟（8 核，工具链已缓存时更快）
```
