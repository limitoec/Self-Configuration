#!/usr/bin/env bash
# =============================================================================
# mbp2t macOS PF 防泄漏铁闸（单文件极简版 + 多状态红绿灯仪表盘）
#
# 常用命令（配好别名后只需记住 ks-on / ks-off / ks-status）：
#   sudo ./killswitch.sh on            # 开启锁死（出门前必开：断网或 100% 走 DMIT，零 DNS / IPv6 泄漏）
#   sudo ./killswitch.sh off           # 关闭锁死（回家直连或临时需要打开官方 Tailscale App 时使用）
#   sudo ./killswitch.sh status        # 5 盏状态灯一眼看清：PF 开关 / 规则 / DNS+IPv6 / TUN 隧道 / 出口 IP
#   sudo ./killswitch.sh portal [秒数] # 酒店/机场公网认证页临时解锁（默认 60 秒，到期自动重锁）
#   ./killswitch.sh test               # 快速实测公网出口 IP
#   sudo ./killswitch.sh uninstall     # 彻底卸载并恢复系统原始 /etc/pf.conf
# =============================================================================

set -euo pipefail

# 唯一允许物理网卡直连的公网服务器 IP（你的美国 DMIT CN2）
DMIT_IP="154.17.24.233"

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
    echo "❌ 请使用 sudo 运行：sudo $0 $*"
    exit 1
  fi
}

write_anchor_and_hook() {
  local tmp_file
  tmp_file="$(mktemp /tmp/mbp2t_pf.XXXXXX)"

  cat <<EOF > "${tmp_file}"
# mbp2t Strict Kill Switch (macOS PF Anchor)
# 仅放行本机回环、clash.md 隧道网卡、DHCP/局域网网关（不含53端口DNS）以及 DMIT IP

ext_ifs = "{ en0, en1, en2, en3, en4, en5, en6, en7, en8, en9, en10 }"
tun_ifs = "{ utun0, utun1, utun2, utun3, utun4, utun5, utun6, utun7, utun8, utun9, utun10, utun11, utun12, utun13, utun14, utun15 }"
lan_nets = "{ 192.168.0.0/16, 10.0.0.0/8, 172.16.0.0/12, 169.254.0.0/16 }"
allowed_vps = "{ ${DMIT_IP} }"

# 1. 放行本机回环（clash.md 本地代理、Ollama、本机服务）
pass quick on lo0 all

# 2. 放行所有虚拟隧道网卡（clash.md 3层 TUN 加密隧道流量）
pass quick on \$tun_ifs all keep state

# 3. 拦截物理网卡所有明文 DNS (UDP/TCP 53) —— 即使发往本地路由器 192.168.x.1:53 也不放行，彻底零 DNS 泄漏！
block drop out quick on \$ext_ifs proto { udp, tcp } to any port 53

# 4. 放行物理网卡 DHCP 获取 IP（双向）
pass out quick on \$ext_ifs inet proto udp from any port 68 to any port 67 keep state
pass in quick on \$ext_ifs inet proto udp from any port 67 to any port 68 keep state

# 5. 放行物理网卡访问本地局域网网关（不含上面已拦截的 53 端口 DNS）与 mDNS
pass out quick on \$ext_ifs inet to \$lan_nets keep state
pass out quick on \$ext_ifs inet proto udp to 224.0.0.251 port 5353 keep state

# 6. 核心白名单：仅允许物理网卡连接你的美国 DMIT 服务器
pass out quick on \$ext_ifs inet to \$allowed_vps keep state

# 7. 铁闸（IPv6）：拦截物理网卡所有 IPv6 出站（杜绝深圳/香港宽带及 5G 热点 IPv6 泄漏）
block drop out quick on \$ext_ifs inet6 all

# 8. 铁闸（IPv4）：拦截物理网卡发往其他任何公网 IPv4 的流量
block drop out quick on \$ext_ifs inet all
EOF

  if ! pfctl -n -f "${tmp_file}" >/dev/null 2>&1; then
    echo "❌ PF 规则语法校验失败："
    pfctl -n -f "${tmp_file}" || true
    rm -f "${tmp_file}"
    exit 1
  fi

  mv "${tmp_file}" "${ANCHOR_FILE}"
  chmod 644 "${ANCHOR_FILE}"
  chown root:wheel "${ANCHOR_FILE}"

  if [ ! -f "${PF_CONF_BAK}" ]; then
    cp "${PF_CONF}" "${PF_CONF_BAK}"
    echo "💾 已备份原始 ${PF_CONF} -> ${PF_CONF_BAK}"
  fi

  if ! grep -q "anchor \"${ANCHOR_NAME}\"" "${PF_CONF}"; then
    {
      echo ""
      echo "# --- mbp2t Strict Kill Switch ---"
      echo "anchor \"${ANCHOR_NAME}\""
      echo "load anchor \"${ANCHOR_NAME}\" from \"${ANCHOR_FILE}\""
    } >> "${PF_CONF}"
  fi

  if ! pfctl -n -f "${PF_CONF}" >/dev/null 2>&1; then
    echo "❌ ${PF_CONF} 校验失败："
    pfctl -n -f "${PF_CONF}" || true
    exit 1
  fi
}

