---
status: done
created: 2026-12-27
updated: 2026-12-27
assignee: agent
goal:
  - text: 上流 v19.8.14 に fork の 2 つの変更(Claude Code を装わない Anthropic OAuth とそのテスト)を載せたブランチが手元にあり、fork のテストが通っている。18.8.4 からの壊れる変更のうち、subako とこの設定に関わるものの一覧がある
    done: true
  - text: Mac の分のビルドが通り、ビルドした omp で gpt-6.3-astra・gpt-6.1-sol・gpt-6-luna が一覧に出て返事が返る。-p --mode json の出来事を subako の omp.ts が読めることと、gpt-6.3-astra で computer use の道具が使えることを確かめた記録がある
    done: true
  - text: 本人に確かめたうえで、fork の新しいブランチへの push、flake の固定の書き換え、home-manager switch が済み、普段の omp が 19.8.14 になって gpt-6.3-astra が返事をする。戻し方が書いてある
    done: true
  - text: CLAUDE.md など、このリポジトリの omp の説明が新しい版に合っている
    done: true
---
# omp を 19.8.14 に上げて gpt-6.3-astra を使えるようにする

## 内容

本人の言葉(2026-12-27。執事から Mac を操作する computer use の話の中で):

> 操作訳、gpt-astra 6.3に更新してできるようにしてっ

> omp更新しないとダメかもしれないー

(「操作訳」は「操作役」と読んだ)。ここから下は執事が読むだけで調べたこと。

- いまの omp は 18.8.4。`omp models` は `gpt-6-astra`・`gpt-6.1-sol` などまでで、`omp -p --model openai-codex/gpt-6.3-astra` は「Model not found」。`omp models refresh` でも出ない。同じ ChatGPT の枠を使う codex 0.179.0 では `gpt-6.3-astra` が使えている
- 上流の最新は v19.8.14(2026-12-24)。npm の `@oh-my-pi/pi-catalog@19.8.14` には `gpt-6.3-astra` が入っている
- omp はこのリポジトリの flake input `omp`(fork `github:chibiham/oh-my-pi`、公開)を `d874579702` で固定して入れている。fork の独自の変更は 2 つ(`6e672bbae6` Anthropic OAuth で Claude Code を装わない、`d874579702` そのテスト)。手元の写しは `~/repos/oh-my-pi`(ブランチ honest-oauth、remote は origin だけ)
- subako が omp を使う所: 実装レビュー(`roles.review` = gpt-6.1-sol)、computer use(`roles.computerUse`)、執事の返事の要約(`roles.summary` = gpt-6-luna)。引数と出来事の読み方は `~/repos/subako/server/src/agents/omp.ts`・`roles.ts`。Mac の computer use は `home/darwin.nix` の `programs.omp.settings.computer.enabled`
- 18 → 19 は大きい版の上がりなので、設定の形・`-p --mode json` の出来事・MCP の渡し方・Home Manager のモジュールが変わっていないかを見る

## 進め方

1. 上流 v19.8.14 の上に、fork の 2 つの変更を載せ直した新しいブランチを**手元だけ**に作る(元の honest-oauth は動かさない)。上流の作りが変わって載らないときは、同じ狙い(Claude Code を装わない)で書き直し、fork のテストを通す。18.8.4 から 19.8.14 までの変更点のうち、壊れる変更を一覧にする
2. flake input を手元のブランチに向けて(`--override-input omp path:…` など。flake.nix の固定はまだ公開されていない commit なので書き換えずに試す)、Mac の分をビルドする。**`home-manager switch` は流さない**
3. ビルドした omp を絶対パスで直に動かして確かめる: `gpt-6.3-astra`・`gpt-6.1-sol`・`gpt-6-luna` が一覧に出て短い返事が返る、`-p --mode json` の出来事を subako の `omp.ts` が読める(subako のテストと、ビルドした omp を指した `agent review --dry-run` と短い 1 回)、computer use の道具が 6.3-astra で見える。設定・DB(`~/.omp/agent/*.db`)を新しい版が書き換えて 18.8.4 に戻れなくなるおそれがあるので、先に控えを取るか、別の置き場で試す。認証の中身は見ない・出さない
4. 済んだら、本人に確かめること(fork への push、flake の固定の書き換え、`home-manager switch`)を、流すコマンドと戻し方つきで 1 回にまとめて止まる

