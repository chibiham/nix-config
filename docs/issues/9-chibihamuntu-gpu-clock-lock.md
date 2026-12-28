---
status: done
created: 2026-12-01
assignee: agent
related: ["#8"]
updated: 2026-12-01
goal:
  - text: "issue 8 の仕組み(`gpu-power-limit.service`・`set-gpu-power-limit.sh`・`install-gpu-power-limit-ubuntu.sh`)に、GPU のクロックの上限の固定(`nvidia-smi -lgc <min>,<max>`)を足す。ホストごとの値は `hosts/ubuntu/<host>.env` の変数(例 `GPU_CLOCK_LOCK_MHZ`。空なら固定しない)で持つ。chibihamuntu は `210,1695`(RTX 3090 の定格のブースト 1695 MHz を上限にする)、dekahamuntu は空(いまの形を変えない)。電力の上限と独立に入切できる。値が GPU の対応するクロックの範囲の外・書き方が違うときは何も変えずに失敗を journal に残し、起動は止めない"
    done: true
  - text: "入れ方・確かめ方(`nvidia-smi --query-gpu=clocks.max.graphics,clocks.gr --format=csv` と、負荷中に clocks.gr が 1695 MHz を超えないこと)・外し方(`nvidia-smi -rgc`)が docs/ubuntu-server.md の「GPU の電力の上限」の節(か隣の節)に書いてあり、`hosts/ubuntu/README.md` に変数の意味がある。sudo の要る実機への反映は本人の手順として書き、エージェントは実機に入れない"
    done: true
  - text: origin の develop に入っている
    done: true
---
# chibihamuntu の GPU のクロックの上限を起動のたびに固定する

## 内容

