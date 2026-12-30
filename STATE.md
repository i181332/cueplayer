# STATE（上書き式）
## 今動いている物
- 無し。**利用者の指示で中断中（2026-12-31。PC 版の改良を先に進める）。**
## 停止点
- 核（PlayerCore）と試作アプリ（Adapters / Engine / UI）は main に取り込み、push 済み。**GitHub Actions の最新の run（4ff7cff）は成功**: 核の試験 174 件が成功、アプリの build 成功（警告は AVAudioAdapter の Sendable 5 件）、未署名の ipa（artifact `CuePlayer-unsigned`）あり。実機では未確認。
- 再開の最初の一手: 試作の独立レビューの指摘を直す（控え: local/review-app-prototype.md。公開しない。優先順つき。「最初の試しの前に必ず」の5件から）→ 未署名の ipa を利用者が Sideloadly で iPhone に入れる（第0段の関門。空のアプリで先に関門だけ試すなら、今の artifact をそのまま使える）。
- レビュー前から分かっている課題: 接続失敗が続く時に間を置かず繰り返す／`SERVICE_NOT_FOUND`・`PROFILE_NOT_FOUND` の後も画面が「再接続中」／`AppSettings` に項目を足すと古い設定が既定値に戻る／強制終了時は停止を送れない（切断で機器が自分で止まるかを実機で確認）／`build.yml` に `needs: core-test` と `concurrency` が無い。
- 関門の合格: サインインが通る／開発者モードが出る／7日の自動更新が動く。落ちたら利用者が「年 99 USD」か「中止」を決める。
- 戻し方: GitHub の repo `cueplayer`（public）とフォルダを消せば元に戻る（削除は利用者の承認を取る）。
- 計画: 第0段 関門 → 第1段 試作（ロックのまま30分）→ 第2段 本体。決定 docs/decisions.md、仕様 docs/spec-core.md・docs/spec-app-prototype.md。
## 工程
- 骨組み: build 済み。実機への導入（関門）待ち。
- 核: 実装済み、試験 174 件成功（CI）。独立レビュー1回目の指摘は反映済み。
- 試作アプリ: 実装済み、compile 成功（CI）。独立レビューの指摘は未対応。
## 触らない物
- repo の外のフォルダ（読むだけ）。利用者の CSV・音声は repo に入れない。
## 書込みの所有
- 実装は枝と worktree（`..\ios-player.worktrees\<枝>`）で、親が指名した子1つだけが書く。main への取り込みは親。
## 判断待ち
- 形式の自動判定（3列の CSV は左右に同じ動き）への異論の有無。
- 専用の Apple ID は利用者が作成済み（PC の Sideloadly でだけ使う）。
