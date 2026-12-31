# 月1回の依存更新 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Blowfish、Hugo、ビルド用コンテナイメージを月1回まとめて更新できるよう、スクリプト、Dependabot 設定、手順書を整える。

**Architecture:** `scripts/update_blowfish.sh` の既定ターゲット選択に、GitHub Releases の `published_at` で測る96時間の公開待ちを加え、Hugo 用に `scripts/update_hugo.sh` を新設する。ビルド確認は `amplify.yml` に固定した版の Hugo を取得して実行する `scripts/run_pinned_hugo.sh` で行う。Dependabot の docker と pip は monthly にし、作業日に画面から手動実行する。手順は README と AGENTS.md に書く。

**Tech Stack:** Bash、git、gh、jq、pkgutil、shasum、Dependabot

**Spec:** `docs/superpowers/archive/specs/2026-12-31-monthly-dependency-updates-design.md`

## Global Constraints

- 公開から96時間（345600秒）たっていない版は既定では選ばない。
- Hugo は更新後の Blowfish の `themes/blowfish/config.toml` `[module.hugoVersion]` の `min` 以上 `max` 以下から選ぶ。`max` がなければ上限なし。
- Blowfish の公開日時は GitHub Releases（`nunocoracao/blowfish`）の `published_at`。コミット日時は使わない。
- `HUGO_SHA256` は `hugo_<version>_checksums.txt` 内の `hugo_<version>_linux-amd64.tar.gz` の値。
- GitHub Actions と pre-commit の Dependabot は `weekly` のまま。
- コメントは英語、コードの現状について書く。シェルスクリプト名はアンダースコア区切り。
- push、PR 作成、TickTick への書き込みの前にユーザーの確認を取る。

## Review Focus

- Blowfish の最新リリースがまだ96時間たっていないが、タグの付いたコミットは古い：既定実行はその1つ前の96時間たったリリースを選ぶ（Task 7 のテストで固定）。
- Blowfish のタグを引数で明示した：公開待ちに関係なくそのタグに更新する（既存テストが若いタグを使わないので、Task 1 で明示指定の若いタグを追加）。
- Hugo の対応範囲内に96時間たった版がない：何も書き換えず、その旨を出して終了コード0（Task 2 のテスト）。
- Hugo のプレリリースや範囲外（`max` より新しい）版：選ばれない（Task 2 のテスト）。`max` がない config では `min` 以上の最新が選ばれる（Task 8 のテスト）。
- checksums ファイルに対象アセットの行がない：`amplify.yml` を書き換えずに失敗する（Task 2 のテスト）。macOS 用 pkg のハッシュが合わない：hugo を実行せずに失敗する（Task 9 のテスト）。

---

### Task 1: Blowfish の既定ターゲットに公開待ちを加える（完了。年齢の測り方は Task 7 で置き換える）

> 完了済み（4e4e1e9）。コミット日時で年齢を測る部分は Task 7 で GitHub Releases の `published_at` に置き換える。再実行しないこと。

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

### Task 2: Hugo 更新スクリプト（完了）

> 完了済み（847716d、66069b9）。`max` 省略への対応は Task 8 で行う。再実行しないこと。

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

### Task 3: Dependabot の docker と pip を monthly にする（完了）

> 完了済み（ad6bf55）。再実行しないこと。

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

### Task 4: 月例作業の手順書（完了。手順4の変更は Task 10 で行う）

> 完了済み（affcf47）。再実行しないこと。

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

### Task 5: 全体検証と PR（完了。PR 50 を作成済み。再検証と push は Task 11 で行う）

> 完了済み。再実行しないこと。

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

### Task 6: 月例の定期タスク（完了）

> 完了済み（TickTick に第4日曜の定期タスクを作成）。再実行しないこと。

- [ ] **Step 1: TickTick の ⏱Routine に定期タスクを作る**

