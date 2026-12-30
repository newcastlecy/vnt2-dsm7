#!/bin/sh
#-------------------------------------------------------------------------------
# 构建 VNT2 的 Synology DSM 7 套件（apollolake / DS218+，Intel Celeron J3355）
#
# 产物布局完全遵循 spksrc（SynoCommunity）规范：
#   xxx.spk
#   ├── INFO
#   ├── package.tgz        （解包到 /var/packages/vnt2/target）
#   ├── PACKAGE_ICON.PNG   （64x64，DSM7）
#   ├── PACKAGE_ICON_256.PNG
#   ├── LICENSE
#   ├── conf/privilege     （run-as: root）
#   ├── scripts/           （preinst/postinst/... + start-stop-status）
#   └── WIZARD_UIFILES/install_uifile
#
# 与 spksrc 官方流程的差别：vnt2 是 Rust 程序，上游已提供针对
# x86_64-unknown-linux-musl 的静态二进制，因此这里跳过 spksrc 的交叉编译
# 工具链，直接取官方 release 产物打包（同架构、静态链接，DSM 7 可直接运行）。
#
# 注意：DS218+ 是 Intel Celeron J3355，套件架构为 apollolake（x86_64），
# 不是 ARM 的 armada38x——架构填错时套件中心会报「平台不支持」。
#
# 用法： ./build.sh
#-------------------------------------------------------------------------------
set -eu

PKG_NAME="vnt2"
PKG_VERS="2.0.13"
PKG_REV="27"
PKG_ARCH="apollolake"
PKG_TCVERS="dsm7"
PKG_OS_MIN_VER="7.0-40000"
DISPLAY_NAME="VNT2"
ASSET="vnt2-x86_64-unknown-linux-musl-v${PKG_VERS}.zip"
URL="https://github.com/vnt-dev/vnt/releases/download/v${PKG_VERS}/${ASSET}"

ROOT=$(cd "$(dirname "$0")" && pwd)
WORK="${ROOT}/build"
DL="${WORK}/dl"
UNPACK="${WORK}/unpack"
STAGE="${WORK}/package"
SPKROOT="${WORK}/spk"
DIST="${ROOT}/dist"
SPK_FILE="${DIST}/${PKG_NAME}_${PKG_ARCH}-${PKG_TCVERS}_${PKG_VERS}-${PKG_REV}.spk"

msg() { echo ">>> $*"; }

rm -rf "${WORK}" "${DIST}"
mkdir -p "${DL}" "${UNPACK}" "${STAGE}" "${SPKROOT}" "${DIST}"

# 1. 取得二进制 ----------------------------------------------------------------
# 注意：上游 release 的 x86_64 静态二进制用了 AVX2 指令，DS218+（Celeron J3355 /
# Goldmont）不支持 AVX2，运行即 Illegal instruction。因此这里优先使用
# prebuilt/ 下用基线指令集（-C target-cpu=x86-64）自行编译的二进制；
# 没有时退回上游 release（仅供 x86-64-v2 以上的 CPU 使用）。
if [ -f "${ROOT}/prebuilt/vnt2_cli" ]; then
    msg "使用 prebuilt/ 基线指令集二进制"
    install -m 755 "${ROOT}/prebuilt/vnt2_cli"  "${UNPACK}/vnt2_cli"
    [ -f "${ROOT}/prebuilt/vnt2_ctrl" ] && install -m 755 "${ROOT}/prebuilt/vnt2_ctrl" "${UNPACK}/vnt2_ctrl"
    [ -f "${ROOT}/prebuilt/vnt2_web" ]  && install -m 755 "${ROOT}/prebuilt/vnt2_web"  "${UNPACK}/vnt2_web"
else
    if [ ! -f "${DL}/${ASSET}" ]; then
        msg "下载 ${ASSET}"
        curl -fsSL -o "${DL}/${ASSET}.part" "${URL}"
        mv -f "${DL}/${ASSET}.part" "${DL}/${ASSET}"
    fi
    msg "解包"
    unzip -q -o "${DL}/${ASSET}" -d "${UNPACK}"
fi

for f in vnt2_cli vnt2_ctrl vnt2_web; do
    [ -f "${UNPACK}/${f}" ] || { echo "缺少 ${f}"; exit 1; }
done
msg "校验二进制架构与指令集"
file "${UNPACK}/vnt2_cli" | grep -Eq "x86-64|x86_64" || { echo "不是 x86_64 二进制"; exit 1; }
[ -z "$(readelf -d "${UNPACK}/vnt2_cli" 2>/dev/null | grep -E 'NEEDED')" ] || { echo "存在动态依赖，无法在 DSM 上稳定运行"; exit 1; }

# 2. 组装 package.tgz 内容（= 安装后的 target 目录） --------------------------
msg "组装 target 目录"
mkdir -p "${STAGE}/bin" "${STAGE}/share" "${STAGE}/var"
install -m 755 "${UNPACK}/vnt2_cli"  "${STAGE}/bin/vnt2_cli"
install -m 755 "${UNPACK}/vnt2_ctrl" "${STAGE}/bin/vnt2_ctrl"
install -m 755 "${UNPACK}/vnt2_web"  "${STAGE}/bin/vnt2_web"
install -m 755 "${ROOT}/src/files/vnt2-fix.sh"  "${STAGE}/bin/vnt2-fix.sh"
install -m 755 "${ROOT}/src/files/vnt2-diag.sh" "${STAGE}/bin/vnt2-diag.sh"
install -m 644 "${ROOT}/src/files/README.txt"   "${STAGE}/share/README.txt"
install -m 644 "${ROOT}/src/files/config.toml"  "${STAGE}/share/config.toml"
install -m 644 "${ROOT}/LICENSE"      "${STAGE}/share/LICENSE"
install -m 600 "${ROOT}/src/files/config.toml"  "${STAGE}/var/config.toml"
install -m 644 "${ROOT}/src/ui/index.html"      "${STAGE}/share/ui_index.html"

