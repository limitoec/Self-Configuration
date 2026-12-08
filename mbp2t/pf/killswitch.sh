#!/usr/bin/env bash
# =============================================================================
# mbp2t macOS PF Strict Kill Switch 管理脚本
# 兼容 macOS 默认 /bin/bash 3.2 与 zsh 环境
#
# 常用命令：
#   sudo ./killswitch.sh install          # 首次安装：备份 /etc/pf.conf 并挂载锚点（不立即断网）
#   sudo ./killswitch.sh on               # 开启防泄漏铁闸（自动同步最新 VPS 白名单并清旧连接）
#   sudo ./killswitch.sh off              # 关闭防泄漏铁闸（在家需要直连时使用）
#   sudo ./killswitch.sh reload           # 修改 vps_ips.local.txt 后热重载白名单
#   sudo ./killswitch.sh portal [秒数]    # 临时解锁（默认 60 秒）用于公网 IP 酒店认证页，到期自动重新上锁
#   ./killswitch.sh status                # 查看 PF 与锚点当前状态
#   ./killswitch.sh test                  # 检测当前公网出口 IP 是否走美国 VPS
#   sudo ./killswitch.sh uninstall        # 完整卸载锚点并恢复 /etc/pf.conf
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TEMPLATE_FILE="${SCRIPT_DIR}/com.mbp2t.killswitch.tmpl"
VPS_LIST_FILE="${SCRIPT_DIR}/vps_ips.local.txt"

ANCHOR_NAME="com.mbp2t.killswitch"
ANCHOR_FILE="/etc/pf.anchors/${ANCHOR_NAME}"
PF_CONF="/etc/pf.conf"
PF_CONF_BAK="/etc/pf.conf.mbp2t.orig"

require_macos() {
  if [ "$(uname -s)" != "Darwin" ]; then
    echo "❌ 本脚本仅适用于 macOS（当前系统: $(uname -s)）。"
    exit 1
  fi
}

require_root() {
  if [ "$(id -u)" -ne 0 ]; then
    echo "❌ 该操作需要 root 权限，请使用 sudo 运行："
    echo "  sudo $0 $*"
    exit 1
  fi
}

read_vps_ips() {
  if [ ! -f "${VPS_LIST_FILE}" ]; then
    echo "❌ 未找到白名单文件: ${VPS_LIST_FILE}"
    echo "请先运行 ../render-config.sh 生成，或手动创建："
    echo "  cp \"${SCRIPT_DIR}/vps_ips.example.txt\" \"${VPS_LIST_FILE}\""
    exit 1
  fi

  local ips=""
  local line=""
  while IFS= read -r line || [ -n "${line}" ]; do
    # 去掉行内注释与首尾空白
    line="$(echo "${line}" | sed 's/#.*$//' | tr -d '[:space:]')"
    [ -z "${line}" ] && continue

    if ! echo "${line}" | grep -Eq '^([0-9]{1,3}\.){3}[0-9]{1,3}(/[0-9]{1,2})?$'; then
      echo "❌ ${VPS_LIST_FILE} 包含非法 IPv4 条目: ${line}"
      exit 1
    fi

    if [ -z "${ips}" ]; then
      ips="${line}"
    else
      ips="${ips}, ${line}"
    fi
  done < "${VPS_LIST_FILE}"

  if [ -z "${ips}" ]; then
    echo "❌ ${VPS_LIST_FILE} 中没有有效的公网 VPS IP！"
    exit 1
  fi

  echo "${ips}"
}

render_anchor() {
  local allowed_ips
  allowed_ips="$(read_vps_ips)"

  local tmp_file
  tmp_file="$(mktemp /tmp/mbp2t_pf.XXXXXX)"
  sed "s|__ALLOWED_VPS_IPS__|${allowed_ips}|g" "${TEMPLATE_FILE}" > "${tmp_file}"

  # 先对锚点文件单独做语法校验，防止写入错误规则
  if ! pfctl -n -f "${tmp_file}" >/dev/null 2>&1; then
    echo "❌ 生成的 PF 规则语法校验失败！详细错误："
    pfctl -n -f "${tmp_file}" || true
    rm -f "${tmp_file}"
    exit 1
  fi

  mv "${tmp_file}" "${ANCHOR_FILE}"
  chmod 644 "${ANCHOR_FILE}"
  chown root:wheel "${ANCHOR_FILE}"
  echo "📝 已更新 PF 锚点规则 (${ANCHOR_FILE})，放行白名单: { ${allowed_ips} }"
}

