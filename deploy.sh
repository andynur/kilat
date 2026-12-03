#!/usr/bin/env bash
set -Eeuo pipefail

APP_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
ENV_FILE=$APP_ROOT/.env.deploy
FILE_VPS_HOST=
FILE_VPS_USER=
FILE_VPS_ARCH=
FILE_APP_DIR=

fail() {
	printf 'Error: %s\n' "$*" >&2
	exit 1
}

if [[ -f $ENV_FILE ]]; then
	while IFS= read -r line || [[ -n $line ]]; do
		[[ -z $line || $line == \#* ]] && continue
		[[ $line == *=* && $line != *=*=* ]] || fail "Invalid line in $ENV_FILE. Use KEY=value with no quotes."
		key=${line%%=*}
		value=${line#*=}
		[[ $value =~ ^[A-Za-z0-9_./:-]+$ ]] || fail "Invalid value for $key in $ENV_FILE."
		case $key in
			VPS_HOST) FILE_VPS_HOST=$value ;;
			VPS_USER) FILE_VPS_USER=$value ;;
			VPS_ARCH) FILE_VPS_ARCH=$value ;;
			APP_DIR) FILE_APP_DIR=$value ;;
			*) fail "Unsupported key '$key' in $ENV_FILE." ;;
		esac
	done < "$ENV_FILE"
fi

VPS_HOST=${VPS_HOST:-$FILE_VPS_HOST}
VPS_USER=${VPS_USER:-$FILE_VPS_USER}
VPS_ARCH=${VPS_ARCH:-${FILE_VPS_ARCH:-x86_64-unknown-linux-musl}}
APP_DIR=${APP_DIR:-${FILE_APP_DIR:-/var/www/laravel-rust}}