`ticktick` スキルに従い、同じ題材の既存タスクを探してから、負荷が最も軽い第N日曜を計算する。タイトル `Update Blowfish, Hugo, and the build image`、タグ `weight-heavy`、説明に README の「Monthly updates」への参照を入れ、作成前にユーザーに日曜の候補を示して確認を取る。

---

PR 50 で Pullfrog が出した P1 の3件（Blowfish の `max` 省略、コミット日時と公開日時のずれ、手元の hugo でのビルド確認）に対応するタスク。

### Task 7: Blowfish の公開日時を GitHub Releases で測る

**Files:**
- Modify: `scripts/update_blowfish.sh`
- Test: `tests/test_update_blowfish.sh`

**Interfaces:**
- Produces: 引数なしの `scripts/update_blowfish.sh` は `gh api 'repos/nunocoracao/blowfish/releases?per_page=100'` の JSON（`tag_name`、`published_at`、`draft`、`prerelease`）から、draft とプレリリースを除き、タグが `^v[0-9]+(\.[0-9]+)*$` に合い、`published_at` が現在から345600秒以上前のもののうち、版が最も新しいタグを選ぶ。引数でタグを渡したときは gh を呼ばない。

- [ ] **Step 1: テストを偽の gh に切り替える**

`tests/test_update_blowfish.sh` で、上流のコミットはすべて `GIT_AUTHOR_DATE`/`GIT_COMMITTER_DATE` を `2020-01-01T00:00:00Z` にしたまま作る（`v3.7.0` のコミットも古くする。`unset` の行を消す）。`PATH` の先頭に、`api` を受けたら `"$FAKE_GH_DIR/releases.json"` を出力する偽の `gh` を置く。

```bash
NOW_DATE=$(date -u +%Y-%m-%dT%H:%M:%SZ)
cat > "$FAKE_GH_DIR/releases.json" <<EOF
[
  {"tag_name": "v9.0.0-beta.1", "published_at": "2020-01-01T00:00:00Z", "draft": false, "prerelease": true},
  {"tag_name": "v3.8.0", "published_at": "2020-01-01T00:00:00Z", "draft": true, "prerelease": false},
  {"tag_name": "v3.7.0", "published_at": "$NOW_DATE", "draft": false, "prerelease": false},
  {"tag_name": "v3.6.0", "published_at": "2020-01-01T00:00:00Z", "draft": false, "prerelease": false},
  {"tag_name": "v2.0.0", "published_at": "2020-01-01T00:00:00Z", "draft": false, "prerelease": false}
]
EOF
```

既存の期待値はそのまま使う：`AGED_DIR` の既定実行は HEAD が `$AGED_COMMIT`（v3.6.0）になり `Target Blowfish version: v3.6.0` を出す。`EXPLICIT_DIR` で `v3.7.0` を渡すと HEAD が `$YOUNG_COMMIT` になる。`DEFAULT_OUTPUT` は `Target Blowfish version: v3.6.0` と "Current revision is newer than the latest version tag" を出す。

- [ ] **Step 2: テストが失敗することを確かめる**

Run: `tests/test_update_blowfish.sh`
Expected: FAIL。コミット日時がすべて古いので、今の実装は v3.7.0 を選び、`Default update downgraded from ...` か `Expected default update to choose v3.6.0 over the young v3.7.0` で止まる。

- [ ] **Step 3: `latest_version_tag()` を GitHub Releases に切り替える**

`BLOWFISH_REPO="nunocoracao/blowfish"` を定数にし、`gh api "repos/$BLOWFISH_REPO/releases?per_page=100"` を jq で絞る（版の比較は `ltrimstr("v") | split(".") | map(tonumber)`）。タグがコミットより後に打たれることがあるため公開日時を使う旨をコメントに書く。`theme_git fetch --tags origin` と `resolve_commit` はそのまま使う。

- [ ] **Step 4: テストが通ることを確かめる**

Run: `tests/test_update_blowfish.sh`
Expected: `PASS: explicit target and layout migration paths work`

- [ ] **Step 5: 実データで確かめて、shellcheck を通してコミットする**