ensure_pf_conf_hook() {
  if [ ! -f "${PF_CONF_BAK}" ]; then
    cp "${PF_CONF}" "${PF_CONF_BAK}"
    echo "💾 已备份系统原始 ${PF_CONF} -> ${PF_CONF_BAK}"
  fi

  if grep -q "anchor \"${ANCHOR_NAME}\"" "${PF_CONF}"; then
    echo "ℹ️  ${PF_CONF} 已挂载 ${ANCHOR_NAME} 锚点，跳过重复写入。"
  else
    {
      echo ""
      echo "# --- mbp2t Strict Kill Switch ---"
      echo "anchor \"${ANCHOR_NAME}\""
      echo "load anchor \"${ANCHOR_NAME}\" from \"${ANCHOR_FILE}\""
    } >> "${PF_CONF}"
    echo "🔗 已将 ${ANCHOR_NAME} 锚点挂载到 ${PF_CONF}"
  fi

  if ! pfctl -n -f "${PF_CONF}" >/dev/null 2>&1; then
    echo "❌ ${PF_CONF} 整体验证失败！请检查输出："
    pfctl -n -f "${PF_CONF}" || true
    exit 1
  fi
}

cmd_install() {
  require_macos
  require_root "install"
  render_anchor
  ensure_pf_conf_hook
  echo ""
  echo "✅ 安装与语法检查全部通过（尚未启用拦截，不会立即断网）。"
  echo "👉 请先确认 clash.md 已连接正常，再执行开启锁死："
  echo "   sudo $0 on"
}

cmd_on() {
  require_macos
  require_root "on"
  render_anchor
  ensure_pf_conf_hook

  # 加载规则并开启 PF（若 PF 已开启，pfctl -e 会返回非零，故用 || true）
  pfctl -f "${PF_CONF}" 2>/dev/null
  pfctl -e 2>/dev/null || true
  # 清空已有连接状态表，杜绝开启前建立的直连长连接残留
  pfctl -F states 2>/dev/null || true

  echo "🔒 [Kill Switch 已开启] 物理网卡已锁死：除局域网与白名单 VPS 外，零公网直连！"
}

cmd_reload() {
  require_macos
  require_root "reload"
  if [ ! -f "${ANCHOR_FILE}" ]; then
    echo "ℹ️  尚未安装锚点，自动执行 install..."
    cmd_install
    return
  fi
  render_anchor
  pfctl -a "${ANCHOR_NAME}" -f "${ANCHOR_FILE}" 2>/dev/null
  echo "🔄 已热重载 ${ANCHOR_NAME} 白名单规则。"
}

cmd_off() {
  require_macos
  require_root "off"
  pfctl -a "${ANCHOR_NAME}" -F all 2>/dev/null || true
  pfctl -d 2>/dev/null || true
  echo "🔓 [Kill Switch 已关闭] 物理网卡已恢复正常直连（适合回家信任网络使用）。"
}

cmd_portal() {
  require_macos
  require_root "portal"
  local duration="${1:-60}"
  if ! echo "${duration}" | grep -Eq '^[0-9]+$' || [ "${duration}" -lt 5 ] || [ "${duration}" -gt 600 ]; then
    echo "❌ 临时解锁时长需为 5~600 秒之间的整数（默认 60 秒）。"
    exit 1
  fi

  # 无论正常结束还是 Ctrl+C 中断，退出前必定重新上锁
  trap 'echo ""; echo "⏱️  正在恢复防泄漏锁死..."; cmd_on; exit 0' INT TERM

  echo "⚠️  [Captive Portal 模式] 临时解除锁死 ${duration} 秒，请尽快完成酒店/机场 Wi-Fi 网页认证！"
  echo "   认证完成后按 Ctrl+C 可立即提前重新上锁。"
  cmd_off

  local remaining="${duration}"
  while [ "${remaining}" -gt 0 ]; do
    printf "\r⏳ 距离自动重新锁死还剩: %3d 秒 (按 Ctrl+C 立即上锁)..." "${remaining}"
    sleep 1
    remaining=$((remaining - 1))
  done
  echo ""
  trap - INT TERM
  cmd_on
}

