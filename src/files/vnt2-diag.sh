#!/bin/sh
#-------------------------------------------------------------------------------
# vnt2-diag.sh —— 一键诊断（需要 root）
#
# 用法：控制面板 → 任务计划 → 新增 → 触发的任务 → 开机任务
#       用户 root，命令：
#       /bin/sh /var/packages/vnt2/target/bin/vnt2-diag.sh > /tmp/vnt2-diag.txt 2>&1
# 运行后把 /tmp/vnt2-diag.txt 的内容发出来即可。
#-------------------------------------------------------------------------------
PKG=/var/packages/vnt2
BIN=$PKG/target/bin/vnt2_web

echo "===== vnt2 诊断 $(date '+%F %T') ====="
echo "--- 系统"
uname -a
[ -f /etc/VERSION ] && cat /etc/VERSION
echo "whoami: $(id -un) uid=$(id -u)"

echo "--- 套件状态"
synopkg status vnt2 2>&1
ls -l $PKG/target/bin 2>&1 | head

echo "--- tun 设备"
ls -l /dev/net 2>&1
[ -c /dev/net/tun ] && echo "tun: OK" || {
    modprobe tun 2>&1
    mknod /dev/net/tun c 10 200 2>&1
    chmod 666 /dev/net/tun 2>&1
    [ -c /dev/net/tun ] && echo "tun: 手工创建成功" || echo "tun: 仍然失败"
}
grep -i tun /proc/modules 2>/dev/null
find /lib/modules /usr/lib/modules -name 'tun.ko*' 2>/dev/null | head -3

echo "--- 提权工具"
echo "setcap: $(command -v setcap || echo 无)"
echo "getcap: $(command -v getcap || echo 无)"
echo "sudo:   $(command -v sudo || echo 无)"
getcap $BIN 2>&1
echo "sudoers 规则:"; cat /etc/sudoers.d/vnt2 2>&1
echo "包用户是否存在: $(id sc-vnt2 2>&1)"

echo "--- 包用户 sudo 自检"
sudo -n -l -U sc-vnt2 $BIN 2>&1 | tail -5

echo "--- 配置文件（密码已打码）"
sed 's/^\(password[[:space:]]*=[[:space:]]*\).*/\1"***"/' $PKG/var/vnt_config/config.toml 2>&1

echo "--- 日志 /var/packages/vnt2/var/vnt2.log（末 40 行）"
tail -n 40 $PKG/var/vnt2.log 2>&1
echo "--- 日志 /var/log/packages/vnt2.log（末 20 行）"
tail -n 20 /var/log/packages/vnt2.log 2>&1

echo "--- 端口 19090 是否在监听"
netstat -tlnp 2>/dev/null | grep 19090 || ss -tlnp 2>/dev/null | grep 19090 || echo "未监听"

echo "--- 手动以 root 起 web 10 秒（验证二进制与配置）"
TOKEN=$(cat $PKG/var/web_token 2>/dev/null)
timeout 10 $BIN --addr 127.0.0.1:19099 --conf vnt_config/config.toml --token "$TOKEN" 2>&1 | tail -n 25
echo "退出码：$?"

echo "===== 诊断结束 ====="
