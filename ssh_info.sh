#!/bin/bash
# SSH 登入資訊面板安裝器
set -euo pipefail

banner=$(hostname)
color=35
interactive=1
uninstall=0
disks=()
while (($#)); do
    case "$1" in
        --banner) banner="${2:?缺少藝術字文字}"; shift 2 ;;
        --color)
            case "${2:-}" in
                red) color=31;; green) color=32;; yellow) color=33;;
                blue) color=34;; purple) color=35;; cyan) color=36;; white) color=37;;
                *) echo '無效的色彩' >&2; exit 2;;
            esac
            shift 2;;
        --disk) disks+=("${2:?缺少掛載路徑}"); shift 2;;
        --non-interactive) interactive=0; shift;;
        --uninstall) uninstall=1; shift;;
        --help) echo '用法：ssh_info.sh [--banner 文字] [--color purple] [--disk 路徑] [--non-interactive] [--uninstall]'; exit 0;;
        *) printf '未知參數：%s\n' "$1" >&2; exit 2;;
    esac
done
if (( EUID != 0 )); then
    echo '請使用 sudo bash ssh_info.sh 執行安裝。' >&2
    exit 1
fi
target=/etc/profile.d/ssh_hello.sh
if (( uninstall )); then
    rm -f -- "$target"
    echo '解除安裝完成。'
    exit 0
fi
if (( interactive )); then
    read -r -p "請輸入藝術字文字（預設：$banner）：" input
    banner=${input:-$banner}
    printf '%s\n' '1. 紅色  2. 綠色  3. 黃色  4. 藍色  5. 紫色  6. 青色  7. 白色'
    read -r -p '請輸入色彩編號（預設：5）：' choice
    case "$choice" in [1-7]) color=$((30+choice));; '') ;; *) echo '無效的色彩' >&2; exit 2;; esac
fi
if [[ "$banner" =~ [[:cntrl:]] ]]; then
    echo '藝術字不得包含控制字元。' >&2; exit 2
fi
(("${#disks[@]}" > 0)) || disks=(/)
if ! command -v figlet >/dev/null; then
    echo '正在嘗試安裝 figlet…'
    if command -v apt-get >/dev/null; then
        (apt-get update && apt-get install -y figlet) || true
    elif command -v dnf >/dev/null; then dnf install -y figlet || true
    elif command -v yum >/dev/null; then yum install -y figlet || true
    elif command -v pacman >/dev/null; then pacman -S --noconfirm figlet || true
    fi
fi
art=$banner
if command -v figlet >/dev/null; then
    if rendered=$(printf '%s\n' "$banner" | figlet -f standard) && [[ -n "$rendered" ]]; then
        art=$rendered
    fi
fi
# 以 Bash 安全引用資料，不將使用者輸入直接嵌入程式碼。
# POSIX 載入器以獨立 Bash 執行面板，避免污染登入 Shell。
tmp=$(mktemp /etc/profile.d/.ssh_hello.XXXXXXXX)
trap 'rm -f -- "$tmp"' EXIT
{
cat <<'LOADER'
if [ -n "${SSH_CONNECTION:-}" ] && [ -t 1 ]; then
    case $- in
        *i*) bash <<'SSH_HELLO_RUNTIME'
LOADER
printf 'banner=%q\ncolor=%q\n' "$art" "$color"
printf 'disks=('
printf ' %q' "${disks[@]}"
printf ' )\n'
cat <<'RUNTIME'
export LC_ALL=C
set -o pipefail
unknown='無法取得'
now=$(date '+%F %T')
read -r client_ip client_port server_ip server_port <<< "$SSH_CONNECTION"
user=$(id -un)
cpu_sample() {
    awk '/^cpu / {for(i=2;i<=9;i++) total+=$i; printf "%.0f %.0f\n",total,$5+$6; exit}' /proc/stat
}
read -r t1 i1 < <(cpu_sample)
sleep 0.2
read -r t2 i2 < <(cpu_sample)
cpu=$(awk -v a="$t1" -v b="$t2" -v c="$i1" -v d="$i2" 'BEGIN {if(b>a && d>=c && d-c<=b-a) printf "%.1f%%",100*(1-(d-c)/(b-a))}')
os=$( . /etc/os-release 2>/dev/null && printf '%s' "${PRETTY_NAME:-Linux}" )
memory=$(awk '/^MemTotal:/ {t=$2} /^MemAvailable:/ {a=$2; found=1} END {if(t>0 && found) printf "%.1f%% %.1f MiB",100*a/t,a/1024}' /proc/meminfo)
swap=$(awk '/^SwapTotal:/ {t=$2; found=1} /^SwapFree:/ {f=$2} END {if(found) {if(t==0) print "未啟用"; else printf "%.1f%% %.1f / %.1f MiB",100*(t-f)/t,(t-f)/1024,t/1024}}' /proc/meminfo)
uptime=$(awk '{s=int($1); printf "%d 天 %d 小時 %d 分鐘 %d 秒",int(s/86400),int(s%86400/3600),int(s%3600/60),s%60}' /proc/uptime)
load=$(awk '{print $1,$2,$3}' /proc/loadavg)
processes=$(ps -e --no-headers 2>/dev/null | awk 'END {print NR}')
get_ip() {
    local family=$1 dev
    dev=$(ip "-$family" route show default 2>/dev/null | awk '{for(i=1;i<NF;i++) if($i=="dev"){print $(i+1);exit}}')
    if [[ -n "$dev" ]]; then
        ip -o "-$family" addr show dev "$dev" scope global 2>/dev/null | awk 'NR==1 {split($4,a,"/");print a[1]}'
    fi
}
ipv4=$(get_ip 4)
ipv6=$(get_ip 6)
device_ip=$ipv4
if [[ -n "$ipv6" ]]; then device_ip="${device_ip:+$device_ip / }$ipv6"; fi