`git -C themes/blowfish stash` は使わない。代わりに `gh api 'repos/nunocoracao/blowfish/releases?per_page=100'` を同じ jq に通し、今日（2026-12-31）なら v3.14.0（2026-12-23 公開）が出ることを確かめる。

```bash
uvx pre-commit run shellcheck --files scripts/update_blowfish.sh tests/test_update_blowfish.sh
git add scripts/update_blowfish.sh tests/test_update_blowfish.sh
git commit -m "fix: measure Blowfish release age from the GitHub release date"
```

### Task 8: Blowfish の `max` 省略に対応する

**Files:**
- Modify: `scripts/update_hugo.sh`
- Test: `tests/test_update_hugo.sh`

**Interfaces:**
- Produces: `max` がない config では上限なしとして選ぶ。範囲の表記は `max` があれば `<min> to <max>`、なければ `<min> or later`。この表記を `Blowfish supports Hugo <range>`、`No Hugo release in <range> is at least 96 hours old.`、`Warning: Hugo <v> is outside the Blowfish range <range>.`、README の `- Hugo <range>` に使う。README の行は両方の形に一致させて書き換える。`min` がなければ従来どおり失敗する。

- [ ] **Step 1: min だけの config のテストを書く**

`tests/test_update_hugo.sh` の `make_site` に第2引数 `max` を足し、空文字のときは `max = ...` の行を書かない（既定は `0.172.0`）。PASS 行の前に次を足す。

```bash
# A config without max has no upper bound.
write_releases "$OLD_DATE"
MINONLY="$TMP_DIR/minonly"
make_site "$MINONLY" ""
OUTPUT=$("$MINONLY/scripts/update_hugo.sh")
[[ "$OUTPUT" == *"Blowfish supports Hugo 0.168.0 or later"* ]] || fail "Unexpected range:" "$OUTPUT"
expect_line "$MINONLY/amplify.yml" "    HUGO_VERSION: 0.173.0"
expect_line "$MINONLY/amplify.yml" "    HUGO_SHA256: $HASH_1730"
expect_line "$MINONLY/README.md" "- Hugo 0.168.0 or later"

# Going back to a bounded range rewrites the "or later" form.
printf 'max = "0.173.0"\n' >> "$MINONLY/themes/blowfish/config.toml"
"$MINONLY/scripts/update_hugo.sh" >/dev/null
expect_line "$MINONLY/README.md" "- Hugo 0.168.0 to 0.173.0"
```

- [ ] **Step 2: テストが失敗することを確かめる**

Run: `tests/test_update_hugo.sh`
Expected: FAIL。`No [module.hugoVersion] range in ...` で非0終了し、`OUTPUT=$(...)` の行で `set -e` により止まる。

- [ ] **Step 3: `max` を省略可にする**

`range_text(min, max)` を足して表記を一か所で作る。`select_version` と `in_range` の jq は `$max == ""` のとき上限の比較を省く。`sync_readme_range` の sed は `^- Hugo [0-9.]+( to [0-9.]+| or later)$` に合わせる。

- [ ] **Step 4: テストが通ることを確かめる**

Run: `tests/test_update_hugo.sh`
Expected: `PASS: Hugo selection, checksum, and file updates work`

- [ ] **Step 5: shellcheck を通してコミットする**

```bash
uvx pre-commit run shellcheck --files scripts/update_hugo.sh tests/test_update_hugo.sh
git add scripts/update_hugo.sh tests/test_update_hugo.sh
git commit -m "fix: treat a missing Blowfish Hugo max as no upper bound"
```

### Task 9: 固定した版の Hugo を実行するスクリプト

**Files:**
- Create: `scripts/run_pinned_hugo.sh`
- Test: `tests/test_run_pinned_hugo.sh`

