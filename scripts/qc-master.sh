#!/bin/bash
# 成片自动验收（最佳实践采纳清单 A3，2026-07-16；2026-07-21 扩容 7/8/9：提速方案 v2 排队项 2，错题 #33/#34，broll 规则 12）
# 用法: bash scripts/qc-master.sh <mp4> [期望时长秒] [硬切白名单文件(每行一个秒数)] [素材段时间表]
#   素材段时间表三种写法（秒）：
#     a) 分段工坊 segments.md（自动提取含「素材段」行的时间范围列）
#     b) 区间文件：每行 起-止
#     c) 命令行列表：起-止,起-止,...
#   传入后：人物在场段冻帧=FAIL、素材接管段冻帧=WARN（素材卡本身静止属正常）；
#   并对每个素材段中点抽 1 帧到 <片名>.qc-frames/，供 LLM/人目视三查（脚本不做图像判断）。
# 输出: 同名 .qc.txt 报告；exit 0=无 FAIL / 1=有 FAIL
set -u
IN="${1:?用法: qc-master.sh <mp4> [期望时长] [硬切白名单] [素材段时间表]}"
EXPECT_DUR="${2:-}"
CUT_WHITELIST="${3:-}"
BROLL_ARG="${4:-}"
REPORT="${IN%.mp4}.qc.txt"
FAIL=0
WARN=0
: > "$REPORT"
log() { echo "$1" | tee -a "$REPORT"; }
fail() { log "[FAIL] $1"; FAIL=$((FAIL+1)); }
pass() { log "[PASS] $1"; }
warn() { log "[WARN] $1"; WARN=$((WARN+1)); }

