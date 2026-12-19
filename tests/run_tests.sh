#!/usr/bin/env bash
# termux-audio-keepalive — offline test suite.
# Uses a mock termux-media-player, so it runs on any Linux/macOS/git-bash box.
#   bash tests/run_tests.sh

set -uo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
KP="$ROOT/bin/keepalive"
TMP="$(mktemp -d 2>/dev/null || mktemp -d -t kp)"
export HOME="$TMP/home"
export MOCK_STATE_DIR="$TMP/mock"
export KEEPALIVE_PLAYER="$ROOT/tests/mocks/termux-media-player"
export KEEPALIVE_POLL=1
export KEEPALIVE_SILENCE_SECS=2
mkdir -p "$HOME" "$MOCK_STATE_DIR"
chmod +x "$ROOT/tests/mocks/termux-media-player" "$KP" 2>/dev/null

PIDFILE="$HOME/.keepalive.pid"
pass=0
fail=0
ok()  { printf '  ok   %s\n' "$1"; pass=$((pass + 1)); }
bad() { printf '  FAIL %s\n' "$1"; fail=$((fail + 1)); }

running() {
  local p
  p="$(cat "$PIDFILE" 2>/dev/null)" || return 1
  [ -n "${p:-}" ] && kill -0 "$p" 2>/dev/null
}

cleanup() { "$KP" stop >/dev/null 2>&1; rm -f "$TMP/flag"; }
trap cleanup EXIT

echo "== 1. gen-audio: 纯 shell 写出合法 WAV =="
out="$("$KP" gen-audio 2 2>&1)"
wav="$HOME/.termux/keepalive_silence.wav"
size="$(wc -c <"$wav" 2>/dev/null | tr -d ' ')"
if [ "$size" = "32044" ]; then ok "大小 = 44 + 2s*16000 = 32044"; else bad "大小 $size != 32044"; fi
if [ "$(head -c 4 "$wav")" = "RIFF" ] && [ "$(dd if="$wav" bs=1 skip=8 count=4 2>/dev/null)" = "WAVE" ]; then
  ok "RIFF/WAVE 头正确"
else
  bad "WAVE 头不对"
fi

echo "== 2. 时间解析 =="
v="$(bash -c "source '$KP' help >/dev/null 2>&1; hms_to_secs 01:02:03")"
[ "$v" = "3723" ] && ok "hms_to_secs 01:02:03 = 3723" || bad "hms_to_secs -> '$v'"
v="$(bash -c "source '$KP' help >/dev/null 2>&1; hms_to_secs 02:03")"
[ "$v" = "123" ] && ok "hms_to_secs 02:03 = 123" || bad "hms_to_secs 02:03 -> '$v'"
v="$(bash -c "source '$KP' help >/dev/null 2>&1; hms_to_secs garbage")"
[ -z "$v" ] && ok "垃圾输入返回空" || bad "垃圾输入 -> '$v'"
now="$(date +%s)"
v="$(bash -c "source '$KP' help >/dev/null 2>&1; parse_duration 30m")"
[ "$((v - now))" -ge 1790 ] && [ "$((v - now))" -le 1810 ] && ok "parse_duration 30m ≈ +1800s" || bad "30m -> $((v - now))"
v="$(bash -c "source '$KP' help >/dev/null 2>&1; parse_duration 45s")"
[ "$((v - now))" -ge 44 ] && [ "$((v - now))" -le 47 ] && ok "parse_duration 45s ≈ +45s" || bad "45s -> $((v - now))"

echo "== 3. 到期自动停：start 3s（轨道 10s，远长于时长）=="
export MOCK_TRACK_SECS=10
"$KP" start 3s >/dev/null 2>&1
sleep 1
running && ok "启动后进程在" || bad "启动后没进程"
sleep 7
running && bad "3s 到期后仍在跑（超时判断漏在内层循环）" || ok "到期后自动停止"
[ -f "$PIDFILE" ] && bad "pid 文件没清理" || ok "pid 文件已清理"

echo "== 4. 播完续播：轨道 2s、无限时长，应持续存活 =="
export MOCK_TRACK_SECS=2
"$KP" start >/dev/null 2>&1
sleep 8
running && ok "轨道反复播完后仍存活" || bad "轨道播完后进程死了（续播逻辑失效）"
if grep -q "track ended" "$HOME/.keepalive.log" 2>/dev/null; then
  ok "日志记录到位置停滞检测"
else
  bad "日志里没有位置停滞检测记录"
fi
"$KP" stop >/dev/null 2>&1
sleep 1
running && bad "stop 后仍在跑" || ok "stop 后已退出"
[ -f "$MOCK_STATE_DIR/start" ] && bad "stop 没调 termux-media-player stop" || ok "stop 释放了音频"

echo "== 5. status 输出 =="
s_out="$("$KP" status 2>&1)"
case "$s_out" in *"未运行"*) ok "未运行状态正确" ;; *) bad "status 未运行输出异常: $s_out" ;; esac
"$KP" start >/dev/null 2>&1
sleep 1
s_out="$("$KP" status 2>&1)"
case "$s_out" in *"运行中"*) ok "运行中状态正确" ;; *) bad "status 运行中输出异常: $s_out" ;; esac
"$KP" stop >/dev/null 2>&1

echo "== 6. auto 挡：判据为真才播，转假后 idle 秒退出 =="
export MOCK_TRACK_SECS=2
touch "$TMP/flag"
"$KP" auto --idle 2 --need "test -f '$TMP/flag'" >/dev/null 2>&1
sleep 3
running && ok "判据为真时在保活" || bad "判据为真却没保活"
[ -f "$MOCK_STATE_DIR/start" ] && ok "判据为真时确实在播放" || bad "判据为真但没播放"
rm -f "$TMP/flag"
sleep 9
running && bad "判据转假 idle 过后仍在跑" || ok "判据转假后自动退出"
grep -q "idle .* 退出保活" "$HOME/.keepalive.log" 2>/dev/null && ok "日志记录退出原因" || bad "日志缺退出记录"

echo "== 7. probe：诊断不崩、能给出判决 =="
sleep 30 &
spid=$!
p_out="$("$KP" probe "$spid" 2>&1)"
rc=$?
case "$p_out" in
  *ALIVE*|*UNKNOWN*) ok "对活动进程给出 ALIVE/UNKNOWN (rc=$rc)" ;;
  *) bad "probe 输出异常: $p_out" ;;
esac
kill "$spid" 2>/dev/null
"$KP" probe 999999 >/dev/null 2>&1
[ $? = 3 ] && ok "不存在的 pid 返回 3" || bad "不存在的 pid 返回码不对"

echo
printf '通过 %d / 失败 %d\n' "$pass" "$fail"
[ "$fail" -eq 0 ] || exit 1
