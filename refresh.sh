#!/usr/bin/env bash
# IPTV 直播源定期刷新：提取 → 探活 → 去重 → 过滤 → 循环检测 → 生成 m3u + TVBox txt
#
# 完整管线：
#   merge_playlists.py   提取(jsDelivr+iptv-org+fnos) + URL/频道名去重 + 两遍探活
#                        + 死链过滤 + 黑名单 + 重分类(中文分组) + 排序 + 防护(掉70%中止)
#   verify_playlist.py   ExoPlayer ParserException 校验(走每条到首个媒体分片,查 magic bytes)
#   check_live.py        媒体序号推进 → 疑似录播/循环
#   check_loop.py        30s 间隔对比分片列表滚动 → 确认真循环(直播滚动/录播不滚动)
#   check_content.py     内容哈希 → loop-confirm
#   remove_loop.py       剔除录播/循环频道
#   gen_live.py          m3u → TVBox4.1+ 直播 txt（组,#genre# 格式）
#
# 用法: bash refresh.sh          # 手动跑一次（本地）
#       GitHub Actions 每日定时跑（见 .github/workflows/iptv-live-refresh.yml）
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HERE/scripts"

# 产物（m3u/txt）提交到仓库 playlists/ 目录单独存放；探活缓存/报告不提交
export IPTV_OUT="${IPTV_OUT:-$HERE/playlists}"
export IPTV_CACHE="${IPTV_CACHE:-$HERE/playlists/.probe-cache.json}"
export IPTV_UA="${IPTV_UA:-ExoPlayerLib/2.19.1}"
export IPTV_REFERER="${IPTV_REFERER:-auto}"
export PYTHONUNBUFFERED=1

# 死源黑名单（config/box-dead.env: IPTV_SKIP_HOSTS=... IPTV_SKIP_NAMES=...）
if [[ -f "$HERE/config/box-dead.env" ]]; then set -a; . "$HERE/config/box-dead.env"; set +a; fi

mkdir -p "$IPTV_OUT"

echo "[refresh] $(date '+%F %T') merge+probe+filter ..."
python3 merge_playlists.py 2>&1 | tail -8 || { echo "[refresh] merge failed, keep old" >&2; exit 0; }

echo "[refresh] live/loop detection ..."
python3 check_live.py   "$IPTV_OUT/merged.m3u" "$IPTV_OUT/live-check.tsv"   2>/dev/null || true
python3 check_loop.py   "$IPTV_OUT/live-check.tsv" "$IPTV_OUT/loop-check.tsv"   2>/dev/null || true
python3 check_content.py "$IPTV_OUT/loop-check.tsv" "$IPTV_OUT/content-check.tsv" 2>/dev/null || true
python3 remove_loop.py  "$IPTV_OUT/merged.m3u" "$IPTV_OUT/content-check.tsv" "$IPTV_OUT/merged.clean.m3u" 2>/dev/null || true
if [[ -s "$IPTV_OUT/merged.clean.m3u" ]]; then
  mv "$IPTV_OUT/merged.clean.m3u" "$IPTV_OUT/merged.m3u"
  echo "[refresh] loop channels removed"
fi

echo "[refresh] generate TVBox live txt ..."
python3 gen_live.py "$IPTV_OUT/merged.m3u" "$IPTV_OUT/live.txt"

echo "[refresh] done $(date '+%F %T')"
echo "  m3u  (TiviMate/主流播放器): $IPTV_OUT/merged.m3u"
echo "  tvbox (TVBox4.1+ 直播 txt): $IPTV_OUT/live.txt"
echo "  report (探活明细):         $IPTV_OUT/report.txt"