cmd_status() {
  require_macos
  echo "=== macOS PF 总体状态 ==="
  sudo pfctl -s info 2>/dev/null | grep -E "^Status:" || true
  echo ""
  echo "=== 锚点 (${ANCHOR_NAME}) 当前生效规则 ==="
  sudo pfctl -a "${ANCHOR_NAME}" -s rules 2>/dev/null || echo "(锚点未加载或无规则)"
  echo ""
  echo "=== 当前活跃 utun 隧道接口 ==="
  ifconfig -l | tr ' ' '\n' | grep '^utun' || echo "(未检测到 utun 接口)"
  echo ""
  if [ -f "${VPS_LIST_FILE}" ]; then
    echo "=== 本地白名单文件 (${VPS_LIST_FILE}) ==="
    grep -vE '^[[:space:]]*(#|$)' "${VPS_LIST_FILE}" || true
  fi
}

cmd_test() {
  echo "🔍 正在检测当前公网出口 IP（超时 6 秒）..."
  local ip_info
  if ip_info="$(curl -sS --max-time 6 https://ipinfo.io/json 2>/dev/null)"; then
    echo "${ip_info}"
    echo ""
    echo "✅ 连通正常。请核对上面的 ip / country / org 是否为你的美国 VPS（如 DMIT）。"
  else
    echo "🛡️  无法访问公网（超时或被拦截）。"
    echo "   - 如果你此时【已关闭 clash.md】且开启了 Kill Switch，这说明断网保护生效，零泄漏！"
    echo "   - 如果你【已开启 clash.md】，请检查 clash.md 是否连接成功及 vps_ips.local.txt 中的 VPS IP 是否正确。"
  fi
}

cmd_uninstall() {
  require_macos
  require_root "uninstall"
  cmd_off
  if grep -q "${ANCHOR_NAME}" "${PF_CONF}"; then
    local tmp_pf
    tmp_pf="$(mktemp /tmp/pf_conf_clean.XXXXXX)"
    grep -v -E "(# --- mbp2t Strict Kill Switch ---|anchor \"${ANCHOR_NAME}\"|load anchor \"${ANCHOR_NAME}\")" "${PF_CONF}" > "${tmp_pf}"
    mv "${tmp_pf}" "${PF_CONF}"
    chmod 644 "${PF_CONF}"
    chown root:wheel "${PF_CONF}"
    echo "🧹 已从 ${PF_CONF} 移除 ${ANCHOR_NAME} 挂载项。"
  fi
  rm -f "${ANCHOR_FILE}"
  echo "✅ 已卸载 mbp2t Kill Switch 锚点。"
}

usage() {
  cat <<EOF
mbp2t macOS PF Strict Kill Switch 管理工具

用法:
  sudo $0 install            首次安装锚点与配置校验（不立即拦截）
  sudo $0 on                 开启防泄漏锁死（出门前必开）
  sudo $0 off                关闭锁死，恢复正常直连（回家后使用）
  sudo $0 reload             更新 vps_ips.local.txt 后热重载白名单
  sudo $0 portal [秒数]      临时解锁（默认 60 秒）供公网认证页使用，到期自动重锁
  $0 status                  查看 PF 与锚点状态、当前 utun 网卡与白名单 IP
  $0 test                    检查当前真实出口 IP，验证防泄漏效果
  sudo $0 uninstall          卸载锚点并清理 /etc/pf.conf
EOF
}

case "${1:-}" in
  install)   cmd_install ;;
  on)        cmd_on ;;
  off)       cmd_off ;;
  reload)    cmd_reload ;;
  portal)    cmd_portal "${2:-60}" ;;
  status)    cmd_status ;;
  test)      cmd_test ;;
  uninstall) cmd_uninstall ;;
  *)         usage; exit 1 ;;
esac
