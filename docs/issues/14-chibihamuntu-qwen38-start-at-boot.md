---
status: doing
created: 2026-12-09
updated: 2026-12-09
assignee: agent
goal:
  - text: chibihamuntu で qwen38.service が起動のたびに立ち上がる(default.target から。ホストごとの設定で、dekahamuntu の今の形は変えない)
    done: true
  - text: LoRA 学習・ai-mode と qwen38・comfyui の排他(Conflicts=)と、学習の前にモデルを下ろす動きは弱めない。学習で止まった qwen38 が学習のあとに戻るかを調べて issue に書く
    done: true
  - text: 実機への入れ方(sudo の要否)が docs/ubuntu-server.md などに書いてあり、テスト(tests/)と shellcheck が通り、origin の develop に入っている。エージェントは実機に入れない
    done: true
---
# chibihamuntu: qwen38(Qwen4)を起動のたびに立ち上げる

## 内容

本人(2026-12-09、原文):「chibiのqwen4がデフォルトで上がるようにしてほしい。」

## いまの形(2026-12-09 に執事が見た)

- 2026-12-09 に chibihamuntu を再起動したら、qwen38.service(llama.cpp の router。Qwen4-35B-A3B を含む)が立ち上がらなかった。unit は enabled だが `WantedBy=comfyui.service`(`scripts/install-qwen38-ubuntu.sh` の `QWEN_WANTED_BY`)で、chibihamuntu の comfyui.service は disabled なので、起動時に何も引っぱらない。執事が手で `systemctl --user start qwen38` して戻した
- dekahamuntu の qwen38.service は `WantedBy=default.target` で、起動時に立ち上がっている
- 使っているもの: melomemo の setlist_stock(knowledges)が `https://chibihamuntu.tailded45d.ts.net:8443`(Tailscale Serve → 127.0.0.1:8080)の `Qwen4-35B-A3B-UD-Q6_K_XL` を 30 分おきに呼ぶ。qwen38 が止まっているとセトリ取りが失敗する
- chibihamuntu では art-studio(学習)・lora-charactor などの LoRA 学習も動く。`home/linux.nix` の `ai-mode` と LoRA 学習(`lora-train-*.service`)は qwen38・comfyui と Conflicts= で排他にしている。この排他と、学習の前にモデルを下ろす動き(`unload_qwen_models`)は弱めない

## 進め方

- chibihamuntu でも qwen38.service が `default.target` から起動するようにする(ホストごとの設定で。dekahamuntu の今の形は変えない)
- `ai-mode comfy` の「qwen38 は WantedBy=comfyui.service で一緒に起動する」などのコメントと文書(`docs/ubuntu-server.md` など)を合わせる
- LoRA 学習が qwen38 を止めたあと、学習が終わったら戻るか(戻らないなら戻す道があるか)を調べて書く。直すかは本人に聞く(この issue の範囲は起動時)
- 実機への入れ方(sudo が要らなければ執事が流す)を書く。エージェントは実機に入れない

## 作業ログ