cmd_on() {
  require_macos
  require_root "on"
  write_anchor_and_hook
  pfctl -f "${PF_CONF}" 2>/dev/null
  pfctl -e 2>/dev/null || true
  pfctl -F states 2>/dev/null || true
  echo "🔒 [防泄漏铁闸已开启] 仅放行美国 DMIT (${DMIT_IP})；物理网卡 DNS(53) 与 IPv6 已彻底锁死！"
  echo ""
  cmd_status
}

cmd_off() {
  require_macos
  require_root "off"
  pfctl -a "${ANCHOR_NAME}" -F all 2>/dev/null || true
  pfctl -d 2>/dev/null || true
  echo "🔓 [防泄漏铁闸已关闭] 物理网卡已解锁（可打开官方 Tailscale App 连家里，或关掉 clash.md 恢复全部直连）。"
}

cmd_portal() {
  require_macos
  require_root "portal"
  local duration="${1:-60}"
  if ! echo "${duration}" | grep -Eq '^[0-9]+$' || [ "${duration}" -lt 5 ] || [ "${duration}" -gt 600 ]; then
    echo "❌ 时长需为 5~600 秒的整数（默认 60 秒）。"
    exit 1
  fi

  trap 'echo ""; echo "⏱️  正在恢复锁死..."; cmd_on; exit 0' INT TERM

  echo "⚠️  [酒店/机场认证模式] 临时解锁 ${duration} 秒，请尽快完成网页登录！"
  echo "   登录完成后按 Ctrl+C 立刻重新上锁。"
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

  # 如果非 root 运行，尝试用 sudo 调用 pfctl
  local pf_cmd="pfctl"
  if [ "$(id -u)" -ne 0 ]; then
    pf_cmd="sudo pfctl"
  fi

  # 1. 检测 PF 内核开关
  local pf_info pf_enabled=0
  pf_info="$(${pf_cmd} -s info 2>/dev/null || true)"
  if echo "${pf_info}" | grep -q "Status: Enabled"; then
    pf_enabled=1
  fi

  # 2. 检测铁闸锚点规则与 DNS/IPv6 封锁
  local anchor_rules rule_count=0 dns_v6_locked=0
  anchor_rules="$(${pf_cmd} -a "${ANCHOR_NAME}" -s rules 2>/dev/null || true)"
  if [ -n "${anchor_rules}" ]; then
    rule_count="$(echo "${anchor_rules}" | grep -cE '^(pass|block)' || true)"
    if echo "${anchor_rules}" | grep -q "port = 53" && echo "${anchor_rules}" | grep -q "inet6"; then
      dns_v6_locked=1
    fi
  fi

  # 3. 检测 clash.md 3层 TUN (198.18.x.x) 与官方 Tailscale (100.x.y.z) 虚拟网卡
  local clash_tun ts_tun
  clash_tun="$(ifconfig 2>/dev/null | awk '/^utun[0-9]+:/{gsub(":","",$1); cur=$1} /inet 198\.18\./{print cur; exit}' || true)"
  ts_tun="$(ifconfig 2>/dev/null | awk '/^utun[0-9]+:/{gsub(":","",$1); cur=$1} /inet 100\.(6[4-9]|[7-9][0-9]|1[0-1][0-9]|12[0-7])\./{print cur; exit}' || true)"

  # 4. 实时检测公网出口 IP（超时 4 秒，不卡顿）
  local pub_ip=""
  pub_ip="$(curl -4 -sS --max-time 4 https://api.ipify.org 2>/dev/null || true)"

  # 输出直观红绿灯仪表盘
  echo "=============================================================="
  echo "             🛡️  mbp2t 防泄漏状态仪表盘"
  echo "=============================================================="

  if [ "${pf_enabled}" -eq 1 ]; then
    echo "  1. PF 防火墙总开关  : 🟢 已开启 (Enabled)"
  else
    echo "  1. PF 防火墙总开关  : 🔴 已关闭 (Disabled)"
  fi

  if [ "${pf_enabled}" -eq 1 ] && [ "${rule_count}" -gt 0 ]; then
    echo "  2. 铁闸锚点规则     : 🟢 已生效 (${rule_count} 条规则，仅放行 ${DMIT_IP})"
  else
    echo "  2. 铁闸锚点规则     : 🔴 未生效"
  fi

  if [ "${pf_enabled}" -eq 1 ] && [ "${dns_v6_locked}" -eq 1 ]; then
    echo "  3. DNS/IPv6 封锁    : 🟢 已锁死（物理网卡 53 端口 + IPv6 全拦截）"
  else
    echo "  3. DNS/IPv6 封锁    : 🔴 未锁死"
  fi

  if [ -n "${clash_tun}" ]; then
    echo "  4. clash.md 3层TUN  : 🟢 运行中 (${clash_tun}, Fake-IP 198.18.0.x)"
  else
    echo "  4. clash.md 3层TUN  : 🟡 未检测到（clash.md 未开启或未接管）"
  fi

  if [ -n "${ts_tun}" ]; then
    echo "  5. 官方 Tailscale   : 🟢 运行中 (${ts_tun}, 100.x 内网活跃)"
  else
    echo "  5. 官方 Tailscale   : ⚪ 未运行（需要连家里时再打开）"
  fi

  if [ "${pub_ip}" = "${DMIT_IP}" ]; then
    echo "  6. 实时公网出口 IP  : 🟢 ${pub_ip} (美国 DMIT 匹配成功！)"
  elif [ -z "${pub_ip}" ]; then
    echo "  6. 实时公网出口 IP  : 🛡️  无法直连公网（已断网拦截）"
  else
    echo "  6. 实时公网出口 IP  : ⚠️  ${pub_ip} (非 DMIT！当前为本地或其他出口)"
  fi

  echo "--------------------------------------------------------------"

  # 综合结论判定
  if [ "${pf_enabled}" -eq 1 ] && [ "${rule_count}" -gt 0 ]; then
    if [ "${pub_ip}" = "${DMIT_IP}" ]; then
      echo "  综合结论: 🔒【绝对安全】铁闸已锁 + 隧道已通，100% 走美国 DMIT！"
    elif [ -z "${pub_ip}" ]; then
      echo "  综合结论: 🛡️【断网保护中】铁闸已锁 + 隧道未通，零字节泄漏！"
    else
      echo "  综合结论: ⚠️【异常】铁闸已开但出口 IP (${pub_ip}) 不是 DMIT，请检查！"
    fi
  else
    if [ "${pub_ip}" = "${DMIT_IP}" ]; then
      echo "  综合结论: 🟡【仅代理保护】流量正走美国，但 PF 铁闸未开（适合临时开 Tailscale 连家里；出门切 Wi-Fi 前请敲 ks-on）。"
    else
      echo "  综合结论: 🔓【自由直连模式】铁闸已关且未走代理（适合在家信任网络使用）。"
    fi
  fi
  echo "=============================================================="
}

