# IPTV 直播源自动获取

从多个公开源**提取** IPTV 节目源 → **探活** → **去重** → **过滤**（死链/黑名单/ExoPlayer 校验/录播循环检测）→ **重分类排序** → 生成 **m3u**（TiviMate/主流播放器）与 **TVBox4.1+ 直播 txt** 两种格式，支持**定期自动更新**。

频道量远超单源：合并 jsDelivr Collect-IPTV + iptv-org 8 个分类（news/cn/hk/tw/zh/movies/sports/entertainment）+ 可选 fnos 综合源，实测 **1200~1900+ 频道**。

## 完整管线

```
refresh.sh（每 4h 或手动）
│
├─ merge_playlists.py   提取 + 去重 + 探活 + 过滤 + 重分类 + 排序
│   ├─ 提取:   jsDelivr Collect-IPTV + iptv-org×8 + fnos（fetch 重试 3 次退避）
│   ├─ baseline: 上次 merged.m3u 优先（源故障不丢已有频道）
│   ├─ 去重:   URL 去重（先到先得）→ 频道名去重（规范化 CCTV-13/CCTV13/CCTV 13）
│   ├─ 探活:   Pass1 TCP 可达性预筛（廉价）→ Pass2 严格媒体探活 → 失败项 ≤8 并发复测
│   │          （HEAD→GET 回退、Content-Type、真实吞吐门控 256KB/8s/32KB/s、HTML 检测）
│   ├─ cache:  probe-cache.json，TTL 6h（避免重复探活）
│   ├─ 黑名单: SKIP_HOSTS（YouTube/googlevideo）+ 频道名黑名单
│   ├─ 防护:   频道数 < 上次 70% 中止（不发布残缺列表）
│   └─ 重分类: 统一中文分组（央视频道/卫视频道/港澳台/新闻/电影/体育/海外…）
│       排序:   CCTV 数字序在前 → 用户分组顺序 → 组内字母序
│
├─ verify_playlist.py   ExoPlayer 校验：走每条到首个媒体分片，查 payload magic bytes
│                       （TS/fMP4/MP4/FLV/WebM/ADTS/MP3），剔除坏的
│
├─ check_live.py        全部 URL（含非 .m3u8）解析主播放列表 → 媒体序号推进 → 疑似录播/循环
├─ check_loop.py        30s 间隔拉两次分片列表对比（直播滚动/录播循环不滚动）
├─ check_content.py     内容哈希 → loop-confirm
├─ remove_loop.py       剔除录播/循环频道
│
└─ gen_live.py          m3u → TVBox4.1+ 直播 txt（组,#genre# 格式）
```

## 输出

| 文件 | 格式 | 用途 |
|---|---|---|
| `playlists/merged.m3u` | `#EXTM3U` + `#EXTINF group-title=...` + URL + `#EXTVLCOPT:http-user-agent` | TiviMate / VLC / 主流播放器 |
| `playlists/live.txt` | `分组名,#genre#` + `频道名,URL` | TVBox4.1+ 直播源（type 0） |
| `playlists/report.txt` | 每 URL 探活结果（OK/DEAD + 备注） | 排查（不提交仓库） |
| `playlists/.probe-cache.json` | 探活缓存（TTL 6h） | 加速（不提交仓库） |

## 节目源（为什么频道多）

| 源 | 内容 | 频道量级 |
|---|---|---|
| jsDelivr Collect-IPTV `best_sorted.m3u` | 中文为主的精选直播（央视/卫视/地方/影视） | ~500 |
| iptv-org `categories/news` | 全球新闻 | ~100 |
| iptv-org `countries/cn` | 中国频道 | ~100 |
| iptv-org `countries/hk` / `tw` | 港澳台 | ~50 |
| iptv-org `languages/zho` | 中文频道（含海外华人） | ~100 |
| iptv-org `categories/movies` / `sports` / `entertainment` | 影视/体育/娱乐（entertainment=原 freetv 国际频道） | ~400+ |
| fnos 综合（可选） | BBC/CNN 等 | 2 |
| TVBox4.1+ 内置直播源 | `#genre#` txt，CCTV/卫视/港澳台/少儿（最低优先级补源，自动剥离 `$LR•...` 线路标签） | 2253 条原始（去重后 1950 URL，约 40 个存活频道） |

**合并后约 1100~1500 频道**（探活剔死链后；2026-01-02 为 1341 频道）。源 URL 在 `scripts/merge_playlists.py` 的 `SOURCES` 列表，可自行增删。

已剔除 metshop 流媒体测试源（动漫/剧集轮播，`TEST_SOURCE_NAMES`，电影频道保留）；CCTV 台标统一为 `CCTV-1综合` 格式。

## 用法（GitHub Actions 线上每日执行）

本仓库由 **GitHub Actions 定时刷新**（`.github/workflows/iptv-live-refresh.yml`，每日 03:00 UTC）：
线上拉取多源 → 探活 → 去重 → 过滤 → 重分类 → 生成 `playlists/merged.m3u` + `playlists/live.txt` 并提交回仓库。

**不需要本地定时任务**——打开仓库的 Actions 页即可看到每日运行记录；产物直接在
`playlists/` 目录（随仓库分发，raw 直链可直接给播放器/TiviMate/TVBox 导入）：

```
https://raw.githubusercontent.com/zseagate/iptv-live-auto-fetch/master/playlists/merged.m3u
https://raw.githubusercontent.com/zseagate/iptv-live-auto-fetch/master/playlists/live.txt
```

本地调试可手动跑（产物默认输出到 `playlists/`）：

```bash
pip3 install requests urllib3
bash refresh.sh
```

