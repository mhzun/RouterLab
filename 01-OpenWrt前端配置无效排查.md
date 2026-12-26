# OpenWrt 前端修改配置无效 —— 排查手册

> 适用：GL-SFT1200 / OpenWrt 25.12-SNAPSHOT (apk-tools 3) / LuCI + argon
> 来源：2026-11-10 至 11-14 的实际排障记录

---

## 一、先分清「三层」，不要一上来就怀疑固件

配置改了不生效，绝大多数是下面三层之一，**顺序从上往下查**：

```
① 配置层   uci 有没有真正写进 /etc/config
      ↓
② 服务层   对应守护进程有没有重新加载新配置
      ↓
③ 前端层   LuCI 有没有重新读取（缓存/版本迁移）
```

---

## 二、配置层

### 2.1 只 `uci set` 没 `uci commit`

最常见的错。

```sh
uci set network.lan.ipaddr='10.27.78.1/24'
uci commit network          # ← 少了这句，写入只在内存里
```

判断方法：

```sh
uci changes network          # 有输出 = 有未提交的改动
```

**空输出 = 已全部提交。**

### 2.2 overlay 损坏（本机踩过）

现象：改完配置、`uci commit` 也执行了，**重启后全部回到旧值**。

原因：这台机器的 overlay 是 UBIFS，曾经因为装 OpenClash 写坏过一个目录项（`clash`），
导致 `/overlay` 挂载异常，写入被静默丢弃。

检查：

```sh
mount | grep overlay          # 应看到 overlayfs:/overlay ... rw
df -h /overlay                # 有可用空间（本机 98.3M / 剩 88.8M）
ubinfo -a | head -20          # 看 bad PEB / corrupt 计数
dmesg | grep -iE 'ubi|ubifs'   # 有无 I/O error
```

判断：**commit 成功但重启丢失 → 一定是存储层问题，不是 uci 问题。**

### 2.3 配置文件被别的备份覆盖

本机真实事故：回滚 DNS 时执行

```sh
cp /root/dhcp.bak3 /etc/config/dhcp
```

结果把**之后加的 33 条域名屏蔽规则一起冲掉了**（因为 bak3 是加规则之前的状态）。

**教训：回滚前先 `diff` 一下，看清楚会丢什么。**

```sh
diff /etc/config/dhcp /root/dhcp.bak3
```

---

## 三、服务层

### 3.1 改完配置没重启对应服务

| 改了哪 | 要重启什么 |
|---|---|
| `/etc/config/network` | `/etc/init.d/network restart`（会断几秒） |
| `/etc/config/dhcp`（dnsmasq） | `/etc/init.d/dnsmasq restart` |
| `/etc/config/wireless` | `wifi reload` |
| `/etc/config/firewall` | `fw4 reload` |
| `/etc/config/uhttpd` | `/etc/init.d/uhttpd restart` |
| `/etc/config/system`（NTP） | `/etc/init.d/sysntpd restart` |
| `/etc/config/system`（log_size） | `/etc/init.d/log restart` |

### 3.2 `fw4 reload` 不会删掉已存在的自定义 chain

**本机实测**：删掉 `/etc/nftables.d/20-bwmon.nft` 后执行 `fw4 reload`，
`nft list chain inet fw4 bwmon_out` **仍然能列出这个 chain**。

必须用：

```sh
fw4 restart        # 完全重建规则集
```

或者手工删：

```sh
nft delete chain inet fw4 bwmon_out
```

**`reload` 是增量，`restart` 才是重建。**

### 3.3 dnsmasq 的缓存会掩盖配置变更

改完 `server=` 后，旧答案还在缓存里。

```sh
killall -HUP dnsmasq          # 只重读配置，不清缓存
/etc/init.d/dnsmasq restart   # 清缓存
```

注意：**重启 dnsmasq 会顺带触发 WAN 的 udhcpc 探测**，日志里会出现

```
udhcpc: started, v1.37.0
udhcpc: broadcasting discover
udhcpc: no lease, failing
```

**这是正常现象，不影响 WAN 已有的 IP。**

### 3.4 `ifup`/`ifdown` 与 `network restart` 的区别

| 命令 | 影响范围 | 耗时 |
|---|---|---|
| `ifup wan` | 只重起 wan | 几秒，LAN/SSH 不断 |
| `/etc/init.d/network restart` | 全部接口 | 30~45 秒，LAN 会断 |

本机实测：`network restart` 后 **42 秒**恢复。

---

## 四、前端层（LuCI）

### 4.1 LuCI 页面缓存

改完配置后页面不刷新，先试：

- **Ctrl + F5** 强制刷新
- 或清浏览器缓存
- 或直接 `curl` 验证后端：

```sh
curl -s -o /dev/null -w '%{http_code}\n' http://10.27.78.1/
```

### 4.2 前端菜单不出现新装的插件

重启这两个：

```sh
/etc/init.d/rpcd restart
/etc/init.d/uhttpd restart
```

LuCI 的菜单来自 `/usr/share/luci/menu.d/*.json`，ACL 来自 `/usr/share/rpcd/acl.d/*.json`。
新装的应用只有在 rpcd 重载后才会被识别。

### 4.3 **25.12 移除了 Lua 运行时（重大变更）**

装 `luci-app-vnstat2` 时报：

```
luci-lua-runtime (no such package)
required by: luci-app-vnstat2-...apk
```

**原因**：OpenWrt 25.12 把 LuCI 全面迁移到 **ucode + JS**，
`luci-lua-runtime` 不再提供。

**后果**：所有仍用 Lua 写的旧 `luci-app-*` **一律装不上**。

判断一个插件能不能装：看它是否依赖 `luci-lua-runtime` / `luci-compat`。

### 4.4 装插件失败时先看「缺什么」

