# 💻 mbp2t — MacBook Pro 深圳/香港移动零泄漏极简手册

本目录一共只有 **2 个核心文件 + 本说明文档**，专为你在深圳、香港随身携带 MacBook Pro 打造，只用 **美国 DMIT CN2** 一台服务器：

```text
mbp2t/
├── clash.yaml      # 文件 1：clash.md 配置文件（只需填 1 处 PSK 即可直接导入）
├── killswitch.sh   # 文件 2：macOS 底层 PF 防泄漏铁闸 + 6 盏状态灯仪表盘
└── README.md       # 本说明文档
```

---

## 💡 3 个最容易搞懂的底层原理（消除疑惑）

### 1. 为什么 `clash.md` 界面里没有“TUN 模式开关”？`All Traffic` 是什么？
- **它天生就是 3 层（IP 层 TUN）！** `clash.md` 是苹果原生 NetworkExtension 客户端，只要主开关点亮，就已经创建了 `utun` 3 层虚拟网卡（Fake-IP `198.18.0.x`）接管全机流量，不再需要像普通桌面软件那样额外手动勾“TUN 模式”。
- **`All Traffic`（接管所有流量 / `Include All Networks`）**：苹果 NetworkExtension 的增强选项，会把系统底层进程流量也一并拉进 3 层隧道，防泄漏更彻底（如果不影响你的日常使用，建议打开）。

### 2. 为什么不再把 Tailscale 塞进 `clash.md`（或换 `sing-box`）？
- 实测 Mihomo（`#3142`）和 `sing-box`（`#2743`）目前都不支持稳定地把内置 Tailscale 套进上游代理隧道（开启 `dialer-proxy`/`detour` 会报错或官方未支持）。
- **最稳、最不折腾的做法**：**继续用已经跑通的 `clash.md` + 保留官方 Tailscale Mac App**！
  - [clash.yaml](clash.yaml) 已把 `100.64.0.0/10` 排除出 TUN（跟你原来 Surge Mac 里的 `tun-excluded-routes` **完全一致**），两个 3 层虚拟网卡各管各的，绝不打架；
  - 直接沿用你原来 ACL 里的 `mbp2t`（`100.88.33.23`），**Tailscale ACL 一行都不用改，也不用申请 Auth Key！**

### 3. IPv6 与 DNS 如何保证零泄漏？
- **彻底关死 IPv6**：深圳宽带/热点与香港 5G/Wi-Fi 几乎都默认下发公网 IPv6，已在 `clash.yaml` 与 PF 铁闸里双层封死，杜绝 IPv6 暴露所在地。
- **双层零 DNS 泄漏**：
  - `clash.yaml` 强制劫持全部 DNS，用纯 IP 加密 DoT/DoH（`1.1.1.1:853` / `8.8.8.8:853`）走美国 DMIT 隧道解析；
  - `killswitch.sh` 直接在内核层拦死物理网卡所有 `53` 端口（连发往本地路由器 `192.168.x.1:53` 的请求也会直接丢弃）。

---

## 🚀 首次配置（2 分钟搞定）

### 第 1 步：只填 1 处密码，导入 `clash.md`
> ⚠️ 因为本仓库是公开仓库，复制一份 `.local.yaml`（已被 `.gitignore` 忽略），不要把真实 PSK 提交到 GitHub：

```bash
cd /你的仓库路径/Self-Configuration
cp mbp2t/clash.yaml mbp2t/clash.local.yaml
```

打开 `mbp2t/clash.local.yaml`，只改 **1 处**：
- 把 `psk: "YOUR_SNELL_PSK"` 改成你 DMIT 的真实 Snell v6 PSK。

将 `mbp2t/clash.local.yaml` 导入免费的 **`clash.md`**（App Store：`Clash - Rule Based Proxy`），开启主开关，并在设置里打开 **`Always On` / `Connect On Demand`**（以及 **`All Traffic`**）。

### 第 2 步：在 `~/.zshrc` 加上 4 个快捷命令

```bash
export MBP2T_KS="$HOME/你的路径/Self-Configuration/mbp2t/killswitch.sh"
alias ks-on='sudo "$MBP2T_KS" on'
alias ks-off='sudo "$MBP2T_KS" off'
alias ks-status='sudo "$MBP2T_KS" status'
alias ks-portal='sudo "$MBP2T_KS" portal 60'
alias ks-test='"$MBP2T_KS" test'
```

执行 `source ~/.zshrc` 生效。

---

## 🧭 日常 4 大场景（一眼看灯，零心智负担）

### 随时确认当前到底锁没锁：`ks-status`
敲一下 `ks-status`，直接看 6 盏状态灯和底部的【综合结论】：
- 🟢 PF 总开关 / 🟢 铁闸规则 / 🟢 DNS+IPv6 封锁 / 🟢 `clash.md` 3层 TUN / ⚪ 官方 Tailscale / 🟢 实时出口 IP (`154.17.24.233`)
- 看到 **`🔒【绝对安全】`** 就是 100% 铁闸锁死且走美国 DMIT；
- 看到 **`🛡️【断网保护中】`** 就是铁闸锁死且已断网，零泄漏；
- 看到 **`🔓【自由直连模式】`** 就是已彻底解除锁死。

### 场景 1：出门跑深圳 / 香港（最高安全等级）
1. 确认 `clash.md` 已连接，官方 Tailscale App 处于关闭状态；
2. 敲 `ks-on`（开启后会自动弹出一次 6 盏灯仪表盘让你一眼确认）。

### 场景 2：在外面突然需要连回家里 `studio` / `mini` / `omarchy`
1. 敲 `ks-off`（此时 **`clash.md` 依然开着**，你的浏览器、AI 等公网流量照常 100% 走美国 DMIT，只是 PF 放开让官方 Tailscale 握手）；
2. 打开官方 **Tailscale Mac App**，直接连 `100.88.33.33` / `100.88.33.88` 等内网设备；
3. 用完关闭官方 Tailscale App，再敲 `ks-on` 重新上锁。

### 场景 3：遇到酒店 / 机场公网认证页打不开
- 敲 `ks-portal` 临时放行 60 秒完成网页登录，登录完按 `Ctrl+C` 立刻重锁（忘了按也会 60 秒后自动上锁）。

### 场景 4：不想用了，一键恢复一切直连
1. 敲 `ks-off`；
2. 关掉 `clash.md`（或切到 `Direct` 模式）。
*(如需彻底移除防火墙规则挂载，执行 `sudo "$MBP2T_KS" uninstall` 即可恢复系统原始 `/etc/pf.conf`。)*
