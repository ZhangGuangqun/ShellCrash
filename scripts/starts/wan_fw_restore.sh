#!/bin/sh
# WAN 或防火墙被固件重写后，补回 ShellCrash 劫持规则。

[ -z "$CRASHDIR" ] && CRASHDIR=$(
	cd "$(dirname "$0")"
	cd ..
	pwd
)
[ -f "$CRASHDIR"/libs/get_config.sh ] || exit 0
. "$CRASHDIR"/libs/get_config.sh
. "$CRASHDIR"/libs/check_cmd.sh
. "$CRASHDIR"/libs/logger.sh

[ "$firewall_mod" = "nftables" ] && exit 0

LOCKDIR="$TMPDIR"/wan_fw_restore.lock

unlock() {
	rm -fr "$LOCKDIR" 2>/dev/null
}

if ! mkdir "$LOCKDIR" 2>/dev/null; then
	if [ -n "$(find "$LOCKDIR" -mmin +2 2>/dev/null)" ]; then
		rm -fr "$LOCKDIR" 2>/dev/null
		mkdir "$LOCKDIR" 2>/dev/null || exit 0
	else
		exit 0
	fi
fi
trap unlock EXIT

# ShellCrash 正在启动时交给原启动流程
[ -d "$TMPDIR"/start_shellcrash.lock ] && exit 0
pidof CrashCore >/dev/null 2>&1 || exit 0

[ -z "$fwmark" ] && fwmark=7892
[ -z "$table" ] && table=100
[ -z "$firewall_area" ] && firewall_area=1
[ -z "$redir_mod" ] && redir_mod=Redir
[ -z "$dns_mod" ] && dns_mod=redir_host
lan_proxy=""
[ "$firewall_area" = 1 -o "$firewall_area" = 3 -o "$firewall_area" = 5 ] && lan_proxy=true
mark_hex=$(printf '0x%x' "$fwmark")
hijack_fail=""

hijack_ok() {
	hijack_fail=""
	if [ "$firewall_area" -le 3 ] && [ "$lan_proxy" = true ]; then
		iptables -t nat -S PREROUTING 2>/dev/null | grep -q 'shellcrash_dns' || hijack_fail="dns"
	fi
	if [ -z "$hijack_fail" ] && [ "$lan_proxy" = true ] && { [ "$redir_mod" = "Redir" ] || [ "$redir_mod" = "Mix" ]; }; then
		iptables -t nat -S PREROUTING 2>/dev/null | grep -q -- '-j shellcrash$' || hijack_fail="tcp"
	fi
	if [ -z "$hijack_fail" ] && [ "$lan_proxy" = true ] && [ "$redir_mod" != "Redir" ]; then
		iptables -t mangle -S PREROUTING 2>/dev/null | grep -q 'shellcrash_mark' || hijack_fail="udp"
		[ -z "$hijack_fail" ] && { ip rule 2>/dev/null | grep -q "fwmark ${mark_hex} lookup ${table}" || hijack_fail="iprule"; }
	fi
	if [ -z "$hijack_fail" ] && [ "$lan_proxy" = true ] && { [ "$redir_mod" = "Tun" ] || [ "$redir_mod" = "Mix" ]; }; then
		iptables -S FORWARD 2>/dev/null | grep -q -- '-o utun -j ACCEPT' || hijack_fail="forward"
		[ -z "$hijack_fail" ] && { ip route show table "$table" 2>/dev/null | grep -q 'utun' || hijack_fail="table"; }
	fi
	if [ -z "$hijack_fail" ] && [ "$cn_ip_route" = "ON" ] && [ "$dns_mod" != "fake-ip" ]; then
		ipset list -n 2>/dev/null | grep -qx 'cn_ip' || hijack_fail="cn_ipset"
		[ -z "$hijack_fail" ] && { iptables -t nat -S shellcrash 2>/dev/null | grep -q 'match-set cn_ip' || hijack_fail="cn_iprule"; }
	fi
	[ -z "$hijack_fail" ]
}

restore_cn_ip() {
	[ "$cn_ip_route" = "ON" ] || return 0
	[ "$dns_mod" = "fake-ip" ] && return 0
	[ -f "$BINDIR"/cn_ip.txt ] || return 0
	echo "create cn_ip hash:net family inet hashsize 10240 maxelem 10240" >"$TMPDIR"/cn_ip.ipset
	awk '!/^$/&&!/^#/{printf("add cn_ip %s\n",$0)}' "$BINDIR"/cn_ip.txt >>"$TMPDIR"/cn_ip.ipset
	ipset destroy cn_ip >/dev/null 2>&1
	ipset -! restore <"$TMPDIR"/cn_ip.ipset
	rm -f "$TMPDIR"/cn_ip.ipset
}

hijack_ok && exit 0

# 固件可能还在重写规则，稍等后再确认一次
sleep 8
[ -d "$TMPDIR"/start_shellcrash.lock ] && exit 0
pidof CrashCore >/dev/null 2>&1 || exit 0
hijack_ok && exit 0

logger "检测到防火墙或策略路由丢失(${hijack_fail})，正在重新加载 ShellCrash 规则"

if { [ "$redir_mod" = "Tun" ] || [ "$redir_mod" = "Mix" ]; } && ! ip link show utun >/dev/null 2>&1; then
	logger "找不到 utun，正在重启 ShellCrash"
	"$CRASHDIR"/start.sh restart >/dev/null 2>&1
	exit 0
fi

sh "$CRASHDIR"/starts/fw_stop.sh >/dev/null 2>&1
restore_cn_ip
. "$CRASHDIR"/starts/fw_start.sh >/dev/null 2>&1

if hijack_ok; then
	logger "ShellCrash 防火墙规则已恢复"
	exit 0
fi

logger "防火墙规则恢复失败(${hijack_fail})，正在重启 ShellCrash"
"$CRASHDIR"/start.sh restart >/dev/null 2>&1