**Interfaces:**
- Produces: `scripts/run_pinned_hugo.sh [hugo arguments...]`。リポジトリルートで次を行う。
  1. `amplify.yml` の `HUGO_VERSION` を読む。macOS（`uname -s` が `Darwin`）以外では `run_pinned_hugo.sh supports only macOS` で失敗する。
  2. `mktemp -d /tmp/pinned-hugo.XXXXXX` に、`gh release download "v<v>" -R gohugoio/hugo -p "hugo_<v>_darwin-universal.pkg" -p "hugo_<v>_checksums.txt" -D <dir>` で取得する。終了時に一時ディレクトリを消す。
  3. checksums の `hugo_<v>_darwin-universal.pkg` の行と `shasum -a 256` の結果が一致しなければ `Checksum mismatch for hugo_<v>_darwin-universal.pkg` で失敗する。行がなければ `No checksum for hugo_<v>_darwin-universal.pkg` で失敗する。
  4. `pkgutil --expand-full <pkg> <dir>/expanded` で展開し、`<dir>/expanded/Payload/hugo` を使う。`hugo version` の出力に `v<v>` が含まれなければ `Expanded hugo is not v<v>` で失敗する。
  5. その hugo に引数をそのまま渡して実行し、終了コードを返す。

- [ ] **Step 1: テストを書く**

`tests/test_run_pinned_hugo.sh` は一時ディレクトリにサイトの雛形（`scripts/run_pinned_hugo.sh` のコピーと、`HUGO_VERSION: 0.171.0` を含む `amplify.yml`）を作る。`PATH` の先頭に次の偽コマンドを置く。

- `gh`：`release download` を受けたら、`-D` のディレクトリに `"$FAKE_DIR/pkg"` を `hugo_0.171.0_darwin-universal.pkg` として、`"$FAKE_DIR/checksums.txt"` を `hugo_0.171.0_checksums.txt` としてコピーする。
- `pkgutil`：`--expand-full <pkg> <out>` を受けたら `<out>/Payload/hugo` に、`version` なら `hugo v$FAKE_HUGO_VERSION darwin/universal` を出し、それ以外なら `ran:` に続けて引数と `pwd` を `"$FAKE_DIR/ran.txt"` に書く実行可能スクリプトを作る。

`"$FAKE_DIR/pkg"` は中身 `fake pkg` のファイルで、`shasum -a 256` で求めた正しい行を `"$FAKE_DIR/checksums.good"` に書き、`"$FAKE_DIR/checksums.txt"` にコピーしておく。

ケースと期待値:

```bash
# Matching checksum and version: hugo runs with the arguments in the repo root.
FAKE_HUGO_VERSION=0.171.0 "$SITE/scripts/run_pinned_hugo.sh" --gc --minify
[[ $(cat "$FAKE_DIR/ran.txt") == "ran: --gc --minify $SITE" ]] || fail "Unexpected run:" "$(cat "$FAKE_DIR/ran.txt")"

# Wrong checksum: fails and hugo does not run.
rm -f "$FAKE_DIR/ran.txt"
printf '%064d  hugo_0.171.0_darwin-universal.pkg\n' 0 > "$FAKE_DIR/checksums.txt"
if FAKE_HUGO_VERSION=0.171.0 "$SITE/scripts/run_pinned_hugo.sh" --gc 2>"$TMP_DIR/err"; then fail 'Ran with a wrong checksum'; fi
grep -q 'Checksum mismatch for hugo_0.171.0_darwin-universal.pkg' "$TMP_DIR/err" || fail "Unexpected error:" "$(cat "$TMP_DIR/err")"
[[ ! -e "$FAKE_DIR/ran.txt" ]] || fail 'hugo ran after a checksum mismatch'

# Expanded binary of another version: fails and hugo does not run.
cp "$FAKE_DIR/checksums.good" "$FAKE_DIR/checksums.txt"
if FAKE_HUGO_VERSION=0.170.0 "$SITE/scripts/run_pinned_hugo.sh" --gc 2>"$TMP_DIR/err"; then fail 'Ran another version'; fi
grep -q 'Expanded hugo is not v0.171.0' "$TMP_DIR/err" || fail "Unexpected error:" "$(cat "$TMP_DIR/err")"

# The temporary download directory is removed.
[[ -z $(find /tmp -maxdepth 1 -name 'pinned-hugo.*' -newer "$TMP_DIR/start" 2>/dev/null) ]] || fail 'Temporary directory left behind'
```

