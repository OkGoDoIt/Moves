#!/usr/bin/env bash
# Install on a Debian server with .NET 10, PostgreSQL (peer auth), Caddy and rsync.
# The configured Caddyfile must import /etc/caddy/conf.d/*.caddy.
set -euo pipefail
target="${1:?Usage: install.sh user@host boards.example.org}"
domain="${2:?Missing board host}"
[[ "$domain" =~ ^[a-zA-Z0-9.-]+$ ]] || exit 2
cd "$(dirname "$0")/.."
release="$(date -u +%Y%m%d%H%M%S)-$(git rev-parse --short HEAD)"
out="$(mktemp -d)"
trap 'rm -rf "$out"' EXIT
dotnet publish -c Release -o "$out"
cp deploy/moves-boards.service "$out"
printf '%s {\n    reverse_proxy 127.0.0.1:5184\n}\n' "$domain" > "$out/moves.caddy"
remote=$(ssh "$target" mktemp -d)
[[ "$remote" == /tmp/tmp.* ]] || exit 2
rsync -a "$out/" "$target:$remote/"
ssh "$target" sudo bash -s -- "$remote" "$release" <<'REMOTE'
set -euo pipefail
root=/opt/moves-boards
id movesboards >/dev/null 2>&1 || useradd --system --home "$root" --shell /usr/sbin/nologin movesboards
if ! runuser -u postgres -- psql -Atc "SELECT 1 FROM pg_roles WHERE rolname='movesboards'" | grep -qx 1; then
    runuser -u postgres -- createuser movesboards
fi
if ! runuser -u postgres -- psql -Atc "SELECT 1 FROM pg_database WHERE datname='movesboards'" | grep -qx 1; then
    runuser -u postgres -- createdb --owner=movesboards movesboards
fi
dest="$root/releases/$2"
install -d "$dest" /etc/caddy/conf.d
cp -a "$1/." "$dest/"
chown -R root:root "$dest"
chmod -R a+rX "$dest"
install -m 644 "$dest/moves-boards.service" /etc/systemd/system/
install -m 644 "$dest/moves.caddy" /etc/caddy/conf.d/moves.caddy
caddy validate --config /etc/caddy/Caddyfile
ln -sfn "$dest" "$root/next"
mv -Tf "$root/next" "$root/current"
systemctl daemon-reload
systemctl enable moves-boards
systemctl restart moves-boards
curl -fsS --retry 8 --retry-connrefused --retry-delay 2 http://127.0.0.1:5184/health
systemctl reload caddy
REMOTE
ssh "$target" rm -r -- "$remote"
curl -fsS --retry 5 "https://$domain/health"
