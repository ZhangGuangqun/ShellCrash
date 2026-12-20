#本地面板请求。部分设备的 curl/wget 访问 127.0.0.1 会返回空内容，这时改用 nc。

_http_path() {
	printf '%s' "$1" | sed 's#^https\?://[^/]*##'
}

_http_body() {
	awk 'BEGIN{b=0} /^\r?$/{b=1;next} b{print}'
}

_http_nc() {
	# $1=METHOD $2=PATH $3=optional JSON body
	local method="$1" path="$2" body="$3" host="127.0.0.1" port="${db_port:-9999}" len
	type nc >/dev/null 2>&1 || return 1
	if [ -n "$body" ]; then
		len=$(printf '%s' "$body" | wc -c)
		{
			printf '%s %s HTTP/1.0\r\n' "$method" "$path"
			printf 'Host: %s\r\n' "$host"
			printf 'Content-Type: application/json\r\n'
			printf 'Content-Length: %s\r\n' "$len"
			[ -n "$secret" ] && printf 'Authorization: Bearer %s\r\n' "$secret"
			printf '\r\n'
			printf '%s' "$body"
			sleep 1
		} | nc "$host" "$port"
	else
		{
			printf '%s %s HTTP/1.0\r\n' "$method" "$path"
			printf 'Host: %s\r\n' "$host"
			[ -n "$secret" ] && printf 'Authorization: Bearer %s\r\n' "$secret"
			printf '\r\n'
			sleep 1
		} | nc "$host" "$port"
	fi
}

get_save() { #获取面板信息并内部处理所有异常
	local response exit_code path
	if curl --version >/dev/null 2>&1; then
		response=$(curl -sf --connect-timeout 2 --max-time 5 -H "Authorization: Bearer ${secret}" -H "Content-Type:application/json" "$1" 2>/dev/null)
		exit_code=$?
		[ $exit_code -eq 0 ] && [ -n "$response" ] && [ "$response" != "{}" ] && {
			echo "$response"
			return 0
		}
	elif [ -n "$(wget --help 2>&1 | grep '\-\-method')" ]; then
		response=$(wget -q --header="Authorization: Bearer ${secret}" --header="Content-Type:application/json" -O - "$1" 2>/dev/null)
		exit_code=$?
		[ $exit_code -eq 0 ] && [ -n "$response" ] && [ "$response" != "{}" ] && {
			echo "$response"
			return 0
		}
	fi
	path=$(_http_path "$1")
	[ -z "$path" ] && path="/"
	response=$(_http_nc GET "$path" | _http_body)
	[ -n "$response" ] && [ "$response" != "{}" ] && {
		printf '%s\n' "$response"
		return 0
	}
	return 1
}

web_save() { #最小化保存面板节点选择
	#使用get_save获取面板节点设置，失败自动退出
	response=$(get_save "http://127.0.0.1:${db_port}/proxies") || return 1

	echo "$response" | sed 's/{}//g' | sed 's/:{/\
/g' | grep -aE '"Selector"' >"$TMPDIR"/web_proxies

	>"$TMPDIR"/web_save
	[ -s "$TMPDIR"/web_proxies ] && while read line; do
		def=$(echo "$line" | grep -oE '"all".*",' | awk -F "[\"]" '{print $4}')
		now=$(echo "$line" | grep -oE '"now".*",' | awk -F "[\"]" '{print $4}')
		[ "$def" != "$now" ] && {
			name=$(echo "$line" | grep -oE '"name".*",' | awk -F "[\"]" '{print $4}')
			echo "${name},${now}" >>"$TMPDIR"/web_save
		}
	done <"$TMPDIR"/web_proxies
	rm -f "$TMPDIR"/web_proxies
	. "$CRASHDIR"/libs/compare.sh && compare "$TMPDIR"/web_save "$CRASHDIR"/configs/web_save
	[ "$?" = 0 ] && rm -f "$TMPDIR"/web_save || mv -f "$TMPDIR"/web_save "$CRASHDIR"/configs/web_save
}