```
ERROR: unable to select packages:
  ttyd (no such package):
    required by: luci-app-ttyd[...]
```

两种含义完全不同：

| 报错 | 真实原因 |
|---|---|
| `xxx (no such package)` 但 xxx 确实在源里 | **apk 索引没更新成功**，本地元数据缺失 |
| `xxx (no such package)` 且源里真的没有 | 该平台没有这个包 |

本机 `apk update` **永远失败**（见第五节），所以永远是第一种。

### 4.5 `--force-broken-world` 会污染 world 文件

本机事故：

```sh
apk add --allow-untrusted --force-broken-world /tmp/nlbwmon.apk
```

包没装上，但 **`nlbwmon` 被写进了 `/etc/apk/world`**，导致之后**任何 apk 操作全失败**：

```
ERROR: unable to select packages:
  nlbwmon (no such package):
    required by: world[nlbwmon><Q1L9...]
```

修复：

```sh
sed -i '/nlbwmon/d' /etc/apk/world
```

**结论：不要用 `--force-broken-world`。** 它不会真的帮你绕过依赖，只会留个坑。

---

## 五、这台机器特有的环境陷阱

### 5.1 `apk update` 永远失败

```
ERROR: wget: exited with error 4
WARNING: ... packages.adb: unexpected end of file
```

**根因**：内置 `wget 1.25.0` 走 OpenSSL 后端，与 Fastly CDN 的 TLS 握手不兼容。
同一个 URL 用 `curl 8.23.0`（mbedTLS）访问 **HTTP 200 正常**。

**所以装包只能走**：

```sh
curl -sSL -o /tmp/x.apk 'https://downloads.openwrt.org/.../xxx.apk'
apk add --allow-untrusted /tmp/x.apk
```

**并且严禁写 for 循环重试** —— 高频失败请求会被校园网判为代理行为（本机被封过两次）。

### 5.2 BusyBox 缺少的命令

| 命令 | 状态 | 替代 |
|---|---|---|
| `nohup` | ❌ 不存在 | `setsid` 或 `( ... ) &` |
| `base64` | ❌ 不存在 | 改用 `cat <<'EOF'` |
| `grep -o` | ❌ 不支持 | 用 `sed` 的 `s/.../\1/p` |
| `tcpdump` | ❌ 未安装 | 无替代（只能用 conntrack） |
| `lsof` / `ss` | ❌ | 读 `/proc/net/nf_conntrack` |
| `time` | ⚠️ 有限 | 用 `date` 差值 |

### 5.3 `siflower` 平台没有官方 target

**所有 `kmod-*` 包都下载不到。**

本机 `world` 里虽然有 `kmod-nf-conntrack` 之类的条目（是随固件预装的），
但**源里没有 siflower 的 kmod 索引**，所以任何新 kmod 都装不上。

直接后果：
- `nlbwmon` ❌（需要 `kmod-nf-conntrack-netlink`）
- `samba4` / `ksmbd` ❌（需要 `kmod-fs-vfat` / `kmod-fs-ext4`）
- UA3F ❌（需要 NFQUEUE 内核功能，本机连 `nft ... queue` 都不支持）

### 5.4 驱动能力受限

```sh
nft add rule ... queue num 0
# Error: Could not process rule: No such file or directory
```

```
$ cat /proc/net/netfilter/nfnetlink_queue
NFQUEUE 未注册
```

**内核编译时就没开 `CONFIG_NETFILTER_NETLINK_QUEUE`。靠配置补不回来。**

同类问题：
- `iwinfo phy1-ap0 scan` 输出为空 → 无法自动选信道
- `iw dev phy1-ap0 station dump` 恒为 0 → 无线关联数不可信
- 5G 只有 HT20/HT40，**无 VHT** → 最高 300Mbps

---

## 六、通用排查清单（照着做）

```sh
# 1. 配置真的提交了吗
uci changes

# 2. 配置真的写进文件了吗
cat /etc/config/<相关文件>

# 3. 生成的运行时配置对不对
cat /var/etc/dnsmasq.conf.*
nft list ruleset | grep <关键字>
cat /tmp/resolv.conf.d/resolv.conf.auto

# 4. 服务真的重载了吗
/etc/init.d/<服务> restart
pgrep -f <服务>

# 5. 生效结果对不对
ip -4 addr
ip route
logread | tail -20

# 6. 前端
Ctrl+F5
/etc/init.d/rpcd restart; /etc/init.d/uhttpd restart
```

---

## 七、几个反直觉的点

1. **`df -h /rom` 显示 100% 是正常的**，squashfs 只读挂载点固定大小，不代表没空间。
2. **`iwinfo` 显示 `Tx-Power: 20 dBm` 但 uci 里是 13** —— `iwinfo` 报的是驱动上限。
3. **LuCI 显示「wan6 已连接」不代表能上网** —— 接口有 `fe80::` 链路本地地址就会显示 up，
   但没有全局地址、没有 `default` 路由，实际出不了网。
4. **`ps | grep xxx` 会匹配到自己这条命令**，改用 `ps | grep '[x]xx'`。
5. **`nft -a list chain` 的输出里 `comment "名字"` 是抓取每条规则计数的唯一办法。**

---

## 附：本机当前关键参数（排障基准）

```
管理地址   http://10.27.78.1     root / Sft#2026@King
LAN        10.27.78.1/24         br-lan (lan1, lan2)
DHCP 池    10.27.78.100 ~ 249    lease 12h
WAN        dhcp, 见 ip -4 addr
DNS        学校 10.1.1.10 / 210.38.32.2, cache 8192, filter_aaaa=1
NTP        每天 12:30 同步一次
定时重启   每周日 04:00
日志       512KB, logqueries 已关闭
uhttpd     仅监听 10.27.78.1:80
```