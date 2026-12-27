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

nginx_config() {
    cat <<'NGINX'
# 只适用于回环发布端口和可信 Pod 网络；外层代理必须覆盖 IP 和协议头。
# 宿主机进程及可直连 Pod 的容器均视为可信，不能直接将入口开放到公网。
set_real_ip_from 0.0.0.0/0;
set_real_ip_from ::/0;
real_ip_header X-Forwarded-For;

# 创建名为 image_uploads 的限频 zone，按用户 IP 分开记录，平均每分钟允许 10 次。
# 1m 是 zone 的 1MiB 内存，不是文件大小。此处只定义规则，后面在上传路由启用
limit_req_zone $binary_remote_addr zone=image_uploads:1m rate=10r/m;

server {
    listen 8081;
    listen [::]:8081;

    location / {
        proxy_set_header Host $http_host;
        # 普通页面转发、真实 IP 和 HTTPS 信息.
        proxy_set_header X-Forwarded-For $remote_addr;
        proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;
        proxy_pass http://127.0.0.1:5000;
    }

    #  禁止用户通过公开入口访问 Website 的内部接口。
    # ^~ 是前缀匹配，表示优先不使用正则匹配。
    location ^~ /internal/ { return 404; }

    # 禁止访问隐藏文件和目录，但允许 .well-known/ 下的非隐藏内容。
    location ~* /\.(?!well-known\/) { deny all; }
    # 禁止访问常见备份、配置、脚本和编辑器临时文件。
    location ~* (?:\#.*\#|\.(?:bak|conf|dist|fla|in[ci]|log|orig|psd|sh|sql|sw[op])|~)$ { deny all; }

    location = /uploads {
        if ($request_method != POST) { return 405; }
        
        # 发起一个内部子请求，根据返回的 HTTP 状态码决定原始 /uploads 是否继续进行
        # 默认使用 GET 方法。
        # auth_request 接受的是 Nginx 内部 URI，不是后端 HTTP URL，不能直接写：        
        # auth_request http://127.0.0.1:5000/internal/uploads/authorize;
        auth_request /_upload_auth;
        
        # 用于请求频率限制，使用名为 image_uploads 的请求 zone.(前面已经定义了）
        limit_req zone=image_uploads burst=5 nodelay;
        
        
        limit_req_status 429;
        # Includes multipart overhead; not an exact file-size limit.
        client_max_body_size 2176k;
        
        # 禁用请求体缓冲，阻止 nginx 提前上传，并写入临时文件，我们需要等待授权通过才上传。
        # 代之，边接收边转发，不先完整接收并落盘。
        proxy_request_buffering off;

        # 原始 host 头
        proxy_set_header X-Forwarded-Host $http_host;
        # 原始真实 IP
        proxy_set_header X-Real-IP $remote_addr;
        # 原始请求协议
        proxy_set_header X-Forwarded-Proto $http_x_forwarded_proto;
        
        proxy_pass http://127.0.0.1:8080/-/upload;
    }

    # 上传前授权
    location = /_upload_auth {
        internal;
        # 授权子请求继承上传长度，但不发送图片，实际大小由 /uploads 限制。
        client_max_body_size 0;
        # nginx 使用 POST 方法发送请求。
        proxy_method POST;
        
        # 禁止发送请求体，Content-Length 配合它一起，下面三行一起，是典型的 auth_request 对应配置
        proxy_pass_request_body off;
        proxy_set_header Content-Length "";
        # 避免某些后端框架尝试解析不存在的 multipart 表单。
        proxy_set_header Content-Type "";
        
        proxy_pass http://127.0.0.1:5000/internal/uploads/authorize;
    }

    location ^~ /files/ {
        if ($request_method !~ ^(GET|HEAD)$) { return 405; }
        alias /app/files/;
        # 两个安全设置
        add_header X-Content-Type-Options nosniff always;
        add_header Content-Security-Policy "sandbox; default-src 'none'" always;
    }
}
server {
    listen 8081;
    listen [::]:8081;
    server_name images.crystal-china.org;

    location / { return 404; }

    location ^~ /files/ {
        if ($request_method !~ ^(GET|HEAD)$) { return 405; }
        alias /app/files/;
        add_header X-Content-Type-Options nosniff always;
        add_header Content-Security-Policy "sandbox; default-src 'none'" always;
    }
}
server {
    listen 8081;
    listen [::]:8081;
    server_name assets.crystal-china.org;
    root /app/public;

    # 客户端支持 gzip 时，优先发送构建时生成的 .gz 文件。

    # 没有对应 .gz 时，按 gzip_types 等规则动态压缩，有的话不压缩
    gzip on;
    # 客户端支持 gzip 且存在对应 .gz 时直接发送它；没有 .gz 时继续走动态压缩规则。
    gzip_static on;
    gzip_vary on;
    gzip_proxied any;
    gzip_min_length 256;

    gzip_types text/plain text/css text/xml application/xml application/json
               application/javascript text/javascript application/rss+xml image/svg+xml;

    # 禁止下载 Markdown 和 YAML 源文件。
    location ~* \.(md|ya?ml)$ { return 410; }
    # 禁止访问隐藏文件和目录，但允许 .well-known/ 下的非隐藏内容。
    location ~* /\.(?!well-known\/) { deny all; }
    # 禁止访问常见备份、配置、脚本和编辑器临时文件。
    location ~* (?:\#.*\#|\.(?:bak|conf|dist|fla|in[ci]|log|orig|psd|sh|sql|sw[op])|~)$ { deny all; }

    location / {
        expires max;
        add_header Cache-Control "public, immutable";
        add_header Access-Control-Allow-Origin *;
    }
}
NGINX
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
    web_port=$(sed -n 's/^PublishPort=127\.0\.0\.1:\([0-9]*\):\(5000\|8081\)$/\1/p' "$app_dir/crystal_china.quadlets")
fi

if [[ -z "$web_port" ]]; then
    web_port=$(next_available_port 5000)
fi

curl -fsSL https://raw.githubusercontent.com/crystal-china/website/master/podman/crystal_china.quadlets \
     -o "$app_dir/crystal_china.quadlets"
sed -i "s/^PublishPort=127\\.0\\.0\\.1:5000:8081$/PublishPort=127.0.0.1:$web_port:8081/" \
    "$app_dir/crystal_china.quadlets"

# Website：显式 pull
podman pull "$image"

# 将配置保存到 podman, crystal_china_nginx_config 是起了一个内部名字，存在就替换。
# 之后可以通过如下代码 mount 到一个只读卷
# [Container]
# Image=docker.io/library/nginx:stable-alpine
# Secret=my_nginx_config,type=mount,target=/etc/nginx/conf.d/default.conf
nginx_config | podman secret create --replace crystal_china_nginx_config - >/dev/null
# 检查 nginx 有没有语法错误。
podman run --rm --pull=missing \
    --secret crystal_china_nginx_config,type=mount,target=/etc/nginx/conf.d/default.conf \
    docker.io/library/nginx:stable-alpine nginx -t

# Pull=missing 本地没有才下载, 已有就继续使用, 免运行安装脚本时顺便升级数据库和 Redis.
podman quadlet install --replace "$app_dir/crystal_china.quadlets"

systemctl --user start crystal_china_pg.service
systemctl --user start crystal_china_web.service

shopt -s expand_aliases # 让 非交互式 Bash 脚本也展开 alias。默认只有交互式终端会展开
# Check stdin when the alias is invoked, including after it is saved to .bashrc.
alias crystal_china_task="podman run --rm --pull=never \$([[ -t 0 ]] && printf -- '-it') --pod systemd-crystal_china --env-file \"$env_file\" --env SUPER_ADMIN_PASSWORD --volume \"$app_dir/public:/app/public:rw,z\" --tmpfs /tmp:rw,mode=1777 \"$image\""

# 已保存的任务 alias 也必须使用共享标签，避免重新标记 Nginx 正在读取的目录。
if task_alias_exists; then
    sed -i '/^alias crystal_china_task=/s|/app/public:rw,Z|/app/public:rw,z|g' "$HOME/.bashrc"
fi

if ! task_alias_exists; then
    crystal_china_task db.migrate

    crystal_china_task db.seed.required_data
    printf '\n%s\n' "$(alias crystal_china_task)" >> "$HOME/.bashrc"
fi

if [[ ! -e "$HOME/.bash_profile" && ! -e "$HOME/.bash_login" && ! -e "$HOME/.profile" ]]; then
    printf '%s\n' '. "$HOME/.bashrc"' > "$HOME/.profile"
fi

systemctl --user restart crystal_china-pod.service
systemctl --user start crystal_china_web.service crystal_china_nginx.service

printf '\nCrystal China is running at http://127.0.0.1:%s.\n' "$web_port"
printf 'Point your HTTPS reverse proxy at this address.\n'
printf 'Configuration: %s\n' "$env_file"
printf 'Logs: journalctl --user -u crystal_china_web.service -f\n'
