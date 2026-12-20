#
# 华硕等设备上的 BusyBox 可能没有 hexdump，面板组名需要按字节做百分号编码
urlencode_name() {
	awk -v str="$1" '
	BEGIN {
		for (i = 0; i < 256; i++) ord[sprintf("%c", i)] = i
		n = length(str)
		for (i = 1; i <= n; i++) {
			c = substr(str, i, 1)
			if (c ~ /^[A-Za-z0-9._~-]$/) printf "%s", c
			else printf "%%%02X", ord[c]
		}
	}'
}

json_escape() {
	printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

put_save() { #推送面板选择
	local code path body status
	[ -z "$3" ] && request_type=PUT || request_type=$3
	type get_save >/dev/null 2>&1 || . "$CRASHDIR"/libs/web_save.sh
	if curl --version >/dev/null 2>&1; then
		code=$(curl -sS -o /dev/null -w '%{http_code}' --connect-timeout 2 --max-time 5 -X "$request_type" -H "Authorization: Bearer $secret" -H "Content-Type:application/json" "$1" -d "$2" 2>/dev/null)
		case "$code" in
		2??) return 0 ;;
		esac
	elif wget --version >/dev/null 2>&1; then
		wget -q --method="$request_type" --header="Authorization: Bearer $secret" --header="Content-Type:application/json" --body-data="$2" "$1" >/dev/null 2>&1 && return 0
	fi
	path=$(_http_path "$1")
	[ -z "$path" ] && path="/"
	body=$(_http_nc "$request_type" "$path" "$2")
	status=$(printf '%s\n' "$body" | awk 'NR==1{print $2}')
	case "$status" in
	2??) return 0 ;;
	esac
	return 1
}
web_restore() { #还原面板选择
	local num i group_name now_name enc payload
	type get_save >/dev/null 2>&1 || . "$CRASHDIR"/libs/web_save.sh
	[ -s "$CRASHDIR"/configs/web_save ] || return 0
	i=1
	while [ "$i" -lt 20 ]; do
		get_save "http://127.0.0.1:${db_port}/version" >/dev/null 2>&1 && break
		sleep 1
		i=$((i + 1))
	done
	num=$(wc -l <"$CRASHDIR"/configs/web_save)
	i=1
	while [ "$i" -le "$num" ]; do
		group_name=$(awk -F ',' -v n="$i" 'NR==n {print $1}' "$CRASHDIR"/configs/web_save)
		now_name=$(awk -F ',' -v n="$i" 'NR==n {print $2}' "$CRASHDIR"/configs/web_save)
		[ -n "$group_name" ] && [ -n "$now_name" ] || {
			i=$((i + 1))
			continue
		}
		enc=$(urlencode_name "$group_name")
		payload="{\"name\":\"$(json_escape "$now_name")\"}"
		put_save "http://127.0.0.1:${db_port}/proxies/${enc}" "$payload"
		i=$((i + 1))
	done
}
