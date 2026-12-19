#!/usr/bin/env bash
# termux-audio-keepalive — installer. Run inside Termux:  bash install.sh
set -euo pipefail

SRC_DIR="$(cd "$(dirname "$0")" && pwd)"
: "${PREFIX:=/data/data/com.termux/files/usr}"

if [ ! -d "$PREFIX" ]; then
  echo "找不到 \$PREFIX ($PREFIX)。这个安装器要在 Termux 里跑。" >&2
  exit 1
fi
if [ ! -x "$PREFIX/bin/bash" ]; then
  echo "找不到 $PREFIX/bin/bash —— 确认这是 Termux 而不是 proot 外的环境。" >&2
  exit 1
fi

BIN="$PREFIX/bin"

echo "[1/3] 安装 $BIN/keepalive"
install -m 755 "$SRC_DIR/bin/keepalive" "$BIN/keepalive"
# Termux has no /usr/bin/env, so the portable shebang must be pinned.
sed -i "1s|.*|#!$PREFIX/bin/bash|" "$BIN/keepalive"

echo "[2/3] 检查依赖 termux-media-player"
if command -v termux-media-player >/dev/null 2>&1; then
  echo "      ok"
else
  cat >&2 <<'EOF'
      缺 termux-media-player:
        1) 装 Termux:API APK（必须与 Termux 主程序同源：F-Droid 版对 F-Droid 版）
        2) pkg install termux-api
EOF
fi

echo "[3/3] 生成静音文件"
"$BIN/keepalive" gen-audio

cat <<EOF

装好了。常用：
  keepalive start 30m     # 保活 30 分钟
  keepalive start         # 一直保活，直到 stop
  keepalive auto --need 'ss -ltn | grep -q ":8022 "'   # 有业务才保活
  keepalive stop
  keepalive status
  keepalive probe <pid>   # 判断进程是不是被 cgroup freezer 冻住了

前提：系统设置里把 Termux 的省电策略设为「无限制」。音频保活能挡住
cgroup freezer，挡不住用户手动「强制停止」。
EOF
