#!/bin/sh
# 在 sing-box 路由中挂上远程规则集。
# 配置见 $CRASHDIR/configs/custom_rules.cfg，地址和策略组都可以改。

custom_rules_load() {
	CUSTOM_CFG="$CRASHDIR/configs/custom_rules.cfg"
	[ -f "$CUSTOM_CFG" ] || CUSTOM_CFG="$CRASHDIR/custom_rules.cfg"
	[ -f "$CUSTOM_CFG" ] || return 1
	custom_direct_url=
	custom_proxy_url=
	custom_direct_outbound='🎯 本地直连'
	custom_proxy_outbound='🚀 节点选择'
	custom_fakeip_filter=
	. "$CUSTOM_CFG"
	[ -n "$custom_direct_url" ] || [ -n "$custom_proxy_url" ] || return 1
	case "$custom_direct_url$custom_proxy_url$custom_direct_outbound$custom_proxy_outbound" in
	*\"* | *\\*) return 1 ;;
	esac
	return 0
}

custom_rules_prepare() {
	custom_rules_load || return 0
	[ -n "$custom_fakeip_filter" ] || return 0
	FILTER="$CRASHDIR/configs/fake_ip_filter"
	[ -f "$FILTER" ] || : >"$FILTER"
	OLDIFS=$IFS
	IFS=,
	for item in $custom_fakeip_filter; do
		IFS=$OLDIFS
		item=$(printf '%s' "$item" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
		[ -n "$item" ] || continue
		grep -qxF "$item" "$FILTER" || printf '%s\n' "$item" >>"$FILTER"
	done
	IFS=$OLDIFS
}

custom_rules_inject() {
	custom_rules_load || return 0
	ROUTE="$TMPDIR/jsons/route.json"
	[ -f "$ROUTE" ] || return 0
	grep -q '"tag": "custom-direct"' "$ROUTE" && return 0
	grep -q '"tag": "custom-proxy"' "$ROUTE" && return 0
	rules="$TMPDIR/sb-custom-rules.frag"
	sets="$TMPDIR/sb-custom-sets.frag"
	: >"$rules"
	: >"$sets"
	if [ -n "$custom_direct_url" ]; then
		cat >>"$rules" <<EOF
      {
        "rule_set": "custom-direct",
        "outbound": "$custom_direct_outbound"
      },
EOF
		cat >>"$sets" <<EOF
      {
        "type": "remote",
        "tag": "custom-direct",
        "format": "source",
        "url": "$custom_direct_url",
        "path": "./ruleset/custom-direct.sb.json",
        "download_detour": "DIRECT",
        "update_interval": "3m"
      },
EOF
	fi
	if [ -n "$custom_proxy_url" ]; then
		cat >>"$rules" <<EOF
      {
        "rule_set": "custom-proxy",
        "outbound": "$custom_proxy_outbound"
      },
EOF
		cat >>"$sets" <<EOF
      {
        "type": "remote",
        "tag": "custom-proxy",
        "format": "source",
        "url": "$custom_proxy_url",
        "path": "./ruleset/custom-proxy.sb.json",
        "download_detour": "DIRECT",
        "update_interval": "3m"
      },
EOF
	fi
	awk -v rules="$rules" -v sets="$sets" '
		function dump(path, line) {
			while ((getline line < path) > 0) print line
			close(path)
		}
		{ lines[NR] = $0 }
		END {
			for (i = 1; i <= NR; i++) {
				if (!did_rules && lines[i] ~ /^      \{$/ && lines[i + 1] ~ /"action": "resolve"/) {
					dump(rules)
					did_rules = 1
				}
				if (!did_sets && lines[i] ~ /^      \{$/ && lines[i + 2] ~ /"tag": "private"/) {
					dump(sets)
					did_sets = 1
				}
				print lines[i]
			}
		}
	' "$ROUTE" >"$ROUTE.new"
	chk="$TMPDIR/sb-custom-check"
	rm -rf "$chk"
	mkdir -p "$chk"
	cp -a "$TMPDIR/jsons/." "$chk/"
	cp -f "$ROUTE.new" "$chk/route.json"
	core="$TMPDIR/CrashCore"
	[ -x "$core" ] || core="$BINDIR/CrashCore"
	if "$core" check -D "$BINDIR" -C "$chk" >"$TMPDIR/sb-custom-check.out" 2>&1; then
		mv "$ROUTE.new" "$ROUTE"
		rm -rf "$chk" "$TMPDIR/sb-custom-check.out" "$rules" "$sets"
		type logger >/dev/null 2>&1 && logger "已写入自定义直连和代理规则"
		return 0
	fi
	type logger >/dev/null 2>&1 && logger "自定义规则校验失败，未写入路由" 31
	rm -f "$ROUTE.new"
	rm -rf "$chk" "$rules" "$sets"
	return 1
}