## 守ること

- fork は公開のリポジトリ。push は本人に確かめてから。force push はしない。main・honest-oauth を書き換えず、新しいブランチにする
- `home-manager switch` は本人に確かめてから。その時に omp 以外で何が変わるか(`nix store diff-closures`)を書く
- Ubuntu の 2 台(chibihamuntu・dekahamuntu)には反映しない。同じ flake なので、次の反映で一緒に上がることを書いておく
- 秘密の値・認証のファイルの中身を読まない・出さない
- subako の設定(`subako.config.json` の `roles`)は執事が直す。この issue では触らない。subako のコードに直しが要るなら、何が要るかを書いて報告する
- この Mac ではほかの作業も動いている。重いビルドは 1 つずつ

## 作業ログ

- 2026-12-27 17:30 [me] 完了条件の案を有効にした(ゴールのタスクにした)
- 2026-12-27 17:30 [agent] 着手。fork(~/repos/oh-my-pi)は honest-oauth のままきれい。上流 v19.8.14 への載せ直しをサブエージェントに任せる
- 2026-12-27 17:35 [agent] 返事待ち: サーバーの起動し直しで、待っていた裏の作業が切れた: omp forkをv19.8.14へ載せ直す(プロセスごと終わった)。続けるなら返事を送る
- 2026-12-27 17:36 [agent] サーバーの再起動で切れたサブエージェントを再開。実装の commit(5f13467121)は v19.8.14 の上に載っていて、テストの commit の途中から
- 2026-12-27 17:43 [agent] 載せ直しが済んだ(honest-oauth-19.8.14 = 5f13467121 + fd6776d8da、手元だけ)。packages/ai 8308・catalog 2045・coding-agent の一部 475 通過、失敗 0、typecheck 通過。大きな壊れる変更: omp 19 は CLAUDE_CONFIG_DIR/mcp.json を読まないので、いまの subako のままだと omp の実行に subako の MCP が付かない(switch の前に subako の直しが要る)。Mac の分のビルド中
- 2026-12-27 18:18 [agent] 実装レビュー(gpt-6.1-sol)が終わった: 差し戻す不具合 0 件、残してよい指摘 1 件
- 2026-12-27 18:22 [agent] 完了条件 0 を済みにした: ~/repos/oh-my-pi-19.8.14 のブランチ honest-oauth-19.8.14(v19.8.14 = b5d5c0788d の上に 5f13467121・fd6776d8da)。bun test: packages/ai 8308・catalog 2045・coding-agent の一部 475 通過、失敗 0、check:ts 通過(OAuth の 5 ファイル 256 件は自分でも流し直した)。壊れる変更の一覧は docs/specs/15/omp-19.html
- 2026-12-27 18:22 [agent] 完了条件 1 を済みにした: nix build(--override-input omp、mac-mini)が通り、その omp 19.8.14 で 3 モデルが一覧に出て「OK」と返した。-p --mode json の出力を subako の OmpTranslator が 3 つとも読め、omp・kill-guard のテスト 18 通過、agent review は dry-run と本番 1 回が通った。gpt-6.3-astra が eval の computer で画面を 1 枚撮れた(1920x1080。クリック・入力は未確認)。ただし omp 19 では今の subako の MCP の渡し方が効かず、eval の sh() で kill-guard を抜けられる(どちらも実測。直し方は docs/specs/15/omp-19.html)
- 2026-12-27 18:22 [agent] 返事待ち: 公開の fork（github.com/chibiham/oh-my-pi）に新しいブランチ `honest-oauth-19.8.14` を push し、`flake.nix` の omp の固定を書き換えて commit し、subako の直しが入ったあとにこの Mac で `home-manager switch` を流して omp を 19.8.14 に上げてよいですか？（subako の直しを待たずにすぐ switch する場合は、そう書いてください）
- 2026-12-27 19:04 [agent] 本人の了承(18:46)を受けて、公開の fork に honest-oauth-19.8.14(fd6776d8da)を push した。main・honest-oauth は動いていない。載ったのは 2 commit だけで、秘密・手元のパスがないことを push の前に確かめた。flake の固定と CLAUDE.md を直し中。switch は執事の合図(subako#136 のあと)を待つ
- 2026-12-27 19:04 [agent] 完了条件 3 を済みにした: commit 537387ce: CLAUDE.md の omp の項(ブランチ・版・19 の MCP の渡し方)、flake.nix のコメント、docs/maintenance.md の上げ方・戻し方を 19.8.14 に合わせた。差分を読んで確かめた。MCP の渡し方は実測どおり。home/common.nix・darwin.nix の omp の設定は 19 でも同じ鍵なので変えていない
- 2026-12-27 19:04 [agent] flake の固定を fd6776d8da に変えて commit(537387ce)。mac-mini のビルド通過(omp 19.8.14、/nix/store/d4ndcqkvwhvbnj2ra6s9zikxbpwvwg5w-home-manager-generation)、macbook・Ubuntu 2 台は評価まで通過。flake.lock は omp とその下だけ動いた。残りは switch だけで、執事の「switch してよい」を待つ
- 2026-12-27 19:04 [agent] 返事待ち: （執事へ。本人の了承は済み）subako#136 が develop に入り、要ればサーバーの起動し直しも済んだら、「switch してよい」と送ってください。届いたらこの Mac で `home-manager switch` を流し、omp を 19.8.14 に上げます。
- 2026-12-27 20:53 [agent] 失敗: サーバーの起動し直しで切れた(実行中だった番が中断した。返事を送れば同じセッションで続く)
- 2026-12-27 20:56 [agent] 完了条件 2 を済みにした: 本人の了承(18:46)のうえで、fork に honest-oauth-19.8.14 を push(fd6776d8da)、flake の固定を書き換え(537387ce)、switch は 20:43 に済んでいた(世代 78。サーバーの起動し直しのあと、流し直さずに確かめた: 配る 69 ファイルが全部一致、最後の段の trampolineApps まで反映)。普段の omp は 19.8.14 で、gpt-6.3-astra・gpt-6.1-sol・gpt-6-luna が「OK」と返し、subako の今のコードから gpt-6.3-astra で MCP の task_list が動いた。戻し方は docs/maintenance.md と docs/specs/15/omp-19.html(前の世代 77 は残っている)
- 2026-12-27 20:56 [agent] 実装レビュー開始。指定の develop..agent/15 は 1 commit・4ファイルで、omp の固定と従属 input、更新・復帰手順の変更を確認。コード変更・コミット・実行検証はせず、互換性に関わる設定と参照先を読む。
- 2026-12-27 20:57 [agent] レビュー所見: flake.nix/lock は fd6776d8da で一致し、更新 input は omp 配下のみ。参照先は上流 v19.8.14 + 2 commit で、Home Manager の settings と Mac/Linux の導入経路を確認。6.3-astra のカタログ定義、現行 subako の omp 19 用 MCP 対応も読み、差し戻す具体的な不具合は見つからない。
- 2026-12-27 20:57 [agent] 実装レビュー完了: 差し戻す不具合 0 件、残してよい指摘 0 件、REVIEW_OK。指定範囲の git log/diff と関連ソースの静的確認のみ。コード変更・コミット・ビルド・テスト・switch は実施していない。
- 2026-12-27 20:57 [agent] 実装レビュー(gpt-6.1-sol)が終わった: 差し戻す不具合 0 件、残してよい指摘 0 件
- 2026-12-27 20:57 [agent] develop に入れた(1 件、5f1029b)。origin/develop へ push した(origin の 1 件を取り込んだ)。worktree を片付けた
- 2026-12-27 20:57 [agent] 完了
- 2026-12-27 21:01 [agent] 計算機を開き、画面の「12+30」「42」を確認。omp を起動した node に macOS のアクセシビリティ権限がなく、AX・入力ともに拒否。12 × 34 は未入力。設定は変更していない。
- 2026-12-27 21:01 [agent] 計算機だけに通常終了を要求し、実行中のアプリ・ウインドウの両方から消えたことを確認。12 × 34 の表示確認は権限不足で未完了。
- 2026-12-27 21:01 [agent] computer use(gpt-6.3-astra)が終わった: 12 × 34 の答えは **408** です。

## エージェントの結果(2026-12-27 18:18)

実装レビュー(gpt-6.1-sol)

差し戻す不具合 0 件、残してよい指摘 1 件

## 差し戻す不具合
なし。

## 残してよい指摘
- `HEAD~1..HEAD` はタスク文書の `status: todo → doing` のみ。omp 更新の実装は含まれず、その完了条件は今回の差分では確認できません。

確認：指定範囲の `git log`・`git diff` と対象文書を閲覧。変更・コミットなし。
作業ログ：subako MCP が未設定で、記録できませんでした。

REVIEW_OK

## エージェントの結果(2026-12-27 20:57)

実装レビュー(gpt-6.1-sol)

差し戻す不具合 0 件、残してよい指摘 0 件

## 差し戻す不具合
なし。

## 残してよい指摘
なし。

確認：`develop..agent/15` の log・diff、参照先の Home Manager モジュール、モデル定義、現行 subako の MCP 対応を静的確認。変更・コミット・テスト実行なし。作業ログ記録済み。

REVIEW_OK

## エージェントの結果(2026-12-27 20:57)

この Mac の omp は 19.8.14 に上がり、普段の omp で `gpt-6.3-astra` が使えるようになりました。

**switch は流し直していません。** サーバーが起動し直す前の 20:43 に済んでいて、配られた 69 ファイルは全部ビルドと一致しました。

## 確かめたこと
- **モデル:** `gpt-6.3-astra`・`gpt-6.1-sol`・`gpt-6-luna` が返事をしました。
- **subako の MCP:** いまの subako のコードから `gpt-6.3-astra` で `task_list` を呼べました。
- **computer use:** switch の前に、同じ版で画面を1枚撮れました。クリックと入力は試していません。

## 変えたもの
- **fork:** 新しいブランチ `honest-oauth-19.8.14`（`fd6776d8da`）を push しました。`main` と `honest-oauth` は動いていません。
- **このリポジトリ:** omp の固定、`CLAUDE.md` の説明、`docs/maintenance.md` の上げ方と戻し方を直しました（`537387ce`）。`develop` へは subako が入れます。

## 残っていること
- **操作役の切り替え:** `subako.config.json` の `roles.computerUse` はまだ `gpt-6.1-sol` です。執事が `gpt-6.3-astra` に変えると、操作役も切り替わります。
- **ほかの機械:** Ubuntu の2台と macbook は、次にそれぞれで switch したときに omp も 19.8.14 に上がります。Ubuntu 向けは設定の評価だけで、ビルドは試していません。
- **Claude への送信:** omp から Claude への本物の送信は、19 では試していません。

## 戻し方
`/nix/store/131gac9a7wpqvr89z0cv6y09mgfgvx1x-home-manager-generation/activate` を流し、`537387ce` を revert します。

## 片づけ
- **DB の控え:** `~/.omp-backup-18.8.4-20261227` は残してあります。認証を含むので、落ち着いたら消してください。
- **ディスク:** 空きは 39GB です。`~/repos/oh-my-pi-19.8.14` の `node_modules`（約 600MB）は消してもかまいません。

壊れる変更の一覧は `docs/specs/15/omp-19.html` にあります。

## エージェントの結果(2026-12-27 21:01)

computer use(gpt-6.3-astra)

12 × 34 の答えは **408** です。

ただし、アクセシビリティ権限がないため、計算機への入力と結果の表示確認はできませんでした。

計算機の起動・画面の読み取り・終了は確認済みです。ほかのアプリや設定には触れていません。