# 顶层 box 顺序探测：moov 先于 mdat = faststart
first_moov_or_mdat() {
  local f="$1" off=0 fsize hdr size type
  fsize=$(stat -f%z "$f" 2>/dev/null || stat -c%s "$f" 2>/dev/null) || { echo unknown; return; }
  while [ "$off" -lt "$fsize" ]; do
    hdr=$(dd if="$f" bs=1 skip="$off" count=16 2>/dev/null | od -An -tx1 | tr -d ' \n')
    [ ${#hdr} -lt 16 ] && break
    size=$((16#${hdr:0:8}))
    type=$(echo "${hdr:8:8}" | xxd -r -p)
    case "$type" in moov|mdat) echo "$type"; return ;; esac
    if [ "$size" -eq 1 ]; then
      [ ${#hdr} -lt 32 ] && break
      size=$((16#${hdr:16:16}))
    elif [ "$size" -eq 0 ]; then
      break
    fi
    [ "$size" -lt 8 ] && break
    off=$((off + size))
  done
  echo unknown
}

# 素材段时间表解析 → BROLL_IVS="起:止 起:止 ..."（供 8/9 使用）
BROLL_IVS=""
if [ -n "$BROLL_ARG" ]; then
  if [ -f "$BROLL_ARG" ]; then
    case "$BROLL_ARG" in
      *.md) RAW=$(grep '素材段' "$BROLL_ARG" | awk -F'|' 'NF>3{print $3}') ;;
      *)    RAW=$(cat "$BROLL_ARG") ;;
    esac
  else
    RAW=$(echo "$BROLL_ARG" | tr ',' '\n')
  fi
  BROLL_IVS=$(echo "$RAW" | sed 's/–/-/g; s/—/-/g; s/[[:space:]]//g' | grep -E '^[0-9.]+-[0-9.]+$' | tr '-' ':' | tr '\n' ' ')
  [ -z "$BROLL_IVS" ] && warn "素材段时间表解析为空: $BROLL_ARG（8/9 将按未传处理）"
fi

log "=== 成片验收 $(basename "$IN") ==="

# 1. 解码完整性
ERR=$(ffmpeg -v error -i "$IN" -f null - 2>&1 | head -5)
if [ -n "$ERR" ]; then fail "解码有错: $ERR"; else pass "解码完整"; fi

# 2. 元数据断言
META=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height,r_frame_rate -of csv=p=0 "$IN")
VDUR=$(ffprobe -v error -select_streams v:0 -show_entries stream=duration -of csv=p=0 "$IN")
ADUR=$(ffprobe -v error -select_streams a:0 -show_entries stream=duration -of csv=p=0 "$IN" 2>/dev/null)
case "$META" in
  1920,1080,30/1*) pass "元数据 1920x1080@30 ✓" ;;
  *) fail "元数据异常: $META" ;;
esac
if [ -z "$ADUR" ]; then
  warn "无音轨（片段渲染可接受，交付母带必须有）"
else
  DIFF=$(awk -v a="$VDUR" -v b="$ADUR" 'BEGIN{d=a-b; if(d<0)d=-d; print (d<0.15)?"ok":d}')
  [ "$DIFF" = "ok" ] && pass "音画等长 ✓" || fail "音画时长差 ${DIFF}s"
fi
if [ -n "$EXPECT_DUR" ]; then
  DD=$(awk -v a="$VDUR" -v b="$EXPECT_DUR" 'BEGIN{d=a-b; if(d<0)d=-d; print (d<0.15)?"ok":d}')
  [ "$DD" = "ok" ] && pass "时长符合 ${EXPECT_DUR}s ✓" || fail "时长 ${VDUR}s ≠ 期望 ${EXPECT_DUR}s"
fi

# 3. 黑帧
BLACK=$(ffmpeg -i "$IN" -vf "blackdetect=d=0.1:pix_th=0.10" -an -f null - 2>&1 | grep -o "black_start:[0-9.]*" | head -10)
[ -n "$BLACK" ] && fail "检出黑帧段: $BLACK" || pass "无黑帧"

# 4. 静帧（>2.5s 完全静止；MG hold 若在白名单时段可人工豁免）
FREEZE=$(ffmpeg -i "$IN" -vf "freezedetect=n=0.0005:d=2.5" -an -f null - 2>&1 | grep -o "freeze_start: [0-9.]*" | head -10)
[ -n "$FREEZE" ] && warn "静帧段（确认是否合法 hold）: $FREEZE" || pass "无长静帧"

# 5. 意外硬切（scdet 高分 = 突变；对照白名单）
CUTS=$(ffmpeg -i "$IN" -vf "scdet=t=10" -an -f null - 2>&1 | grep -oE "lavfi\.scd\.time: [0-9.]+" | awk '{print $2}')
UNEXPECTED=""
for t in $CUTS; do
  ok=""
  if [ -n "$CUT_WHITELIST" ] && [ -f "$CUT_WHITELIST" ]; then
    while read -r w; do
      [ -z "$w" ] && continue
      d=$(awk -v a="$t" -v b="$w" 'BEGIN{x=a-b; if(x<0)x=-x; print (x<0.3)?"y":"n"}')
      [ "$d" = "y" ] && ok=1 && break
    done < "$CUT_WHITELIST"
  fi
  [ -z "$ok" ] && UNEXPECTED="$UNEXPECTED $t"
done
if [ -n "$UNEXPECTED" ]; then
  if [ -n "$CUT_WHITELIST" ]; then fail "白名单外硬切 @${UNEXPECTED}s"; else warn "检出画面突变点（无白名单，人工确认是否预期转场）:${UNEXPECTED}"; fi
else
  pass "无意外硬切"
fi

# 6. 音频（有音轨时）：死寂 + 响度
if [ -n "$ADUR" ]; then
  SIL=$(ffmpeg -i "$IN" -af "silencedetect=noise=-40dB:d=0.6" -vn -f null - 2>&1 | grep -c "silence_start")
  [ "$SIL" -gt 0 ] && warn "-40dB 以下静音段 ${SIL} 处（母带不允许，片段可接受）" || pass "无死寂段"
  LUFS=$(ffmpeg -i "$IN" -af "ebur128" -vn -f null - 2>&1 | grep -A0 "I:" | tail -1 | grep -oE "\-?[0-9.]+ LUFS" | head -1)
  log "[INFO] 综合响度: ${LUFS:-未测出}（母带目标 -16，验收 ≥-17）"
fi

# 7. 交付编码兼容（错题 #33 附注：交付版建议 -bf 0 -g 30 -movflags +faststart）
BF=$(ffprobe -v error -select_streams v:0 -show_entries stream=has_b_frames -of default=noprint_wrappers=1:nokey=1 "$IN" | tr -dc '0-9')
if [ "${BF:-0}" -gt 0 ]; then
  fail "含 B 帧（has_b_frames=${BF}）——部分播放器 seek 解码卡顿，交付版按 -bf 0 -g 30 重编码"
else
  pass "无 B 帧 ✓"
fi
FIRST_BOX=$(first_moov_or_mdat "$IN")
case "$FIRST_BOX" in
  moov) pass "faststart（moov 在前）✓" ;;
  mdat) fail "非 faststart（moov 在 mdat 后）——交付版加 -movflags +faststart" ;;
  *)    warn "faststart 检测未果（未识别顶层 box 结构）" ;;
