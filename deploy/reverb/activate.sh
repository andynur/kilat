#!/usr/bin/env bash
set -Eeuo pipefail

if (( EUID != 0 )) || [[ $# != 2 ]]; then
    printf 'Usage: sudo bash activate.sh APP_DIR SIDECAR_DIR\n' >&2
    exit 2
fi

app_dir=$(realpath -e -- "$1")
sidecar=$(realpath -e -- "$2")
if [[ ! $app_dir =~ ^/[A-Za-z0-9_./-]+$ || $sidecar != "$app_dir"/shared/reverb-releases/* ||
    ! $sidecar =~ ^/[A-Za-z0-9_./-]+$ || ! -r $sidecar/artisan ]]; then
    printf 'Deploy the sidecar to a versioned directory under APP_DIR/shared/reverb-releases.\n' >&2
    exit 2
fi

unit=laravel-rust-reverb.service
drop_dir="/etc/systemd/system/$unit.d"
override="$drop_dir/50-kilat-php.conf"
backup=$(mktemp)
trap 'rm -f -- "$backup"' EXIT
if [[ -f $override ]]; then
    cp -- "$override" "$backup"
fi

read -r key port origin < <(awk -F= '
    $1 == "REVERB_APP_KEY" { key = $2 }
    $1 == "REVERB_PORT" { port = $2 }
    $1 == "APP_URL" { origin = $2 }
    END { gsub(/"/, "", origin); print key, port, origin }
' "$app_dir/shared/.env")
if [[ ! $key =~ ^[A-Za-z0-9_-]+$ || ! $port =~ ^[0-9]+$ || ! $origin =~ ^https://[A-Za-z0-9.-]+$ ]]; then
    printf 'Check the public APP_URL, Reverb key and loopback port.\n' >&2
    exit 2
fi

rollback() {
    local result=$?
    trap - ERR
    if [[ -s $backup ]]; then
        install -m 0644 -- "$backup" "$override"
    else
        rm -f -- "$override"
    fi
    systemctl daemon-reload
    systemctl restart "$unit"
    exit "$result"
}

mkdir -p -- "$drop_dir"
trap rollback ERR
cat >"$override" <<CONFIG
[Service]
WorkingDirectory=$sidecar
ExecStart=
ExecStart=/usr/bin/php $sidecar/artisan reverb:start --host=127.0.0.1
CONFIG
systemctl daemon-reload
systemctl restart "$unit"
for _ in {1..5}; do
    status=$(curl --silent --max-time 1 --output /dev/null --write-out '%{http_code}' --http1.1 \
        -H "Origin: $origin" -H 'Connection: Upgrade' -H 'Upgrade: websocket' \
        -H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' \
        "http://127.0.0.1:$port/app/$key?protocol=7" || true)
    if [[ $status == 101 ]] && systemctl is-active --quiet "$unit"; then
        trap - ERR
        printf 'Laravel Reverb sidecar is ready.\n'
        exit 0
    fi
    sleep 1
done
printf 'Reverb readiness failed. Restoring the previous service configuration.\n' >&2
false
