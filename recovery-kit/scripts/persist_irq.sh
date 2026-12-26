#!/bin/sh
# 把 IRQ 亲和性配置持久化到 rc.local(重启后自动生效)
if grep -q 'smp_affinity' /etc/rc.local; then
  echo 'rc.local 中已存在配置,跳过'
else
  sed -i '/^exit 0$/d' /etc/rc.local
  printf '%s\n' \
    '# IRQ affinity: 将 eth0/WiFi 中断分散到不同核心 (zcode 2026-11-21 添加)' \
    'echo 2 > /proc/irq/35/smp_affinity' \
    'echo 4 > /proc/irq/19/smp_affinity' \
    'echo 8 > /proc/irq/20/smp_affinity' \
    'echo 2 > /sys/class/net/eth0/queues/rx-0/rps_cpus' \
    'exit 0' >> /etc/rc.local
  echo '已写入 rc.local:'
fi
cat /etc/rc.local
