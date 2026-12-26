# RouterLab

路由器（OpenWrt / GL-SFT1200）刷机、主题与校园网实测笔记。

- `01-OpenWrt前端配置无效排查.md`
- `02-GL-SFT1200刷社区固件与主题.md`
- `03-降低校园网检测的措施与实测.md`
- `04-错误与反思.md`
- `Aurora Openwrt/` — OpenWrt 25.12.6 Aurora 编译与刷机指南

私钥、证书、固件镜像、刷机日志与 MAC 改写脚本按安全策略排除。

MIT License

## 脱敏说明
仓库内 WiFi 密码、MAC 地址（WAN/电脑/设备）、clientid、主机名、WAN IP 均以 `<...-REDACTED>` 占位符呈现；真实值仅保留在本机工作副本（git skip-worktree 锁定），不会推送。出厂/当前密码区分：出厂 KING = 占位符 A，当前 5G KING = 占位符 B。
