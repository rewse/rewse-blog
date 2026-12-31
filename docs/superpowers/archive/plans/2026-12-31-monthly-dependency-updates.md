# 月1回の依存更新 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Blowfish、Hugo、ビルド用コンテナイメージを月1回まとめて更新できるよう、スクリプト、Dependabot 設定、手順書を整える。

**Architecture:** `scripts/update_blowfish.sh` の既定ターゲット選択に96時間の公開待ちを加え、Hugo 用に `scripts/update_hugo.sh` を新設する。Dependabot の docker と pip は monthly にし、作業日に画面から手動実行する。手順は README と AGENTS.md に書く。

**Tech Stack:** Bash、git、gh、jq、Dependabot

**Spec:** `docs/superpowers/archive/specs/2026-12-31-monthly-dependency-updates-design.md`

## Global Constraints

- 公開から96時間（345600秒）たっていない版は既定では選ばない。
- Hugo は更新後の Blowfish の `themes/blowfish/config.toml` `[module.hugoVersion]` の `min` 以上 `max` 以下から選ぶ。
- `HUGO_SHA256` は `hugo_<version>_checksums.txt` 内の `hugo_<version>_linux-amd64.tar.gz` の値。
- GitHub Actions と pre-commit の Dependabot は `weekly` のまま。
- コメントは英語、コードの現状について書く。シェルスクリプト名はアンダースコア区切り。
- push、PR 作成、TickTick への書き込みの前にユーザーの確認を取る。

## Review Focus

- Blowfish の最新タグがまだ96時間たっていない：既定実行はその1つ前の96時間たったタグを選ぶ（Task 1 のテストで固定）。
- Blowfish のタグを引数で明示した：公開待ちに関係なくそのタグに更新する（既存テストが若いタグを使わないので、Task 1 で明示指定の若いタグを追加）。
- Hugo の対応範囲内に96時間たった版がない：何も書き換えず、その旨を出して終了コード0（Task 2 のテスト）。
- Hugo のプレリリースや範囲外（`max` より新しい）版：選ばれない（Task 2 のテスト）。
- checksums ファイルに対象アセットの行がない：`amplify.yml` を書き換えずに失敗する（Task 2 のテスト）。

---

### Task 1: Blowfish の既定ターゲットに公開待ちを加える

**Files:**
- Modify: `scripts/update_blowfish.sh`
- Test: `tests/test_update_blowfish.sh`

**Interfaces:**
- Produces: 引数なしの `scripts/update_blowfish.sh` が「作成日時（`%(creatordate:unix)`、Blowfish のタグは lightweight なのでコミット日時）が現在から345600秒以上前のリリースタグのうち最新」を選ぶ。出力行 `Target Blowfish version: <tag>` は既存のまま。

- [ ] **Step 1: テストを書き換える**

`tests/test_update_blowfish.sh` で、上流の既存コミット（v2.0.0、v3.6.0、`untagged-test-release`）を `GIT_COMMITTER_DATE='2020-01-01T00:00:00Z'` と `GIT_AUTHOR_DATE` を同値にして作る。その後に現在時刻のコミットで `v3.7.0`（96時間未満）を足す。次を確かめる:

- 既存の既定実行（`DEFAULT_OUTPUT`）が、引き続き `Target Blowfish version: v3.6.0` と "Current revision is newer than the latest version tag" を出す（`v3.7.0` を選ばない）。
- 新しいシナリオ `AGED_DIR`：v2.0.0 から既定実行すると HEAD が v3.6.0 のコミットになり、出力に `Target Blowfish version: v3.6.0` を含む。
- 新しいシナリオ `EXPLICIT_DIR`：v2.0.0 から `v3.7.0` を明示指定すると HEAD が v3.7.0 のコミットになる。

- [ ] **Step 2: テストが失敗することを確かめる**

Run: `tests/test_update_blowfish.sh`
Expected: FAIL（既定実行が `v3.7.0` を選ぶ）

- [ ] **Step 3: `latest_version_tag()` を変更する**

`theme_git for-each-ref --sort=-v:refname --format='%(refname:short) %(creatordate:unix)' 'refs/tags/v[0-9]*'` を読み、既存の正規表現（プレリリース除外）に加えて作成日時が `now - 345600` 以下のものの先頭を返す。96時間は `MIN_AGE_SECONDS` 定数にし、理由（4日ルール）をコメントで残す。