esac

# 8. 冻帧断言（错题 #33：只有 freezedetect -50dB 有噪声容差才准；md5/mpdecimate 会被压缩噪声骗）
#    人物在场段冻帧=FAIL（铺底人物应始终在动）；素材接管段冻帧=WARN（素材卡静止属正常）
FRZ=$(ffmpeg -i "$IN" -vf "freezedetect=n=-50dB:d=0.3" -an -f null - 2>&1 | grep -oE "freeze_(start|end): [0-9.]+")
FRZ_PAIRS=$(echo "$FRZ" | awk -v dur="$VDUR" '/freeze_start/{s=$2} /freeze_end/{if(s!=""){print s, $2; s=""}} END{if(s!="")print s, dur}')
MERGED=""
if [ -n "$BROLL_IVS" ]; then
  # 相邻素材段并成连续区间，跨段边界的 freeze 不误判
  MERGED=$(printf '%s\n' $BROLL_IVS | tr ':' ' ' | sort -n | awk '{if(a==""){a=$1;b=$2} else if($1<=b+0.2){if($2>b)b=$2} else {print a":"b; a=$1; b=$2}} END{if(a!="")print a":"b}')
fi
if [ -z "$FRZ_PAIRS" ]; then
  pass "无冻帧（freezedetect -50dB/0.3s 全片零检出）"
else
  while read -r fs fe; do
    [ -z "$fs" ] && continue
    SPAN=$(awk -v a="$fs" -v b="$fe" 'BEGIN{printf "%.1f-%.1f", a, b}')
    if [ -z "$MERGED" ]; then
      warn "冻帧段 ${SPAN}s（未传素材段时间表，人工确认是否素材接管段）"
    else
      inside=""
      for iv in $MERGED; do
        a=${iv%%:*}; b=${iv##*:}
        y=$(awk -v fs="$fs" -v fe="$fe" -v a="$a" -v b="$b" 'BEGIN{print (fs>=a-0.5 && fe<=b+0.5)?"y":"n"}')
        [ "$y" = "y" ] && inside=1 && break
      done
      if [ -n "$inside" ]; then
        warn "素材接管段冻帧 ${SPAN}s（素材卡静止，属正常）"
      else
        fail "人物在场段冻帧 ${SPAN}s（错题 #33：查铺底源是否 4K/解码卡顿，转 1080p 源重渲）"
      fi
    fi
  done <<< "$FRZ_PAIRS"
fi

# 9. 素材段卡内抽帧（broll 规则 12 渲后验收闸脚本化：只抽帧落盘列清单，图像判断交给 LLM/人）
if [ -n "$BROLL_IVS" ]; then
  FRAMES_DIR="${IN%.mp4}.qc-frames"
  mkdir -p "$FRAMES_DIR"
  rm -f "$FRAMES_DIR"/broll-*.jpg
  N=0; MISS=0
  for iv in $BROLL_IVS; do
    a=${iv%%:*}; b=${iv##*:}
    MID=$(awk -v a="$a" -v b="$b" 'BEGIN{printf "%.2f", (a+b)/2}')
    OUT="$FRAMES_DIR/broll-${a}-${b}s-mid${MID}.jpg"
    ffmpeg -v error -ss "$MID" -i "$IN" -frames:v 1 -q:v 2 -y "$OUT" 2>/dev/null
    if [ -s "$OUT" ]; then N=$((N+1)); log "[INFO] 抽帧 ${MID}s → $OUT"; else MISS=$((MISS+1)); fail "素材段 ${a}-${b}s 抽帧失败（${MID}s 无输出）"; fi
  done
  [ "$MISS" -eq 0 ] && pass "素材段抽帧 ${N} 张落盘 ${FRAMES_DIR}/（目视三查：①四边铺满死区≤5% ②原片字幕/窗口chrome零残留 ③稳态不透明度=1）"
fi

log "=== 结果: $([ "$FAIL" -eq 0 ] && echo 全部通过 || echo 存在 FAIL) | FAIL ${FAIL} 项 / WARN ${WARN} 项 ==="
[ "$FAIL" -gt 0 ] && exit 1
exit 0
