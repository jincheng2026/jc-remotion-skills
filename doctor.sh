#!/usr/bin/env bash
# 环境体检：检查剪辑 skill 运行所需的一切
# 用法: bash doctor.sh [你的Remotion项目目录，默认当前目录]
set -u
TARGET="${1:-.}"
TARGET="$(cd "$TARGET" 2>/dev/null && pwd)" || { echo "目录不存在"; exit 1; }
PASS=0; FAIL=0; WARN=0
ok()   { echo "  ✓ $1"; PASS=$((PASS+1)); }
bad()  { echo "  ✗ $1"; FAIL=$((FAIL+1)); }
warn() { echo "  ⚠ $1"; WARN=$((WARN+1)); }

echo "== 系统工具 =="
for c in node npm npx ffmpeg ffprobe pgrep rsync; do
  command -v "$c" >/dev/null 2>&1 && ok "$c" || bad "$c 未安装（有 brew 时 Agent 会自动装；手动: brew install ffmpeg node）"
done
if command -v codex >/dev/null 2>&1; then ok "codex CLI（主推）"
elif command -v claude >/dev/null 2>&1; then ok "claude CLI"
else bad "未检测到 codex 或 claude CLI——需装其一来驱动剪辑（Codex: npm i -g @openai/codex）"; fi

echo "== 项目: $TARGET =="
[ -f "$TARGET/package.json" ] && ok "package.json" || bad "无 package.json——先 npx create-video@latest 建 Remotion 项目"
if [ -f "$TARGET/package.json" ]; then
  for dep in remotion lucide-react @fontsource/noto-sans-sc @fontsource/inter @fontsource/archivo-black; do
    grep -q "\"$dep\"" "$TARGET/package.json" && ok "依赖 $dep" || bad "缺依赖 $dep（npm i $dep）"
  done
fi

echo "== skill 与脚本 =="
[ -f "$TARGET/.claude/skills/remotion-assembly/SKILL.md" ] && ok "六 skill 在位" || bad "skill 未安装（bash install.sh --target \"$TARGET\"）"
[ -f "$TARGET/scripts/render-service.cjs" ] && ok "管线脚本在位" || bad "scripts/ 缺失（重跑 install.sh）"
[ -f "$TARGET/src/design/fonts.ts" ] && ok "工程底座在位" || bad "src/design/ 底座缺失（重跑 install.sh）"
[ -f "$TARGET/AGENTS.md" ] && ok "Codex 桥在位" || warn "无 AGENTS.md（只用 Claude Code 可忽略）"

echo "== 可选项 =="
if ls "$TARGET/public/sfx/"*.wav >/dev/null 2>&1; then
  ok "音效库在位（$(ls "$TARGET/public/sfx/"*.wav | wc -l | tr -d ' ') 件）"
else
  warn "音效库为空——首片可跳过配声，或按 remotion-sfx SKILL §1-2 建库（选源→试听板→用户认领，音效质感必须人耳挑）"
fi
[ -d "$TARGET/public/footage" ] && ok "public/footage/ 在位" || warn "public/footage/ 不存在（首次装配会自动创建）"

echo
echo "结果: $PASS 项通过, $FAIL 项失败, $WARN 项提醒"
[ "$FAIL" -eq 0 ] && echo "✅ 可以开工：在项目里对 Claude Code 说「装配这条口播：<视频> <SRT>」" || echo "❌ 先修复上面的失败项"
exit "$FAIL"