`$SITE` は `pwd -P` で物理パスにしておく（スクリプトの `pwd` と比べるため）。`"$TMP_DIR/start"` はテストの最初に `touch` する。

- [ ] **Step 2: テストが失敗することを確かめる**

Run: `tests/test_run_pinned_hugo.sh`
Expected: FAIL（`cp` が `scripts/run_pinned_hugo.sh` を見つけられない）

- [ ] **Step 3: `scripts/run_pinned_hugo.sh` を実装する**

`set -euo pipefail`、`die()`、`REPO_ROOT` は `update_hugo.sh` と同じ形にする。hugo は `exec` せずに実行し、`trap` で一時ディレクトリを消してから終了コードを返す。

- [ ] **Step 4: テストが通ることを確かめる**

Run: `tests/test_run_pinned_hugo.sh`
Expected: `PASS: pinned Hugo is verified before it runs`

- [ ] **Step 5: 実物で確かめて、shellcheck を通してコミットする**

Run: `scripts/run_pinned_hugo.sh version`
Expected: `hugo v0.171.0` で始まる行。

Run: `scripts/run_pinned_hugo.sh --gc --minify --destination /tmp/pinned-hugo-site`
Expected: 終了コード0。`/tmp/pinned-hugo-site` は確認後に消す。

```bash
uvx pre-commit run shellcheck --files scripts/run_pinned_hugo.sh tests/test_run_pinned_hugo.sh
git add scripts/run_pinned_hugo.sh tests/test_run_pinned_hugo.sh
git commit -m "feat: add a script that runs the Hugo version pinned for Amplify"
```

### Task 10: 手順書を新しい振る舞いに合わせる

**Files:**
- Modify: `README.md`
- Modify: `AGENTS.md`

- [ ] **Step 1: README の「Monthly updates」を直す**

手順2に、引数なしでは GitHub Releases の公開日時で96時間を測ることを足す。手順3に、Blowfish が上限を宣言しないときは上限なしで選ぶことを足す。手順4の `hugo --gc --minify` を `scripts/run_pinned_hugo.sh --gc --minify` に替え、`amplify.yml` に固定した版を取得して検証してから実行する、と書く（macOS のみ）。

- [ ] **Step 2: AGENTS.md を直す**

「Hugo and theme」の `scripts/update_hugo.sh` の項目に、ビルド確認は `scripts/run_pinned_hugo.sh` で固定した版を使うことを足す。「Validation」の列挙に `tests/test_run_pinned_hugo.sh` を足す。

- [ ] **Step 3: コミットする**

```bash
uvx pre-commit run --files README.md AGENTS.md
git add README.md AGENTS.md
git commit -m "docs: build with the pinned Hugo in the monthly update"
```

Expected: pre-commit が成功する。

### Task 11: 再検証、アーカイブ、push

- [ ] **Step 1: リポジトリの検証を通す**

```bash
uvx pre-commit run --all-files
DYLD_FALLBACK_LIBRARY_PATH=/opt/homebrew/lib uv run --with pyvips python -m unittest discover -s tests
tests/test_update_blowfish.sh
tests/test_update_hugo.sh
tests/test_run_pinned_hugo.sh
```

Expected: すべて成功。

- [ ] **Step 2: spec と plan をアーカイブする**

spec と plan を `docs/superpowers/archive/` の対応先へ `git mv` し、plan の `**Spec:**` のパスを `docs/superpowers/archive/specs/...` に直してコミットする。

- [ ] **Step 3: push して Pullfrog の各スレッドに返信する**

`git push` し、3件のインラインコメントそれぞれに、直したコミットと内容をスレッドで返信する（`gh api repos/rewse/rewse-blog/pulls/50/comments/<id>/replies`）。PR 本文の Changes と Tests を新しい内容に合わせて更新する。Pullfrog の再レビューを待つ。
