# 🖥️ omarchy-singbox — Omarchy (Arch Linux) 原生 sing-box v1.14 方案

适用于 **Omarchy Linux（`dellpromax`、`omarchy-xiaoxin`）**：系统原生 `sing-box`（systemd + TUN）与外部原生 `tailscaled` 彻底解耦共存，摆脱旁路由 DNS/网关割裂与 Tailscale DERP Exit Node 卡顿。

## ✨ 核心架构

- **数据面（`sing-box.service`，`sb-tun0` TUN 模式）**：
  - **主力出口 `dmit-reality`（443）**：`VLESS + REALITY + XTLS-Vision`（`www.usc.edu` TLS 1.3 + Chrome uTLS，服务端带 Fallback 限速防偷流量），彻底告别 GFW 对裸全加密流的 180s/360s 动态封端口；
  - **二号备选 `dmit-snell-stls`（8443）**：`Shadow-TLS v3 (strict)` 包裹 DMIT Snell v6；
  - **Google / Gemini / DeepMind / Antigravity / OpenAI / Anthropic 硬锁 `dmit-reality`**：绝不自动切到被送中的备用机（无 `urltest` 自动乱跳）；
  - **本地离线规则集**：直接挂载 Arch 官方包 `sing-geosite-rule-set`、`sing-geoip-rule-set`（`/usr/share/sing-box/rule-set/*.srs`），国内直连、海外代理，零远程下载依赖；
  - **防污染 + 防抖动 DNS**：systemd drop-in（`systemd/sing-box-dns.conf`）启动时自动通过 `resolvectl` 将 `sb-tun0` 设为 `~.`（关闭 DoT，指向 `172.19.0.2` 交由 `sing-box` 劫持分流：`geosite-cn` 走阿里 DoH `223.5.5.5`，海外走经代理的 Cloudflare DoH `1.1.1.1`，并开启 `optimistic: true`）；停服务时 `sb-tun0` 消失自动恢复，不破坏 `/etc/resolv.conf`。
- **控制面（外部原生 `tailscaled`）**：
  - 关闭 Exit Node（`tailscale set --exit-node= --accept-dns=true`），只做内网组网、SSH 和 `*.ts.net` 分裂 DNS；
  - 路由顶部加入 **`process_name: ["tailscaled"] -> direct`** 与 `route_exclude_address: ["100.64.0.0/10", "fc00::/7"]`，防止 Tailscale 每 5 分钟 27 路全球 DERP 探针冲进代理节点。
- **本地安全面板（Zashboard）**：
  - 监听 `127.0.0.1:9090` + 随机 `secret` 鉴权（无密钥返回 `401`），前端静态文件放在 `/var/lib/sing-box/ui`，浏览器或 Omarchy 启动器打开 **`http://127.0.0.1:9090/ui/`** 即可实时观测流量与日志。

```text
omarchy-singbox/
├── sing-box/
│   └── config.example.json   # sing-box v1.14 脱敏模板（本地填好的 config.json 已 gitignore）
├── systemd/
│   └── sing-box-dns.conf     # systemd-resolved 自动接管/还原 sb-tun0 DNS 的 drop-in
├── scripts/
│   ├── apply.sh              # 一键校验、安装配置与 drop-in、关 Exit Node、重启并验收
│   └── rollback.sh           # 一键停 sing-box 并回退到 Tailscale Exit Node
└── README.md                 # 本说明文档
```

---

## 🚀 新机器部署步骤

### 1. 安装 Arch 官方包
```bash
omarchy pkg add sing-box sing-geosite-rule-set sing-geoip-rule-set
```

### 2. 复制并填写本地配置（已加入 `.gitignore`，不会提交密钥）
```bash
cd ~/Dev/self-configuration/omarchy-singbox
cp sing-box/config.example.json sing-box/config.json
```
将 `sing-box/config.json` 中的占位符（`YOUR_DMIT_*`、`YOUR_RACK2_*`、`clash_api.secret`）替换为真实值。

### 3. 一键校验并生效（开机自启）
```bash
./scripts/apply.sh
```

### 4. 安装本地 Zashboard 面板 & Omarchy 启动器图标（可选）
```bash
# 下载 Zashboard 静态包到 /var/lib/sing-box/ui
curl -fsSL -x http://127.0.0.1:7890 -o /tmp/zashboard.zip \
  https://github.com/Zephyruso/zashboard/releases/latest/download/dist.zip
sudo install -d -o sing-box -g sing-box -m 0755 /var/lib/sing-box/ui
sudo bsdtar -xf /tmp/zashboard.zip --strip-components=1 -C /var/lib/sing-box/ui
sudo chown -R sing-box:sing-box /var/lib/sing-box/ui
rm -f /tmp/zashboard.zip

# 注册 Omarchy 启动器 WebApp
omarchy webapp install "Zashboard" "http://127.0.0.1:9090/ui/" "/var/lib/sing-box/ui/pwa-512x512.png"
```

---

## 🛠️ 日常维护命令

```bash
systemctl status sing-box                    # 查看运行状态
sudo systemctl restart sing-box              # 重启服务
sudo systemctl stop sing-box                 # 临时停止（DNS 自动恢复）
./scripts/apply.sh                           # 修改 config.json 后一键生效
./scripts/rollback.sh rack2                  # 紧急回退到 Tailscale Exit Node
journalctl -u sing-box -f                    # 查看实时日志
```
