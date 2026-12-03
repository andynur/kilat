#!/usr/bin/env bash
set -Eeuo pipefail

APP_DIR=${APP_DIR:-/var/www/laravel-rust}
SERVICE_USER=laravel-rust
SERVICE_GROUP=laravel-rust
DEPLOY_USER=${DEPLOY_USER:-${SUDO_USER:-}}
DOMAIN=${DOMAIN:-}
WEB_PORT=${WEB_PORT:-8080}
REVERB_PORT=${REVERB_PORT:-8081}
CADDY_MODE=${CADDY_MODE:-standalone}
SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
STAMP=$(date -u +%Y%m%d%H%M%S)
UNITS=(laravel-rust.service laravel-rust-reverb.service laravel-rust-queue.service)

fail() {
	printf 'Error: %s\n' "$*" >&2
	exit 1
}

[[ ${EUID} -eq 0 ]] || fail 'Run this script with sudo.'
[[ -n $DEPLOY_USER ]] || fail 'Set DEPLOY_USER or run through sudo from the SSH deploy account.'
[[ $DEPLOY_USER =~ ^[a-z_][a-z0-9_-]*[$]?$ ]] || fail 'DEPLOY_USER has an unsupported format.'
[[ $DOMAIN =~ ^[A-Za-z0-9][A-Za-z0-9.-]*[A-Za-z0-9]$ && $DOMAIN == *.* ]] || fail 'Set DOMAIN to a DNS name such as app.example.com.'
for port in "$WEB_PORT" "$REVERB_PORT"; do
	if [[ ! $port =~ ^[1-9][0-9]{0,4}$ ]] || (( port < 1024 || port > 65535 )); then
		fail 'Use loopback ports between 1024 and 65535.'
	fi
done
[[ $WEB_PORT != "$REVERB_PORT" ]] || fail 'Web and Reverb must listen on different ports.'
case $CADDY_MODE in
	standalone) CADDY_SITE=/etc/caddy/Caddyfile ;;
	import)
		[[ -d /etc/caddy/sites-enabled ]] || fail 'Create the existing Caddy sites-enabled directory first.'
		grep -Eq '^[[:space:]]*import[[:space:]]+/etc/caddy/sites-enabled/\*\.caddy([[:space:]]+#.*)?[[:space:]]*$' /etc/caddy/Caddyfile ||
			fail 'The existing Caddyfile must import /etc/caddy/sites-enabled/*.caddy.'
		CADDY_SITE=/etc/caddy/sites-enabled/kilat-engine.caddy
		if [[ -L $CADDY_SITE ]] || { [[ -e $CADDY_SITE ]] && ! grep -Fxq '# Managed by Kilat Engine setup' "$CADDY_SITE"; }; then
			fail "Caddy site already exists and is not managed by Kilat Engine: $CADDY_SITE."
		fi
		;;
	*) fail 'CADDY_MODE must be standalone or import.' ;;
esac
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
missing_tools=()
for tool in curl rsync sqlite3; do
	command -v "$tool" >/dev/null 2>&1 || missing_tools+=("$tool")