- [ ] **Step 4: テストが通ることを確かめる**

Run: `tests/test_update_blowfish.sh`
Expected: `PASS: ...`

- [ ] **Step 5: shellcheck を通してコミットする**

```bash
uvx pre-commit run shellcheck --files scripts/update_blowfish.sh tests/test_update_blowfish.sh
git add scripts/update_blowfish.sh tests/test_update_blowfish.sh
git commit -m "feat: skip Blowfish tags younger than 96 hours by default"
```

### Task 2: Hugo 更新スクリプト

**Files:**
- Create: `scripts/update_hugo.sh`
- Test: `tests/test_update_hugo.sh`

**Interfaces:**
- Produces: `scripts/update_hugo.sh [version]`。リポジトリルートは `$(dirname "$0")/..`。
  - 範囲は `themes/blowfish/config.toml` の `[module.hugoVersion]` の `min`、`max`。
  - リリース一覧は `gh api 'repos/gohugoio/hugo/releases?per_page=100'`（JSON 配列、`tag_name`、`published_at`、`prerelease`、`draft`）を jq で絞る。
  - checksums は `gh release download v<version> -R gohugoio/hugo -p 'hugo_<version>_checksums.txt' -O -`。
  - 書き換え先：`amplify.yml` の `HUGO_VERSION: <v>` と `HUGO_SHA256: <hash>`、`README.md` の `- Hugo <min> to <max>`。
  - 出力：`Current Hugo version: <v>`、`Target Hugo version: <v>`、更新なしなら `Already up to date.`、候補なしなら `No Hugo release in <min> to <max> is at least 96 hours old.`（いずれも終了コード0、ファイルは変えない）。
  - 引数で版を指定したときは公開待ちと範囲の判定を省き、範囲外なら `Warning: Hugo <v> is outside the Blowfish range <min> to <max>.` を出して続ける。

- [ ] **Step 1: テストを書く**

`tests/test_update_hugo.sh` は `tests/test_update_blowfish.sh` に倣い、一時ディレクトリにサイトの雛形（`scripts/update_hugo.sh` のコピー、`themes/blowfish/config.toml`、`amplify.yml`、`README.md` の該当行）を作る。`PATH` の先頭に偽の `gh` を置き、`api` にはフィクスチャ JSON を、`release download` には指定版の checksums を返させる。フィクスチャは範囲 `min = "0.168.0"`、`max = "0.172.0"` に対して次を含む:

- `v0.173.0`（範囲外、古い）、`v0.172.1-rc1` 相当のプレリリース、`v0.172.0`（現在時刻、若い）、`v0.171.1`（古い）、`v0.171.0`（古い、現在の版）。

ケースと期待値:

- 既定実行：`amplify.yml` が `HUGO_VERSION: 0.171.1` と、その checksums の linux-amd64 行のハッシュになる。README が `- Hugo 0.168.0 to 0.172.0` になる。
- 再実行：`Already up to date.`、ファイルは変わらない。
- `v0.171.1` も若いフィクスチャ：`No Hugo release in 0.168.0 to 0.172.0 is at least 96 hours old.`、終了コード0、ファイルは変わらない。
- 引数 `0.173.0`：警告行を出し、`HUGO_VERSION: 0.173.0` に更新する。
- checksums に linux-amd64 の行がない：非0で終わり、`amplify.yml` は変わらない。

- [ ] **Step 2: テストが失敗することを確かめる**

Run: `tests/test_update_hugo.sh`
Expected: FAIL（スクリプトがない）

- [ ] **Step 3: `scripts/update_hugo.sh` を実装する**

版の比較は `.` で分けた数値配列で行う（jq 内でも同じ）。ハッシュの取得と検証（64桁の16進）がすべて済んでから、`amplify.yml` と `README.md` を一時ファイル経由で書き換える。`set -euo pipefail` と `die()` は `update_blowfish.sh` と同じ形にする。

- [ ] **Step 4: テストが通ることを確かめる**

Run: `tests/test_update_hugo.sh`
Expected: `PASS: ...`

- [ ] **Step 5: 実データで空実行して、shellcheck を通してコミットする**

一時コピーで `scripts/update_hugo.sh` を実行し、今の Blowfish（v3.12.0）の範囲では `0.171.0` のまま `Already up to date.` になることを確かめる（実ファイルを変えたら `git restore amplify.yml README.md`）。

