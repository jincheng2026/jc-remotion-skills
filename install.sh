#!/usr/bin/env bash
# 安装 Remotion 口播 MG 剪辑 skill 体系到你的 Remotion 项目
# 用法: bash install.sh --target <你的Remotion项目目录> [--force]
#   --target  目标项目根目录（含 package.json）
#   --force   允许覆盖目标里已存在的 AGENTS.md；skill 与 scripts 总是更新到最新
set -euo pipefail

TARGET=""
FORCE=0
while [ $# -gt 0 ]; do
  case "$1" in
    --target) TARGET="$2"; shift 2 ;;
    --force)  FORCE=1; shift ;;
    *) echo "未知参数: $1"; exit 1 ;;
  esac
done

REPO_DIR="$(cd "$(dirname "$0")" && pwd)"
[ -n "$TARGET" ] || { echo "用法: bash install.sh --target <你的Remotion项目目录> [--force]"; exit 1; }
[ -d "$TARGET" ] || { echo "目标目录不存在: $TARGET"; exit 1; }
TARGET="$(cd "$TARGET" && pwd)"

if [ ! -f "$TARGET/package.json" ]; then
  echo "⚠️  $TARGET 没有 package.json——请先建一个 Remotion 项目（npx create-video@latest）再安装。"
  exit 1
fi

echo "== 1/4 安装六个 skill → $TARGET/.claude/skills/"
mkdir -p "$TARGET/.claude/skills"
rsync -a "$REPO_DIR/skills/" "$TARGET/.claude/skills/"

echo "== 2/4 安装管线脚本 → $TARGET/scripts/"
mkdir -p "$TARGET/scripts"
cp "$REPO_DIR/scripts/"* "$TARGET/scripts/"

echo "== 3/4 安装工程底座（只补缺失文件，不覆盖你已有的代码）→ $TARGET/src/"
ADDED=$(rsync -a --ignore-existing --itemize-changes "$REPO_DIR/substrate/src/" "$TARGET/src/" | grep -c '^>f' || true)
echo "   新增 $ADDED 个文件（已存在的一律跳过）"

echo "== 4/4 生成 Codex 桥 AGENTS.md（路径已替换为你的项目）"
if [ -f "$TARGET/AGENTS.md" ] && [ "$FORCE" -ne 1 ]; then
  echo "   已存在 $TARGET/AGENTS.md，跳过（用 --force 覆盖）"
else
  sed -e "s|{{PROJECT_ROOT}}|$TARGET|g" \
    "$REPO_DIR/codex-bridge/AGENTS.md" > "$TARGET/AGENTS.md"
  echo "   已写入 $TARGET/AGENTS.md"
fi

echo "== 4.5/5 独立质检员 mg-judge"
mkdir -p "$TARGET/.claude/agents"
cp "$REPO_DIR/agents/mg-judge.md" "$TARGET/.claude/agents/" 2>/dev/null && echo "   已装 .claude/agents/mg-judge.md（Claude 端读帧质检员；Codex 端用 codex exec 等价）" || echo "   （仓库缺 agents/mg-judge.md，跳过）"
echo "== 5/5 Codex 斜杠命令 /remotion-assembly（可选）"
if [ -d "$HOME/.codex" ]; then
  mkdir -p "$HOME/.codex/prompts"
  if [ -f "$HOME/.codex/prompts/remotion-assembly.md" ] && [ "$FORCE" -ne 1 ]; then
    echo "   已存在 ~/.codex/prompts/remotion-assembly.md，跳过（--force 覆盖）"
  else
    cp "$REPO_DIR/codex-bridge/prompts/remotion-assembly.md" "$HOME/.codex/prompts/remotion-assembly.md"
    echo "   已安装（Codex 里输入 /remotion-assembly 触发；prompt 按当前项目根自寻规则，多项目通用）"
  fi
else
  echo "   未检测到 ~/.codex（未装 Codex CLI），跳过——直接说「装配这条口播：…」也一样能触发"
fi

echo
echo "✅ 安装完成。接下来："
echo "   1. 补依赖：cd \"$TARGET\" && npm i remotion react lucide-react @fontsource/noto-sans-sc @fontsource/inter @fontsource/archivo-black"
echo "   2. 体检：bash \"$REPO_DIR/doctor.sh\" \"$TARGET\""
echo "   3. 在 $TARGET 打开 Codex（或 Claude Code），说：装配这条口播：<视频.mp4> <字幕.srt>"
