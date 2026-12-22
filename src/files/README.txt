================================================================
 VNT2 for Synology DSM 7 —— DS218+ (apollolake / x86_64)
================================================================

版本：vnt2 2.0.13-8
适用：DSM 7.x（os_min_ver 7.0-40000），Intel x86_64 机型 apollolake
      （DS218+ / DS718+ / DS918+ / DS418play 等同架构机型）
组成：vnt2_cli   主程序，由套件服务托管（开机自启）
      vnt2_ctrl  状态查询工具（读取 ctrl_port 控制服务）
      vnt2_web   可选网页管理端，需手动启动（默认监听 127.0.0.1:19099）

----------------------------------------------------------------
一、安装
----------------------------------------------------------------
1. 套件中心 → 手动安装 → 选择 vnt2_apollolake-dsm7_2.0.13-8.spk
2. 若提示「未签名套件」，需先在套件中心 → 设置 → 常规中，把信任级别
   设为「Synology Inc. 及信任的发行者」或允许安装任何发行者的套件。
3. 安装向导中填写：
   - 组网编号：如 123456（要互通的设备必须一致）
   - 服务端地址：公共服务器 tcp://vnt2.rustvnt.com:29872
                 自建服务器 tcp://你的IP:29872 或 quic://你的IP:29872
   - 组网密码：建议填写，节点间端到端加密，服务端无法解密
   - 虚拟 IP：可留空（由服务端分配）
   - 设备名称：可留空（默认 NAS 主机名）
4. 安装完成会自动启动，套件中心显示「运行中」即表示组网已建立。

----------------------------------------------------------------
零点五、配置字段对照（旧版客户端 → vnt2）
----------------------------------------------------------------
旧版客户端（token / server_address 那套）与 vnt2 的键名不同，套件向导
按同样的语义提问，写出来的是 vnt2 的 TOML：

  旧版字段             vnt2 字段              说明
  ------------------   --------------------   ------------------------------
  token                network_code          组网编号，同编号在同一虚拟网
  name                 device_name           设备名
  server_address       server = [ ... ]      ★ 支持多个，逗号分隔（可带引号）
  password             password              端到端加密密码
  stun_server          udp_stun / tcp_stun   可多个，逗号分隔
  in_ips               input                 点对网入栈：网段,目标虚拟IP
  out_ips              output                点对网出栈：本机允许被访问网段
  mtu                  mtu                   默认 1400
  ip                   ip                    固定虚拟 IP，可留空
  tcp: true            tcp:// 前缀           协议由地址前缀决定
  use_channel          —（v2 自动）          v2 自动 P2P 打洞，可 no_punch 关闭
  compress             compress = true/false  向导第三步可勾选
  cipher_model         —（固定）             v2 固定 ChaCha20-Poly1305
  server_encrypt       cert_mode              skip / standard / finger:<指纹>

多服务器示例（config.toml）：
  server = ["tcp://vnt2.rustvnt.com:29872", "quic://vnt2.rustvnt.com:29872"]
日志里会同时看到 Connecting to server[0] (TlsTcp) 与 server[1] (Quic)。

----------------------------------------------------------------
一点四、桌面图标与配置页面
----------------------------------------------------------------
装好后 DSM 桌面会出现 VNT2 图标，点开进入配置页面（也可直接访问
http://NAS地址:19090/?token=<令牌>，令牌在 /var/packages/vnt2/var/web_token）。
配置页面可以填写/修改组网编号、多个服务端、密码、虚拟IP、点对网等，
保存后点启动即生效；套件本身启动时也会按 config.toml 自动连上。
注意：多服务端时必须填固定虚拟 IP。

----------------------------------------------------------------
一点五、安装后必做的一步 root 授权（写入 sudo 规则）（每台机器一次）
----------------------------------------------------------------
DSM 7 不允许第三方套件带 root 权限（包括安装脚本的 ctrl-script），否则会
直接报「由于XX以 root 权限运行，因此无法安装」。所以套件本身完全以包用户
sc-vnt2 运行，只有下面这步需要 root，由你做一次即可：

  1. 控制面板 → 任务计划 → 新增 → 触发的任务 → 开机任务
  2. 用户选 root，任务设置里粘贴：
       /bin/sh /var/packages/vnt2/target/bin/vnt2-fix.sh boot
  3. 保存后在任务列表选中它，点「运行」

