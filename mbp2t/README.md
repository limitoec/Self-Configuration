# 💻 mbp2t — MacBook Pro 深圳/香港移动零泄漏极简手册

本目录一共只有 **2 个核心文件 + 本说明文档**，专为你在深圳、香港随身携带 MacBook Pro 打造，只用 **美国 DMIT CN2** 一台服务器：

```text
mbp2t/
├── clash.yaml      # 文件 1：clash.md 配置文件（填入 PSK 和 Tailscale Auth Key 即可直接导入）
├── killswitch.sh   # 文件 2：macOS 底层 PF 防泄漏铁闸（一条命令上锁 / 解锁，防 IP + DNS + IPv6 泄漏）
└── README.md       # 本说明文档
```

---

## 💡 两个关键设计说明（为什么这样配）

### 1. IPv6 要不要开？会不会有助于 Tailscale 打洞？
**结论：彻底关闭（且防火墙直接拦死）！**
- **为什么必须关**：深圳宽带/手机热点和香港 5G/Wi-Fi 几乎都默认下发公网 IPv6。只要物理网卡允许 IPv6 出站，系统后台就可能绕过代理直接用你的真实 IPv6 连公网，瞬间暴露你在深圳还是香港。
- **Tailscale 不需要物理网卡 IPv6**：公网流量（浏览器 / AI / 金融 / 系统）100% 走 DMIT CN2 IPv4 加密隧道；内网 `100.x.y.z` 走内置 `TS-Internal`。
  > **已知内核限制（`MetaCubeX/mihomo#3142`）**：当前版本 Mihomo 给 `type: tailscale` 开启 `dialer-proxy` 会触发 `magicsock: Rebind IPv4 failed (tried [0])`，因此 `clash.yaml` 中已暂时注释 `dialer-proxy: "DMIT-CN2"`。
  > - **在 `ks-on` 锁死物理网卡期间**：所有公网流量 100% 走 DMIT（零泄漏），但内置 Tailscale 需等 `clash.md` 后续内核更新修复 `#3142` 并重新开启 `dialer-proxy` 后，才能在单 IP PF 锁死下同时握手；现阶段需要连内网设备时，可先 `ks-off` 使用。
  > - **Tailscale ACL 放行**：首次上线 `mbp2t-clash` 后，需在 Tailscale 后台把它的 IP 改成你 ACL 白名单里的 `100.88.33.23`（或把新 IP 加入 `ipset:level1`）并关闭 Key Expiry。

### 2. 如何保证 DNS 绝对不泄漏？
做了**双层铁闸**：
1. **`clash.yaml` 内层**：关闭 IPv6，开启 TUN `dns-hijack` + `fake-ip`，且只使用**纯 IP 的加密 DoT/DoH**（`tls://1.1.1.1:853#Proxy-Exit`、`tls://8.8.8.8:853#Proxy-Exit`）强制走美国 DMIT 隧道解析，不问任何国内或香港本地 DNS。
2. **`killswitch.sh` 外层**：macOS PF 内核直接**拦截物理网卡所有 UDP/TCP 53 端口**（哪怕是发往本地路由器 `192.168.x.1:53` 的请求也会直接丢弃），彻底堵死软件重启或断线瞬间的 DNS 抢跑泄漏。

---

## 🚀 首次配置（3 分钟完成）

### 第 1 步：安装 `clash.md` 并关闭独立 Tailscale App
1. 打开 Mac App Store，免费下载 **`Clash - Rule Based Proxy`**（官网 `clash.md`，认准开发者 `Open Sourced` / `OmniWide Media Limited`，免费无内购）。
2. **退出并卸载原有的独立 Tailscale App**（以后由 `clash.md` 内置接管，避免双虚拟网卡冲突）。

### 第 2 步：填写密钥并导入 `clash.md`
> ⚠️ 因为本仓库是公开仓库，建议复制成 `.local.yaml`（已被 `.gitignore` 忽略），不要把真实密码提交到 GitHub：

```bash
cd /你的仓库路径/Self-Configuration
cp mbp2t/clash.yaml mbp2t/clash.local.yaml
```

