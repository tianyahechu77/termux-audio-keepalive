#!/usr/bin/env bash
# termux-audio-keepalive — uninstaller.  bash uninstall.sh [--purge]
set -uo pipefail

: "${PREFIX:=/data/data/com.termux/files/usr}"
PURGE=0
[ "${1:-}" = "--purge" ] && PURGE=1

command -v keepalive >/dev/null 2>&1 && keepalive stop >/dev/null 2>&1

rm -f "$PREFIX/bin/keepalive" && echo "已删除 $PREFIX/bin/keepalive"

if [ "$PURGE" = 1 ]; then
  rm -f "${HOME}/.termux/keepalive_silence.wav" "${HOME}/.keepalive.log" "${HOME}/.keepalive.pid"
  echo "已删除静音文件、日志与 pid 文件"
else
  echo "保留了静音文件与日志（加 --purge 一并删除）"
fi