环境变量可调（都有默认值）：

| 变量 | 默认 | 说明 |
|---|---|---|
| `IPTV_OUT` | `out/` | 输出目录 |
| `IPTV_CACHE` | `out/probe-cache.json` | 探活缓存 |
| `IPTV_UA` | `ExoPlayerLib/2.19.1` | 探活 UA（播放器 UA） |
| `IPTV_REFERER` | `auto` | Referer（auto=流源站自身） |
| `IPTV_SKIP_HOSTS` | YouTube/googlevideo | 死源黑名单（config/box-dead.env） |
| `IPTV_SKIP_NAMES` | （空） | 频道名黑名单 |
| `IPTV_STRICT` | `1` | **严格模式**：探活失败的频道一律剔除（含上次列表里的 stale 保底）；`0` 恢复旧宽松模式（保留 stale） |
| `IPTV_WORKERS` | 32 | 探活并发 |
| `IPTV_TIMEOUT` | `5,8` | 探活超时（connect,read） |
| `IPTV_READ_DEADLINE` | `15` | 媒体读取窗口（秒）；长 GOP 直播源（CCTV HQ 4MB 分片）需宽窗口，旧 8s 会误杀（2026-12 已修） |

## 关键设计（踩坑经验）

1. **两遍探活**：1000+ 流同时严格探活会压垮上行、误判健康频道。先 TCP 可达性预筛（1KB），再对可达子集做严格媒体探活。
2. **真实吞吐门控**：HTTP 200 不等于能看。探活要求 8s 内读到 256KB 且速率 ≥32KB/s，否则盒上必卡顿。
3. **URL 百分号编码**：Android Uri 解析器吃不了裸 CJK 路径，`encode_url` 自动编码。
4. **HTML 检测**：很多死链返回 200 + HTML 错误页，按 Content-Type + body 头判死。
5. **baseline 优先**：源故障（仓库删/网络抖）时不丢已有频道——上次 playlist 作为最高优先级源。
5.1 **stale 保底**：探测失败但 URL 存在于上次 playlist 的频道保留并标记 `tvg-stale="1"`——Actions runner 的海外 IP 会被国内 CDN（metshop/蓝系/芒果等）403/SSL 拦，误杀率实测约 65%，不能直接剔除；全新 URL 仍须探测通过才加入。
6. **fetch 重试**：单次网络抖动不该丢整个源（曾致 Al Jazeera 整个消失）。
7. **掉 70% 中止**：上游大面积故障时保留旧列表，不发布残缺 playlist。
8. **循环检测**：直播分片列表会滚动（30s 对比），录播/循环不滚动——剔除"伪直播"（`IPTV_KEEP_NAMES` 白名单，默认保留春晚系列）；探活同时拒绝广告跳转农场（`mkt.m3u8`/`jsbt`/`jsbk`）重定向与 DRM 加密流（`ARCVIDEO-PROTECTED`）。
9. **ExoPlayer 校验**：TiviMate/TVBox 用 ExoPlayer，URL 不是真 HLS/媒体流会 ParserException 白屏——走每条到首个分片查 magic bytes。**网络错误（Error/Timeout）不判死**（inconclusive，只保留 payload 级问题：HTML/非媒体/缺分片）；`tvg-stale="1"` 条目免检（merge 已按保底策略保留）。
11. **测试片占位剔除**：部分代理（如 metshop.top）会把死房间重定向到 jsDelivr 测试视频（`testvideo`）——技术上是真媒体，但内容是测试片不是真频道。`filter_playlist.probe` / `verify_playlist._check` 在任何层级解析到 `testvideo` 标记即判死剔除（`test video placeholder`），杜绝这类"假源"混入。
10. **严格模式（`IPTV_STRICT=1`，默认）**：探活失败的频道一律剔除，**不再保留 stale 保底**——列表只含有探活确认可播的频道，数量会从千级降到几百~千级；代价是探测点网络够不到的源站（海外机探国内 CDN、或国内机探海外流）会被误杀。`IPTV_STRICT=0` 恢复旧的宽松模式（stale 保底）。掉 70% 防护仍然生效：探活大面积失败时保留旧列表，不发布残缺列表。
10. **CCTV 规范化**：CCTV-13 / CCTV13 / CCTV 13 / 央视13 归一为 cctv13 再按数字排序。

## 目录

```
refresh.sh               刷新入口（完整管线，GitHub Actions 每日定时调用）
.github/workflows/
  iptv-live-refresh.yml  每日 03:00 UTC 定时：提取→探活→去重→过滤→生成 m3u/txt→提交
scripts/
  merge_playlists.py     核心：提取+去重+探活+过滤+重分类+排序+防护
  filter_playlist.py     探活引擎（reachable/probe/cache/吞吐门控/URL编码）
  verify_playlist.py     ExoPlayer 校验（magic bytes）
  check_live.py          序号推进 → 疑似录播
  check_loop.py          分片滚动对比 → 真循环
  check_content.py       内容哈希 → loop-confirm
  remove_loop.py         剔除录播/循环
  gen_live.py            m3u → TVBox4.1+ 直播 txt
  merge_rules.py         分组/排序规则（被 merge_playlists 引用）
config/
  box-dead.env           死源/黑名单配置
playlists/               生成产物（merged.m3u + live.txt 提交仓库；report/cache/tsv 不提交）
```

## 导入

- **TiviMate**：播放列表地址指向 `merged.m3u`（本地文件或 HTTP 服务均可）；
- **TVBox4.1+**：直播源配置选"本地文件"或 HTTP 导入 `live.txt`（`组,#genre#` 格式，type 0）；
- **VLC/其他**：打开 `merged.m3u`。
