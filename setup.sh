#!/bin/bash
set -euo pipefail

# Claude Code 安全設定セットアップスクリプト
# - cage でカレントディレクトリ外へのファイルアクセスを遮断
# - hooks で危険なコマンドを拒否
# - bypassPermissions で確認なし自走

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
CLAUDE_DIR="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
CAGE_DIR="$HOME/.config/cage"

# 色付き出力
info()  { printf '\033[1;34m[INFO]\033[0m  %s\n' "$1"; }
warn()  { printf '\033[1;33m[WARN]\033[0m  %s\n' "$1"; }
ok()    { printf '\033[1;32m[OK]\033[0m    %s\n' "$1"; }
error() { printf '\033[1;31m[ERROR]\033[0m %s\n' "$1"; }

# --- jq チェック ---
if ! command -v jq &>/dev/null; then
  error "jq が必要です。brew install jq でインストールしてください。"
  exit 1
fi

# --- cage インストール ---
info "cage の確認..."
if command -v cage &>/dev/null; then
  ok "cage はインストール済みです ($(cage --version 2>/dev/null || echo 'version unknown'))"
else
  info "cage をインストールします..."
  if command -v brew &>/dev/null; then
    brew install cage-cli/tap/cage
    ok "cage をインストールしました"
  else
    error "Homebrew が見つかりません。手動で cage をインストールしてください: https://github.com/cage-cli/cage"
    exit 1
  fi
fi

# --- cage 設定 ---
info "cage 設定を配置..."
mkdir -p "$CAGE_DIR"
if [[ -f "$CAGE_DIR/presets.yml" ]]; then
  warn "既存の cage 設定をバックアップします"
  cp "$CAGE_DIR/presets.yml" "$CAGE_DIR/presets.yml.bak.$(date +%Y%m%d%H%M%S)"
fi
cp "$SCRIPT_DIR/cage/presets.yml" "$CAGE_DIR/presets.yml"
ok "cage/presets.yml -> $CAGE_DIR/presets.yml"

# --- hooks 配置 ---
info "hooks を配置..."
mkdir -p "$CLAUDE_DIR/hooks"
cp "$SCRIPT_DIR/claude/hooks/validate-bash.sh" "$CLAUDE_DIR/hooks/validate-bash.sh"
chmod +x "$CLAUDE_DIR/hooks/validate-bash.sh"
ok "validate-bash.sh -> $CLAUDE_DIR/hooks/validate-bash.sh"

# --- settings.json マージ ---
info "settings.json を設定..."
HOOKS_PATH="$CLAUDE_DIR/hooks"
TEMPLATE="$SCRIPT_DIR/claude/settings.json"

# テンプレートのパスを実際のパスに置換
NEW_SETTINGS=$(perl -pe "s|__HOOKS_DIR__|${HOOKS_PATH}|g" "$TEMPLATE")

if [[ -f "$CLAUDE_DIR/settings.json" ]]; then
  warn "既存の settings.json をバックアップします"
  cp "$CLAUDE_DIR/settings.json" "$CLAUDE_DIR/settings.json.bak.$(date +%Y%m%d%H%M%S)"

  # 既存設定に新しい設定をマージ（既存の env, enabledPlugins 等を保持）
  EXISTING="$CLAUDE_DIR/settings.json"
  MERGED=$(jq -s '
    .[0] as $existing |
    .[1] as $new |
    $existing * $new
  ' "$EXISTING" <(echo "$NEW_SETTINGS"))

  echo "$MERGED" | jq '.' > "$CLAUDE_DIR/settings.json"
  ok "settings.json をマージしました（既存設定を保持）"
else
  echo "$NEW_SETTINGS" | jq '.' > "$CLAUDE_DIR/settings.json"
  ok "settings.json を作成しました"
fi

# --- 結果表示 ---
echo ""
echo "============================================"
ok "セットアップ完了!"
echo "============================================"
echo ""
info "使い方:"
echo "  cage claude           # 通常起動"
echo "  cage claude --continue # 前回のセッションを継続"
echo ""
info "cage が適用する制限:"
echo "  - カレントディレクトリ内 → 読み書き自由"
echo "  - ~/.claude           → 読み書き許可（Claude 動作に必要）"
echo "  - /private/tmp 等     → 一時ファイル用に許可"
echo "  - それ以外            → 読み込みも書き込みも禁止"
echo ""
info "hooks が拒否するコマンド:"
echo "  - git push            → ユーザーが手動で実行"
echo "  - git add -A / .      → ファイル名を個別指定"
echo "  - sed / awk           → Claude の Edit ツールを使用"
echo "  - rm -rf /...         → カレントディレクトリ外の削除"
echo ""
warn "MCP等のツールを追加した場合、そのツールのデータディレクトリを"
warn "~/.config/cage/presets.yml に追加してください。"
