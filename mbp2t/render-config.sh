#!/usr/bin/env bash
# =============================================================================
# mbp2t 配置渲染脚本
# 功能：
#   1. 从 mbp2t/secrets.local.env 读取真实参数（该文件已被 .gitignore 忽略）
#   2. 渲染生成可直接导入 clash.md 的 mbp2t/mbp2t-clash.local.yaml
#   3. 同步生成 macOS PF 防火墙白名单 mbp2t/pf/vps_ips.local.txt
# =============================================================================

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SECRETS_FILE="${SCRIPT_DIR}/secrets.local.env"
TEMPLATE_FILE="${SCRIPT_DIR}/clash.template.yaml"
OUTPUT_YAML="${SCRIPT_DIR}/mbp2t-clash.local.yaml"
OUTPUT_VPS_TXT="${SCRIPT_DIR}/pf/vps_ips.local.txt"

if [ ! -f "${SECRETS_FILE}" ]; then
  echo "❌ 未找到私有配置文件: ${SECRETS_FILE}"
  echo "请先执行以下命令并填入你的真实参数："
  echo "  cp \"${SCRIPT_DIR}/secrets.example.env\" \"${SECRETS_FILE}\""
  exit 1
fi

# 加载并导出本地敏感变量（供子进程 python3 读取）
set -a
# shellcheck disable=SC1090
source "${SECRETS_FILE}"
set +a

# 校验必填项是否已替换占位符
check_required() {
  local name="$1"
  local val="$2"
  if [ -z "${val}" ] || [[ "${val}" == YOUR_* ]] || [[ "${val}" == *REPLACE_ME* ]] || [[ "${val}" == CHANGE_ME* ]]; then
    echo "❌ 请先在 ${SECRETS_FILE} 中填写有效的 ${name}（当前值仍为占位符或为空）"
    exit 1
  fi
}

check_required "DMIT_PUBLIC_IP" "${DMIT_PUBLIC_IP:-}"
check_required "DMIT_TAILSCALE_IP" "${DMIT_TAILSCALE_IP:-}"
check_required "DMIT_SNELL_PORT" "${DMIT_SNELL_PORT:-}"
check_required "DMIT_SNELL_PSK" "${DMIT_SNELL_PSK:-}"
check_required "TAILSCALE_HOSTNAME" "${TAILSCALE_HOSTNAME:-}"
check_required "TAILSCALE_AUTH_KEY" "${TAILSCALE_AUTH_KEY:-}"
check_required "API_SECRET" "${API_SECRET:-}"

# 校验 DMIT_PUBLIC_IP 必须为 IPv4（避免 PF 锁死时需要 DNS 解析代理域名）
if ! echo "${DMIT_PUBLIC_IP}" | grep -Eq '^([0-9]{1,3}\.){3}[0-9]{1,3}$'; then
  echo "❌ DMIT_PUBLIC_IP 必须是 IPv4 地址（当前值: ${DMIT_PUBLIC_IP}），否则在 PF 铁闸开启时无法解析节点域名。"
  exit 1
fi

# 使用 python3 安全替换占位符（避免 sed 对 PSK/密钥中的斜杠或特殊字符转义出错）
python3 - "${TEMPLATE_FILE}" "${OUTPUT_YAML}" <<'PYEOF'
import os
import sys

tmpl_path, out_path = sys.argv[1], sys.argv[2]
with open(tmpl_path, "r", encoding="utf-8") as f:
    content = f.read()

userkey = os.environ.get("DMIT_SNELL_USERKEY", "").strip()
userkey_line = f'userkey: "{userkey}"' if userkey else '# userkey: "" # 未启用 Snell v6 userkey'

replacements = {
    "__DMIT_PUBLIC_IP__": os.environ["DMIT_PUBLIC_IP"].strip(),
    "__DMIT_TAILSCALE_IP__": os.environ["DMIT_TAILSCALE_IP"].strip(),
    "__DMIT_SNELL_PORT__": os.environ["DMIT_SNELL_PORT"].strip(),
    "__DMIT_SNELL_PSK__": os.environ["DMIT_SNELL_PSK"].strip(),
    "__DMIT_SNELL_USERKEY_LINE__": userkey_line,
    "__TAILSCALE_HOSTNAME__": os.environ["TAILSCALE_HOSTNAME"].strip(),
    "__TAILSCALE_AUTH_KEY__": os.environ["TAILSCALE_AUTH_KEY"].strip(),
    "__API_SECRET__": os.environ["API_SECRET"].strip(),
}

for k, v in replacements.items():
    content = content.replace(k, v)

with open(out_path, "w", encoding="utf-8") as f:
    f.write(content)
PYEOF

chmod 600 "${OUTPUT_YAML}"

# 同步生成 PF 白名单 IP 文件
{
  echo "# 由 mbp2t/render-config.sh 自动生成（请勿提交到公开仓库）"
  echo "# 如需临时追加 VPS IP，可直接编辑本文件或修改 secrets.local.env 中的 EXTRA_VPS_IPS"
  echo "${DMIT_PUBLIC_IP}"
  if [ -n "${EXTRA_VPS_IPS:-}" ]; then
    # 将逗号或空格分隔的额外 IP 逐行写入
    echo "${EXTRA_VPS_IPS}" | tr ', ' '\n' | sed '/^[[:space:]]*$/d'
  fi
} > "${OUTPUT_VPS_TXT}"

chmod 600 "${OUTPUT_VPS_TXT}"

echo "✅ 渲染完成！"
echo "  1) clash.md 配置文件 : ${OUTPUT_YAML}"
echo "  2) PF 白名单 IP 清单 : ${OUTPUT_VPS_TXT}"
echo ""
echo "下一步："
echo "  - 将 ${OUTPUT_YAML} 导入 clash.md 并确认连接正常"
echo "  - 安装/更新防火墙规则：sudo \"${SCRIPT_DIR}/pf/killswitch.sh\" install"
echo "  - 开启防泄漏铁闸：    sudo \"${SCRIPT_DIR}/pf/killswitch.sh\" on"
