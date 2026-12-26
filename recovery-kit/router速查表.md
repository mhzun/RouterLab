# 路由器 King 操作速查表

> 管理页:[http://10.27.78.1](http://10.27.78.1) · SSH 免密:`ssh router`(2026-11-21 已配置 RSA 密钥)

## 日常操作(在这台电脑的 Git Bash 里运行)

| 想做什么 | 命令 |
|---|---|
| 登录路由器 | `ssh router` |
| 重启路由器 | `ssh router 'reboot'` |
| 只重启 WAN(改网络配置后) | `ssh router 'ifup wan'` |
| 实时 CPU/进程 | `ssh router 'top'`(按 Ctrl+C 退出) |
| 最近日志 | `ssh router 'logread \| tail -30'` |
| WAN 口累计流量 | `ssh router 'ifstatus wan \| grep route'` |
| 开机自定义脚本 | `ssh router 'cat /etc/rc.local'` |

## WAN MAC 伪装现状(2026-11-21 确认,未改动)

- 配置位置:`/etc/config/network` 的 `wan` 段(**LuCI 界面里找不到是正常的**——你这版 snapshot 固件隐藏了这个字段)
- 当前:`macaddr <WAN-MAC-REDACTED>` + `hostname <HOSTNAME-REDACTED>` + `vendorclass MSFT 5.0`(伪装成 iQOO 手机直连)
- 若以后要换 MAC,喊我改,需要同时更新 `clientid`(=01+新MAC去冒号)保持伪装一致

## 2026-11-21 性能修复(勿动)

`/etc/rc.local` 里的 4 行 IRQ/RPS 配置解决了「下载时管理页卡死」问题:
cpu1 扛 WAN 转发、cpu0 留给系统/LuCI、cpu2/3 扛 WiFi DMA。删掉会回到单核饱和状态。

## 2026-11-21 新增的 LuCI 页面(固件原生没有,自建)

- **网络 → WAN 伪装设置**:直接改 MAC / DHCP 主机名 / ClientID / VendorClass(固件的 LuCI 把该字段删了,这是自建页面)
- **系统 → 自定义命令**:5 个预置命令按钮(在线设备/网络状态/磁盘内存/日志/DNS 测试);固件把执行引擎裁掉了,已用 JS 视图重写修复
- 想增删命令:`ssh router` 编辑 `/etc/config/luci_commands`,照 `config command` 段式样追加,刷新页面生效

## 固件重编(Kali VM,/home/kali/openwrt-build/openwrt,SSH kali@192.168.3.128)✅ 已交付

- 新固件已编译并放到 `G:\File\Project\路由器\firmware\`(factory.img 15.99MB / sysupgrade.tar 13.60MB,SHA256 已校验),旧 2026-11-15 镜像在 `firmware\backup-20261115\`
- 新增内核能力:`CONFIG_SWAP=y`+`CONFIG_PROC_SWAPS=y`(zram 复活)+ NFQUEUE 全套;**注意根开关 `CONFIG_KERNEL_SWAP` 必须在根 .config 里设 y,只改 subtarget config 会被覆盖**
- 新增烤入包:`luci-app-wifischedule`、`luci-app-wol`
- `files/` 定制集烤入:自建三页面 + menu.d + acl.d + luci_commands(**7 个按钮,含"校园网屏蔽 - 开启/关闭"两个开关**)+ rc.local(IRQ+zram)+ TTL nft + sysctl + luci/argon/ksmbd/system 配置 + 幂等 uci-defaults
- **发布版不含任何个人数据**(八项泄漏 grep 全 0):出厂 SSID `KING`/`<WIFI-KEY-REDACTED>`、LAN 10.27.78.1/24、WAN 纯 DHCP 无伪装、crontab 仅 NTP
- 个人数据唯一去处 = oneclick.cmd"个人配置区"(MAC/hostname/clientid/SSID/WiFi密码/定时开关 $P_SCHEDULE)
- NTP 校时:每日 12:30 一次(避开 23:30-06:30 断网时段,零失败连接)

## WiFi 定时开关规律(2026-11-21 确认,手写 cron 实现,勿动)

- **周日晚~周四晚**:23:30 关 → 次日早 06:30 开(`30 23 * * 1,2,3,4,0 /sbin/wifi down` + `30 6 * * 2,3,4,5,1 /sbin/wifi up`)
- **周五、周六晚**:不关,通宵开
- 每周日 04:00 整机自动重启;每 6 小时同步一次 NTP 时间
- **不要启用 LuCI → 系统 → 定时开关 WiFi(wifi_schedule 插件)**:它的"开/关时段"模型表达不了跨天窗口(周五早开→周末通宵→周日晚关),启用后会生成自己的 cron 与手写 cron 叠加,周末夜里 WiFi 也会被关掉

## 2026-11-21 优化与备份

- `network.globals.packet_steering='0'` + packet_steering 服务已禁用(防止网络重启后 IRQ/RPS 调优被覆盖、网速回落;注意这个开关在 network 配置里,不在独立的 globals 文件)
- nlbwmon netlink 缓冲 512KB→2MB(修 BT 高峰期统计丢失报错)
- ~~zram~~ **不可用**:Siflower 内核没编译 swap 支持(swapon exit 255),内存 OOM 风险只能靠"下载别开太多"缓解
- 备份:`/mnt/sda1/king-backup-20261121.tar.gz`(含 /etc + 全部自建文件),电脑副本在 workspace `router-backup/`;自建页面已加入 `/etc/sysupgrade.conf`(刷机保留设置时会带上)

## 已知限制(与校园网防检测的取舍)

- **不要开 flow offloading**(LuCI → 防火墙 → 常规设置里的开关):会绕过 TTL set 64 规则,防检测失效
- 单个 TCP 流转发上限约 100Mbps(单核扛满),BT 多连接请限制连接数
- WiFi 当前 5GHz ch36/HT40(11n,300Mbps 封顶);驱动实测无 VHT/HE 能力段,WiFi5/WiFi6 属于硬件+驱动限制,**无法解锁**
- 固件无 opkg 数据库(全编译进镜像),第三方软件包装不了
- USB 存储(120GB,/mnt/sda1)+ SMB 共享已在运行