cmd_test() {
  echo "🔍 正在检测当前出口 IP 与归属地（超时 6 秒）..."
  if curl -4 -sS --max-time 6 https://ipinfo.io/json; then
    echo ""
    echo "✅ 连通正常！请确认上方 ip 为 ${DMIT_IP}（美国 DMIT）。"
    echo "💡 浏览器 DNS/IPv6 深度防泄漏验真：打开 https://browserleaks.com/dns"
  else
    echo "🛡️  公网访问已被拦截（超时）！"
    echo "   - 若此时【已关闭 clash.md】且开启了 ks-on：说明断网保护 100% 生效，零泄漏！"
    echo "   - 若此时【已打开 clash.md】：请检查 clash.md 是否连上 DMIT-CN2。"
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
  fi
  rm -f "${ANCHOR_FILE}"
  echo "✅ 已彻底卸载 mbp2t 防火墙规则并恢复原始 ${PF_CONF}。"
}

case "${1:-}" in
  on)        cmd_on ;;
  off)       cmd_off ;;
  portal)    cmd_portal "${2:-60}" ;;
  status)    cmd_status ;;
  test)      cmd_test ;;
  uninstall) cmd_uninstall ;;
  *)
    echo "用法: sudo $0 {on|off|status|portal [秒数]|test|uninstall}"
    exit 1
    ;;
esac