这一步会做三件事，并自动把套件启动起来：
  - 加载 tun 模块、创建 /dev/net/tun（chmod 666）
  - 给 vnt2_cli 打文件能力 CAP_NET_ADMIN / CAP_NET_RAW / CAP_NET_BIND_SERVICE
  - 写入 /usr/local/etc/rc.d/vnt2-bootup.sh，之后每次开机自动重做前两步

不想做这一步时，可把 config.toml 中 device_mode 改为 "no"（无虚拟网卡模式），
此时无需 root 也能运行，但其他节点无法直接访问 NAS 的局域网地址。

----------------------------------------------------------------
二、日常使用
----------------------------------------------------------------
配置文件：/var/packages/vnt2/var/config.toml
运行日志：/var/packages/vnt2/var/vnt2.log
进程 PID：/var/packages/vnt2/var/vnt2.pid

改配置后重启服务（SSH，root 或 sudo）：
    synopkg restart vnt2
查看状态：
    synopkg status vnt2
    /var/packages/vnt2/target/bin/vnt2_ctrl info
查看完整参数说明与示例：
    /var/packages/vnt2/target/bin/vnt2_cli --conf-example
    /var/packages/vnt2/target/bin/vnt2_cli -h

----------------------------------------------------------------
三、常用配置项（config.toml）
----------------------------------------------------------------
device_mode   tun（默认，三层网卡）| tap（二层）| no（不建网卡，
              仅做端口映射和流量中转，不需要 TUN 权限）
server        可写多个：["tcp://a:29872", "quic://b:29872"]
password      组网密码，配合端到端加密
mtu           默认 1400，链路差可调小
no_punch      true 关闭自动 P2P 打洞，全部走服务器中继
port_mapping  端口映射，如 ["tcp://0.0.0.0:5000-10.26.0.3-10.26.0.3:5000"]
output        点对网：允许转发的目标网段，如 ["192.168.1.0/24"]
no_nat        true 关闭内置 NAT，改用系统 ip_forward + iptables
              （需要时在 DSM「任务计划」开机脚本里自行配置转发规则）

----------------------------------------------------------------
四、点对网（把 NAS 所在局域网共享给其他节点）
----------------------------------------------------------------
在 config.toml 里加：
    output = ["192.168.1.0/24"]     # 换成 NAS 实际局域网网段
    no_nat = true                   # 建议关闭内置 NAT 以获得更好性能
然后开启内核转发（DSM 重启后需重新执行，建议写入任务计划开机脚本）：
    sysctl -w net.ipv4.ip_forward=1
    iptables -t nat -A POSTROUTING -o eth0 -j MASQUERADE
检查局域网内的 Windows/路由器防火墙是否允许来自其他网段的访问。

----------------------------------------------------------------
五、网页管理端（可选）
----------------------------------------------------------------
    cd /var/packages/vnt2/var
    /var/packages/vnt2/target/bin/vnt2_web --token 你的令牌
默认监听 127.0.0.1:19099，在浏览器中访问
    http://NAS地址:19099/?token=你的令牌
若要从外网访问，请自行加反向代理与访问控制，不要直接暴露。
注意：同一个组网编号在同一台机器上只能运行一个客户端，启用网页端
前请先 synopkg stop vnt2，否则两实例会互相顶替导致网络不通。

----------------------------------------------------------------
六、卸载
----------------------------------------------------------------
套件中心卸载即可。卸载前如需保留配置，先自行备份
/var/packages/vnt2/var/config.toml。

----------------------------------------------------------------
七、排障
----------------------------------------------------------------
- 启动失败提示无法创建 tun：检查 /dev/net/tun 是否存在
    ls -l /dev/net/tun
  缺失时手动创建：
    mkdir -p /dev/net && mknod /dev/net/tun c 10 200 && chmod 666 /dev/net/tun
- 注册失败 / 一直重连：确认服务端地址、端口、组网编号、密码一致，
  以及 NAS 能出网（TCP 29872 / UDP 打洞端口未被运营商或防火墙拦截）。
- 日志实时查看：
    tail -f /var/packages/vnt2/var/vnt2.log

上游项目：https://github.com/vnt-dev/vnt （Apache-2.0）
打包规范：SynoCommunity/spksrc（INFO / package.tgz / scripts / conf / WIZARD_UIFILES）
