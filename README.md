# OpenWrt 网关级 STUN / WebRTC 拦截与分流方案 (`stun_drop`)

[![License: AGPL v3](https://img.shields.io/badge/License-AGPLv3-blue.svg)](./LICENSE)

本方案通过在 OpenWrt 的 `nftables` 防火墙底层挂载独立规则表（`inet stun_drop`），利用 **STUN 协议特征码匹配（DPI）** 精准拦截局域网内的标准 WebRTC 流量，防止代理环境下的真实 IP 泄漏或非授权 P2P 连接。同时内置**设备 MAC 白名单**、**常用音视频通信豁免**以及**配套命令行管理工具**。

---

## 仓库文件说明

* `README.md`：项目说明与部署指南
* `install.sh`：全自动一键安装脚本（自动备份原有配置、注册防火墙、部署规则与管理命令）
* `uninstall.sh`：全自动一键卸载脚本（无损清理规则表、管理命令与持久化文件，保留原有其他自定义配置）
* `firewall.user`：适用于 `/etc/firewall.user` 的防泄漏规则脚本（已剥离其他私有规则）
* `stun_drop.nft`：适用于 `/etc/nftables.d/` 的原生 `firewall4` 规则片段
* `stun-drop`：适用于 `/usr/bin/stun-drop` 的动态 MAC 白名单与统计命令行管理工具

---

## 核心特性

* **协议特征精准拦截**：直接识别 UDP 载荷中的 STUN Magic Cookie（`0x2112a442`），无视端口变化，全面阻断标准 WebRTC 探测。
* **兼容 OpenClash（Fake-IP & IPv6）**：挂载于 `prerouting` 钩子并设置优先级为 `-160`（`mangle - 10`），抢在 OpenClash 透明代理劫持流量之前执行拦截；支持 IPv4 与 IPv6 双栈。
* **常见通信软件无缝放行**：
  * **微信 / QQ 语音视频**：采用腾讯私有 UDP 封装协议，不含标准 STUN 特征码，默认完全不受影响。
  * **FaceTime / FaceTime Audio**：通过苹果专属 IPv4/IPv6 网段及媒体端口精确放行，确保全屋苹果设备通话畅通。
* **本机自动豁免**：规则仅作用于外部进入路由器的 `prerouting` 链，路由器本机（`127.0.0.1` 及本机主动对外请求）走 `output` 链，自动豁免。
* **动态白名单管理**：基于 `nftables` 命名集合（Named Set），支持通过 `stun-drop` 命令行工具实时增删豁免设备 MAC，无需重启防火墙且支持重启持久化。

---

## 快速部署与卸载

### 方式一：使用一键脚本（最推荐）

#### 安装
```bash
chmod +x install.sh
sh install.sh
```
脚本会自动完成以下操作：
1. 检测系统是否支持 `nftables`（`fw4`）。
2. 自动检查并在 `/etc/config/firewall` 中注册 `/etc/firewall.user` 包含项。
3. 自动备份现有的 `/etc/firewall.user`（保留原有自定义规则），无损追加 `stun_drop` 规则。
4. 安装 `/usr/bin/stun-drop` 命令行管理工具并重载防火墙使其立即生效。

安装完成后，使用 `stun-drop add <你的设备MAC>` 添加需要豁免的设备即可。

#### 卸载
```bash
chmod +x uninstall.sh
sh uninstall.sh
```
卸载脚本会自动备份并无损剥离 `/etc/firewall.user` 中的 `stun_drop` 规则块、删除内存规则表、清理 `/usr/bin/stun-drop` 及白名单持久化文件，并重载防火墙（不会影响你原有的其他防火墙规则）。

---

### 方式二：手动部署（二选一）

#### A. 通过 `/etc/firewall.user` 挂载
确保 `/etc/config/firewall` 包含 `include` 配置后，将仓库中的 `firewall.user` 内容（请将示例 MAC `00:00:5e:00:53:01, 00:00:5e:00:53:02` 替换为你的实际设备 MAC）追加至 `/etc/firewall.user` 末尾（确保 `exit 0` 位于最后一行）：

```text
config include
	option path '/etc/firewall.user'
	option fw4_compatible '1'
```

#### B. 使用原生 `.nft` 文件挂载
修改 `stun_drop.nft` 中的示例 MAC 后，将其复制到 `/etc/nftables.d/` 目录即可自动加载（注意避免与 `/etc/firewall.user` 重复挂载）：

```bash
mkdir -p /etc/nftables.d
cp stun_drop.nft /etc/nftables.d/stun_drop.nft
```

随后安装命令行管理工具并重载防火墙：

```bash
cp stun-drop /usr/bin/stun-drop
chmod +x /usr/bin/stun-drop
/etc/init.d/firewall restart
```

---

## 日常使用指南

| 指令 | 功能说明 | 示例 |
| :--- | :--- | :--- |
| `stun-drop add <MAC>` | 动态添加豁免设备（自动转小写，毫秒级生效并持久化） | `stun-drop add 00:00:5e:00:53:01` |
| `stun-drop del <MAC>` | 动态移除设备豁免（立即生效） | `stun-drop del 00:00:5e:00:53:01` |
| `stun-drop list` | 查看当前所有生效的白名单 MAC 地址 | `stun-drop list` |
| `stun-drop stat` | 查看完整的规则链结构与实时放行/拦截数据包计数 | `stun-drop stat` |
| `stun-drop help` | 显示命令行帮助说明 | `stun-drop help` |

---

## 注意事项

1. **关闭终端随机 MAC**：iOS、Android 和 Windows 默认开启“私有 Wi-Fi 地址 / 随机硬件地址”。豁免设备需在连接当前 Wi-Fi 的设置中关闭此功能，使用物理 MAC 才能稳定命中白名单。
2. **端口放行微调**：规则中放行了 `3478-3497` 端口以兼容 Fake-IP 模式下的 FaceTime。若发现部分网页端 WebRTC 借用 `3478` 端口穿透成功，可将该端口范围从规则中移除，仅保留 `16384-16387, 16393-16402` 并在 OpenClash 中将 Apple 相关域名加入 Fake-IP 过滤。
3. **OpenClash 重载检查**：在 OpenClash 网页端点击“应用配置”或“重启”后，可运行 `stun-drop stat` 确认规则表是否依然存在；如插件重载清空了自定义表，可将规则同步写入 OpenClash 的 **“插件设置 -> 开发者选项”** 中。

---

## 开源许可证 (License)

本项目基于 **GNU Affero General Public License v3.0 (AGPL-3.0)** 协议开源，完整条款请参阅仓库根目录下的 [LICENSE](./LICENSE) 文件。