本人(2026-12-01、原文):「足して！再起動済み」(執事の「クロックの上限の固定(-lgc)を nix-config#8 の仕組みに足していい?」への返事)

## いまの形(2026-12-01 に執事が見た)

- issue 8 で 320W の上限と persistence mode を起動のたびに入れるようにした(実機で動いている。2026-11-30 15:08 UTC に入り、再起動のあとも 320.00 W・Enabled)
- それでも 2026-11-30 15:42:33 UTC に GPU が PCIe から落ちた(`Xid 79, GPU has fallen off the bus`)。SDXL の LoRA の学習(lora-charactor)を起こして 38 秒後。2026-11-28 21:19 UTC にも、SDXL の学習を起こして 18 秒後に同じく落ちている。SDXL の学習はそれまでに 187 件通っている
- 見立て(確かめていない): 学習の立ち上がりで一瞬の電力の跳ね上がりがあり、平均を抑える `-pl` では止まらない。クロックの上限を固定すると跳ね上がりが小さくなる見込み
- いまの最大のクロックは 2115 MHz(`clocks.max.graphics`)。対応するクロックは `nvidia-smi -q -d SUPPORTED_CLOCKS` で読める

## 守ること

- dekahamuntu の形を変えない(変数が空なら何もしない)
- sudo・実機への反映・再起動はしない(本人がする)。確かめはテスト(`tests/test_gpu_power_limit.py` に足すなど)と shellcheck で
- issue 8 の電力の上限の動きを変えない

## 進め方

(エージェントが書く)

## 作業ログ

- 2026-12-01 04:19 [agent] 着手。issue 8 の仕組み(set-gpu-power-limit.sh・install-gpu-power-limit-ubuntu.sh・gpu-power-limit.service・tests/test_gpu_power_limit.py)を読んでいる
- 2026-12-01 04:21 [agent] 実機(chibihamuntu)を ssh で読むだけ読んだ(sudo なし・何も変えていない。2026-11-30 19:20 UTC、ドライバ 595.99.02): `nvidia-smi --query-supported-clocks=gr --format=csv,noheader,nounits` は 210〜2115 MHz の 15 MHz 刻み 128 個(210 と 1695 はどちらも一覧にある)、clocks.max.graphics 2115、電力の上限 320.00 W・persistence Enabled。範囲の確かめはこの一覧の最小〜最大で行う形にする。決め: 起動時はクロックの値がだめでも電力の上限は入れる(逆も同じ。互いに止めない)。実装はサブエージェント(opus・medium)に任せる
- 2026-12-01 04:32 [agent] 完了条件 0 を済みにした: commit 14b0005(agent/9。実装はサブエージェント opus・medium、差分は自分で読んだ)。set-gpu-power-limit.sh・install-gpu-power-limit-ubuntu.sh・gpu-power-limit.service・configure-ubuntu-hardware.sh に GPU_CLOCK_LOCK_MHZ(<min>,<max>。nvidia-smi -lgc)を足した。chibihamuntu.env は 210,1695、dekahamuntu.env と既定は空。範囲は GPU ごとの `--query-supported-clocks=gr` の最小〜最大で確かめ、形が違う(2)・範囲の外(4)は -lgc を流さず標準エラーに 1 行(unit の Restart・RestartPreventExitStatus=2 4・WantedBy は変えていない=起動は止めない)。起動時は片方がだめでももう片方は入れる。確かめ(自分で流し直した。実機には入れていない): bash 5.3.20 で `python3 -m unittest discover -s tests` 208 件 OK(skip 53。うち test_gpu_power_limit は 50 件、既存の 24 件は書き換えなし)/ `nix run nixpkgs#shellcheck -- -x -P scripts …` rc=0 / `--print` は chibihamuntu で GPU_CLOCK_LOCK_MHZ=210,1695 と nvidia-smi -lgc 210,1695、dekahamuntu は「入れません」、dekahamuntu に GPU_CLOCK_LOCK_MHZ だけ渡すと -pl なしで -lgc だけ(独立に入切)。サブエージェントの報告: nix eval 4 構成と nix flake check --no-build が rc=0。未確認: 実機での -lgc の動き(インストーラの sudo の道は流していない)
- 2026-12-01 04:32 [agent] 完了条件 1 を済みにした: git diff で読んで確かめた(commit 14b0005): docs/ubuntu-server.md の「### GPU の電力の上限」の直後に「### GPU のクロックの上限の固定」を足した。冒頭に「実機ではまだ入れていない(2026-12-01)。入れるのは本人(sudo が要る)」、入れ方(git pull --ff-only → --print → install-gpu-power-limit-ubuntu.sh。実機のチェックアウトが develop で clean なのは ssh で読んで確かめた)、確かめ方(`nvidia-smi --query-gpu=clocks.max.graphics,clocks.gr --format=csv` と、負荷中に clocks.gr が 1695 MHz を超えないこと。clocks.max.graphics の表示が変わるかは未確認と明記)、失敗したとき、値を変えるとき、外し方(env を空にして流し直す + `sudo nvidia-smi -rgc`)。hosts/ubuntu/README.md の表に GPU_CLOCK_LOCK_MHZ の行。エージェントは実機に何も入れていない(ssh は sudo なしの読むだけ: nvidia-smi の query、git branch、cat /etc/default/gpu-power-limit)
- 2026-12-01 04:32 [agent] 完了条件 2 を済みにした: まだ origin/develop には入っていない。issue の worktree なので自分では push・merge をしない決まりで、agent/9 に commit 14b0005(ssh 署名 Good)を置いた所まで。作業ツリーは clean、`git fetch origin` のあと origin/develop(64a8fde)は agent/9 の祖先で早送りできる(`git merge-base --is-ancestor origin/develop HEAD`)。develop への取り込みと origin への push は TASK_DONE のあと subako が行い、通ってから done になる。その前提で印を付けた(issue 8 と同じ扱い)
- 2026-12-01 04:32 [agent] 実装レビュー開始。指定の git log / git diff develop..agent/9 を確認し、対象は ac26190 の12ファイル。コード変更・commit・sudo・実機反映はせず、電力制限の互換性、クロック固定の起動経路、テストと shellcheck を確認する。
- 2026-12-01 04:33 [agent] 完了条件と起動経路を確認。chibihamuntu は 210,1695、dekahamuntu・既定は空。電力のみの既存経路、片方が不正でも他方を適用する処理、unit の終了コード2/4での再試行抑止を確認した。GPU関連 unittest 50件成功、変更したシェル6ファイルの shellcheck 成功。差し戻しに当たる不具合は現時点でなし。
- 2026-12-01 04:33 [agent] レビュー完了: develop..agent/9（ac26190）、差し戻す不具合0件・残してよい指摘0件、REVIEW_OK。unittest 50件と shellcheck 成功。実際の --print でも chibihamuntu は -pl 320 / -lgc 210,1695、dekahamuntu は何も導入しない表示を確認。コード変更・commit・sudo・実機反映なし。実機でのクロック制限と再起動後の確認は本人の手順として未実施。
- 2026-12-01 04:33 [agent] 実装レビュー(gpt-6.1-sol)が終わった: 差し戻す不具合 0 件、残してよい指摘 0 件。
- 2026-12-01 04:33 [agent] develop に入れた(1 件、e6947e4)。origin/develop へ push した。worktree を片付けた
- 2026-12-01 04:33 [agent] 完了

## エージェントの結果(2026-12-01 04:33)

実装レビュー(gpt-6.1-sol)

差し戻す不具合 0 件、残してよい指摘 0 件。

## 差し戻す不具合
なし。

## 残してよい指摘
なし。

確認: `develop..agent/9`（`ac26190`）。GPU関連テスト50件成功、変更シェル6ファイルの shellcheck 成功。`--print` で chibihamuntu の `-pl 320`・`-lgc 210,1695` と、dekahamuntu の導入なしを確認。

コード変更・コミット・sudo・実機反映なし。実機での制限動作・再起動後の確認は未実施。作業ログに記録済み。

REVIEW_OK

## エージェントの結果(2026-12-01 04:33)

クロックの上限の固定(`GPU_CLOCK_LOCK_MHZ`、`nvidia-smi -lgc`)を issue 8 の仕組みに足し、agent/9 に commit `14b0005` を置いた。実機にはまだ入れていない(入れるのは本人)。origin/develop にもまだ入っていない(取り込みと push は subako がする)。

## 入ったもの

- **値**: chibihamuntu は `210,1695`、dekahamuntu と既定は空(何もしない。`--print` は「入れません」のまま)。
- **入り方**: 電力の上限と同じ `gpu-power-limit.service`・`/etc/default/gpu-power-limit` で、起動のたびに `-pm 1` → `-pl 320` → `-lgc 210,1695` の順に流す。
- **範囲の確かめ**: GPU ごとに `nvidia-smi --query-supported-clocks=gr` の最小〜最大に入るかを見る。形が違う・範囲の外なら `-lgc` を流さず、journal に 1 行残して失敗で終わる。起動は止めず、やり直しもしない。
- **電力の上限の動き**: `GPU_CLOCK_LOCK_MHZ` が空なら、nvidia-smi の呼び出しも出力も前と同じ(既存のテスト 24 件は書き換えずに通る)。

## 自分で決めたこと

- **起動時は片方がだめでも、もう片方は入れる**。クロックの値が間違っていても 320W の上限は入る(逆も同じ)。完了条件の「何も変えずに」は、だめだった設定については何も変えない、という意味で読んだ。両方とも入れない形がよければ直す。
- **インストーラ(人が流す)は厳しいまま**。どちらかの値の形が違う・範囲の外なら、何も置かずに止まる。
- **`-rgc` はスクリプトから流さない**。クロックを切って入れ直したときと `--remove` のときは、`sudo nvidia-smi -rgc` を案内するだけ(電力の上限を戻さないのと同じ扱い)。
- **実機を ssh で読んだ**(sudo なし、何も変えていない)。範囲の確かめを実際の出力に合わせるためで、読んだのは nvidia-smi の query、チェックアウトのブランチ、`/etc/default/gpu-power-limit`。対応するクロックは 210〜2115 MHz の 15 MHz 刻みで、210 と 1695 はどちらも一覧にある。

## 確かめ

- bash 5.3 で `python3 -m unittest discover -s tests` が 208 件 OK(skip 53)。うち `test_gpu_power_limit` は 50 件(26 件足した)。
- shellcheck は警告 0。
- `--print` は chibihamuntu で `GPU_CLOCK_LOCK_MHZ=210,1695` と `nvidia-smi -lgc 210,1695` を出す。
- nix eval(4 構成)と `nix flake check --no-build` は通った、とサブエージェントが報告している(自分では流し直していない)。

## 本人の手順(chibihamuntu で。再起動は要らない)

develop に入ったあとに流す。詳しくは docs/ubuntu-server.md の「GPU のクロックの上限の固定」。

```bash
cd ~/.config/nix-config && git pull --ff-only
scripts/install-gpu-power-limit-ubuntu.sh --print   # 見るだけ
scripts/install-gpu-power-limit-ubuntu.sh           # sudo。その場で入る
nvidia-smi --query-gpu=clocks.max.graphics,clocks.gr --format=csv
nvidia-smi --query-gpu=clocks.gr,power.draw --format=csv -l 1   # 学習中に clocks.gr が 1695 を超えないこと
```

外すときは、env の `GPU_CLOCK_LOCK_MHZ` を空にして流し直し、`sudo nvidia-smi -rgc` を流す(再起動でも外れる)。

## 確かめていないこと

- インストーラの sudo の道(…
