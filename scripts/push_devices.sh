#!/usr/bin/env bash
# 把生成好的直播产物推送到设备（USB / 网络 ADB 均可）。
#
#   P80X 平板 (FongMi 影视):  -> /sdcard/Download/live.txt + live.m3u
#       FongMi 配置地址: file:///sdcard/Download/live.txt
#       (FongMi 自带服务器 9978 的 /file/ 端点读本地文件, 重启持久)
#   老盒子 (TVBox Q 版):      -> /sdcard/iptv/live.txt
#       TVBox 配置地址: clan://localhost/iptv/live.txt (本地文件, 绕老系统 TLS)
#
# 用法:
#   BOX=<SERIAL|IP:5555> ./push_devices.sh            # 默认按 P80X 推送
#   BOX=<SERIAL|IP:5555> ./push_devices.sh --box     # 按老盒子推送
#   ./push_devices.sh --local                        # 不推送, 只在本地备好两份文件
set -euo pipefail

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo="$(dirname "$here")"
ADB="${ADB:-$(command -v adb || echo adb)}"
BOX="${BOX:-}"
MODE="${1:-p80}"
M3U="$repo/playlists/merged.m3u"
TXT="$repo/playlists/live.txt"

if [[ "$MODE" == "--local" ]]; then
  cp "$M3U" "$repo/playlists/live.m3u"
  echo "[push] local ready: playlists/live.txt + playlists/live.m3u"
  exit 0
fi

[[ -n "$BOX" ]] || { echo "用法: BOX=<SERIAL|IP:5555> $0 [--box|--local]" >&2; exit 1; }
[[ -s "$M3U" && -s "$TXT" ]] || { echo "产物不存在, 先跑 iptv-refresh-lowend.sh" >&2; exit 1; }

if [[ "$MODE" == "--box" ]]; then
  DST_DIR="/sdcard/iptv"; DST_TXT="$DST_DIR/live.txt"; NOTES="TVBox Q 版: clan://localhost/iptv/live.txt"
else
  DST_DIR="/sdcard/Download"; DST_TXT="$DST_DIR/live.txt"; NOTES="FongMi: file://$DST_TXT"
fi

"$ADB" connect "$BOX" >/dev/null 2>&1 || true
"$ADB" -s "$BOX" shell "mkdir -p $DST_DIR"
"$ADB" -s "$BOX" push "$TXT" "$DST_TXT"
"$ADB" -s "$BOX" push "$M3U" "$DST_DIR/live.m3u"

sz=$("$ADB" -s "$BOX" shell "wc -c < $DST_TXT" 2>/dev/null | tr -d ' \r' || echo "?")
echo "[push] ok -> $DST_TXT ($sz bytes), live.m3u 同步推送"

# Q 版 TVBox 会把直播清单缓存到应用私有目录 files/<md5(直播源地址)>，
# 只更新 sdcard 上的 live.txt 并不会让它重新解析；删掉缓存后下次进入直播会重建。
if [[ "$MODE" == "--box" ]]; then
  Q_PKG="${Q_PKG:-com.github.tvbox.osc.jun}"
  LIVE_URL="${LIVE_URL:-clan://localhost/iptv/live.txt}"
  h="$(printf '%s' "$LIVE_URL" | md5sum | cut -d' ' -f1)"
  old_h="$(printf '%s' 'http://127.0.0.1:8099/live.txt' | md5sum | cut -d' ' -f1)"
  qdir="/data/data/$Q_PKG/files"
  if "$ADB" -s "$BOX" shell "echo 'rm -f $qdir/$h $qdir/$old_h' | su" >/dev/null 2>&1; then
    echo "[push] Q 版缓存已清 ($Q_PKG/files/${h:0:8}...), 下次进入直播自动重载"
  else
    echo "[push] 警告: 清 Q 版缓存失败 (su 不可用或包名不同, 可用 Q_PKG= 覆盖); 仍显示旧列表时请重启 Q 版" >&2
  fi
fi
echo "[push] 设备上配置: $NOTES"
