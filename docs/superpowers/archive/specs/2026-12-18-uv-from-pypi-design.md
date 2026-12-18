# Amplify ビルドイメージの uv を PyPI から入れる

## 目的

Amplify のカスタムビルドイメージ（`Dockerfile`）は、uv を `ghcr.io/astral-sh/uv` イメージからコピーしている。ghcr.io は公開日時を返さないため、Dependabot の cooldown が効かない。uv はおよそ 2 日に 1 回リリースされ、Dependabot は開いている PR を週次の実行と rebase のたびに最新版へ書き換える。そのため PR の中身は常に公開から 96 時間未満の版になり、いつまでもマージできない（PR #40 では、0.13.15 がマージ可能になってから約 1 日で 0.13.17 に上書きされた）。

uv の取得元を、アップロード日時を返す PyPI に移す。これで Dependabot の cooldown が効き、Dependabot は公開から 5 日以上たった版だけを提案するようになる。PR は届いた時点でマージできる。

## ゴール

- Dependabot が uv の更新を、cooldown を満たす版だけで提案する。
- イメージ内の `uv` と `uvx` は、ハッシュで固定した PyPI の wheel から入れる。
- 最終イメージの中身は今と同じ（`/usr/local/bin/uv` と `/usr/local/bin/uvx`）にする。pip や venv は最終イメージに残さない。

## 非ゴール

- Ubuntu ベースイメージの更新方法は変えない（Dependabot の docker エントリのまま）。
- ECR Public へのイメージの push と Amplify の `_CUSTOM_IMAGE` の切り替えは、この変更に含めない。マージ後に、ユーザーの承認を得てから別に行う。

## 検討した方式

1. pip ecosystem（採用）: `docker/requirements.txt` に `uv==X.Y.Z` とハッシュを書く。Dockerfile では pip の `--require-hashes` で入れる。ハッシュの検証は pip が行い、ハッシュの更新は Dependabot が行う。「pip、requirements.txt、venv を使わない」という Python の方針からは外れるが、uv がまだ無い段階で uv を入れる処理に限った例外とする。
2. uv ecosystem: `docker/pyproject.toml` と `docker/uv.lock` で uv を固定する。ビルド用ステージでは、標準ライブラリだけで書いた Python が `uv.lock` から wheel の URL とハッシュを読み、照合して展開する。方針には沿うが、ハッシュを照合するコードを自前で持つことになるので採らない。
3. ghcr.io のまま、`rebase-strategy: disabled` や月次の実行で上書きを減らす。上書きの回数が減るだけで原因は残るので採らない。

ユーザーは方式 1 を選んだ。

## 設計

- `docker/requirements.txt`: `uv==0.13.15` と、PyPI にあるその版の全ファイルの `--hash=sha256:...` を書く。Dependabot がハッシュを更新するときと同じ形にするためである。
- `Dockerfile`:
  - ghcr.io の uv ステージを、同じ Ubuntu 26.04 のダイジェストから作るビルド用ステージ `uv` に置き換える。このステージでは `python3-venv` を入れて venv を作り、`pip install --require-hashes --no-deps --only-binary :all: -r requirements.txt` を実行する。
  - 最終ステージは今と同じように、`COPY --from=uv` で `uv` と `uvx` を `/usr/local/bin/` に置く。
- `.github/dependabot.yml`: `pip` エントリ（`directory: /docker`、weekly、`cooldown.default-days: 5` と zizmor の ignore コメント、全更新を 1 つにまとめるグループ）を追加する。
- `.github/workflows/dependency-scan.yml`: OSV-Scanner の `scan-args` に `docker/requirements.txt` を加える（実装側の判断）。
- `AGENTS.md`: イメージを作り直すきっかけに、`docker/requirements.txt` の更新を加える。

## 検証

- `container build --platform linux/amd64` でイメージをビルドし、中で `uv --version` と `uvx --version` が 0.13.15 を返すことを確認する。
- AGENTS.md のスモークテストのうち、`uv run --locked scripts/optimize_images.py --dry-run` をイメージ内で実行する。
- ハッシュを 1 つ壊すとビルドが失敗することを確認し、確認後に元へ戻す。
- Dependabot の pip エントリが期待どおり動くかは、マージ後に最初の PR が届いたときに確認する。

## 実装側に任せる点

- `docker/requirements.txt` のコメントの書き方と、Dependabot グループの名前。
- venv の置き場所など、ビルド用ステージの細部。
