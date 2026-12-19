#!/usr/bin/env bash
set -euo pipefail

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

is_listen() {
  local port=${1:-}
  local host=${2:-127.0.0.1}
  (6<>"/dev/tcp/$host/$port") &>/dev/null
}

next_available_port() {
  local port=${1:-}
  local host=${2:-127.0.0.1}

  if [[ ! "$port" =~ ^[0-9]{1,5}$ ]] || ((10#$port < 1 || 10#$port > 65535)); then
    printf '%s\n' 'Specify a starting port between 1 and 65535.' >&2
    return 1
  fi
  port=$((10#$port))

  while is_listen "$port" "$host"; do
    if ((port == 65535)); then
      printf 'No available TCP port from %s to 65535.\n' "$1" >&2
      return 1
    fi
    ((port += 1))
  done

  printf '%s\n' "$port"
}

task_alias_exists() {
  grep -q '^alias crystal_china_task=' "$HOME/.bashrc" 2>/dev/null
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

  if [[ -t 0 && -z "${SUPER_ADMIN_EMAIL:-}" ]] && ! task_alias_exists; then
    read -r -p 'Super admin email (Enter to skip): ' SUPER_ADMIN_EMAIL
  fi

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

web_port=
if [[ -f "$app_dir/crystal_china.quadlets" ]]; then
  web_port=$(sed -n 's/^PublishPort=127\.0\.0\.1:\([0-9]*\):5000$/\1/p' "$app_dir/crystal_china.quadlets")
fi

if [[ -z "$web_port" ]]; then
  web_port=$(next_available_port 5000)
fi

curl -fsSL https://raw.githubusercontent.com/crystal-china/website/master/podman/crystal_china.quadlets \
  -o "$app_dir/crystal_china.quadlets"
sed -i "s/^PublishPort=127\\.0\\.0\\.1:5000:5000$/PublishPort=127.0.0.1:$web_port:5000/" \
  "$app_dir/crystal_china.quadlets"

# Website：显式 pull
podman pull "$image"

# Pull=missing 本地没有才下载, 已有就继续使用, 免运行安装脚本时顺便升级数据库和 Redis.
podman quadlet install --replace "$app_dir/crystal_china.quadlets"

systemctl --user start crystal_china_pg.service
systemctl --user start crystal_china_web.service

shopt -s expand_aliases # 让 非交互式 Bash 脚本也展开 alias。默认只有交互式终端会展开
alias crystal_china_task="podman run --rm --pull=never --pod systemd-crystal_china --env-file \"$env_file\" --env SUPER_ADMIN_PASSWORD --volume \"$app_dir/public:/app/public:rw,Z\" --tmpfs /tmp:rw,mode=1777 \"$image\""

if ! task_alias_exists; then
  if [[ -t 0 && -z "${SUPER_ADMIN_PASSWORD:-}" ]] && grep -q '^SUPER_ADMIN_EMAIL=.' "$env_file"; then
    IFS= read -r -s -p 'Super admin password: ' SUPER_ADMIN_PASSWORD
    printf '\n'
    [[ "$SUPER_ADMIN_PASSWORD" == *[![:space:]]* ]] || fail 'Super admin password must not be blank.'
  fi
  export SUPER_ADMIN_PASSWORD

  for task in db.migrate db.seed.required_data; do
    crystal_china_task "$task"
  done
  printf '\n%s\n' "$(alias crystal_china_task)" >> "$HOME/.bashrc"
fi

systemctl --user restart crystal_china_web.service

printf '\nCrystal China is running at http://127.0.0.1:%s.\n' "$web_port"
printf 'Point your HTTPS reverse proxy at this address.\n'
printf 'Configuration: %s\n' "$env_file"
printf 'Logs: journalctl --user -u crystal_china_web.service -f\n'