打开 `mbp2t/clash.local.yaml`，只改 **2 处**（搜索 `YOUR_` 就能找到）：
1. `psk: "YOUR_SNELL_PSK"` → 改成你 DMIT 的真实 Snell v6 PSK
2. `auth-key: "tskey-auth-YOUR_KEY"` → 去 Tailscale 后台 `Settings -> Keys` 生成一个 **Reusable Auth Key** 贴进去（首次连上后，记得去 Tailscale 后台找到 `mbp2t-clash` 点 **Disable key expiry** 关闭密钥过期）

然后把 `mbp2t/clash.local.yaml` 导入 **`clash.md`**，开启连接，并顺手在 `clash.md` 设置里打开 **`Always On` / `Connect On Demand`**。
*(注：如果 `clash.md` 日志提示 `state-dir` 权限问题，把 `state-dir: "./ts-state-mbp2t"` 这一行前面加 `#` 注释掉即可。)*

### 第 3 步：给防火墙脚本配 2 个极短的快捷命令
把下面几行加进你的 `~/.zshrc`（路径改成你本机仓库的实际位置）：

```bash
export MBP2T_KS="$HOME/你的路径/Self-Configuration/mbp2t/killswitch.sh"
alias ks-on='sudo "$MBP2T_KS" on'
alias ks-off='sudo "$MBP2T_KS" off'
alias ks-portal='sudo "$MBP2T_KS" portal 60'
alias ks-test='"$MBP2T_KS" test'
alias ks-status='"$MBP2T_KS" status'
```

执行 `source ~/.zshrc` 让命令生效。

---

## 🧭 日常使用（记住 3 个场景就够了）

### 场景 1：出门跑深圳 / 香港（开启严格防泄漏）
1. 确认 `clash.md` 已打开并连上 `DMIT-CN2`；
2. 终端敲一行：
   ```bash
   ks-on
   ```
3. 以后无论你合盖唤醒、切高铁/咖啡厅/酒店 Wi-Fi 还是连香港 5G 热点，只要 DMIT 没通，整机处于**绝对断网状态**，一滴流量和 DNS 都漏不出去；一旦 DMIT 连通，所有公网流量 100% 走美国，内网 `100.x.y.z` 自动走内置 Tailscale。

### 场景 2：遇到需要网页登录的酒店 / 机场 Wi-Fi
- 如果认证页本身就是局域网 IP（如 `192.168.x.1`）：直接打开就能认证，不用动防火墙。
- 如果认证页跳到了公网域名打不开：敲一行
  ```bash
  ks-portal
  ```
  它会临时解锁 60 秒让你完成网页登录，登录完按 **`Ctrl + C`** 立刻重新上锁（忘了按也会在 60 秒后自动锁死）。

### 场景 3：不想用了，一键恢复一切正常直连
只需要 **两步**：
1. 终端敲：
   ```bash
   ks-off
   ```
2. 关掉 `clash.md`（或在 `clash.md` 里切到 `Direct` 模式）。

电脑立刻 100% 恢复出厂普通的直连上网；如果连防火墙挂载也想彻底清理干净，执行 `sudo "$MBP2T_KS" uninstall` 即可恢复系统原始 `/etc/pf.conf`。

---

## ✅ 上路前必做的 2 次防泄漏验真

1. **开着 `ks-on` + 开着 `clash.md`**：
   - 运行 `ks-test` → 应返回美国 DMIT 的 IP（`154.17.24.233`）。
   - 浏览器打开 `https://browserleaks.com/dns` 和 `https://ipleak.net` → 出口 IP 和 DNS 服务器都应只有美国（绝不出现深圳/中国大陆/香港运营商 DNS，且 IPv6 显示不可达/未检测到）。
2. **开着 `ks-on` + 关掉 `clash.md`**：
   - 运行 `ks-test` → 必须显示**拦截/超时**（连不上任何公网网站），证明断网保护 100% 生效！
3. 测试完重新打开 `clash.md`，几秒内自动恢复上网。