done
if (( ${#missing_tools[@]} > 0 )); then
	apt-get update
	DEBIAN_FRONTEND=noninteractive apt-get install --yes "${missing_tools[@]}"
fi

getent group "$SERVICE_GROUP" >/dev/null || groupadd --system "$SERVICE_GROUP"
id "$SERVICE_USER" >/dev/null 2>&1 || useradd --system --gid "$SERVICE_GROUP" --home-dir "$APP_DIR" --shell /usr/sbin/nologin "$SERVICE_USER"
usermod -a -G "$SERVICE_GROUP" "$DEPLOY_USER"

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
	ENV_TMP=$(mktemp)
	sed -e "s|/var/www/laravel-rust|$APP_DIR|g" -e "s/example\\.com/$DOMAIN/g" \
		-e "s/^PORT=8080$/PORT=$WEB_PORT/" -e "s/^REVERB_PORT=8081$/REVERB_PORT=$REVERB_PORT/" \
		-e "s/^REVERB_SERVER_PORT=8081$/REVERB_SERVER_PORT=$REVERB_PORT/" \
		"$SCRIPT_DIR/.env.staging.example" > "$ENV_TMP"
	install -o "$SERVICE_USER" -g "$SERVICE_GROUP" -m 0640 "$ENV_TMP" "$APP_DIR/shared/.env"
	rm -f -- "$ENV_TMP"
	printf 'Created %s/shared/.env. Replace its placeholders before deployment.\n' "$APP_DIR"
else
	chown "$SERVICE_USER:$SERVICE_GROUP" "$APP_DIR/shared/.env"
	chmod 0640 "$APP_DIR/shared/.env"
fi

for unit in "${UNITS[@]}"; do
	backup_file "/etc/systemd/system/$unit"
	UNIT_TMP=$(mktemp "/etc/systemd/system/.$unit.XXXXXX")
	sed "s|@APP_DIR@|$APP_DIR|g" "$SCRIPT_DIR/$unit" > "$UNIT_TMP"
	chown root:root "$UNIT_TMP"
	chmod 0644 "$UNIT_TMP"
	mv -f -- "$UNIT_TMP" "/etc/systemd/system/$unit"
	UNIT_TMP=
done

SYSTEMCTL=/usr/bin/systemctl
[[ -x $SYSTEMCTL ]] || fail "Missing $SYSTEMCTL."
SUDOERS_FILE=/etc/sudoers.d/laravel-rust-deploy
SUDOERS_TMP=$(mktemp)
UNIT_TMP=
CADDY_TMP=
SUDOERS_INSTALL_TMP=
trap 'rm -f -- "$SUDOERS_TMP" "${UNIT_TMP:-}" "${CADDY_TMP:-}" "${SUDOERS_INSTALL_TMP:-}"' EXIT
for unit in "${UNITS[@]}"; do
	printf '%s ALL=(root) NOPASSWD: %s restart %s, %s stop %s\n' \
		"$DEPLOY_USER" "$SYSTEMCTL" "$unit" "$SYSTEMCTL" "$unit"
done > "$SUDOERS_TMP"
printf '%s ALL=(%s) NOPASSWD: %s/releases/release-*/app migrate --force\n' \
	"$DEPLOY_USER" "$SERVICE_USER" "$APP_DIR" >> "$SUDOERS_TMP"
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

unit_paths=()
for unit in "${UNITS[@]}"; do
	unit_paths+=("/etc/systemd/system/$unit")
done
systemd-analyze verify "${unit_paths[@]}"
systemctl daemon-reload
systemctl enable "${UNITS[@]}"

backup_file "$CADDY_SITE"
CADDY_TMP=$(mktemp "$(dirname "$CADDY_SITE")/.kilat-caddy.XXXXXX")
{
	printf '# Managed by Kilat Engine setup\n'
	sed -e "s/example\\.com/$DOMAIN/g" -e "s/@WEB_PORT@/$WEB_PORT/g" -e "s/@REVERB_PORT@/$REVERB_PORT/g" "$SCRIPT_DIR/Caddyfile"
} > "$CADDY_TMP"
caddy validate --config "$CADDY_TMP" --adapter caddyfile
chmod 0644 "$CADDY_TMP"
mv -f -- "$CADDY_TMP" "$CADDY_SITE"
CADDY_TMP=
if ! caddy validate --config /etc/caddy/Caddyfile --adapter caddyfile ||
	! systemctl enable --now caddy || ! systemctl reload caddy; then
	if [[ -f $CADDY_SITE.backup.$STAMP ]]; then
		mv -f -- "$CADDY_SITE.backup.$STAMP" "$CADDY_SITE"
	else
		rm -f -- "$CADDY_SITE"
	fi
	fail 'Caddy rejected the proposed configuration. The previous site file was restored.'
fi

printf 'VPS setup is ready. Edit %s/shared/.env before the first deployment.\n' "$APP_DIR"
printf 'Set APP_URL=https://%s and replace APP_KEY and any service secrets.\n' "$DOMAIN"