```bash
uvx pre-commit run shellcheck --files scripts/update_hugo.sh tests/test_update_hugo.sh
git add scripts/update_hugo.sh tests/test_update_hugo.sh
git commit -m "feat: add a script that updates Hugo within the Blowfish range"
```

### Task 3: Dependabot の docker と pip を monthly にする

**Files:**
- Modify: `.github/dependabot.yml`

- [ ] **Step 1: docker と pip の `schedule.interval` を `monthly` にする**

それぞれに、作業日に画面から手動実行し、monthly の定期実行はその保険である旨の英語コメントを添える。github-actions と pre-commit は変えない。

- [ ] **Step 2: 検証してコミットする**

```bash
uvx pre-commit run check-dependabot --files .github/dependabot.yml
git add .github/dependabot.yml
git commit -m "build: check the build image dependencies monthly"
```

Expected: `check-dependabot` が Passed。

### Task 4: 月例作業の手順書

**Files:**
- Modify: `README.md`
- Modify: `AGENTS.md`

- [ ] **Step 1: Dependabot の「Check for updates」の場所を確かめる**

`browser-automation` スキルに従ってユーザーのブラウザで `https://github.com/rewse/rewse-blog/network/updates` を開き、docker と pip のボタンの名前と場所を確かめる。見つからなければユーザーに聞く。

- [ ] **Step 2: README の「Updating Blowfish」を「Monthly updates」に書き換える**

月1回、次の順で行うことを英語で書く：Dependabot の docker と pip を手動実行する、`scripts/update_blowfish.sh` と飛ばした版のリリースノート確認、`scripts/update_hugo.sh`、`hugo --gc --minify`、Blowfish と Hugo を1本の PR にする、Dependabot の PR をマージしてイメージをビルド、push、`_CUSTOM_IMAGE` を切り替える。どのスクリプトも既定で公開96時間未満の版を選ばないことも書く。humanizer スキルの観点で読み直す。

- [ ] **Step 3: AGENTS.md を更新する**

「Hugo and theme」に、Blowfish と Hugo は新版の公開ではなく月1回まとめて更新すること、Hugo は `scripts/update_hugo.sh` で Blowfish の範囲内から選ぶこと、`HUGO_SHA256` もこのスクリプトが書き換えることを足す。「AWS Amplify」の `HUGO_VERSION` と、イメージの再ビルドの記述（Dependabot のたびに再ビルド）を月例作業に合わせて直す。「Validation」に `tests/test_update_hugo.sh` を足す。

- [ ] **Step 4: コミットする**

```bash
git add README.md AGENTS.md
git commit -m "docs: describe the monthly dependency update"
```

### Task 5: 全体検証と PR

- [ ] **Step 1: リポジトリの検証を通す**

```bash
uvx pre-commit run --all-files
DYLD_FALLBACK_LIBRARY_PATH=/opt/homebrew/lib uv run --with pyvips python -m unittest discover -s tests
tests/test_update_blowfish.sh
tests/test_update_hugo.sh
hugo --gc --minify
```

Expected: すべて成功。フックが整形したファイルはコミットする。

- [ ] **Step 2: spec と plan をアーカイブする**

`docs/superpowers/specs/2026-12-31-monthly-dependency-updates-design.md` と `docs/superpowers/plans/2026-12-31-monthly-dependency-updates.md` を `docs/superpowers/archive/` の対応先へ `git mv` してコミットする。

- [ ] **Step 3: ユーザーの確認を取って push し、PR を作る**

PR のタイトルは `feat: update Blowfish, Hugo, and the build image monthly`。本文は `issue-pr-format` スキルに従う。Pullfrog のレビューを待ち、指摘があれば `receiving-code-review` スキルで方針をまとめてユーザーに示す。

### Task 6: 月例の定期タスク

- [ ] **Step 1: TickTick の ⏱Routine に定期タスクを作る**

`ticktick` スキルに従い、同じ題材の既存タスクを探してから、負荷が最も軽い第N日曜を計算する。タイトル `Update Blowfish, Hugo, and the build image`、タグ `weight-heavy`、説明に README の「Monthly updates」への参照を入れ、作成前にユーザーに日曜の候補を示して確認を取る。
