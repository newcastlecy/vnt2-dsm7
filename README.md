# vnt2-dsm7

给群晖 DSM 7 打包的 [VNT2](https://github.com/vnt-dev/vnt) 套件（SPK）：把 NAS 接入 VNT 虚拟局域网，像在同一局域网内访问 NAS、远程桌面与内网服务。

A Synology DSM 7 package (.spk) that wraps the VNT2 client, exposing a DSM desktop app with a web UI for status, peer list, routes and `config.toml` editing.

## 特性

- 桌面应用入口：DSM 内部窗口内嵌配置页面（状态 / 运行时长 / 停止 / 启动 / 重启 / 本机信息 / 设备列表 / 路由信息 / 运行日志 / 配置文件编辑）
- 安装向导：组网编号、多服务端（逗号分隔，支持 `tcp://` `quic://` `wss://`）、密码、虚拟 IP、MTU、STUN、点对网、压缩
- 单进程：`vnt2_web` 同时提供 Web UI/API（`:19090`）与隧道
- 配置升级安全：从旧版本升级时自动迁移 `var/config.toml` → `var/vnt_config/config.toml`，不会被默认模板覆盖

## 兼容性

| 项目 | 值 |
| --- | --- |
| 架构 | `apollolake`（x86_64） |
| DSM | 7.0-40000 及以上 |
| 已验证机型 | DS218+（Intel Celeron J3355 / Goldmont，无 AVX2） |
| 上游版本 | vnt 2.0.13 |

`prebuilt/` 里的二进制用 `RUSTFLAGS="-C target-cpu=x86-64"` 编译，避开 AVX2；官方 release 的 x86_64 静态二进制在老 CPU 上会 `Illegal instruction`。

## 安装

1. 套件中心 → 手动安装 → 选择 `vnt2_apollolake-dsm7_2.0.13-21.spk`
2. 按向导填写组网信息（多服务端时必须填固定虚拟 IP，这是 vnt2 的硬性要求）
3. **首次安装后需要一次 root 授权**（DSM 7 不允许套件以 root 身份安装，创建 tun 网卡需要 `CAP_NET_ADMIN`）：

   ```sh
   sudo /bin/sh /volume1/@appstore/vnt2/bin/vnt2-fix.sh boot
   ```

   它会：创建 `/dev/net/tun`、写入 `/etc/sudoers.d/vnt2`、生成访问令牌、把令牌注入桌面页面、安装开机钩子并启动套件。建议同时把它加成「控制面板 → 任务计划 → 开机」任务，重启后自动恢复。

## 升级

直接选新包安装，**不需要先停套件**（`-21` 起不再声明 `adminport`，避免安装时的端口占用校验）。
令牌注入已由 `postinst` 以包用户身份完成，sudo 规则与开机钩子升级后仍然有效，因此升级后无需再跑 `vnt2-fix.sh`。

## 使用

- 启动入口：DSM 主菜单 / 桌面上的 **VNT2** 图标（DSM 内部窗口）
- 直连地址：`http://<NAS地址>:19090/?token=<令牌>`，令牌在 `/var/packages/vnt2/var/web_token`
- 主要文件：

  | 路径 | 说明 |
  | --- | --- |
  | `/var/packages/vnt2/var/vnt_config/config.toml` | 运行配置 |
  | `/var/packages/vnt2/var/web_token` | Web API 令牌 |
  | `/var/packages/vnt2/var/vnt2.log` | 服务日志 |
  | `/var/log/packages/vnt2.log` | 套件控制脚本日志 |

## 配置字段对照

| 概念 | `config.toml` 键 | 说明 |
| --- | --- | --- |
| 组网编号 | `network_code` | 相同编号的设备在同一虚拟局域网 |
| 服务端 | `server = ["tcp://host:port", ...]` | 多个用逗号分隔，支持 `tcp/quic/wss` |
| 密码 | `password` | 组网密码，所有设备必须一致 |
| 虚拟 IP | `ip = "10.x.x.x/24"` | 多服务端时必填 |
| 网卡模式 | `device_mode = "tun"` | `tun` / `no` / `tap` |
| MTU | `mtu` | 默认 1400 |
| 压缩 | `compress` | 旧版字段，等价于新版压缩开关 |
| 点对网入栈 | `input = ["网段,虚拟IP", ...]` | 多条用分号分隔（条目内部含逗号） |
| 点对网出栈 | `output = ["网段", ...]` | |
| STUN | `stun_server = [...]` | 可留空 |

> vnt2 不接受 VNT1（旧版）的 `token` / `server_address` / `in_ips` / `out_ips` 等键名，写错会报 `network_code is required`。

## 从源码构建

```sh
./build.sh          # 产物在 dist/
```

需要：`bash`、`python3` + `Pillow`（生成图标）。`prebuilt/` 存在时不会下载上游二进制；缺失时脚本会尝试从上游 release 取对应平台的 `vnt2_cli` / `vnt2_ctrl` / `vnt2_web`。

自行编译二进制（可选，需 Rust 与 musl 工具链）：

```sh
git clone --depth 1 --branch v2.0.13 https://github.com/vnt-dev/vnt.git
cd vnt && rustup target add x86_64-unknown-linux-musl     # 需已安装 musl-tools
CC_x86_64_unknown_linux_musl=musl-gcc RUSTFLAGS="-C target-cpu=x86-64" \
  cargo build --release --target x86_64-unknown-linux-musl \
  --bin vnt2_cli --bin vnt2_ctrl --features vnt-ipc
CC_x86_64_unknown_linux_musl=musl-gcc RUSTFLAGS="-C target-cpu=x86-64" \
  cargo build --release --target x86_64-unknown-linux-musl \
  --bin vnt2_web --features vnt-web
```

## 常见问题

**套件中心提示「无法启动 VNT2」**
首次安装后还没做 root 授权。执行一次 `vnt2-fix.sh boot` 即可；日志见 `/var/log/packages/vnt2.log`。

**VNT 控制中心显示 NAS 在线，但打不开 `http://NAS:19090`**
先重启对端（Windows）VNT 客户端，让打洞重新建立；控制平面的「在线/直连」不代表数据面可用。判断隧道是否真的通，请用 Linux 对端做 `ping`，不要用 Windows（默认丢 ICMP）。

**页面打开提示需要访问令牌**
令牌注入由 `postinst` / `vnt2-fix.sh` 完成；若手动改动过 `target/ui/index.html`，重跑一次 `vnt2-fix.sh boot`。

## 卸载

套件中心卸载即可。手动清理残留（可选）：

```sh
sudo rm -f /etc/sudoers.d/vnt2 /usr/local/etc/rc.d/vnt2-bootup.sh
```

## 授权

打包脚本与本仓库新增代码可自由使用。`prebuilt/` 中的二进制由 [vnt-dev/vnt](https://github.com/vnt-dev/vnt) 源码编译，遵循上游项目授权，请参考上游仓库的 LICENSE。
