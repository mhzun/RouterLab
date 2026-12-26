# recovery-kit — 路由器恢复工具包(2026-11-22 由上一会话 AI 整理)

用途:U-Boot 刷回旧固件(factory-20261115.img)后,overlay 被出厂化,按主交接文档 §6 的顺序从这里取文件恢复。

## 目录结构

```
recovery-kit/
├── king16/                      ← 从 king16 sysupgrade.tar 解包出的固件定制文件(出厂净化版,零个人数据)
│   ├── etc/config/…             14 个配置(含 7 命令 luci_commands、33 条屏蔽的 dhcp、出厂 wireless KING/<WIFI-KEY-REDACTED>)
│   ├── etc/crontabs/root        出厂 crontab(仅 NTP 每日 12:30)
│   ├── etc/nftables.d/10-ttl.nft   TTL=64 改写规则(防检测,双向)
│   ├── etc/rc.local             IRQ 分配 + zram 启动
│   ├── etc/init.d/ua2f 等       UA2F 服务(出厂 enabled=0)
│   ├── etc/uci-defaults/        80-ua2f / 99_gl-sft1200-wifi / 50-root-passwd
│   ├── usr/share/luci/menu.d/   5 个自建页面的菜单(luci-app-{wanmasking,commands,wifitimer,ua2f,argon-config}.json)
│   ├── usr/share/rpcd/acl.d/    5 个自建页面的 ACL
│   └── www/luci-static/resources/view/
│       ├── network/wanmasking.js     「WAN 伪装设置」页
│       ├── system/commands.js        「自定义命令」页(重写的执行引擎)
│       ├── wifitimer.js              「WiFi 定时开关」页
│       ├── ua2f.js                   「UA2F」页
│       ├── argon-config.js           「Argon Config」页
│       └── status/include/60_wifi.js ← 概览"断开连接"补丁版(reason 3 + 60 秒封禁)
├── king16-custom-files.tar.gz   上面 king16/ 的原始打包
├── user-final-config/           用户刷机前的个人最终态(含隐私,勿发布)
│   ├── cfg-wireless             5G SSID KING / 密码 <WIFI-KEY-REDACTED>,2.4G radio0 禁用(必须保持禁用!)
│   ├── cfg-network              WAN 伪装四件套:MAC <WAN-MAC-REDACTED> / <HOSTNAME-REDACTED> / clientid / vendorclass + LAN 10.27.78.1
│   ├── cfg-dhcp                 DHCP + 33 条域名屏蔽(list server)
│   ├── 10-ttl.nft / rc.local / sysctl.conf / ksmbd / fstab …
│   ├── luci_commands            ⚠️ 5 命令旧版采集;**恢复时用 king16/etc/config/luci_commands(7 命令,含两个屏蔽开关)为准**
│   └── crontab-root-FINAL.txt   用户定时定稿:NTP 每日 12:30 + 周日~周四 23:30 关/06:30 开 + 每周日 04:00 重启
├── scripts/
│   ├── fix_irq3.sh              IRQ 终版:eth0 IRQ 钉 cpu1 + RPS=0(吞吐修复)
│   ├── persist_irq.sh           把 IRQ 配置持久化进 rc.local
│   └── optimize.sh              packet_steering=0 / nlbwmon 2MB / zram / 备份打包(在旧固件上跑)
└── router速查表.md              日常操作速查(SSH 命令、伪装现状、定时规律)
```

## 关键提醒

1. **旧固件上没有 zram/swap**(旧内核未编译 CONFIG_SWAP),`optimize.sh` 里的 zram 段在旧固件上会失败,跳过即可,其余段正常。
2. **自建页面在旧固件上的兼容性未经实测**(旧固件同为 25.12 snapshot + argon,理论兼容);装完必须浏览器实测,并清理 `/tmp/luci-indexcache.*` + 退出重登 + 清浏览器 sessionStorage。
3. `60_wifi.js` 是覆盖 Luci 原生文件的补丁,装回时覆盖旧固件同路径文件即可(Ctrl+F5 强刷浏览器生效)。
4. 一切操作遵守主交接文档 §2 的防检测纪律:不碰 MAC/TTL 伪装值,不写重试循环,不做批量探测。