- 2026-12-09 20:58 [agent] 着手。QWEN_WANTED_BY(chibihamuntu.env:149 が comfyui.service、ubuntu-host.sh:124 の既定も同じ、dekahamuntu.env:127 は default.target)と、home/linux.nix の ai-mode・LoRA 学習の排他を読むところから
- 2026-12-09 21:01 [agent] 実機を読んだ(ssh、読むだけ)。chibihamuntu: qwen38.service は WantedBy=comfyui.service・enabled、印は comfyui.service.wants/ だけ(2026-12-07 08:42)、comfyui.service は disabled、Linger=yes。2026-12-05 までの起動では qwen38 が default.target の前に起きていた(journal)が、12-07 の install-qwen38 の disable→enable で default.target.wants の印が消えた(default.target.wants の更新 12-07 00:14)。dekahamuntu は WantedBy=default.target・default.target.wants に印。方針: chibihamuntu.env と既定を default.target にし、--unit-only が [Install] だけの違いなら Router を起こし直さず、enable の印を WantedBy に合わせ直す(reenable)。実装はサブエージェント(opus・medium)へ
- 2026-12-09 21:01 [agent] 学習のあと qwen38 が戻るかを調べた(chibihamuntu の ~/ai 09470869、読むだけ): lora-train は一時 unit の Conflicts=comfyui.service qwen38.service applio.service で止めるだけで戻さない。戻すのは lora-auto・lora-charactor の restore_comfy()=`ai-mode comfy`(comfyui と qwen38 を起こす)だが、chibihamuntu には学習専用モードの印 ~/.local/state/lora-auto/no-comfy(2026-10-11)があり、restore_comfy は何もしない。なので学習のあと qwen38 は戻らない(journal: 12-05 16:14:19 に lora-train-charactor-sdxl-tatsumaki_chise が始まって qwen38 が止まり、次に起きたのは 12-07 00:00:37 の手の作業)。default.target にしても同じで、戻るのは次の起動か手(systemctl --user start qwen38 / ai-mode qwen)
- 2026-12-09 21:51 [agent] 実装が commit まで済んだ(agent/14 の c73e18a・8d9b20c。サブエージェント opus・medium、差分は自分で読んだ)。自分で流し直した確かめ: bash 5.3.20 で `python3 -m unittest discover -s tests` 330 件 OK(skip 60)、BASE_REPO(origin/develop ae8f3b0 を git archive で /tmp に出した木)つきで 330 件 OK(skip 51)。shellcheck -x は変えた 3 ファイルで rc=0(全部に流すと bootstrap*.sh の SC2088 が 2 つ出るが、変更前の木でも同じ)。nix eval 4 構成 rc=0、nixfmt --check home/linux.nix rc=0。実機の unit の中身(ssh で読んだもの)を手元のにせの環境に置いて --unit-only を流すと、差は WantedBy の 1 行だけで、流すのは daemon-reload と reenable qwen38.service だけ(Router は起こし直さない)。docs の経緯の 2 行が推測を言い切っていたので、直しをサブエージェントに戻した
- 2026-12-09 21:51 [agent] 完了条件 0 を済みにした: リポジトリの側は済み(agent/14 の c73e18a)。hosts/ubuntu/chibihamuntu.env の QWEN_WANTED_BY を default.target に(既定 scripts/lib/ubuntu-host.sh も同じ値に。dekahamuntu.env と home/hosts/ は差分なし)。確かめ: にせの環境で新旧の導入を流して unit を比べ、chibihamuntu の qwen38.service は `-WantedBy=comfyui.service` / `+WantedBy=default.target` の 1 行だけ、dekahamuntu の qwen38.service・qwen38-dual.service は同じ。実機の unit の中身(ssh で読んだ)を置いて `--unit-only` を流すと、差はその 1 行、流すのは daemon-reload と reenable qwen38.service だけで、印は comfyui.service.wants → default.target.wants に移り、2 回目は何もしない。systemd 255 の man で reenable=disable+enable(disable は印を全部消す)を読んだ。まだ確かめていないこと: 実機には入れていない(入れるのは執事。`git pull` → `scripts/install-qwen38-ubuntu.sh --unit-only`、sudo なし)。実機の再起動で上がるかも見ていない
- 2026-12-09 21:52 [agent] 完了条件 1 を済みにした: 排他: `git diff 028a71d HEAD -- scripts home hosts systemd` で Conflicts・unload・guard_training・Restart=・lora-train に触れる行はコメントの 2 行だけ。home/linux.nix の変更はコメントだけ(コメント以外の差分は空)で、ai-mode の guard_training・unload_qwen_models・start/stop はそのまま。Restart=on-failure は Conflicts= や stop で止まったときには起こし直さない。調べた結果(chibihamuntu の ~/ai 09470869 と journal を ssh で読んだ): 学習で止まった qwen38 は学習のあとも戻らない。lora-train は一時 unit の Conflicts= で止めるだけ。戻すのは lora-auto・lora-charactor が学習を全部終えたときの restore_comfy()=`ai-mode comfy` だが、chibihamuntu には学習専用モードの印 ~/.local/state/lora-auto/no-comfy(2026-10-11)があり何もしない(journal: 12-05 16:14:19 UTC に学習で止まり、次に起きたのは 12-07 00:00:37 UTC の手の作業)。この issue では直していない。戻す道の案: (1) chibiham-ai の lora-auto の restore_comfy() を、学習専用モードでも qwen38 だけは起こすようにする、(2) 手で `ai-mode qwen`。docs/ubuntu-server.md の「学習のあと qwen38 は戻るか」にも書いた(8d9b20c)。直すかは本人が決める
- 2026-12-09 21:52 [agent] 完了条件 2 を済みにした: 入れ方: docs/ubuntu-server.md の「起動のたびに Router を立ち上げる(issue 14)」に、sudo は要らない・chibihamuntu だけ(`cd ~/.config/nix-config && git pull` → `scripts/install-qwen38-ubuntu.sh --unit-only`)・確かめ方 4 つ・home-manager switch は要らない、を書いた(8d9b20c・705cd44)。テスト(自分で流し直した、bash 5.3.20): `python3 -m unittest discover -s tests` 330 件 OK(skip 60)、BASE_REPO(origin/develop ae8f3b0)つき 330 件 OK(skip 51)。新しい tests/test_qwen_wanted_by.py は 18 件。macOS の bash 3.2 では test_case_fan_control の 93 件が落ちる(mapfile。サブエージェントの報告では変更前から同じ数)。shellcheck -x: 変えた install-qwen38-ubuntu.sh・lib/ubuntu-host.sh・lib/comfyui.sh で rc=0(scripts 全部だと bootstrap.sh・bootstrap-ubuntu.sh の SC2088 が出るが、変更前の木でも同じ 2 つ)。nix eval 4 構成 rc=0。commit は agent/14 に 3 つ(c73e18a・8d9b20c・705cd44、署名あり)、作業ツリーは空。origin の develop へは、この worktree の決まりどおり TASK_DONE のあと subako が載せて push する(自分では push していない)。実機には入れていない
- 2026-12-09 21:52 [agent] 実装レビュー開始。指定の git log・git diff develop..agent/14（3 commit、11 ファイル）を確認。起動 target の移行、--unit-only の再起動回避・reenable、学習との排他を中心に、コードは変更せず確認する。
- 2026-12-09 21:53 [agent] レビュー途中: 新規 WantedBy テスト 18 件 OK。develop の unit を一時 HOME に生成し変更後の --unit-only を実行すると、chibihamuntu は WantedBy 1 行だけ変更、daemon-reload・reenable のみで default.target.wants へ移行し、2 回目はコマンド呼出しなし。dekahamuntu の通常・dual unit は develop と一致。実機には触れていない。
- 2026-12-09 21:55 [agent] 実装レビュー完了: develop..agent/14 は差し戻す不具合 0 件、残してよい指摘 0 件、REVIEW_OK。BASE_REPO=develop で test_qwen*.py は 103 件 OK（skip 7）。旧 unit からの --unit-only を隔離環境で実行し、WantedBy の移行・再起動なし・再実行の冪等性を確認。dekahamuntu の両 unit は変更前と一致、ai-mode の排他・unload はコメント以外変更なし。学習後は戻らないことと手動復帰・sudo 不要の導入手順は文書に記載済み。実機導入・実機再起動は行っていない。コード変更・コミットなし。
- 2026-12-09 21:55 [agent] 実装レビュー(gpt-6.1-sol)が終わった: 差し戻す不具合 0 件、残してよい指摘 0 件。

## エージェントの結果(2026-12-09 21:55)

実装レビュー(gpt-6.1-sol)

差し戻す不具合 0 件、残してよい指摘 0 件。

### 差し戻す不具合
なし。

### 残してよい指摘
なし。

確認したこと:
- `develop..agent/14` の3コミットをレビュー。排他・モデルの unload 処理に動作変更なし。
- 隔離環境で旧 unit から `--unit-only` を実行し、`default.target.wants` への移行・Router の再起動なし・再実行時の冪等性を確認。dekahamuntu の通常・dual unit は変更前と一致。
- `BASE_REPO=develop` で Qwen 関連テスト103件、失敗なし（7件スキップ）。
- 学習後に戻らない現状・復帰方法・sudo 不要の導入手順は文書化済み。

実機への適用・再起動検証は未実施。コード変更・コミットなし。作業ログ記録済み。

REVIEW_OK
