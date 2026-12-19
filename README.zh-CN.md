# termux-audio-keepalive


[![tests](https://github.com/tianyahechu77/termux-audio-keepalive/actions/workflows/tests.yml/badge.svg)](https://github.com/tianyahechu77/termux-audio-keepalive/actions/workflows/tests.yml)
[English](README.md) | **简体中文**

用一条**静音音频流**让 Termux 在激进省电的安卓 ROM 上不被冻结。不需要 root，不靠前台服务，不靠唤醒锁。

```
keepalive --need 'ss -ltn | grep -q ":8022 "'   # 保 sshd 可连
keepalive start 30m                             # 只保 30 分钟
keepalive probe 12345                           # 这个进程现在被冻了吗
```

## 问题是什么

在 HyperOS / MIUI / ColorOS / EMUI 这类 ROM 上，不在前台 的 Termux 进程会落进后台 oom 桶（`oom_score_adj > 900`）。这个桶里的进程会被 **cgroup freezer** 冻住——不是被杀，是不再被调度。

症状：

- `ssh` 连上了，但停在 `Connection timed out during banner exchange`
- 熄屏后手机上起的服务连不上；亮屏解锁 5–20 秒后自己恢复
- `ps` 里 sshd 的 PID 还在，什么都没被杀，就是冻住了
- 日志中断几小时，然后又接着写

## 什么不管用

同一台机器、同一条件下各观察 207 秒：

| 做法 | 结果 |
|---|---|
| 什么都不做（基线） | 立即冻结 |
| `termux-wake-lock` | 照样冻结 |
| 真前台服务（`am start-foreground-service`） | 照样冻结 |
| 电池优化白名单 / Doze 豁免 | 照样冻结 |
| standby bucket 设为 `active` | 照样冻结 |
| 媒体播放**已暂停** | 33 秒后冻结 |
| **正在播放**本地静音文件 | **全程存活 207 秒** |
| 播放 + 每 20 秒一次唤醒键 | 存活（冗余，无必要） |

一句话结论：**起作用的"正在播放的 AudioTrack"，不是"有音频"**。暂停是最常见的误区——看起来进程很忙，照样被冻。

判据：冻结中的进程 `/proc/<pid>/wchan` 是 `do_freezer_trap`。`keepalive probe` 读的就是这个。

## 原理

1. 纯 shell 生成静音 PCM WAV（`keepalive gen-audio`）——不需要 python / sox / ffmpeg；
2. 通过 `termux-media-player`（Termux:API）在后台循环播放，维持一个真实的 `AudioTrack`；
3. 用 `Current Position` 是否停滞判断"播完了"；
4. 重播；直到时长到期、空闲到期，或你手动停。

实现里写死了两个坑，都是踩出来的：

- **`Status: Playing` 永远不会变回 stopped。** 播完后 `termux-media-player info` 依旧报 Playing，位置停在末尾。只有位置能说实话。
- **时长必须在内层轮询里判断**，否则 `keepalive start 1m` 会多播完整整一首。

`termux-media-player` **不请求音频焦点**——`termux-api` 的 `MediaPlayerAPI.java` 里没有 `requestAudioFocus`，只有一个默认 `MediaPlayer`，所以它不会主动暂停你正在放的歌。但它走默认的 `STREAM_MUSIC`、音量 1.0，**可能与已有音频混流**，蓝牙下也可能触发 A2DP 路由变化（这两点未做逐机型验证）。两轮播放之间的空隙约等于一个轮询间隔（`KEEPALIVE_POLL`，默认 2 秒），远小于上面实测的 33 秒冻结窗口，所以重播不会把门打开。

## 相关工作 / Prior art

**这个办法不是本项目原创。** 用一条静音音频流让进程躲开 Android 的 cached-app freezer，是保活圈早有的套路。公开可查的线索：

| 时间 | 出处 | 做法 |
|---|---|---|
| 2026-01-03 | [驯服 HyperOS 3：Android 16 下 Termux SSH 永不断连](https://www.cnblogs.com/zjw-blog/p/19433176) | `termux-media-player` 循环播 65 秒静音 AMR + `termux-wake-lock`，与本项目路径最接近 |
| 2026-04-12 | [NoSleep-Termux](https://github.com/mrx7014/NoSleep-Termux) | `sox` 生成 `-120dB` 正弦音循环，不依赖 Termux:API |
| 2026-05 前后 | [KeepLiveS](https://github.com/gwb1/KeepLiveS) | 把“静音音频保活（1 秒静音 WAV、零音量）”收为商业 App 的标准招数之一，说明这条路早于 2026 |
| 2026-11-17 | [termux-sleepless](https://github.com/nexw/termux-sleepless) | 同类小仓库 |

本项目相对它们的增量：纯 shell 造 WAV（零外部二进制）、按 `Current Position` 停滞判断而不是固定 `sleep`、时长/空闲双到期、22 条断言 + CI。

关于机制，上面那篇博客把原因写成"抢到音频焦点才免死"，**这个解释不准确**：`termux-api` 的 [`MediaPlayerAPI.java`](https://github.com/termux/termux-api/blob/master/app/src/main/java/com/termux/api/apis/MediaPlayerAPI.java) 里没有 `requestAudioFocus`，只有一个默认 `MediaPlayer`。更可能起作用的是**存在一个处于 STARTED 状态的音频播放配置**（`AudioPlaybackConfiguration`），让系统把进程判为用户可感知，而不是音频焦点。这一点是推断，官方文档没有明文。

## 安装

需要 Termux + **Termux:API**（必须与 Termux 同源：F-Droid 对 F-Droid，GitHub 对 GitHub）：

```bash
pkg install termux-api     # 并安装 Termux:API APK
git clone https://github.com/tianyahechu77/termux-audio-keepalive
cd termux-audio-keepalive
bash install.sh
```

然后把系统设置里 Termux 的省电策略设为**无限制**。这是前提，不是替代品——真正挡住 freezer 的是音频流。

## 用法

```bash
keepalive start              # 一直保活，直到 stop
keepalive start 30m          # 30 分钟后自动停（也支持 45s / 2h / 90=分钟）
keepalive stop
keepalive status             # 含冻结判据
keepalive probe [PID]        # FROZEN / ALIVE / UNKNOWN，退出码 2/0/3
keepalive gen-audio [秒]     # 重新生成静音文件（默认 120 秒）
```

### 按需保活

别为了没事干把手机一直叫醒。给 `auto` 一个判据，业务在跑才播，闲够时长自己退出：

```bash
keepalive auto --idle 180 --need 'ss -ltn | grep -q ":8022 "'
keepalive auto --idle 300 --state-url http://127.0.0.1:8080/api/state
```

`--state-url` 的返回体里含 `"playing": true` 就表示继续保活。

### 环境变量

| 变量 | 默认 | 含义 |
|---|---|---|
| `KEEPALIVE_AUDIO` | `~/.termux/keepalive_silence.wav` | 静音文件；想换自己的静音 AMR 也行 |
| `KEEPALIVE_IDLE` | `180` | `auto` 空闲阈值（秒） |
| `KEEPALIVE_POLL` | `2` | 位置轮询间隔（秒） |
| `KEEPALIVE_LOG` | `~/.keepalive.log` | 日志 |

## 它不做什么

- 挡不住**强制停止**和重启（谁都挡不住）；
- 少数国产 ROM 连音频应用一起杀——先用 `keepalive probe` 确认，别急着怪工具；
- 不需要 root；但 `probe` 查**别的应用**的 PID 需要 root / `run-as`；
- 自身耗电可忽略：8 kHz 单声道静音，不是放歌。

## 自己验证

唯一可信的验证是在你自己的 ROM 上：

```bash
keepalive start
# 按 Home，熄屏放 2 分钟，然后在另一台机器上：
ssh <手机IP> -p 8022 'echo alive'
```

想证明是机制而不是缓存：

```bash
keepalive stop
sleep 240                      # 给 freezer 足够时间去冻
keepalive probe <sshd的pid>    # 预期 FROZEN
keepalive start
sleep 30
keepalive probe <sshd的pid>    # 预期 ALIVE
```

## 测试

逻辑有离线测试套件，用一个会复现"Status 永远 Playing"的假播放器：

```bash
bash tests/run_tests.sh        # 22 项断言，不需要真机
```

## 关于其它 ROM

主要验证于 HyperOS / MIUI + Android 14–16。原生 AOSP 通常对 Termux 更友好。上面的对照表是**单机结论**，请自己重跑一遍"自己验证"，不要当成普适规律。

## 许可

MIT，见 [LICENSE](LICENSE)。