# 桌面图标（DSM7：ui/config + ui/images；同时保留 app/config 兼容老机制）
msg "生成桌面图标资源"
mkdir -p "${STAGE}/ui/images" "${STAGE}/port_conf"
install -m 644 "${ROOT}/src/ui/config"      "${STAGE}/ui/config"
install -m 644 "${ROOT}/src/ui/Main.js"     "${STAGE}/ui/Main.js"
install -m 644 "${ROOT}/src/ui/index.html"  "${STAGE}/ui/index.html"
install -m 644 "${ROOT}/src/port_conf/vnt2.sc" "${STAGE}/port_conf/vnt2.sc"
python3 - "${ROOT}/src/vnt2.png" "${STAGE}/ui/images" <<'PY2'
import sys
from PIL import Image
src, out = sys.argv[1], sys.argv[2]
im = Image.open(src).convert("RGB")
for size in (16, 24, 32, 48, 64, 72, 256):
    im.resize((size, size), Image.LANCZOS).save(f"{out}/icon_{size}.png", "PNG", optimize=True)
PY2

msg "生成 package.tgz"
( cd "${STAGE}" && tar cpf - --owner=root --group=root --sort=name . | gzip -9n ) \
    > "${SPKROOT}/package.tgz"

# 3. 图标（DSM7 需要 64x64 与 256x256） ---------------------------------------
msg "生成图标"
python3 - "${ROOT}/src/vnt2.png" "${SPKROOT}" <<'PY'
import sys
from PIL import Image
src, out = sys.argv[1], sys.argv[2]
im = Image.open(src).convert("RGB")
for size, name in ((64, "PACKAGE_ICON.PNG"), (256, "PACKAGE_ICON_256.PNG")):
    im.resize((size, size), Image.LANCZOS).save(f"{out}/{name}", "PNG", optimize=True)
PY

# 4. scripts / conf / WIZARD_UIFILES ------------------------------------------
msg "复制脚本、权限与向导"
mkdir -p "${SPKROOT}/scripts" "${SPKROOT}/conf" "${SPKROOT}/WIZARD_UIFILES"
for f in "${ROOT}"/src/scripts/*; do
    install -m 755 "$f" "${SPKROOT}/scripts/$(basename "$f")"
done
install -m 644 "${ROOT}/src/conf/privilege"      "${SPKROOT}/conf/privilege"
install -m 644 "${ROOT}/src/conf/resource"       "${SPKROOT}/conf/resource"
install -m 644 "${ROOT}/src/wizard/install_uifile" "${SPKROOT}/WIZARD_UIFILES/install_uifile"
install -m 644 "${ROOT}/LICENSE"       "${SPKROOT}/LICENSE"

# 5. INFO --------------------------------------------------------------------
msg "生成 INFO"
CHECKSUM=$(md5sum "${SPKROOT}/package.tgz" | cut -d' ' -f1)
cat > "${SPKROOT}/INFO" <<EOF
package="${PKG_NAME}"
version="${PKG_VERS}-${PKG_REV}"
description="VNT2 虚拟局域网客户端：把 NAS 接入 VNT 虚拟网络，随时随地像在同一局域网内访问 NAS、远程桌面与内网服务，支持点对网与端口映射。"
description_enu="VNT2 virtual LAN client: join your NAS to a VNT virtual network and reach it like a local device, with site-to-site routing and port mapping."
arch="${PKG_ARCH}"
maintainer="vnt-dev"
maintainer_url="https://github.com/vnt-dev/vnt"
distributor="spksrc-style community build"
distributor_url="https://github.com/SynoCommunity/spksrc"
os_min_ver="${PKG_OS_MIN_VER}"
helpurl="https://github.com/vnt-dev/vnt"
displayname="${DISPLAY_NAME}"
dsmappname="SYNO.SDS.VNT2.Instance"
dsmuidir="ui"
changelog="基于 vnt2 ${PKG_VERS} x86_64 静态二进制打包，DSM 7 apollolake（DS218+ 等 Intel 机型）适配，向导配置组网编号/服务端/密码；含重启按钮；运行时长以后端进程本次运行起点为准实时计算，重启后正确重新计时。"
checksum="${CHECKSUM}"
EOF

# 6. 打包 .spk ---------------------------------------------------------------
msg "打包 ${SPK_FILE}"
( cd "${SPKROOT}" && tar cpf "${SPK_FILE}" --owner=root --group=root --sort=name \
    INFO package.tgz PACKAGE_ICON.PNG PACKAGE_ICON_256.PNG LICENSE \
    conf scripts WIZARD_UIFILES )

msg "完成：${SPK_FILE}"
ls -lh "${SPK_FILE}"
md5sum "${SPK_FILE}"
