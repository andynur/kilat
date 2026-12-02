#!/usr/bin/env bash
set -Eeuo pipefail

APP_DIR=${APP_DIR:-/var/www/laravel-rust}
SERVICE_USER=laravel-rust
SERVICE_GROUP=laravel-rust
DEPLOY_USER=${DEPLOY_USER:-${SUDO_USER:-}}
DOMAIN=${DOMAIN:-}
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
STAMP=$(date -u +%Y%m%d%H%M%S)

fail() {
	printf 'Error: %s\n' "$*" >&2
	exit 1
}

[[ ${EUID} -eq 0 ]] || fail 'Run this script with sudo.'
[[ -n $DEPLOY_USER ]] || fail 'Set DEPLOY_USER or run through sudo from the SSH deploy account.'
[[ $DEPLOY_USER =~ ^[a-z_][a-z0-9_-]*[$]?$ ]] || fail 'DEPLOY_USER has an unsupported format.'
[[ $DOMAIN =~ ^[A-Za-z0-9][A-Za-z0-9.-]*[A-Za-z0-9]$ && $DOMAIN == *.* ]] || fail 'Set DOMAIN to a DNS name such as app.example.com.'
[[ $APP_DIR =~ ^/[A-Za-z0-9._/-]+$ && $APP_DIR != / ]] || fail 'APP_DIR must be a simple absolute path.'
case "/$APP_DIR/" in */../*) fail 'APP_DIR must not contain parent path segments.' ;; esac

[[ -f /etc/os-release ]] || fail 'This script supports Ubuntu only.'
# shellcheck disable=SC1091
. /etc/os-release
[[ ${ID:-} == ubuntu ]] || fail 'This script supports Ubuntu only.'
id "$DEPLOY_USER" >/dev/null 2>&1 || fail "Deploy user '$DEPLOY_USER' does not exist."
[[ ! -L $APP_DIR ]] || fail "APP_DIR must not be a symlink: $APP_DIR."
if [[ -e $APP_DIR && ! -f $APP_DIR/.laravel-rust-managed ]]; then
	fail "$APP_DIR already exists and is not marked as a Laravel Rust deployment directory. Inspect it before setup."
fi
for path in "$APP_DIR/releases" "$APP_DIR/shared" "$APP_DIR/storage"; do
	[[ ! -L $path ]] || fail "Deployment path must not be a symlink: $path."
	[[ ! -e $path || -d $path ]] || fail "Deployment path exists and is not a directory: $path."
done
[[ ! -L $APP_DIR/shared/.env ]] || fail "Environment file must not be a symlink: $APP_DIR/shared/.env."
[[ ! -e $APP_DIR/shared/.env || -f $APP_DIR/shared/.env ]] || fail "Environment path exists and is not a regular file: $APP_DIR/shared/.env."

backup_file() {
	local path=$1
	if [[ -e $path ]]; then
		cp -a -- "$path" "$path.backup.$STAMP"
		printf 'Backed up %s to %s.backup.%s\n' "$path" "$path" "$STAMP"
	fi
}

if ! command -v caddy >/dev/null 2>&1; then
	apt-get update
	DEBIAN_FRONTEND=noninteractive apt-get install --yes debian-keyring debian-archive-keyring apt-transport-https curl gnupg
	curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/gpg.key' | gpg --dearmor --yes -o /usr/share/keyrings/caddy-stable-archive-keyring.gpg
	curl -1sLf 'https://dl.cloudsmith.io/public/caddy/stable/debian.deb.txt' -o /etc/apt/sources.list.d/caddy-stable.list
	chmod o+r /usr/share/keyrings/caddy-stable-archive-keyring.gpg /etc/apt/sources.list.d/caddy-stable.list
	apt-get update
	DEBIAN_FRONTEND=noninteractive apt-get install --yes caddy
fi

getent group "$SERVICE_GROUP" >/dev/null || groupadd --system "$SERVICE_GROUP"
id "$SERVICE_USER" >/dev/null 2>&1 || useradd --system --gid "$SERVICE_GROUP" --home-dir "$APP_DIR" --shell /usr/sbin/nologin "$SERVICE_USER"

if [[ ! -d /var/www ]]; then
	install -d -o root -g root -m 0755 /var/www
fi
if [[ ! -e $APP_DIR ]]; then
	install -d -o "$DEPLOY_USER" -g "$(id -gn "$DEPLOY_USER")" -m 0755 "$APP_DIR"
elif [[ ! -f $APP_DIR/.laravel-rust-managed ]]; then
	fail "$APP_DIR already exists and is not marked as a Laravel Rust deployment directory. Inspect it before setup."
fi
[[ ! -e $APP_DIR/shared/.env || -f $APP_DIR/shared/.env ]] || fail "Environment path exists and is not a regular file: $APP_DIR/shared/.env."
if [[ ! -f $APP_DIR/.laravel-rust-managed ]]; then
	install -o root -g root -m 0644 /dev/null "$APP_DIR/.laravel-rust-managed"
fi
chown "$DEPLOY_USER:$(id -gn "$DEPLOY_USER")" "$APP_DIR"
chmod 0755 "$APP_DIR"
if [[ ! -e $APP_DIR/releases ]]; then
	install -d -o "$DEPLOY_USER" -g "$(id -gn "$DEPLOY_USER")" -m 0755 "$APP_DIR/releases"
elif [[ ! -d $APP_DIR/releases ]]; then
	fail "$APP_DIR/releases exists and is not a directory."
fi
chown "$DEPLOY_USER:$(id -gn "$DEPLOY_USER")" "$APP_DIR/releases"
chmod 0755 "$APP_DIR/releases"
if [[ ! -e $APP_DIR/shared ]]; then
	install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$APP_DIR/shared"
elif [[ ! -d $APP_DIR/shared ]]; then
	fail "$APP_DIR/shared exists and is not a directory."
fi
chown "$SERVICE_USER:$SERVICE_GROUP" "$APP_DIR/shared"
chmod 0750 "$APP_DIR/shared"
if [[ ! -e $APP_DIR/storage ]]; then
	install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$APP_DIR/storage"
fi
chown "$SERVICE_USER:$SERVICE_GROUP" "$APP_DIR/storage"
chmod 0750 "$APP_DIR/storage"
install -d -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0750 "$APP_DIR/storage/app" "$APP_DIR/storage/logs"

if [[ ! -e $APP_DIR/shared/.env ]]; then
	install -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0640 "$SCRIPT_DIR/.env.staging.example" "$APP_DIR/shared/.env"
	printf 'Created %s/shared/.env. Replace its placeholders before deployment.\n' "$APP_DIR"
else
	chown "$SERVICE_USER:$SERVICE_GROUP" "$APP_DIR/shared/.env"
	chmod 0640 "$APP_DIR/shared/.env"
fi

for unit in laravel-rust.service laravel-rust-queue.service; do
	backup_file "/etc/systemd/system/$unit"
	UNIT_TMP=$(mktemp "/etc/systemd/system/.$unit.XXXXXX")
	sed "s|@APP_DIR@|$APP_DIR|g" "$SCRIPT_DIR/$unit" > "$UNIT_TMP"
	chown root:root "$UNIT_TMP"
	chmod 0644 "$UNIT_TMP"
	mv -f -- "$UNIT_TMP" "/etc/systemd/system/$unit"
	UNIT_TMP=
done

if [[ ! -f $SCRIPT_DIR/Caddyfile ]]; then
	fail "Missing $SCRIPT_DIR/Caddyfile."
fi
backup_file /etc/caddy/Caddyfile
CADDY_TMP=$(mktemp /etc/caddy/.Caddyfile.XXXXXX)
sed "s/example\\.com/$DOMAIN/g" "$SCRIPT_DIR/Caddyfile" > "$CADDY_TMP"
chown root:root "$CADDY_TMP"
chmod 0644 "$CADDY_TMP"
mv -f -- "$CADDY_TMP" /etc/caddy/Caddyfile
CADDY_TMP=

SYSTEMCTL=/usr/bin/systemctl
[[ -x $SYSTEMCTL ]] || fail "Missing $SYSTEMCTL."
SUDOERS_FILE=/etc/sudoers.d/laravel-rust-deploy
SUDOERS_TMP=$(mktemp)
UNIT_TMP=
CADDY_TMP=
SUDOERS_INSTALL_TMP=
trap 'rm -f -- "$SUDOERS_TMP" "${UNIT_TMP:-}" "${CADDY_TMP:-}" "${SUDOERS_INSTALL_TMP:-}"' EXIT
printf '%s ALL=(root) NOPASSWD: %s restart laravel-rust.service, %s restart laravel-rust-queue.service, %s stop laravel-rust.service, %s stop laravel-rust-queue.service\n' \
	"$DEPLOY_USER" "$SYSTEMCTL" "$SYSTEMCTL" "$SYSTEMCTL" "$SYSTEMCTL" > "$SUDOERS_TMP"
chmod 0440 "$SUDOERS_TMP"
visudo -cf "$SUDOERS_TMP"
backup_file "$SUDOERS_FILE"
SUDOERS_INSTALL_TMP=$(mktemp /etc/sudoers.d/.laravel-rust-deploy.XXXXXX)
cp "$SUDOERS_TMP" "$SUDOERS_INSTALL_TMP"
chown root:root "$SUDOERS_INSTALL_TMP"
chmod 0440 "$SUDOERS_INSTALL_TMP"
mv -f -- "$SUDOERS_INSTALL_TMP" "$SUDOERS_FILE"
SUDOERS_INSTALL_TMP=
visudo -cf "$SUDOERS_FILE"

caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile
systemd-analyze verify /etc/systemd/system/laravel-rust.service /etc/systemd/system/laravel-rust-queue.service
systemctl daemon-reload
systemctl enable laravel-rust.service laravel-rust-queue.service
systemctl enable --now caddy
systemctl reload caddy

printf 'VPS setup is ready. Edit %s/shared/.env before the first deployment.\n' "$APP_DIR"
printf 'Set APP_URL=https://%s and replace APP_KEY and any service secrets.\n' "$DOMAIN"
