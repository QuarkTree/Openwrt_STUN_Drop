#!/bin/sh
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Copyright (C) 2026 QuarkTree
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU Affero General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU Affero General Public License for more details.
#
# You should have received a copy of the GNU Affero General Public License
# along with this program.  If not, see <https://gnu.org>.

set -e

echo "=== 开始部署 OpenWrt STUN / WebRTC 拦截方案 (stun_drop) ==="

if ! command -v nft >/dev/null 2>&1; then
    echo "❌ 错误：当前系统未检测到 nftables (fw4)，本脚本仅支持 OpenWrt 22.03 及以上版本。"
    exit 1
fi

if ! grep -q "/etc/firewall.user" /etc/config/firewall 2>/dev/null; then
    echo "正在将 /etc/firewall.user 注册到 /etc/config/firewall..."
    cat << "EOF" >> /etc/config/firewall

config include
	option path '/etc/firewall.user'
	option fw4_compatible '1'
EOF
fi

if [ -f /etc/firewall.user ]; then
    cp /etc/firewall.user "/etc/firewall.user.bak.$(date +%Y%m%d%H%M%S)"
    sed -i '/nft delete table inet stun_drop/,$d' /etc/firewall.user
    sed -i '/^exit 0$/d' /etc/firewall.user
else
    echo "#!/bin/sh" > /etc/firewall.user
fi

cat << "EOF" >> /etc/firewall.user

nft delete table inet stun_drop 2>/dev/null
nft -f - <<'NFT'
table inet stun_drop {
    set allowed_macs {
        type ether_addr
        elements = { 00:00:5e:00:53:01, 00:00:5e:00:53:02 }
    }

    chain prerouting {
        type filter hook prerouting priority -160; policy accept;

        meta l4proto != udp return
        udp length < 28 return
        @th,96,32 != 0x2112a442 return

        ether saddr @allowed_macs counter return

        ip daddr 17.0.0.0/8 counter return
        ip6 daddr { 2620:149::/32, 2a01:b740::/32, 2403:300::/32 } counter return
        udp dport { 3478-3497, 16384-16387, 16393-16402 } counter return

        counter drop
    }
}
NFT

if [ -f /etc/stun_drop.list ]; then
    while read -r mac; do
        [ -n "$mac" ] && nft add element inet stun_drop allowed_macs "{ $mac }" 2>/dev/null
    done < /etc/stun_drop.list
fi

exit 0
EOF

chmod +x /etc/firewall.user

cat << "EOF" > /usr/bin/stun-drop
#!/bin/sh
# SPDX-License-Identifier: AGPL-3.0-or-later
#
# Copyright (C) 2026 QuarkTree
#
# This program is free software: you can redistribute it and/or modify
# it under the terms of the GNU Affero General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU Affero General Public License for more details.
#
# You should have received a copy of the GNU Affero General Public License
# along with this program.  If not, see <https://gnu.org>.

LIST_FILE="/etc/stun_drop.list"
touch "$LIST_FILE"

MAC=$(echo "$2" | tr 'A-Z' 'a-z' | xargs)

show_help() {
    echo "STUN / WebRTC 豁免与状态管理工具"
    echo "用法:"
    echo "  stun-drop add <MAC地址>   # 添加设备豁免（自动转小写，立即生效且持久化）"
    echo "  stun-drop del <MAC地址>   # 删除设备豁免（立即生效）"
    echo "  stun-drop list            # 查看当前所有生效的豁免 MAC"
    echo "  stun-drop stat            # 查看规则详情与实时拦截数据包统计"
    echo "  stun-drop help            # 显示此帮助信息"
}

case "$1" in
    add)
        [ -z "$MAC" ] && echo "用法: stun-drop add <MAC地址>" && exit 1
        nft add element inet stun_drop allowed_macs "{ $MAC }" 2>/dev/null
        if [ $? -eq 0 ]; then
            grep -qxF "$MAC" "$LIST_FILE" || echo "$MAC" >> "$LIST_FILE"
            echo "✅ 已添加豁免并立即生效: $MAC"
        else
            echo "❌ 添加失败，请检查 MAC 格式（如 aa:bb:cc:dd:ee:ff）或确认防火墙规则已加载。"
        fi
        ;;
    del)
        [ -z "$MAC" ] && echo "用法: stun-drop del <MAC地址>" && exit 1
        nft delete element inet stun_drop allowed_macs "{ $MAC }" 2>/dev/null
        sed -i "/^$MAC$/d" "$LIST_FILE"
        if grep -qi "$MAC" /etc/firewall.user 2>/dev/null || grep -qi "$MAC" /etc/nftables.d/stun_drop.nft 2>/dev/null; then
            echo "⚠️ 已从当前生效内存中移除 $MAC，但因其写在初始规则列表里，重启防火墙后会恢复。如需永久删除请同步修改初始配置。"
        else
            echo "✅ 已永久移除豁免并立即生效: $MAC"
        fi
        ;;
    list)
        echo "=== 当前生效的 STUN 豁免 MAC 列表 ==="
        nft list set inet stun_drop allowed_macs
        ;;
    stat)
        echo "=== STUN 拦截规则实时统计 ==="
        nft list table inet stun_drop
        ;;
    help|-h|--help)
        show_help
        exit 0
        ;;
    *)
        show_help
        exit 1
        ;;
esac
EOF

chmod +x /usr/bin/stun-drop

nft delete table inet webrtc_block 2>/dev/null || true
rm -f /etc/nftables.d/block_webrtc.nft /usr/share/nftables.d/block_webrtc.nft /usr/bin/webrtc-mac /etc/webrtc_macs.list

echo "正在重载防火墙使规则生效..."
/etc/init.d/firewall restart

echo "✅ 部署完成！请使用 'stun-drop add <你的设备MAC>' 添加白名单，或运行 'stun-drop stat' 查看拦截统计。"
