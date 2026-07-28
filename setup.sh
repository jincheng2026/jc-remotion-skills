#!/usr/bin/env bash
# 一条命令从零到能剪：建工程 + 装依赖 + 装 skill/脚本/底座/Codex 桥 + 体检
# 用法:
#   bash setup.sh                    # 在当前目录下新建 ./remotion-koubo-studio
#   bash setup.sh /path/to/dir       # 指定工程目录（不存在则新建；已是 Remotion 项目则只装 skill）
# 也可远程一行（仓库公开后）:
#   bash <(curl -fsSL https://raw.githubusercontent.com/jincheng2026/jc-remotion-skills/master/setup.sh)
set -euo pipefail

REPO_URL="https://github.com/jincheng2026/jc-remotion-skills.git"
SELF_DIR="$(cd "$(dirname "${BASH_SOURCE[0]:-.}")" 2>/dev/null && pwd || pwd)"

# curl 管道运行时本地没有仓库文件 → 先克隆再转交
if [ ! -d "$SELF_DIR/skills" ]; then
  echo "== 未在仓库目录内运行，先克隆仓库 =="
  git clone --depth 1 "$REPO_URL" ./jc-remotion-skills
  exec bash ./jc-remotion-skills/setup.sh "$@"
fi

TARGET="${1:-$PWD/remotion-koubo-studio}"

if [ -f "$TARGET/package.json" ]; then
  echo "== 检测到现有项目：$TARGET，跳过建工程 =="
else
  echo "== 1/3 新建 Remotion 工程：$TARGET =="
  mkdir -p "$TARGET"
  rsync -a --ignore-existing "$SELF_DIR/template/" "$TARGET/"
fi

echo "== 2/3 安装 skill + 脚本 + 工程底座 + Codex 桥 =="
bash "$SELF_DIR/install.sh" --target "$TARGET"

echo "== 3/3 安装 npm 依赖（首次几分钟，包含 Remotion 与字体包）=="
( cd "$TARGET" && npm install --no-fund --no-audit )

echo
bash "$SELF_DIR/doctor.sh" "$TARGET" || true

echo
echo "🎬 就绪。开始剪辑："
echo "   1. 把你的 口播视频.mp4 和 字幕.srt 放到任意位置"
echo "   2. 在 $TARGET 目录打开 Codex（或 Claude Code）"
echo "   3. 说：装配这条口播：<视频路径> <SRT路径>"
