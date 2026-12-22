#!/bin/sh
#-------------------------------------------------------------------------------
# vnt2-fix.sh —— 唯一需要 root 的一次性操作（DSM 7 不允许套件自带 root 权限）
#
# 做的事：
#   1. 加载 tun 模块、创建 /dev/net/tun 并 chmod 666
#   2. 生成 Web 访问令牌，并写好桌面图标落地页（带令牌）
#   3. 让包用户 sc-vnt2 能以 root 身份执行 vnt2_web / vnt2_cli（/etc/sudoers.d 规则），
#      这样启动时才能创建 tun 网卡；若系统有 setcap 还会顺带打上文件能力
#   3. 写 /usr/local/etc/rc.d/vnt2-bootup.sh（每次开机会重做 1、2）
#   4. 把套件启动起来
#
# 用法（root）：
#   /bin/sh /var/packages/vnt2/target/bin/vnt2-fix.sh boot
#
# 推荐放到「控制面板 → 任务计划 → 新增 → 触发的任务 → 开机」：
#   用户 root，命令 /bin/sh /var/packages/vnt2/target/bin/vnt2-fix.sh boot
# 装完点一次「运行」即生效，之后每次开机自动重做。
#-------------------------------------------------------------------------------
PKG_NAME=vnt2
PKG_DIR=/var/packages/${PKG_NAME}
PKG_USER=sc-vnt2
BIN="${PKG_DIR}/target/bin/vnt2_cli"
WEB="${PKG_DIR}/target/bin/vnt2_web"
CAPS="CAP_NET_ADMIN=+eip CAP_NET_RAW=+eip CAP_NET_BIND_SERVICE=+eip"
CAP_FILE="${PKG_DIR}/scripts/capabilities.sha256"
SUDO_FILE=/etc/sudoers.d/vnt2
LOG=/var/log/packages/${PKG_NAME}.log
TASK="${1:-boot}"

log() {
    mkdir -p /var/log/packages 2>/dev/null
    echo "$(date "+%Y/%m/%d %H:%M:%S")	vnt2-fix (${TASK}): $*" >> "${LOG}" 2>/dev/null
}

if [ "$(id -u)" != "0" ]; then
    echo "vnt2-fix.sh 需要 root 权限运行" >&2
    exit 3
fi

[ -f "${BIN}" ] || { log "ERROR: missing ${BIN}，套件尚未安装完成"; exit 1; }

# 1. /dev/net/tun -------------------------------------------------------------
ensure_tun() {
    if [ -c /dev/net/tun ]; then
        chmod 666 /dev/net/tun 2>/dev/null
        log "/dev/net/tun ready"
        return 0
    fi
    mkdir -p /dev/net
    modprobe tun 2>/dev/null
    for m in $(find /lib/modules /usr/lib/modules -name 'tun.ko*' 2>/dev/null); do
        insmod "${m}" 2>/dev/null && log "insmod ${m}"
    done
    [ -c /dev/net/tun ] || mknod /dev/net/tun c 10 200 2>/dev/null
    [ -c /dev/net/tun ] && chmod 666 /dev/net/tun
    if [ -c /dev/net/tun ]; then
        log "/dev/net/tun created"
        return 0
    fi
    log "ERROR: 无法创建 /dev/net/tun（内核缺少 tun 模块？）"
    return 1
}

# 2a. sudo 规则：包用户可用 root 执行 vnt2_cli ---------------------------------
install_sudo() {
    [ -x /usr/bin/sudo ] || [ -x /bin/sudo ] || { log "ERROR: 系统没有 sudo"; return 1; }
    mkdir -p /etc/sudoers.d 2>/dev/null
    cat > "${SUDO_FILE}" <<SUDO
# 由 vnt2 套件生成：允许包用户以 root 运行 vnt2_cli（创建 tun 网卡需要）
${PKG_USER} ALL=(root) NOPASSWD: ${BIN}, ${BIN} --conf *, ${BIN} -h, ${BIN} -V, ${WEB}, ${WEB} --addr *, /bin/kill, /usr/bin/kill
SUDO
    chown root:root "${SUDO_FILE}" 2>/dev/null
    chmod 440 "${SUDO_FILE}" 2>/dev/null
    if command -v visudo >/dev/null 2>&1; then
        visudo -cf "${SUDO_FILE}" >/dev/null 2>&1 || {
            log "ERROR: sudoers 语法检查失败，已撤销"
            rm -f "${SUDO_FILE}"
            return 1
        }
    fi
    if sudo -n -l -U "${PKG_USER}" "${BIN}" >/dev/null 2>&1; then
        log "sudo rule ok: ${PKG_USER} -> root ${BIN}"
    else
        log "WARN: sudo 规则已写入，但自检未通过（继续，启动时仍会尝试）"
    fi
    return 0
}