# 僅使用可確認的 SSH 驗證紀錄；不猜測缺失的登入歷史。
last_ip=$unknown
last_time=$unknown
failed=$unknown
if command -v journalctl >/dev/null; then
    if records=$(journalctl -q --no-pager -o short-unix -t sshd -t sshd-session -t sshd-auth 2>/dev/null | awk '
        /Accepted / || /Failed (password|publickey|keyboard-interactive|hostbased|none) / {print}
    '); then
        result=$(printf '%s\n' "$records" | awk -v user="$user" -v ip="$client_ip" -v port="$client_port" '
            /Failed (password|publickey|keyboard-interactive|hostbased|none) / {fail++; next}
            /Accepted / {
                u=""; a=""; p=""
                for(i=1;i<NF;i++) {
                    if($i=="for") u=$(i+1)
                    if($i=="from") a=$(i+1)
                    if($i=="port") p=$(i+1)
                }
                if(u!=user || a=="") next
                if(a==ip && p==port) {
                    out=""
                    if(prev!="") out=prev " " prev_ip " " fail+0
                }
                prev=$1; prev_ip=a; fail=0
            }
            END {if(out!="") print out}
        ')
        if [[ -n "$result" ]]; then
            read -r epoch last_ip failed <<< "$result"
            last_time=$(date -d "@$epoch" '+%F %T' 2>/dev/null) || last_time=$unknown
        fi
    fi
fi
sessions=$unknown
if command -v loginctl >/dev/null; then
    if list=$(loginctl list-sessions --no-legend --no-pager 2>/dev/null); then
        sessions=0
        while read -r sid rest; do
            [[ -n "$sid" ]] || continue
            if props=$(loginctl show-session "$sid" -p Remote -p Service 2>/dev/null); then
                if grep -qx 'Remote=yes' <<< "$props" && grep -qx 'Service=sshd' <<< "$props"; then
                    sessions=$((sessions+1))
                fi
            else
                sessions=$unknown; break
            fi
        done <<< "$list"
    fi
fi
if [[ "${TERM:-dumb}" != dumb && -z "${NO_COLOR:-}" ]]; then
    printf '\033[%sm' "$color"
    printf '%s\n' "$banner" | sed 's/^/            /'
    printf '\033[0m'
else
    printf '%s\n' "$banner" | sed 's/^/            /'
fi
printf '\n'
field() { printf '        %s : %s\n' "$1" "$2"; }
field '主 機 名' "$(hostname)"
field '登入時間' "$now"
field 'CPU 資訊' "$(nproc) 個邏輯核心 | $(uname -m) 架構"
field '系統版本' "${os:-$unknown} | $(uname -r)-$(getconf LONG_BIT)"
field '系統負載' "$load (1/5/15 min)"
field 'CPU 使用率' "${cpu:-$unknown}"
for disk in "${disks[@]}"; do
    info=$(df -Pk -- "$disk" 2>/dev/null | awk 'NR==2 && $2>0 {
        p=$4*100/$2; printf "%.1f%% %.1f MiB",p,$4/1024
        if(p<5) printf " [嚴重：剩餘空間不足 5%%]"
        else if(p<10) printf " [警告：剩餘空間不足 10%%]"
    }')
    field "可用儲存 ($disk)" "${info:-$unknown}"
done
field '可用記憶體' "${memory:-$unknown}"
field '交換空間' "${swap:-$unknown}"
field '程序數量' "$processes"
field '運作時間' "$uptime"
field '裝置 IP' "${device_ip:-$unknown}"
field '本次 IP' "$client_ip"
field '上次 IP' "$last_ip"
field '上次登入' "$last_time"
field 'SSH 工作階段' "$sessions"
field '驗證失敗次數' "$failed"
printf '\n'
RUNTIME
cat <<'LOADER'
SSH_HELLO_RUNTIME
        ;;
    esac
fi
LOADER
} > "$tmp"
# 分別檢查 POSIX 載入器及內嵌 Bash 面板。
sh -n "$tmp"
sed -n "/^ *\*i\*) bash <<'SSH_HELLO_RUNTIME'$/,/^SSH_HELLO_RUNTIME$/p" "$tmp" | sed '1d;$d' | bash -n
chmod 0644 "$tmp"
chown root:root "$tmp"
mv -fT -- "$tmp" "$target"
echo '安裝完成！請重新連線 SSH 查看效果。'