[[ $VPS_HOST =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || fail 'Set VPS_HOST to a hostname or SSH config alias.'
[[ $VPS_USER =~ ^[A-Za-z_][A-Za-z0-9_-]*$ ]] || fail 'Set VPS_USER to a simple SSH account name.'
[[ $APP_DIR =~ ^/[A-Za-z0-9._/-]+$ && $APP_DIR != / ]] || fail 'APP_DIR must be a simple absolute path.'
case "/$APP_DIR/" in */../*) fail 'APP_DIR must not contain parent path segments.' ;; esac
case $VPS_ARCH in
	x86_64-unknown-linux-musl|aarch64-unknown-linux-musl) ;;
	*) fail 'VPS_ARCH must be x86_64-unknown-linux-musl or aarch64-unknown-linux-musl.' ;;
esac
[[ -d $APP_ROOT && -f $APP_ROOT/Cargo.toml && -f $APP_ROOT/Cargo.lock ]] || fail 'The Kilat Engine app or Cargo.lock is missing.'

for tool in cargo rustc rsync ssh; do
	command -v "$tool" >/dev/null 2>&1 || fail "Required tool '$tool' is missing."
done
cargo zigbuild --help >/dev/null 2>&1 || fail 'cargo-zigbuild is missing. Install Zig and cargo-zigbuild first.'

if [[ -f $APP_ROOT/package.json ]]; then
	command -v npm >/dev/null 2>&1 || fail 'The frontend exists, but npm is missing.'
	command -v node >/dev/null 2>&1 || fail 'The frontend exists, but Node.js is missing.'
	[[ -f $APP_ROOT/package-lock.json ]] || fail 'The frontend package-lock.json is missing.'
	node -e 'const p=require(process.argv[1]); if (!p.scripts || !p.scripts.build) process.exit(1)' "$APP_ROOT/package.json" || fail 'No frontend build script is defined.'
fi

SSH_TARGET=$VPS_USER@$VPS_HOST
RELEASE_NAME=release-$(date -u +%Y%m%d%H%M%S)-$$
RELEASE_PATH=$APP_DIR/releases/$RELEASE_NAME

# The worker uses the loopback settings. Only the app key and origin reach Vite.
# shellcheck disable=SC2029
BROWSER_CONFIG=$(ssh "$SSH_TARGET" bash -s -- "$APP_DIR" <<'REMOTE_CONFIG'
set -Eeuo pipefail
awk -F= '
	$1 == "APP_KEY" && $2 ~ /^base64:/ && $2 !~ /REPLACE_WITH/ { app_key = 1 }
	$1 == "APP_ENV" && $2 == "staging" { staging = 1 }
	$1 == "APP_DEBUG" && $2 == "false" { debug_off = 1 }
	$1 == "APP_URL" && $2 ~ /^https:\/\/[A-Za-z0-9][A-Za-z0-9.-]+$/ { origin = $2 }
	$1 == "BROADCAST_CONNECTION" && $2 == "reverb" { broadcast = 1 }
	$1 == "REVERB_APP_ID" && $2 != "" { reverb_id = 1 }
	$1 == "REVERB_APP_KEY" && $2 ~ /^[A-Za-z0-9_-]+$/ && $2 !~ /REPLACE_WITH/ { key = $2 }
	$1 == "REVERB_APP_SECRET" && $2 != "" && $2 !~ /REPLACE_WITH/ { secret = 1 }
	$1 == "REVERB_APP_ALLOWED_ORIGINS" { allowed_origins = $2 }
	$1 == "REVERB_HOST" && $2 == "127.0.0.1" { loopback = 1 }
	$1 == "REVERB_PORT" && $2 ~ /^[1-9][0-9]*$/ && $2 >= 1024 && $2 <= 65535 { reverb_port = $2 }
	$1 == "REVERB_SERVER_PORT" { server_port = $2 }
	$1 == "REVERB_SCHEME" && $2 == "http" { reverb_http = 1 }
	END {
		host = substr(origin, 9)
		if (!(app_key && staging && debug_off && host != "" && host == allowed_origins \
		      && broadcast && reverb_id && key != "" && secret && loopback && reverb_port && reverb_port == server_port && reverb_http)) exit 1
		print key, host, reverb_port
	}
' "$1/shared/.env"
REMOTE_CONFIG
) || fail "Configure staging and Reverb in $APP_DIR/shared/.env. Check deploy account group membership."
read -r REVERB_KEY PUBLIC_HOST REVERB_PORT <<< "$BROWSER_CONFIG"

printf 'Building %s for %s...\n' "$APP_ROOT" "$VPS_ARCH"
cargo zigbuild --locked --manifest-path "$APP_ROOT/Cargo.toml" --target-dir "$APP_ROOT/target" --release --target "$VPS_ARCH" --bin kilat

if [[ -f $APP_ROOT/package.json ]]; then
	printf 'Building frontend assets...\n'
	npm ci --prefix "$APP_ROOT"
	VITE_REVERB_APP_KEY=$REVERB_KEY VITE_REVERB_HOST=$PUBLIC_HOST VITE_REVERB_PORT=443 VITE_REVERB_SCHEME=https \
		npm run --prefix "$APP_ROOT" build
fi

BINARY=$APP_ROOT/target/$VPS_ARCH/release/kilat
[[ -x $BINARY ]] || fail "Build did not produce executable $BINARY."
[[ -d $APP_ROOT/public ]] || fail 'The public runtime directory is missing.'
[[ -d $APP_ROOT/resources/views ]] || fail 'The views runtime directory is missing.'

printf 'Preparing %s...\n' "$RELEASE_PATH"
# The validated paths intentionally expand on the client.
# shellcheck disable=SC2029
ssh "$SSH_TARGET" "test -d '$APP_DIR/storage' && test -w '$APP_DIR/releases' && mkdir -m 0755 '$RELEASE_PATH' '$RELEASE_PATH/resources'"
rsync -az -e ssh --chmod=Fu=rwx,Fgo=rx -- "$BINARY" "$SSH_TARGET:$RELEASE_PATH/app"
rsync -az --delete --exclude=/hot --chmod=Du=rwx,Dgo=rx,Fu=rw,Fgo=r -e ssh -- "$APP_ROOT/public/" "$SSH_TARGET:$RELEASE_PATH/public/"
rsync -az --delete --chmod=Du=rwx,Dgo=rx,Fu=rw,Fgo=r -e ssh -- "$APP_ROOT/resources/views/" "$SSH_TARGET:$RELEASE_PATH/resources/views/"

# shellcheck disable=SC2029
ssh "$SSH_TARGET" bash -s -- "$APP_DIR" "$RELEASE_NAME" "$REVERB_KEY" "$PUBLIC_HOST" "$REVERB_PORT" <<'REMOTE_ACTIVATE'
set -Eeuo pipefail
app_dir=$1
release_name=$2
reverb_key=$3
public_host=$4
reverb_port=$5
release_path=$app_dir/releases/$release_name
units=(laravel-rust.service laravel-rust-reverb.service laravel-rust-queue.service)
previous_release=
previously_active=()
port=$(awk -F= '$1 == "PORT" { print $2; exit }' "$app_dir/shared/.env")
port=${port:-8080}
if [[ ! $port =~ ^[0-9]{1,5}$ ]] || (( 10#$port < 1 || 10#$port > 65535 )); then
	printf 'The VPS PORT must be between 1 and 65535.\n' >&2
	exit 1
fi

if [[ -L $app_dir/current ]]; then
	previous_release=$(readlink -f "$app_dir/current")
	if [[ $previous_release != "$app_dir"/releases/release-* || ! -d $previous_release ]]; then
		printf 'The current symlink must point to a managed release.\n' >&2
		exit 1
	fi
elif [[ -e $app_dir/current ]]; then
	printf 'The current path must be a symlink.\n' >&2
	exit 1
fi
for unit in "${units[@]}"; do
	previously_active+=("$(systemctl is-active "$unit" 2>/dev/null || true)")
done

# Normalize the uploaded tree on the VPS, including existing destination directories.
find "$release_path/public" "$release_path/resources/views" -type d -exec chmod 0755 {} +
find "$release_path/public" "$release_path/resources/views" -type f -exec chmod 0644 {} +

ln -s "$app_dir/shared/.env" "$release_path/.env"
ln -s "$app_dir/storage" "$release_path/storage"
printf 'Running migrations for %s...\n' "$release_name"
(cd "$release_path" && sudo -n -u laravel-rust -- "$release_path/app" migrate --force)

switch_release() {
	local release=$1 link=$app_dir/.current-$release_name
	ln -s "$release" "$link" && mv -Tf "$link" "$app_dir/current"
}

rollback() {
	local status=$? index
	trap - ERR
	printf 'Release activation failed. Restoring the previous release and service state.\n' >&2
	if [[ -n $previous_release ]]; then
		switch_release "$previous_release" || { printf 'Could not restore the current symlink.\n' >&2; exit "$status"; }
	else
		rm -f -- "$app_dir/current"
	fi
	for index in "${!units[@]}"; do
		if [[ -n $previous_release && ${previously_active[index]} == active ]]; then
			sudo -n /usr/bin/systemctl restart "${units[index]}" || printf 'Could not restart %s.\n' "${units[index]}" >&2
		else
			sudo -n /usr/bin/systemctl stop "${units[index]}" || printf 'Could not stop %s.\n' "${units[index]}" >&2
		fi
	done
	exit "$status"
}

frontend_ready() {
	local url="http://127.0.0.1:$port" route html assets asset status
	local headers=(-H "Host: $public_host" -H 'X-Forwarded-Proto: https')
	for route in / /login; do
		html=$(curl --fail --silent --show-error --max-time 2 "${headers[@]}" "$url$route") || return 1
		if ! grep -qE 'src="/build/assets/[[:alnum:]_.-]+\.js"' <<< "$html" ||
			! grep -qE 'href="/build/assets/[[:alnum:]_.-]+\.css"' <<< "$html"; then
			printf 'Frontend bundles missing from %s.\n' "$route" >&2
			return 1
		fi
		assets=$(grep -oE '/build/assets/[[:alnum:]_.-]+\.(js|css)' <<< "$html" | sort -u)
		while IFS= read -r asset; do
			status=$(curl --silent --show-error --max-time 2 "${headers[@]}" --output /dev/null \
				--write-out '%{http_code}' "$url$asset") || return 1
			if [[ $status != 200 ]]; then
				printf 'Frontend asset %s returned HTTP %s.\n' "$asset" "$status" >&2
				return 1
			fi
		done <<< "$assets"
	done
}

services_ready() {
	local reverb_status
	curl --fail --silent --max-time 2 --output /dev/null "http://127.0.0.1:$port/up" || return 1
	frontend_ready || return 1
	reverb_status=$(curl --silent --max-time 1 --output /dev/null --write-out '%{http_code}' --http1.1 \
		-H "Origin: https://$public_host" -H 'Connection: Upgrade' -H 'Upgrade: websocket' \
		-H 'Sec-WebSocket-Version: 13' -H 'Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==' \
		"http://127.0.0.1:$reverb_port/app/$reverb_key?protocol=7" || true)
	[[ $reverb_status == 101 ]] && systemctl is-active --quiet laravel-rust-queue.service
}

switch_release "$release_path"
trap rollback ERR
for unit in "${units[@]}"; do
	sudo -n /usr/bin/systemctl restart "$unit"
done
for attempt in {1..5}; do
	if services_ready; then
		trap - ERR
		exit 0
	fi
	sleep 1
done
printf 'Web, frontend assets, Reverb or queue readiness failed.\n' >&2
false
REMOTE_ACTIVATE

# shellcheck disable=SC2029
ssh "$SSH_TARGET" bash -s -- "$APP_DIR" "$RELEASE_NAME" <<'REMOTE_PRUNE'
set -Eeuo pipefail
app_dir=$1
current_name=$2
releases=()
while IFS= read -r name; do
	[[ $name == release-* ]] && releases+=("$name")
done < <(find "$app_dir/releases" -mindepth 1 -maxdepth 1 -type d -name 'release-*' -printf '%f\n' | sort -r)
kept=0
for name in "${releases[@]}"; do
	if [[ $name == "$current_name" || $kept -lt 3 ]]; then
		kept=$((kept + 1))
		continue
	fi
	rm -rf -- "$app_dir/releases/$name"
done
REMOTE_PRUNE

printf 'Deployment succeeded: %s\n' "$RELEASE_NAME"
printf 'Loopback web, frontend assets and Reverb checks passed, and the queue worker is active.\n'
