# 💻 mbp2t — MacBook Pro 独享 · 移动零泄漏断网保护方案

专为随身携带、频繁切换公共 Wi-Fi（酒店 / 咖啡厅 / 机场 / 高铁 / 手机热点）的 MacBook Pro 打造。
基于 **`clash.md`（Mihomo v1.19.33+ / Apple NetworkExtension）** + **美国 DMIT Snell v6** + **内置 `type: tailscale`** + **macOS 底层 PF 防火墙铁闸（Strict Kill Switch）**，实现：

> **要么彻底断网（零字节外泄），要么 100% 经由指定美国加密隧道出站；同时无需安装独立 Tailscale App，零双 TUN 冲突直连家中/内网设备。**

---

## 🧭 整体架构

```mermaid
flowchart LR
    Apps["MacBook Pro 全部应用 & 终端"] --> TUN["clash.md 虚拟网卡 (utun*)<br/>Fake-IP + 规则分流 + 广告/隐私拦截"]
    TUN -->|"全部公网流量 & 远程 DNS<br/>(默认含国内站点，零 DIRECT 泄漏)"| Exit["Proxy-Exit -> Auto-Fallback<br/>🇺🇸 DMIT-CN2 (Snell v6)"]
    TUN -->|"100.64.0.0/10 & *.ts.net"| TS["TS-Internal (内置 tsnet)<br/>dialer-proxy: Auto-Fallback"]
    TS -->|"控制面 & DERP 全部走隧道"| Exit
    TUN -->|"localhost / 11434 / orb.local / 局域网"| Local["本机 / 物理局域网 DIRECT"]
    Exit --> PF["macOS 底层 PF 防火墙铁闸<br/>com.mbp2t.killswitch"]
    PF -->|"仅放行白名单 VPS IP + DHCP/LAN"| Net["物理网卡 en0..en10 (Wi-Fi / USB)"]
    PF -.->|"拦截其余全部公网 IPv4 & IPv6<br/>(含明文 DNS 53 端口)"| Drop["❌ DROP (绝对断网)"]
```

---

## 🔄 与原 Surge Mac（全屋网关版）的关键差异

| 维度 | 原 Mac mini Surge Mac | 本目录 `mbp2t` (`clash.md` + PF) |
| :--- | :--- | :--- |
| **服务对象** | 全屋多设备网关（LG TV / Apple TV / Google Home / NAS 等 `SRC-IP` 分流） | **仅此 MacBook Pro 独享**，移除所有 `SRC-IP` 与局域网共享 |
| **端口暴露** | `http-listen = 0.0.0.0`、`http-api = 0.0.0.0:6166` | **仅监听 `127.0.0.1`**（`allow-lan: false`），杜绝公网 Wi-Fi 被扫端口 |
| **Tailscale 形态** | 独立 Tailscale App + Surge `tun-excluded-routes` 避让 | **`clash.md` 内置 `type: tailscale`**（单 TUN 无冲突），`100.64.0.0/10` **必须**进入 TUN 由内置 `tsnet` 接管 |
| **公网默认策略** | 国内直连 (`Mainland` / `ChinaMax` / 国内 DNS `223.5.5.5`) | **外出零泄漏模式**：所有公网与 DoT/DoH DNS（`1.1.1.1`/`8.8.8.8` 纯 IP + `#Proxy-Exit`）全部强制走美国隧道 |
| **规则集更新** | 走默认链路 | 全部指定 `proxy: Proxy-Exit`，在 PF 铁闸锁死时照常更新 |
| **MITM / 重写** | 开启 MITM 证书做知乎 UA / Google.cn 重写 | `clash.md` 专注纯代理内核，无需安装根 CA 证书，更轻更安全 |
| **隐私安全** | 真实 IP/PSK 容易误提交 | 所有私有参数存放在被 `.gitignore` 忽略的 `*.local.*` 文件中 |

---

## 📁 文件清单

```text
mbp2t/
├── README.md                     # 本使用手册
├── clash.template.yaml           # clash.md (Mihomo) 脱敏配置模板
├── secrets.example.env           # 本地敏感参数模板（复制为 secrets.local.env）
├── render-config.sh              # 一键渲染本地 clash 配置与 PF 白名单
└── pf/
    ├── com.mbp2t.killswitch.tmpl # macOS PF 防火墙锚点模板
    ├── vps_ips.example.txt       # VPS 公网 IP 白名单模板
    └── killswitch.sh             # PF 防火墙一键管理工具
```

