# 📦 mbp2t-singbox — sing-box v1.14.8 单节点纯净方案（内置 Tailscale + PF 铁闸）

本目录与 [../mbp2t/](../mbp2t/)（`clash.md` 方案）**完全独立、互不干扰**。
专门针对 **sing-box v1.14.8**（官方免费开源 macOS 客户端 **SFM** 或纯命令行 **CLI**）打造，已通过官方 `sing-box v1.14.8 check` 严格校验，核心特性：

- **极度纯净**：只有 DMIT CN2 Snell v6 一条出口 + 内置 Tailscale Endpoint，零冗余规则。
- **内置 Tailscale（零 Mihomo `#3142` 报错）**：原生 `endpoints.tailscale` + 原生 `dns.servers.tailscale` + `preferred_by` MagicDNS，单 App 搞定公网与内网，不用再装独立 Tailscale App。
- **零 DNS 泄漏 + 零 IPv6 泄漏**：
  - 所有公网 DNS 均通过 `tls://1.1.1.1:853`（`detour: "proxy"` 走美国 DMIT）加密解析；
  - DNS 主动屏蔽全部 `AAAA` / `HTTPS` / `SVCB` IPv6 记录，路由层拦截公网 IPv6，PF 内核再封死物理网卡 IPv6 与 `53` 端口；
  - 规则集（`geosite-category-ads-all.srs`）通过 `http_clients` 走 DMIT 下载，锁死 PF 时照常更新。

```text
mbp2t-singbox/
├── config.json     # sing-box v1.14.8 完整配置（SFM 图形版 & CLI 通用，只需填 PSK 与 Auth Key）
├── killswitch.sh   # 独立 PF 铁闸 + 6 盏状态灯仪表盘（自动识别 172.19.0.1 TUN）
└── README.md       # 本说明文档
```

---

## 🚀 3 分钟上手

### 第 1 步：安装 `sing-box v1.14.8`（图形界面或纯 CLI 二选一）

- **方式 A（推荐 · 官方 macOS 图形客户端 SFM）**：
  - 去 [SagerNet/sing-box v1.14.8 Releases](https://github.com/SagerNet/sing-box/releases/tag/v1.14.8) 下载 **`SFM-1.14.8-Apple.pkg`** 安装（或运行 `brew install --cask sfm`）。
  - 免费开源，原生 macOS NetworkExtension，设置里自带 **`Always On`** 和 **`Include All Networks`** 开关。
- **方式 B（极客纯命令行 CLI）**：
  ```bash
  brew install sing-box
  ```

### 第 2 步：填 2 处密钥（复制成 `.local.json` 避免推到公开仓库）

```bash
cd /你的仓库路径/Self-Configuration
cp mbp2t-singbox/config.json mbp2t-singbox/config.local.json
```

编辑 `mbp2t-singbox/config.local.json`，只改 **2 处**（搜索 `YOUR_`）：
1. `"psk": "YOUR_SNELL_PSK"` → 改成你 DMIT 的真实 Snell v6 PSK
2. `"auth_key": "tskey-auth-YOUR_KEY"` → 填 Tailscale 后台生成的 Reusable Auth Key（**不填也行**：留空 `""` 时首次启动会在日志里打出登录链接，浏览器点一下授权即可）

> ⚠️ **别忘了你的 Tailscale ACL 放行**：
> `mbp2t-sb` 首次上线后，去 Tailscale 后台 `Machines` 找到 `mbp2t-sb`，点右侧 `...`：
> 1. 选 **Disable key expiry**（关闭过期）；
> 2. 把它的 IP 改成你 ACL 白名单里的 **`100.88.33.23`**（替换旧 `mbp2t`），或者把新 IP 加进 ACL 的 `ipset:level1`。

### 第 3 步：启动 `sing-box`

- **SFM 图形客户端**：点 Profiles → New Profile → 选择 Local 导入 `mbp2t-singbox/config.local.json`，打开主开关（建议同时打开设置里的 `Always On` 和 `Include All Networks`）。
- **纯命令行 CLI**：
  ```bash
  # 先做一次配置校验
  sing-box check -c mbp2t-singbox/config.local.json
  # 启动（创建 3 层 TUN 需要 sudo）
  sudo sing-box run -c mbp2t-singbox/config.local.json
  ```

### 第 4 步：与 PF 铁闸配合（加进 `~/.zshrc`）

```bash
export MBP2T_SB_KS="$HOME/你的路径/Self-Configuration/mbp2t-singbox/killswitch.sh"
alias sb-on='sudo "$MBP2T_SB_KS" on'
alias sb-off='sudo "$MBP2T_SB_KS" off'
alias sb-status='sudo "$MBP2T_SB_KS" status'
alias sb-portal='sudo "$MBP2T_SB_KS" portal 60'
alias sb-test='"$MBP2T_SB_KS" test'
```

> 说明：`mbp2t-singbox/killswitch.sh` 和 `mbp2t/killswitch.sh` **底层操作同一个系统 PF 铁闸锚点**，所以实际上已经实现了“合二为一”——无论你今天切去用 `clash.md` 还是用 `sing-box`，PF 铁闸都能无缝接管，绝不会互相冲突。

---

## 🧭 日常使用与内置 Tailscale 说明

- **重要前提（`sing-box` 官方当前限制 `#2743`）**：`sing-box` 的内置 Tailscale Endpoint 目前同样不支持把 DERP/WireGuard 通过 `detour` 套进 DMIT 隧道。
- **因此日常分两种状态切换，一眼通过 `sb-status` 确认**：
  1. **出门最严格防泄漏（`sb-on`）**：物理网卡只放行 DMIT `154.17.24.233`，拦截一切本地 DNS 和 IPv6。此时所有公网流量 100% 走美国 DMIT，哪怕关掉 `sing-box` 也是绝对断网状态（零泄漏）。
  2. **需要通过内置 Tailscale 连家里 `studio` / `mini` / `omarchy` 时（`sb-off`）**：保持 `sing-box` 运行，敲 `sb-off` 放开物理网卡让内置 Tailscale 握手——此时**所有浏览器/AI/公网流量依然 100% 走美国 DMIT**，同时内网 `100.88.33.x` 直接秒通；用完切回 `sb-on` 锁死。
  3. **酒店公网认证页**：敲 `sb-portal` 临时放行 60 秒，登录后按 `Ctrl+C` 立刻重锁。
  4. **彻底不用，恢复直连**：敲 `sb-off` + 关闭 SFM / `sing-box`。
