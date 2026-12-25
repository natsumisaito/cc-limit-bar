# cc-limit-bar

[English](README.md) | [日本語](README.ja.md)

Claude Codeのレートリミット（5時間セッション枠・1週間枠）を macOSのメニューバーに常時表示する軽量ネイティブアプリです。

> **Note:** 本ツールは非公式のコミュニティツールであり、Anthropic社とは提携・関係していません。

<p align="center">
  <img src="docs/screenshot_ja.jpg" alt="cc-limit-bar screenshot" width="240">
</p>


## 特徴

- **完全オフライン・外部通信なし** — 外部サーバーやAPIへの通信は一切行いません。Claude Codeの `statusLine` がローカルに出力するJSONのみを読み取ります。
- **Keychain アクセス不要** — OAuthトークンや認証情報には触れません。
- **2段数値 & 二重円ゲージ** — 5h（内側の扇形）と 7d（外周リング）をメニューバーで一目で確認できます。ゲージは通常グリーンで、使用率80%以上でオレンジ、90%以上で赤に変わります。
- **既存 `statusLine` と自動共存** — `statusLine` 未設定の環境でも、`ccusage` や自作スクリプトを設定済みの環境でもワンコマンドでセットアップ可能です。
- **日本語 / 英語UI 対応** — ポップオーバーから言語・配色（`Auto` / `Light` / `Dark`）・アイコン（`円グラフ` / `スパークル` / `非表示`）・`ログイン時に起動` を切り替え可能。

## 動作環境

- macOS 14.0 (Sonoma) 以降（macOS Golden Gateで動作確認済み）
- Xcode Command Line Tools (`swiftc`, `python3`)
- Claude Code CLI

## クイックスタート

```bash
git clone https://github.com/natsumisaito/cc-limit-bar.git
cd cc-limit-bar

# 1. statusLine連携の自動セットアップ（既存設定がある場合は自動でラップします）
./scripts/setup-statusline.sh

# 2. アプリをビルドして /Applications にインストール & 起動
./scripts/build.sh --install --open
```

セットアップ後、Claude Codeで1回メッセージを送信するとメニューバーに数値が反映されます。

> `/Applications` にコピーせずビルドディレクトリから試す場合は `./scripts/build.sh --open` を実行してください。

## `statusLine` 連携の仕組み（手動設定したい場合）

`./scripts/setup-statusline.sh` は、`~/.claude/settings.json` を `settings.json.bak` にバックアップした上で、状態に応じて以下のどちらかを自動構成します。

### ケースA：`statusLine` をまだ設定していない場合

以下が `~/.claude/settings.json` に追加されます。

```json
{
  "statusLine": {
    "type": "command",
    "command": "~/.claude/scripts/cc-limit-bar-hook.sh"
  }
}
```

### ケースB：すでに `statusLine`（自作スクリプトや `ccusage` 等）を設定している場合

既存のコマンドの先頭に `cc-limit-bar-hook.sh` が中継ラッパーとして挟み込まれます。  
現在のターミナル上のステータスライン表示はそのまま維持され、同時に `~/.claude/menubar_limits.json` が更新されます。

```json
{
  "statusLine": {
    "type": "command",
    "command": "~/.claude/scripts/cc-limit-bar-hook.sh <あなたの既存コマンド>"
  }
}
```

## アンインストール

```bash
# 1. statusLine設定を元に戻す
./scripts/setup-statusline.sh --uninstall

# 2. アプリ本体と一時JSONを削除
killall cc-limit-bar 2>/dev/null || true
rm -rf /Applications/cc-limit-bar.app ~/.claude/menubar_limits.json
```

## 謝辞

- メニューバーの二重ゲージおよびポップオーバーのUIデザインは [s-age/ccmeter](https://github.com/s-age/ccmeter) にインスパイアされています。  
  Keychain参照や外部API通信を行わず、`statusLine` のローカルJSONのみで動作するアプローチとしてゼロから実装しました。

## ライセンス

[MIT License](LICENSE)