> ⚠️ **公开仓库安全提示**：仓库已配置 `.gitignore` 忽略所有 `*.local.env`、`*.local.yaml`、`*.local.txt`。请**永远不要**直接把真实 IP、Snell PSK、Tailscale Auth Key 写进 `clash.template.yaml` 或 `secrets.example.env` 中提交。

---

## 🚀 首次配置（5 分钟落地）

### 第 1 步：准备本地私有参数

```bash
cd /你的仓库路径/Self-Configuration
cp mbp2t/secrets.example.env mbp2t/secrets.local.env
```

编辑 `mbp2t/secrets.local.env`，填入：
- `DMIT_PUBLIC_IP`：你的美国 DMIT 公网 IPv4（**必须填 IP，不能填域名**，否则 PF 锁死后无法解析域名）
- `DMIT_TAILSCALE_IP`：DMIT 在 Tailnet 中的 `100.x.y.z` IP
- `DMIT_SNELL_PORT` / `DMIT_SNELL_PSK`（如服务端开启了 Snell v6 `userkey`，也一并填入）
- `TAILSCALE_AUTH_KEY`：去 Tailscale 后台 `Settings -> Keys` 生成一个 **Reusable Auth Key**
- `API_SECRET`：自定义一个本地强密码

### 第 2 步：一键渲染配置与防火墙白名单

```bash
./mbp2t/render-config.sh
```

脚本会自动生成两个**仅存本机、不入 Git** 的文件（权限自动设为 `600`）：
1. `mbp2t/mbp2t-clash.local.yaml`（供导入 `clash.md`）
2. `mbp2t/pf/vps_ips.local.txt`（供 macOS PF 防火墙放行）

### 第 3 步：导入 `clash.md` 并验证

1. 确认 MacBook 上**已退出或卸载官方独立的 Tailscale App**（避免与内置 `type: tailscale` 冲突）。
2. 将 `mbp2t/mbp2t-clash.local.yaml` 导入 **`clash.md`** 并启动连接（确保客户端内开启 TUN / 增强模式）。
3. 首次连接成功后：
   - 去 Tailscale Admin Console，找到新上线的 `mbp2t-clash` 设备，点击右侧菜单选择 **Disable key expiry（关闭密钥过期）**；
   - 测试内网连通性（例如 `ping` 或 `ssh` 你的 Mac Studio / NAS 的 `100.x.y.z`）；
   - 如 `clash.md` 沙盒日志提示 `state-dir` 权限报错，可将 `mbp2t-clash.local.yaml` 中的 `state-dir: "./ts-state-mbp2t"` 注释掉，使用 App 默认沙盒目录。

### 第 4 步：安装并测试 macOS PF 铁闸

先安装锚点（此步骤仅做语法校验与挂载，**不会立即断网**）：

```bash
sudo ./mbp2t/pf/killswitch.sh install
```

确认 `clash.md` 已正常连接美国 DMIT 后，开启严格防泄漏锁死：

```bash
sudo ./mbp2t/pf/killswitch.sh on
```

### 第 5 步：配置 `~/.zshrc` 快捷命令（强烈推荐）

把以下别名加入 `~/.zshrc`（将路径替换为你本机克隆仓库的实际路径）：

```bash
export MBP2T_KS="$HOME/你的路径/Self-Configuration/mbp2t/pf/killswitch.sh"

alias ks-on='sudo "$MBP2T_KS" on'
alias ks-off='sudo "$MBP2T_KS" off'
alias ks-reload='sudo "$MBP2T_KS" reload'
alias ks-portal='sudo "$MBP2T_KS" portal 60'
alias ks-status='"$MBP2T_KS" status'
alias ks-test='"$MBP2T_KS" test'
```

执行 `source ~/.zshrc` 即可随时一键操作。

---

## 🛠️ 日常高频场景操作指南

### 1. 偶尔需要直连时，是不是直接关掉 `clash.md` 就行？

