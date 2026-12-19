#!/usr/bin/env bash

# 在 AMD64 Alpine edge 的 LLVM 23 环境内交叉编译，并用 Zig 链接 ARM64 release。
# 产物和缓存保存在 bin/arm64-zig-edge，不覆盖现有发布文件，也不执行部署。
set -euo pipefail

image=localhost/crystal_arm64_zig_edge_builder
output_dir=bin/arm64-zig-edge
tmpdir=$(mktemp -d)
trap 'rm -f -- "$tmpdir/Dockerfile"; rmdir -- "$tmpdir"' EXIT

cat > "$tmpdir/Dockerfile" <<'DOCKERFILE'
FROM --platform=linux/amd64 docker.io/library/alpine:edge

RUN apk add --no-cache bash crystal shards zig time file ca-certificates tzdata git \
    pkgconf yaml-dev openssl-dev zlib-dev libxml2-dev libunwind-dev

# 用 AMD64 的 apk 安装 ARM64 静态库到独立目录，不执行 ARM64 安装脚本。
RUN mkdir -p /opt/arm64/etc/apk/keys /opt/arm64/etc/ssl/certs && \
    cp /etc/apk/repositories /opt/arm64/etc/apk/repositories && \
    cp -L /usr/share/apk/keys/aarch64/* /opt/arm64/etc/apk/keys/ && \
    cp /etc/ssl/certs/ca-certificates.crt /opt/arm64/etc/ssl/certs/ && \
    apk --root /opt/arm64 --arch aarch64 --initdb --no-scripts --no-cache add \
        gc-static pcre2-static libevent-static \
        openssl-libs-static yaml-static zlib-static \
        libxml2-static gmp-static xz-static sqlite-static

WORKDIR /app

# Alpine 的 GMP 静态包含 GCC LTO；与 sb 的预编译库一样，改用 Zig 构建无 LTO 版本。
RUN apk add --no-cache make m4 curl && \
    curl -fL --retry 3 --retry-all-errors --connect-timeout 15 \
        https://mirrors.ustc.edu.cn/gnu/gmp/gmp-6.3.0.tar.xz -o /tmp/gmp.tar.xz && \
    echo 'a3c2b80201b89e68616f4ad30bc66aee4927c3ce50e33929ca819d5c43538898 /tmp/gmp.tar.xz' | sha256sum -c - && \
    tar -xf /tmp/gmp.tar.xz -C /tmp && \
    cd /tmp/gmp-6.3.0 && \
    CC='zig cc -target aarch64-linux-musl' CC_FOR_BUILD=cc \
    AR='zig ar' RANLIB='zig ranlib' CFLAGS='-O3 -fno-lto' \
        ./configure --host=aarch64-linux-musl --build=x86_64-pc-linux-musl \
        --disable-shared --enable-static --disable-cxx --with-pic --prefix=/opt/arm64/usr && \
    make -j$(nproc) && \
    make install && \
    rm -rf /tmp/gmp-6.3.0 /tmp/gmp.tar.xz
DOCKERFILE

podman build --platform linux/amd64 --pull=always -t "$image" -f "$tmpdir/Dockerfile" .

mkdir -p "$output_dir/cache"
cache_dir=$(realpath "$output_dir/cache")

podman run --rm -i --platform linux/amd64 \
    -v "$PWD:/app" \
    -v "$cache_dir:/root/.cache" \
    -e OUTPUT_DIR="$output_dir" \
    "$image" bash -s <<'BUILD'
set -euo pipefail

crystal --version
crystal --version | grep -q '^LLVM: 23\.'
zig version

shards check --production || \
    shards install --production --ignore-crystal-version --skip-postinstall --skip-executables

# 先准备 Zig 的 ARM64 libc 缓存，不把首次准备运行库的时间算进链接。
printf 'int main(void) { return 0; }\n' | \
    zig cc -target aarch64-linux-musl -static -s -no-pie -rdynamic \
        -x c - -lunwind -o "$OUTPUT_DIR/zig-warmup"

export SHARDS_BIN_PATH="$OUTPUT_DIR"

# 先编译宏辅助程序，不生成应用目标文件；避免首次宏编译影响正式计时。
shards build crystal_china --production \
    --release --no-codegen --cross-compile --target=aarch64-linux-musl \
    -Dstrict_multi_assign -Dno_number_autocast -Duse_pcre2 -Dpreview_overload_order

/usr/bin/time -p -o "$OUTPUT_DIR/compile.time" \
    shards build crystal_china --production \
    --release --static --stats --time \
    --cross-compile --target=aarch64-linux-musl \
    -Dstrict_multi_assign -Dno_number_autocast -Duse_pcre2 -Dpreview_overload_order \
    --link-flags=-s --link-flags=-no-pie 2>&1 | tee "$OUTPUT_DIR/compile.log"

# 与 sb 一样改写 Crystal 输出的链接命令，使用目标架构的静态库。
grep '^cc ' "$OUTPUT_DIR/compile.log" | \
    sed \
        -e 's/^cc /zig cc -target aarch64-linux-musl /' \
        -e 's#-L[^ ]*#-L/opt/arm64/usr/lib#g' \
        -e 's/-licuuc//g' \
        -e 's/-licudata//g' \
        -e 's/-lxml2/-lxml2 -llzma/' \
        -e 's/$/ -lunwind/' > "$OUTPUT_DIR/link.sh"

/usr/bin/time -p -o "$OUTPUT_DIR/link.time" bash "$OUTPUT_DIR/link.sh" \
    2>&1 | tee "$OUTPUT_DIR/link.log"

printf '\nCompilation:\n'
cat "$OUTPUT_DIR/compile.time"
printf '\nLinking:\n'
cat "$OUTPUT_DIR/link.time"
awk '/^real / { total += $2 } END { printf "\nCompile + link: %.2f seconds\n", total }' \
    "$OUTPUT_DIR/compile.time" "$OUTPUT_DIR/link.time"
file "$OUTPUT_DIR/crystal_china"
BUILD
