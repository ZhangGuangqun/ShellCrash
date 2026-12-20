# 获取局域网访问地址。优先 LAN 网关，避免把 WAN 口地址写进面板。
get_host() {
	local lan_ip wan_if iface addr
	host=""

	# 华硕等固件可直接读 LAN 地址
	if command -v nvram >/dev/null 2>&1; then
		lan_ip=$(nvram get lan_ipaddr 2>/dev/null)
		echo "$lan_ip" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$' && host="$lan_ip"
	fi

	# OpenWrt
	[ -z "$host" ] && host=$(ubus call network.interface.lan status 2>/dev/null | grep '"address"' | grep -oE '[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}' | head -n 1)

	# 常见 LAN 桥
	for iface in br0 br-lan lan; do
		[ -n "$host" ] && break
		host=$(ip -4 -o addr show dev "$iface" scope global 2>/dev/null | awk '{split($4, a, "/"); print a[1]; exit}')
	done

	# 排除默认路由所在的 WAN 口，再取第一个内网地址
	if [ -z "$host" ]; then
		wan_if=$(ip route 2>/dev/null | awk '/^default/ {for (i = 1; i <= NF; i++) if ($i == "dev") {print $(i + 1); exit}}')
		host=$(ip -4 -o addr show scope global 2>/dev/null | awk -v wan="$wan_if" '
			$2 != wan && $2 != "lo" && $2 != "utun" && $4 ~ /^(192\.168\.|10\.|172\.(1[6-9]|2[0-9]|3[0-1])\.)/ {
				split($4, a, "/")
				print a[1]
				exit
			}')
	fi

	[ -z "$host" ] && host="127.0.0.1"
}