**不是！**
- 如果你当前开着 PF 防火墙铁闸（`ks-on`），**直接关闭 `clash.md` 会导致整台电脑彻底断网**——这恰恰证明防泄漏铁闸生效，杜绝任何后台 App 趁机直连暴露本地 IP。
- **正确做法（比如回到家里的信任网络，想临时直连国内）：**
  1. 先执行 `ks-off` 解除 PF 铁闸；
  2. 再关闭 `clash.md`（或在 `clash.md` 中切到 `Direct` 模式）；
  3. 下次出门前，重新打开 `clash.md`（`Rule` 模式）并执行 `ks-on`。

### 2. 出差遇到酒店 / 机场 / 高铁 Wi-Fi 网页认证（Captive Portal）怎么办？

- **常见局域网网关认证页**（`192.168.x.x` / `10.x.x.x` / `172.16.x.x`）：PF 规则已默认放行局域网与 DHCP，认证页可直接打开；认证完成后隧道自动接通，全程零外泄。
- **少数使用公网 IP / 域名跳转的认证页**：在终端运行：
  ```bash
  ks-portal   # 临时解锁 60 秒（也可指定秒数，如 sudo "$MBP2T_KS" portal 90）
  ```
  完成网页登录后按 `Ctrl + C` 立刻重新上锁；即使忘记按，倒计时结束也会**自动重新锁死**。

### 3. 如何验证防泄漏真的 100% 生效？

建议在出门前做一次“双态实测”：
1. **开启 `ks-on` + 打开 `clash.md`** -> 运行 `ks-test`：应返回你美国 DMIT VPS 的 IP 与归属地。
2. **保持 `ks-on` + 关掉 `clash.md`** -> 再次运行 `ks-test`：应显示**超时/被拦截**（无法拿到任何公网 IP），说明物理网卡已被彻底锁死。
3. **测试完重新打开 `clash.md`** -> 几秒内网络自动恢复走美国出口。

### 4. 顺手开启的 macOS 本机安全加固（公共 Wi-Fi 防扫描）

- `系统设置 -> 网络 -> 防火墙`：开启 macOS 应用防火墙，并在选项中勾选 **启用隐身模式（Stealth Mode）**（不回应同 Wi-Fi 下他人的 Ping / 端口探测）。
- `系统设置 -> Wi-Fi -> 详细信息`：公共 Wi-Fi 开启 **专用无线局域网地址（Private Wi-Fi Address）**。

---

## 🔮 未来如何添加 RackNerd 小 VPS 与甲骨文 OCI 免费服务器？

### 值不值得加？怎么安排最好？
非常建议作为**灾备与防断联冗余**加入：
- **单节点风险**：在 PF 铁闸开启状态下，若唯一的 DMIT VPS 维护或线路临时中断，整台笔记本将彻底失联。
- **推荐分工**：
  - 如果 **RackNerd 是美国机房**：强烈建议加入 `Auto-Fallback` 自动故障转移组（排在 `DMIT-CN2` 之后）。主力一断，120 秒内自动无缝切到 RackNerd，同时 `TS-Internal` 也能继续在线，全程不用关 PF 防火墙！
  - 如果 **OCI 是非美国地区**（如日本/新加坡/韩国）且你希望公网出口 IP 严格保持美国：建议只加入 `Proxy-Exit` 作为**手动应急备选**，不要放进 `Auto-Fallback`，避免无感知漂移出口国家；如果 OCI 也是美国机房，同样可以放进 `Auto-Fallback`。

### 以后添加只需 4 步（不到 2 分钟）

1. **在 `mbp2t/clash.template.yaml` 中启用备用节点**：
   - 取消 `proxies:` 底部 `RackNerd-US` / `OCI-Backup` 的注释并填入服务器信息（支持 `snell`、`vless`、`trojan`、`hysteria2`、`ss` 等任意 Mihomo 协议）；
   - 将节点名加入 `Proxy-Exit`（需要自动故障转移的美国节点同时加入 `Auto-Fallback`）。
2. **把新 VPS 的公网 IPv4 加入白名单**：
   - 在 `mbp2t/secrets.local.env` 中设置：
     ```bash
     EXTRA_VPS_IPS="你的RackNerd公网IP 你的OCI公网IP"
     ```
3. **重新渲染本地配置与白名单**：
   ```bash
   ./mbp2t/render-config.sh
   ```
4. **导入更新后的 `mbp2t-clash.local.yaml` 到 `clash.md`，并热重载 PF 白名单**：
   ```bash
   ks-reload
   ```
   无需重启电脑，也无需关闭防泄漏锁死，新 VPS 立刻生效！
