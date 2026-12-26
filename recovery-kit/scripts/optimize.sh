#!/bin/sh
echo '=== 1. 禁用 packet_steering(防覆盖 IRQ 调优) ==='
uci set globals.globals.packet_steering='0'
uci commit globals
/etc/init.d/packet_steering disable 2>/dev/null
echo "globals.packet_steering = $(uci get globals.globals.packet_steering)"

echo ''
echo '=== 2. 启用 zram 32MB 压缩交换 ==='
if grep -q zram0 /proc/swaps 2>/dev/null; then
  echo "zram 已在用,跳过"
else
  echo 33554432 > /sys/block/zram0/disksize && echo "  disksize 32MB OK"
  mkswap /dev/zram0 >/dev/null 2>&1 && echo "  mkswap OK"
  swapon -p 5 /dev/zram0 && echo "  swapon OK"
fi
free | tail -1

echo ''
echo '=== 3. nlbwmon 缓冲 512KB -> 2MB ==='
uci set nlbwmon.@nlbwmon[0].netlink_buffer_size='2097152'
uci commit nlbwmon
/etc/init.d/nlbwmon restart >/dev/null 2>&1
echo "netlink_buffer_size = $(uci get nlbwmon.@nlbwmon[0].netlink_buffer_size)"

echo ''
echo '=== 4. rc.local 追加 zram 持久化 ==='
if ! grep -q zram /etc/rc.local; then
  sed -i '/^exit 0$/d' /etc/rc.local
  printf '%s\n' \
    '# zram 32MB swap (2026-11-21 添加)' \
    'if ! grep -q zram0 /proc/swaps; then echo 33554432 > /sys/block/zram0/disksize; mkswap /dev/zram0 2>/dev/null; swapon -p 5 /dev/zram0; fi' \
    'exit 0' >> /etc/rc.local
  echo "已追加"
else
  echo "已存在,跳过"
fi

echo ''
echo '=== 5. IRQ/RPS 现状复查(确认未被动过) ==='
echo "eth0 rps_cpus = $(cat /sys/class/net/eth0/queues/rx-0/rps_cpus) (期望 0)"
echo "irq35 affinity = $(cat /proc/irq/35/smp_affinity) (期望 2)"

echo ''
echo '=== 6. 把自建文件加入 sysupgrade 备份清单 ==='
for f in /usr/share/luci/menu.d/luci-app-wanmasking.json /usr/share/luci/menu.d/luci-app-commands.json /usr/share/rpcd/acl.d/luci-app-wanmasking.json /usr/share/rpcd/acl.d/luci-app-commands.json /www/luci-static/resources/view/network/wanmasking.js /www/luci-static/resources/view/system/commands.js; do
  grep -q "^$f\$" /etc/sysupgrade.conf 2>/dev/null || echo "$f" >> /etc/sysupgrade.conf
done
echo "sysupgrade.conf 尾部:"
tail -6 /etc/sysupgrade.conf

echo ''
echo '=== 7. 打包备份到 U 盘 ==='
tar czf /mnt/sda1/king-backup-20261121.tar.gz /etc /usr/share/luci/menu.d/luci-app-wanmasking.json /usr/share/luci/menu.d/luci-app-commands.json /usr/share/rpcd/acl.d/luci-app-wanmasking.json /usr/share/rpcd/acl.d/luci-app-commands.json /www/luci-static/resources/view/network/wanmasking.js /www/luci-static/resources/view/system/commands.js 2>/dev/null
ls -la /mnt/sda1/king-backup-20261121.tar.gz

echo ''
echo '=== 8. 最终状态 ==='
free | head -2
echo "swap: $(cat /proc/swaps | grep -c zram0) 个 zram 设备在用"
