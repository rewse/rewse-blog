# 月1回の依存更新の設計

## 目的

Blowfish は新版が出るたびに、公開から4日（96時間）待って更新してきた。最近は4日以内に次の版が出るため、待っている間に対象が変わり、更新が追いつかない。Hugo は Blowfish の対応範囲に縛られて止まっており、ビルド用コンテナイメージは Dependabot が毎週 PR を出すが、反映には手元でのビルドと切り替えが要る。新版の公開を起点にせず、月1回 Blowfish、Hugo、コンテナイメージをまとめて更新する運用に変える。

## ゴール

- 月1回の作業日に、公開から96時間たった最新版の Blowfish、Hugo、コンテナイメージが本番に入る。
- 作業の手順がリポジトリに残り、毎月同じ手順で回せる。

## 非ゴール

- GitHub Actions と pre-commit の Dependabot 設定（weekly のまま）。
- 更新作業の CI 化。イメージのビルドと push、カスタム layouts のマージ確認は手元で続ける。

## 制約

- 4日ルール：公開から96時間たっていない版は入れない。月1回の時点で「96時間たった中で最新」を選べば守れる。
- Hugo は更新後の Blowfish が `[module.hugoVersion]` で宣言する範囲の中から選ぶ。
- Dependabot の `monthly` は毎月1日に動くだけなので、作業日が月の後半だと最大で2カ月近く遅れる。
- Dependabot の手動実行は GitHub の画面（Insights、Dependency graph、Dependabot、各エコシステムの Recent update jobs、Check for updates）でしかできない。手動実行でもクールダウンは効く。

## 検討した方法

1. 毎月の定期タスクを起点に、手順書とスクリプトで手元で回す。仕組みは最小だが、忘れると止まる。
2. GitHub Actions が毎月 Blowfish と Hugo の更新 PR を作り、イメージは手元で更新する。上げ忘れは防げるが、layouts のマージ確認は人手のまま残る。
3. 2 に加えて、イメージのビルドと push も Actions で行う。CI に ECR への書き込み権限を渡す必要があり、作業が最も大きい。

layouts の確認とイメージの切り替えはどの方法でも手元に残り、自動化で減る手間が小さいため、1 を選んだ。

## 決めたこと

月例作業は次の順で行う。

1. 定期タスク：個人のタスク管理に毎月の定期タスクを置く（リポジトリ外）。
2. Dependabot：docker と pip の `schedule.interval` を `weekly` から `monthly` に変える。作業日の最初に両方の「Check for updates」を押して PR を最新にする。monthly の定期実行は、押し忘れたときの保険として残す。
3. Blowfish：`scripts/update_blowfish.sh` が引数なしで選ぶタグを、「公開から96時間たったリリースタグのうち最新」に変える。飛ばした版のリリースノートはすべて確認する。
4. Hugo：新しい `scripts/update_hugo.sh` が、Blowfish の対応範囲内で公開から96時間たった最新版を選び、その版の checksums ファイルから `hugo_<version>_linux-amd64.tar.gz` の SHA-256 を取得して、`amplify.yml` の `HUGO_VERSION` と `HUGO_SHA256` を書き換える。README の Hugo 対応範囲の記載も更新する。
5. Blowfish と Hugo の更新は1本の PR にまとめる。
6. Dependabot の docker、pip の PR をマージし、イメージをビルドして push し、Amplify の `_CUSTOM_IMAGE` を新しいタグに切り替える。
7. README の「Updating Blowfish」を月例作業の手順に書き換え、AGENTS.md の Blowfish、Hugo、イメージの記述をこの方針に合わせる。

## 実装者に任せること

- タグや Hugo リリースの公開時刻の取り方（`git for-each-ref` の作成日時、GitHub Releases の `published_at` など）。リリースノートの確認と合わせるなら GitHub Releases の日時が自然だが、判断は任せる。
- `scripts/update_hugo.sh` の引数（版の明示指定など）と、範囲内に96時間たった版がないときの振る舞い。
- 既存の `tests/test_update_blowfish.sh` に倣ったテストの追加。
- 「Check for updates」ボタンの場所は記憶に基づくため、実装時に画面で確かめて README に書く。
