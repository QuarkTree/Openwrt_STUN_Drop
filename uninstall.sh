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

echo "=== 开始卸载 OpenWrt STUN / WebRTC 拦截方案 (stun_drop) ==="

nft delete table inet stun_drop 2>/dev/null || true
nft delete table inet webrtc_block 2>/dev/null || true

if [ -f /etc/firewall.user ]; then
    cp /etc/firewall.user "/etc/firewall.user.bak.uninstall.$(date +%Y%m%d%H%M%S)"
    sed -i '/nft delete table inet stun_drop/,$d' /etc/firewall.user
    sed -i '/^exit 0$/d' /etc/firewall.user
    echo "exit 0" >> /etc/firewall.user
fi

rm -f /etc/nftables.d/stun_drop.nft /usr/share/nftables.d/stun_drop.nft
rm -f /etc/nftables.d/block_webrtc.nft /usr/share/nftables.d/block_webrtc.nft
rm -f /usr/bin/stun-drop /usr/bin/webrtc-mac
rm -f /etc/stun_drop.list /etc/webrtc_macs.list

echo "正在重载防火墙恢复默认状态..."
/etc/init.d/firewall restart

echo "✅ 卸载完成！已彻底移除 stun_drop 规则及管理命令，原有其他防火墙配置均已完整保留。"
