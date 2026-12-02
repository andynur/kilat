#!/usr/bin/env bash
set -Eeuo pipefail

ROOT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
APP_ROOT=$ROOT_DIR/app
ENV_FILE=$ROOT_DIR/.env.deploy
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
[[ -d $APP_ROOT && -f $APP_ROOT/Cargo.toml && -f $APP_ROOT/Cargo.lock ]] || fail 'The Laravel Rust app or Cargo.lock is missing.'

for tool in cargo rustc rsync ssh; do
	command -v "$tool" >/dev/null 2>&1 || fail "Required tool '$tool' is missing."
done
cargo zigbuild --version >/dev/null 2>&1 || fail 'cargo-zigbuild is missing. Install Zig and cargo-zigbuild first.'

if [[ -f $APP_ROOT/package.json ]]; then
	command -v npm >/dev/null 2>&1 || fail 'The frontend exists, but npm is missing.'
	command -v node >/dev/null 2>&1 || fail 'The frontend exists, but Node.js is missing.'
	[[ -f $APP_ROOT/package-lock.json ]] || fail 'The frontend package-lock.json is missing.'
	node -e 'const p=require(process.argv[1]); if (!p.scripts || !p.scripts.build) process.exit(1)' "$APP_ROOT/package.json" || fail 'No frontend build script is defined.'
fi

SSH_TARGET=$VPS_USER@$VPS_HOST
RELEASE_NAME=release-$(date -u +%Y%m%d%H%M%S)-$$
RELEASE_PATH=$APP_DIR/releases/$RELEASE_NAME

printf 'Building %s for %s...\n' "$APP_ROOT" "$VPS_ARCH"
cargo zigbuild --manifest-path "$APP_ROOT/Cargo.toml" --target-dir "$APP_ROOT/target" --release --target "$VPS_ARCH"

if [[ -f $APP_ROOT/package.json ]]; then
	printf 'Building frontend assets...\n'
	npm ci --prefix "$APP_ROOT"
	npm run --prefix "$APP_ROOT" build
fi

BINARY=$APP_ROOT/target/$VPS_ARCH/release/app
[[ -x $BINARY ]] || fail "Build did not produce executable $BINARY."
[[ -d $APP_ROOT/public ]] || fail 'The public runtime directory is missing.'
[[ -d $APP_ROOT/resources/views ]] || fail 'The views runtime directory is missing.'

printf 'Checking the VPS and preparing %s...\n' "$RELEASE_PATH"
ssh "$SSH_TARGET" "test -f '$APP_DIR/shared/.env' && test -d '$APP_DIR/storage' && test -w '$APP_DIR/releases' && mkdir '$RELEASE_PATH'"
if ! ssh "$SSH_TARGET" "awk -F= '\$1 == \"APP_KEY\" && \$2 ~ /^base64:/ && \$2 !~ /REPLACE_WITH/ { key = 1 } \$1 == \"APP_ENV\" && \$2 == \"staging\" { staging = 1 } \$1 == \"APP_DEBUG\" && \$2 == \"false\" { debug_off = 1 } END { exit !(key && staging && debug_off) }' '$APP_DIR/shared/.env'"; then
	fail "Set a generated APP_KEY, APP_ENV=staging, and APP_DEBUG=false in $APP_DIR/shared/.env."
fi

PREVIOUS_RELEASE=$(ssh "$SSH_TARGET" "if [ -L '$APP_DIR/current' ]; then readlink -f '$APP_DIR/current'; elif [ -e '$APP_DIR/current' ]; then echo invalid-current >&2; exit 1; fi")
if [[ -n $PREVIOUS_RELEASE && $PREVIOUS_RELEASE != "$APP_DIR"/releases/release-* ]]; then
	fail 'The current symlink points outside the managed releases directory.'
fi
WEB_WAS_ACTIVE=$(ssh "$SSH_TARGET" 'systemctl is-active laravel-rust.service 2>/dev/null || true')
QUEUE_WAS_ACTIVE=$(ssh "$SSH_TARGET" 'systemctl is-active laravel-rust-queue.service 2>/dev/null || true')

rsync -az -e ssh -- "$BINARY" "$SSH_TARGET:$RELEASE_PATH/app"
rsync -az --delete -e ssh -- "$APP_ROOT/public/" "$SSH_TARGET:$RELEASE_PATH/public/"
rsync -az --delete -e ssh -- "$APP_ROOT/resources/views/" "$SSH_TARGET:$RELEASE_PATH/resources/views/"
ssh "$SSH_TARGET" "ln -s '$APP_DIR/shared/.env' '$RELEASE_PATH/.env' && ln -s '$APP_DIR/storage' '$RELEASE_PATH/storage'"

printf 'Running migrations for %s...\n' "$RELEASE_NAME"
ssh "$SSH_TARGET" "cd '$RELEASE_PATH' && ./app migrate --force"

PORT=$(ssh "$SSH_TARGET" "awk 'BEGIN { FS = \"=\" } \\$1 == \"PORT\" { print \\$2; exit }' '$APP_DIR/shared/.env'")
PORT=${PORT:-8080}
[[ $PORT =~ ^[0-9]{1,5}$ ]] && (( PORT > 0 && PORT < 65536 )) || fail 'The VPS PORT value must be between 1 and 65535.'

ssh "$SSH_TARGET" "ln -s '$RELEASE_PATH' '$APP_DIR/.current-$RELEASE_NAME' && mv -Tf '$APP_DIR/.current-$RELEASE_NAME' '$APP_DIR/current' && sudo -n /usr/bin/systemctl restart laravel-rust.service && sudo -n /usr/bin/systemctl restart laravel-rust-queue.service"

if ! ssh "$SSH_TARGET" "curl --fail --silent --show-error --max-time 10 --output /dev/null 'http://127.0.0.1:$PORT/up'"; then
	printf 'Health check failed. Restoring the previous release.\n' >&2
	if [[ -n $PREVIOUS_RELEASE ]]; then
		if [[ $WEB_WAS_ACTIVE == active ]]; then
			ssh "$SSH_TARGET" "ln -s '$PREVIOUS_RELEASE' '$APP_DIR/.rollback-$RELEASE_NAME' && mv -Tf '$APP_DIR/.rollback-$RELEASE_NAME' '$APP_DIR/current' && sudo -n /usr/bin/systemctl restart laravel-rust.service" || true
		else
			ssh "$SSH_TARGET" "ln -s '$PREVIOUS_RELEASE' '$APP_DIR/.rollback-$RELEASE_NAME' && mv -Tf '$APP_DIR/.rollback-$RELEASE_NAME' '$APP_DIR/current' && sudo -n /usr/bin/systemctl stop laravel-rust.service" || true
		fi
		if [[ $QUEUE_WAS_ACTIVE == active ]]; then
			ssh "$SSH_TARGET" 'sudo -n /usr/bin/systemctl restart laravel-rust-queue.service' || true
		else
			ssh "$SSH_TARGET" 'sudo -n /usr/bin/systemctl stop laravel-rust-queue.service' || true
		fi
	else
		ssh "$SSH_TARGET" "rm -f '$APP_DIR/current' && sudo -n /usr/bin/systemctl stop laravel-rust.service && sudo -n /usr/bin/systemctl stop laravel-rust-queue.service" || true
	fi
	fail "Health check failed for $RELEASE_NAME. Review the VPS journal."
fi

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
printf 'Health check passed: http://127.0.0.1:%s/up\n' "$PORT"
