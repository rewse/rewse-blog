# Amplify ビルドイメージの uv を PyPI から入れる 実装計画

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Dockerfile の uv を ghcr.io イメージから PyPI の wheel に切り替え、Dependabot の cooldown が効く pip ecosystem で更新する。

**Architecture:** `docker/requirements.txt` で uv をバージョンとハッシュで固定する。Dockerfile のビルド用ステージ `uv` で、Ubuntu の python3 から venv を作って pip の `--require-hashes` で入れ、最終ステージには `uv` と `uvx` だけをコピーする。Dependabot には `pip` エントリを追加する。

**Tech Stack:** Docker (Apple `container` CLI 1.7.1, `--platform linux/amd64`), Ubuntu 26.04, pip (`python3-venv`), Dependabot, OSV-Scanner

**Spec:** `docs/superpowers/archive/specs/2026-12-18-uv-from-pypi-design.md`

## Global Constraints

- uv のバージョンは `0.13.15`（公開 2026-12-12、96 時間を経過済み）。
- ビルド用ステージのベースは、最終ステージと同じ `public.ecr.aws/ubuntu/ubuntu:26.04@sha256:51c73e2050b35e6f280a3dc97094b0f511ff56ae62f1cf008e3796626555ac89`。
- pip の引数は `--require-hashes --no-deps --only-binary :all:`。
- 最終イメージに pip と venv を残さない。`/usr/local/bin/uv` と `/usr/local/bin/uvx` を置く。
- Dependabot の `pip` エントリは `directory: /docker`、`interval: weekly`、`cooldown.default-days: 5` に `# zizmor: ignore[dependabot-cooldown] Dependabot counts whole days, so 5 keeps the 96-hour minimum package age`。
- ECR Public への push と `_CUSTOM_IMAGE` の切り替えはこの計画に含めない。

## Review Focus

- pip が manylinux x86_64 以外の wheel（musllinux など）を選ぶ: Task 1 Step 5 で `uv --version` がイメージ内で動くことを確かめる。
- ハッシュが一致しない wheel を pip が受け入れる: Task 1 Step 2 でハッシュを壊したビルドが失敗することを確かめる。
- venv の `uv` が venv 内のパスに依存していて、コピー先で動かない: Task 1 Step 5 で最終イメージの `/usr/local/bin/uv` と `uvx` を直接実行する。
- Amplify の `uv run --locked scripts/optimize_images.py` が新しいイメージで動かない: Task 1 Step 6 でスモークテストを実行する。
- OSV-Scanner が `docker/requirements.txt` を読めずに CI が落ちる: Task 2 Step 3 でローカルの `osv-scanner` に同じ引数を渡す。

---

### Task 1: uv を PyPI の wheel から入れる

**Files:**
- Create: `docker/requirements.txt`
- Modify: `Dockerfile:1`（ghcr.io の uv ステージ）と末尾の `COPY --from=uv`

**Interfaces:**
- Produces: `docker/requirements.txt`（Task 2 で Dependabot と OSV-Scanner が参照する）

- [ ] **Step 1: `docker/requirements.txt` を作る**

1 行目にファイルの役割を示すコメント（Dependabot の pip エントリが更新すること、Dockerfile のビルド用ステージが読むこと）を書き、続けて `uv==0.13.15` と、PyPI の全 19 ファイルの `--hash=sha256:...` を書く。ハッシュは `curl -fsS https://pypi.org/pypi/uv/0.13.15/json | jq -r '.urls[].digests.sha256' | sort` で取得する。

- [ ] **Step 2: Dockerfile を書き換え、ハッシュを壊してビルドが失敗することを確かめる**

1 行目の `FROM ghcr.io/astral-sh/uv:... AS uv` を、Global Constraints のダイジェストを使う `FROM ... AS uv` ステージに置き換える。このステージは `python3-venv` を apt で入れ、`docker/requirements.txt` を COPY し、`python3 -m venv /opt/uv` のあと `/opt/uv/bin/pip install --require-hashes --no-deps --only-binary :all: -r` を実行する。最終ステージの `COPY --from=uv /uv /uvx /usr/local/bin/` は `/opt/uv/bin/uv /opt/uv/bin/uvx` からのコピーに変え、その上のコメントを PyPI のハッシュ固定 wheel から入れる説明に直す。

次に、`docker/requirements.txt` の manylinux x86_64 wheel のハッシュ（`uv-0.13.15-py3-none-manylinux2014_x86_64.manylinux_2_17_x86_64.whl` の sha256）の末尾 1 文字を変えてビルドする。

Run: `container build --platform linux/amd64 --target uv -t uv-hash-check .`
Expected: FAIL。pip が `THESE PACKAGES DO NOT MATCH THE HASHES FROM THE REQUIREMENTS FILE` を出す。

- [ ] **Step 3: ハッシュを元に戻す**

変えた 1 文字を戻し、ファイルのハッシュを PyPI の一覧と比べる。

Run: `diff <(rg -o 'sha256:[0-9a-f]{64}' docker/requirements.txt | cut -d: -f2 | sort) <(curl -fsS https://pypi.org/pypi/uv/0.13.15/json | jq -r '.urls[].digests.sha256' | sort)`
Expected: 差分なし（19 個のハッシュがすべて一致する）。

