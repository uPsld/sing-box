#!/bin/bash

# One range belongs to the Hysteria2 inbound created by the installer.
hop_file=${is_core_dir:-/etc/sing-box}/hy2-ports
hop_active=/run/sing-box-hy2.active

hop_valid() {
    [[ $1 =~ ^([1-9][0-9]{0,4})-([1-9][0-9]{0,4})$ ]] &&
        (( BASH_REMATCH[1] < BASH_REMATCH[2] && BASH_REMATCH[2] <= 65535 ))
}

hop_read() {
    hop_port= hop_range=
    [[ -f $hop_file ]] || return 0
    read -r hop_port hop_range <"$hop_file" &&
        [[ $hop_port =~ ^[1-9][0-9]{0,4}$ && $hop_port -le 65535 ]] &&
        hop_valid "$hop_range"
}

# Only redirect UDP traffic addressed to this host, including IPv6.
hop_rules() {
    nft "$@" -f - <<EOF
create table inet sing_box_hy2
add chain inet sing_box_hy2 prerouting { type nat hook prerouting priority -100; policy accept; }
add rule inet sing_box_hy2 prerouting iifname != "lo" fib daddr type local udp dport $hop_range redirect to :$hop_port
EOF
}

hop_stop() {
    [[ -f $hop_active ]] || return 0
    local tables
    tables=$(nft list tables) || return 1
    if grep -Fxq 'table inet sing_box_hy2' <<<"$tables"; then
        nft delete table inet sing_box_hy2 || return 1
    fi
    rm -f "$hop_active"
}

hop_start() {
    hop_stop || return 1
    hop_read || return 1
    [[ $hop_range ]] || return 0
    local config=${hop_file%/*}/conf/Hysteria2-$hop_port.json
    [[ -f $config ]] || return 0
    jq -e --argjson port "$hop_port" '.inbounds[0] | .type == "hysteria2" and .listen_port == $port' "$config" >/dev/null || return 1
    hop_rules || return 1
    if ! touch "$hop_active"; then
        nft delete table inet sing_box_hy2
        return 1
    fi
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    case $1 in
    start) hop_start ;;
    stop) hop_stop ;;
    *) exit 1 ;;
    esac
fi
