#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

[[ $EUID -ne 0 ]] || fail 'Run this script as your deployment user, not root.'

for command in podman systemctl loginctl curl; do
  command -v "$command" >/dev/null || fail "Missing command: $command"
done

version=$(podman version --format '{{.Client.Version}}')
[[ $(printf '%s\n' 5.8.6 "$version" | sort -V | head -n 1) == 5.8.6 ]] || fail 'Podman 5.8.6 or newer is required.'

systemctl --user show-environment >/dev/null

app_dir="$HOME/apps/crystal_china_production"
env_file="$app_dir/.env"
image=ghcr.io/crystal-china/website:latest

if [[ -t 0 ]]; then
  read -r -p "Install or update Crystal China in $app_dir? [y/N] " answer
  case "$answer" in
    y|Y|yes|YES) ;;
    *) exit 0 ;;
  esac
fi

if [[ $(loginctl show-user "$(id -un)" -p Linger --value) != yes ]]; then
  command -v sudo >/dev/null || fail 'sudo is required to enable user services at boot.'
  sudo loginctl enable-linger "$(id -un)"
fi

umask 077
mkdir -p "$app_dir/public"

if [[ ! -f "$env_file" ]]; then
  domain=${1:-}
  if [[ -z "$domain" && -t 0 ]]; then
    read -r -p 'Site URL: ' domain
  fi
  [[ "$domain" == https://* || "$domain" == http://* ]] || fail 'Usage: install.sh https://community.example.com'
  [[ "$domain" != *[[:space:]]* ]] || fail 'The site URL must not contain whitespace.'

  postgres_password=
  if [[ -t 0 ]]; then
    IFS= read -r -s -p 'PostgreSQL password (Enter to generate): ' postgres_password
    printf '\n'
    case "$postgres_password" in
      *[[:space:]]*|*\"*|*\'*|*\\*) fail 'Use a password without whitespace, quotes or backslashes.' ;;
    esac
  fi
  postgres_password=${postgres_password:-$(od -An -N4 -tx1 /dev/urandom | tr -d ' \n')}
  secret_key=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')

  cat > "$env_file" <<EOF
LUCKY_ENV=production
POSTGRES_HOST=127.0.0.1
POSTGRES_PORT=5432
POSTGRES_DB=crystal_china_production
POSTGRES_USER=postgres
POSTGRES_PASSWORD=$postgres_password
SECRET_KEY_BASE=$secret_key
HOST=0.0.0.0
PORT=5000
APP_DOMAIN=${domain%/}
ASSET_HOST=
SUPER_ADMIN_EMAIL=${SUPER_ADMIN_EMAIL:-}
TZ=${TZ:-UTC}
EOF
fi

curl -fsSL https://raw.githubusercontent.com/crystal-china/website/master/podman/crystal_china.quadlets \
  -o "$app_dir/crystal_china.quadlets"

# Website：显式 pull
podman pull "$image"

# Pull=missing 本地没有才下载, 已有就继续使用, 免运行安装脚本时顺便升级数据库和 Redis.
podman quadlet install --replace "$app_dir/crystal_china.quadlets"

systemctl --user start crystal_china_pg.service
systemctl --user start crystal_china_web.service

shopt -s expand_aliases # 让 非交互式 Bash 脚本也展开 alias。默认只有交互式终端会展开
alias crystal_china_task="podman run --rm --pull=never --pod systemd-crystal_china --env-file \"$env_file\" --env SUPER_ADMIN_PASSWORD --tmpfs /tmp:rw,mode=1777 \"$image\""

if ! grep -q '^alias crystal_china_task=' "$HOME/.bashrc" 2>/dev/null; then
  for task in db.migrate db.seed.required_data; do
    crystal_china_task "$task"
  done
  printf '\n%s\n' "$(alias crystal_china_task)" >> "$HOME/.bashrc"
fi

systemctl --user restart crystal_china_web.service

printf '\nCrystal China is running at http://127.0.0.1:5000.\n'
printf 'Point your HTTPS reverse proxy at this address.\n'
printf 'Configuration: %s\n' "$env_file"
printf 'Logs: journalctl --user -u crystal_china_web.service -f\n'