# 2b. 文件能力（系统有 setcap 时一并施加，作为备选路径） ------------------------
apply_caps() {
    SETCAP=$(command -v setcap 2>/dev/null || echo /usr/sbin/setcap)
    [ -x "${SETCAP}" ] || { log "note: 系统没有 setcap，改用 sudo 方式"; return 0; }
    for b in "${BIN}" "${WEB}"; do
        [ -f "${b}" ] && "${SETCAP}" "${CAPS}" "${b}" 2>/dev/null
    done
    GETCAP=$(command -v getcap 2>/dev/null || echo /usr/sbin/getcap)
    AFTER=$("${GETCAP}" "${WEB}" 2>/dev/null)
    mkdir -p "$(dirname "${CAP_FILE}")" 2>/dev/null
    sha256sum "${BIN}" | cut -d' ' -f1 > "${CAP_FILE}" 2>/dev/null
    log "capabilities applied: ${AFTER}"
    return 0
}

# 2c. Web 访问令牌 + 桌面图标落地页 --------------------------------------------
WEB_PORT=19090
TOKEN_FILE="${PKG_DIR}/var/web_token"
UI_DIR="${PKG_DIR}/target/ui"
UI_TPL="${PKG_DIR}/target/share/ui_index.html"

ensure_token() {
    if [ -s "${TOKEN_FILE}" ]; then
        TOKEN=$(cat "${TOKEN_FILE}")
    else
        TOKEN=$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')
        mkdir -p "$(dirname "${TOKEN_FILE}")"
        ( umask 077; printf '%s' "${TOKEN}" > "${TOKEN_FILE}" )
        log "web token generated"
    fi
    chown "${PKG_USER}:$(id -gn "${PKG_USER}" 2>/dev/null || echo root)" "${TOKEN_FILE}" 2>/dev/null
    chmod 600 "${TOKEN_FILE}" 2>/dev/null
}

write_launcher() {
    [ -f "${UI_TPL}" ] || { log "WARN: 缺少 ${UI_TPL}，跳过桌面页生成"; return 0; }
    mkdir -p "${UI_DIR}" 2>/dev/null
    sed -e "s/__TOKEN__/${TOKEN}/" -e "s/__PORT__/${WEB_PORT}/" "${UI_TPL}" > "${UI_DIR}/index.html" 2>/dev/null || {
        log "WARN: 无法写入 ${UI_DIR}/index.html"
        return 1
    }
    chmod 644 "${UI_DIR}/index.html" 2>/dev/null
    log "desktop launcher written: ${UI_DIR}/index.html"
}

# 3. 开机钩子 -----------------------------------------------------------------
install_rc_hook() {
    HOOK=/usr/local/etc/rc.d/vnt2-bootup.sh
    mkdir -p /usr/local/etc/rc.d 2>/dev/null
    cat > "${HOOK}" <<RC
#!/bin/sh
# 由 vnt2 套件生成：开机重建 /dev/net/tun 并恢复 vnt2_cli 的提权方式
/bin/sh ${PKG_DIR}/target/bin/vnt2-fix.sh boot
RC
    chmod 755 "${HOOK}" 2>/dev/null && log "rc.d hook installed: ${HOOK}"
}

RES=0
ensure_tun || RES=1
install_sudo || RES=1
apply_caps
ensure_token && write_launcher
install_rc_hook

# 4. 把套件拉起来 -------------------------------------------------------------
if [ "${RES}" -eq 0 ]; then
    synopkg status "${PKG_NAME}" >/dev/null 2>&1 && log "package already running" || {
        log "starting package"
        synopkg start "${PKG_NAME}" >/dev/null 2>&1 || log "WARN: synopkg start 失败，请到套件中心手动启动"
    }
fi
exit "${RES}"
