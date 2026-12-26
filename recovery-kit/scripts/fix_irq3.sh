#!/bin/sh
# 修正: eth0 IRQ 与收包处理同一核(cpu1),避免 RPS 跨核 IPI 开销
echo 2 > /proc/irq/35/smp_affinity && echo "eth0 IRQ -> cpu1 OK"
echo 0 > /sys/class/net/eth0/queues/rx-0/rps_cpus && echo "RPS 关闭(软中断跟随IRQ所在核cpu1) OK"

# 同步更新 rc.local 持久化
sed -i 's/^echo 1 > \/proc\/irq\/35\/smp_affinity$/echo 2 > \/proc\/irq\/35\/smp_affinity/' /etc/rc.local
sed -i 's/^echo E > \/sys\/class\/net\/eth0\/queues\/rx-0\/rps_cpus$/echo 0 > \/sys\/class\/net\/eth0\/queues\/rx-0\/rps_cpus/' /etc/rc.local
echo '--- rc.local 当前配置 ---'
grep -n 'smp_affinity\|rps_cpus' /etc/rc.local
echo '--- 当前 CPU 快照 ---'
top -b -n1 | head -3
