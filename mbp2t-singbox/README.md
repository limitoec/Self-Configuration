# 📦 mbp2t-singbox — MacBook Pro 移动办公纯净方案（sing-box v1.14 · VLESS+REALITY / Shadow-TLS v3 + 内置 Tailscale + PF 铁闸）

本目录适用于**不安装 Surge 的 MacBook Pro（随身携带、频繁切换酒店/咖啡馆/热点 Wi-Fi）**，与 [../mbp2t/](../mbp2t/)（Clash）和 [../omarchy-singbox/](../omarchy-singbox/)（Linux）完全独立、共用同一套 DMIT 服务端。

已升级告别裸 `5134` Snell v6（防止 GFW 对无 TLS 外壳全加密流的 180s/360s 动态阻断），核心特性：

- **双真 TLS 1.3 外壳出口（默认主力 `DMIT-REALITY`）**：
  - **`DMIT-REALITY`（443，默认主力）**：`VLESS + REALITY + XTLS-Vision`（伪装 `www.usc.edu` + Chrome uTLS，服务端带 Fallback 限速防偷流量），抗审查最强、延迟最低；
  - **`DMIT-Snell-STLS`（8443，备选）**：`Shadow-TLS v3 (strict)` 包裹现有 Snell v6；
  - **`DMIT-CN2`（5134，兜底）**：保留原裸 Snell v6 作手动兜底。
- **内置 Tailscale（零独立 App 冲突）**：原生 `endpoints.tailscale` + `dns.servers.tailscale` + `preferred_by` MagicDNS，出门单 App 搞定公网与内网 `100.88.33.x`。
  - *（注：如果你更习惯在 macOS 上跑官方 Tailscale 独立 App，也可以删掉 `endpoints` 里的 `ts-ep`、把 `100.64.0.0/10` 放进 `route_exclude_address`，像 `omarchy-singbox` 一样外部共存。）*
- **零 DNS 泄漏 + 零 IPv6 泄漏 + PF 内核铁闸**：
  - 公网 DNS 全部经 `tls://1.1.1.1:853`（`detour: "proxy"` 走美国 DMIT）加密解析，并开启 `optimistic: true` 防偶发抖动；
  - 主动拦截 `AAAA`/`HTTPS`/`SVCB` 与公网 IPv6，配合 `killswitch.sh` 在物理网卡层封死 IPv6 与 `53` 端口（`killswitch.sh` 按 IP `154.17.24.233` 放行，升级到 443/8443 无需改任何 PF 规则）。

```text
mbp2t-singbox/
├── config.json     # sing-box v1.14+ 脱敏模板（SFM 与 CLI 通用）
├── killswitch.sh   # macOS PF 防泄漏铁闸 + 6 盏状态灯仪表盘
└── README.md       # 本说明文档
```

---

## 🚀 3 分钟上手（无 Surge 的 MacBook 怎么装？）

### 第 1 步：选客户端（随身携带推荐 **SFM**，极客可选 **CLI**）

- **方式 A（最推荐 · 官方 macOS 图形版 SFM）**：
  - 下载 [SagerNet/sing-box Releases](https://github.com/SagerNet/sing-box/releases) 里的 `SFM-1.14.x-Apple.pkg`（或 `brew install --cask sfm`）。
  - **为什么带出门推荐 SFM**：原生 macOS NetworkExtension，休眠唤醒、切酒店/咖啡馆 Wi-Fi 不断链，设置里自带 **`Always On`** 与 **`Include All Networks`** 开关，不需要在终端常驻 `sudo`。
- **方式 B（纯命令行 CLI + Zashboard）**：
  ```bash
  brew install sing-box
  ```
  配合配置里的 `clash_api`（`127.0.0.1:9090`），浏览器打开 Zashboard 即可像 Omarchy 一样可视化看流量和切节点。

### 第 2 步：填密钥（复制到 `.local.json`，已被 `.gitignore` 忽略，绝不推送 GitHub）

```bash
cd ~/Dev/self-configuration
cp mbp2t-singbox/config.json mbp2t-singbox/config.local.json
```

编辑 `mbp2t-singbox/config.local.json`，替换以下占位符（对应值都在你的 `dmit-tls-client.local.json` 里）：
1. **`DMIT-REALITY`（主力必填）**：`YOUR_DMIT_VLESS_UUID`、`YOUR_DMIT_REALITY_PUBKEY`、`YOUR_DMIT_REALITY_SHORTID`
2. **`DMIT-Snell-STLS` / `DMIT-CN2`（备用）**：`YOUR_DMIT_SHADOWTLS_PASSWORD`、`YOUR_SNELL_PSK`
3. **`ts-ep`（内置 Tailscale）**：`tskey-auth-YOUR_KEY`（留空 `""` 也可，首次启动在日志里点登录链接授权）
4. **`clash_api.secret`**：填一个本地控制面板密码

> ⚠️ **Tailscale ACL 提醒**：
> `mbp2t-sb` 首次上线后，去 Tailscale 后台 `Machines` 找到 `mbp2t-sb`：关闭 Key Expiry，并确认其 IP 在 ACL 允许范围内。

### 第 3 步：校验并启动

- **SFM 图形版**：打开 SFM → `Profiles` → `New Profile` → `Local` 导入 `mbp2t-singbox/config.local.json`，打开总开关（推荐勾选 `Always On` 和 `Include All Networks`）。
- **纯命令行 CLI**：
  ```bash
  sing-box check -c mbp2t-singbox/config.local.json
  sudo sing-box run -c mbp2t-singbox/config.local.json
  ```

### 第 4 步：配合 PF 铁闸（随身出门防泄漏，写入 `~/.zshrc`）

```bash
export MBP2T_SB_KS="$HOME/Dev/self-configuration/mbp2t-singbox/killswitch.sh"
alias sb-on='sudo "$MBP2T_SB_KS" on'
alias sb-off='sudo "$MBP2T_SB_KS" off'
alias sb-status='sudo "$MBP2T_SB_KS" status'
alias sb-portal='sudo "$MBP2T_SB_KS" portal 60'
alias sb-test='"$MBP2T_SB_KS" test'
```

---

## 🧭 随身出门日常用法

1. **酒店 / 咖啡馆公网 Wi-Fi**：
   - 先敲 `sb-portal` 临时解锁 60 秒完成 Captive Portal 网页登录，登完按 `Ctrl+C` 自动重新锁死；
   - 日常保持 **`sb-on` + SFM 开启**：物理网卡只放行美国 DMIT `154.17.24.233`，零 DNS/IPv6 泄漏。
2. **需要连家里 `dellpromax` / `omarchy-xiaoxin` / `m6` 时**：
   - 因 `sing-box` 内置 Tailscale（`#2743`）暂不支持通过代理握手，敲一下 `sb-off` 放行物理网卡让内置 Tailscale 建连（此时公网流量仍 100% 走 DMIT 443 REALITY），用完敲回 `sb-on`。
3. **随时一键看状态**：敲 `sb-status` 查看 6 盏状态灯，敲 `sb-test` 确认出口 IP 为 `154.17.24.233`。
