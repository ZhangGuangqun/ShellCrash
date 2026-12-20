if [ "$network_check" = "OFF" ]; then
    #复用网络检查开关：禁用自启网络检查时，也跳过启动后的面板端口校验
    test=skip
else
    type get_save >/dev/null 2>&1 || . "$CRASHDIR"/libs/web_save.sh
    i=1
    while [ -z "$test" ] && [ "$i" -lt 30 ]; do
        sleep 1
        test=$(get_save "http://127.0.0.1:${db_port}/proxies" 2>/dev/null | grep -o proxies | head -n 1)
        i=$((i + 1))
    done
fi
