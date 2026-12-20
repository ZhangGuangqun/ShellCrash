
select_profile() {
    profile=
    [ -w /opt/etc/profile ] && [ "$systype" = "Padavan" ] && profile=/opt/etc/profile
    [ -z "$profile" ] && [ -w /jffs/configs/profile.add ] && profile=/jffs/configs/profile.add
    #华硕原厂 /etc/profile 会加载 /jffs/etc/profile，重启后仍保留
    if [ -z "$profile" ] && [ -d /jffs ] && [ -f /etc/profile ] && grep -q '/jffs/etc/profile' /etc/profile; then
        mkdir -p /jffs/etc
        [ -f /jffs/etc/profile ] || : >/jffs/etc/profile
        profile=/jffs/etc/profile
    fi
    [ -z "$profile" ] && profile=/etc/profile
}

set_profile() {
    [ -z "$my_alias" ] && my_alias=crash
    [ -z "$shtype" ] && shtype=sh
    sed -i "/ShellCrash\/menu.sh/"d "$1"
    echo "alias ${my_alias}=\"$shtype $CRASHDIR/menu.sh\"" >>"$1" #设置快捷命令环境变量
    sed -i '/export CRASHDIR=*/'d "$1"
    echo "export CRASHDIR=\"$CRASHDIR\"" >>"$1" #设置路径环境变量
    . "$1" >/dev/null 2>&1 || true
}