- [ ] **Step 4: イメージ全体をビルドする**

Run: `container build --platform linux/amd64 --no-cache -t amplify-hugo-vips:uv-pypi .`（数分かかるのでフォアグラウンドで長いタイムアウトをつける）
Expected: 成功する。

- [ ] **Step 5: 最終イメージの uv を確かめる**

実行用のスクリプトを `mktemp -d /tmp/uvpypi.XXXXXX` の中に置き、`-v <run>:/s` でマウントして `bash /s/check.sh` で実行する。スクリプトは `uv --version`、`uvx --version`、`command -v pip pip3`、`ls /opt` を実行する。

Expected: `uv 0.13.15` と `uvx 0.13.15` を表示し、pip は見つからず、`/opt/uv` は存在しない。

- [ ] **Step 6: スモークテストを実行する**

リポジトリを `-v "$PWD":/w -w /w` でマウントし、`UV_CACHE_DIR=/tmp/uvc` をつけて `uv run --locked scripts/optimize_images.py --dry-run` を実行する。出力はログに書き、終了コードを echo する。

Expected: 終了コード 0。

- [ ] **Step 7: Commit**

```bash
git add docker/requirements.txt Dockerfile
git commit -m "build: install uv from PyPI with pinned hashes"
```

### Task 2: Dependabot、OSV-Scanner、AGENTS.md を合わせる

**Files:**
- Modify: `.github/dependabot.yml`（`pre-commit` エントリの前、アルファベット順で `pip` が入る位置）
- Modify: `.github/workflows/dependency-scan.yml`（`osv-scan` と `osv-scan-pr` の `scan-args`）
- Modify: `AGENTS.md`（AWS Amplify 節のカスタムビルドイメージの行）

**Interfaces:**
- Consumes: Task 1 の `docker/requirements.txt`

- [ ] **Step 1: `.github/dependabot.yml` に `pip` エントリを追加する**

Global Constraints の値で追加し、`groups` は `pip: patterns: ["*"]` とする。docker エントリの `ubuntu/ubuntu` の ignore はそのまま残す。

- [ ] **Step 2: `dependency-scan.yml` の両方の `scan-args` に `docker/requirements.txt` を加える**

`scan-args` を `|-` のブロックにし、`--lockfile=uv.lock:scripts/optimize_images.py.lock` と `--lockfile=requirements.txt:docker/requirements.txt` を 1 行ずつ書く。上のコメントは、スクリプトのロックファイルに加えて requirements ファイルも明示する旨に直す。

- [ ] **Step 3: OSV-Scanner がファイルを読めることを確かめる**

Run: `osv-scanner scan source --lockfile=uv.lock:scripts/optimize_images.py.lock --lockfile=requirements.txt:docker/requirements.txt`
Expected: 両方のファイルを読み込み、`uv` 0.13.15 を含むパッケージ一覧を出す（脆弱性がなければ終了コード 0）。

- [ ] **Step 4: AGENTS.md を更新する**

AWS Amplify 節の「Rebuild and push the image after Dependabot bumps a digest in `Dockerfile`」の文を、`Dockerfile` のダイジェストか `docker/requirements.txt` の uv が更新されたときに作り直す、という文に直す。uv を PyPI から入れる理由（ghcr.io は公開日時を返さず Dependabot の cooldown が効かない）を 1 文で添える。

- [ ] **Step 5: リポジトリの検証を実行する**

Run: `git add -A docker .github AGENTS.md && uvx pre-commit run --all-files`
Expected: すべて Passed（actionlint、check-jsonschema、zizmor を含む）。

Run: `tests/test_update_blowfish.sh`
Expected: PASS。

`uv run --with pyvips python -m unittest discover -s tests` はこの Mac に libvips がないため `test_optimize_images` が読み込みで落ちる。この変更とは関係がないので、Task 1 Step 6 のイメージ内スモークテストで代える。

- [ ] **Step 6: Commit**

```bash
git add .github/dependabot.yml .github/workflows/dependency-scan.yml AGENTS.md
git commit -m "build: update uv through Dependabot's pip ecosystem"
```

### Task 3: マージの準備

- [ ] **Step 1: spec と plan をアーカイブに移す**

```bash
mkdir -p docs/superpowers/archive/specs docs/superpowers/archive/plans
git mv docs/superpowers/specs/2026-12-18-uv-from-pypi-design.md docs/superpowers/archive/specs/
git mv docs/superpowers/plans/2026-12-18-uv-from-pypi.md docs/superpowers/archive/plans/
git commit -m "docs: archive uv from PyPI spec and plan"
```

- [ ] **Step 2: push と PR 作成の承認をユーザーに求める**

ユーザーの言葉による承認を得てから `git push -u origin build/uv-from-pypi` と `gh pr create` を別々のコマンドで実行する。PR のタイトルは `build: install uv from PyPI so Dependabot applies the cooldown`。マージ後、Dependabot は PR #40 を閉じるはずなので確認する。
