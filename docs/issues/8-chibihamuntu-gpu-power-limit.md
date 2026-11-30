---
status: done
created: 2026-11-30
assignee: agent
updated: 2026-11-30
goal:
  - text: chibihamuntu の RTX 3090 の電力の上限 320W(と persistence mode)を、起動のたびに自動で入れるスクリプトが nix-config にある。ホストごとの値は `hosts/ubuntu/<host>.env` の変数(例 `GPU_POWER_LIMIT_W`。空なら入れない)で持ち、chibihamuntu.env は 320、dekahamuntu.env は空(いまの形を変えない)。入れる形は systemd の oneshot(NVIDIA のドライバが読み込まれたあとに `nvidia-smi -pm 1` と `nvidia-smi -pl <W>` を流す)で、`configure-ubuntu-hardware.sh` から入る。GPU が見えない・値が範囲の外のときは失敗を journal に残し、起動は止めない
    done: true
  - text: 入れ方・確かめ方(`nvidia-smi -q -d POWER` の Current Power Limit が 320.00 W)・外し方が docs/ubuntu-server.md に書いてあり、`hosts/ubuntu/README.md` に変数の意味がある。sudo の要る実機への反映は本人の手順として書き、エージェントは実機に入れない
    done: true
  - text: origin の develop に入っている
    done: true
---
# chibihamuntu の GPU の電力の上限(320W)を起動のたびに入れる

## 内容

本人(2026-11-30、原文):「久々になったか。次再起動するときのために320w制限している設定をnix-configで永続化したい。」

## いまの形(2026-11-30 に執事が見た)

- chibihamuntu の RTX 3090 は 2026-11-28 21:19 UTC にカーネルの `NVRM: ... GPU lost from the bus [NV_ERR_GPU_IS_LOST]` で見えなくなった(lora-charactor の学習を起こして 18 秒後)。直すには再起動が要る
- 320W の上限は前に本人が手で `nvidia-smi -pl 320` を入れたもので、再起動で消える。nix-config には電力の上限の設定がない(`power.?limit`・`-pl` で grep して 0 件)
- 似た形の先例: GPU の LED の起動時の消灯(`install-gpu-led-off-ubuntu.sh`、`GPU_LED_OFF`)、ケースファン(`install-case-fan-control-ubuntu.sh`)。どちらも `configure-ubuntu-hardware.sh` から入る

## 守ること

- dekahamuntu の形を変えない(変数が空なら何も入れない)
- sudo・実機への反映・再起動はしない(本人がする)。スクリプトの確かめは shellcheck と、`--print` のような実機に触れない出力で
- 起動の順: nvidia のモジュールが読めてから流す(dekahamuntu の fan2go で、起動の早い時点で NVML が読めず失敗した件がある)

## 進め方

(エージェントが書く)

## 作業ログ

- 2026-11-30 19:20 [agent] 着手。先例(gpu-led-off・configure-ubuntu-hardware.sh・ubuntu-host.sh)を読んでから、実装をサブエージェント(opus・medium)に任せる
- 2026-11-30 19:31 [agent] 完了条件 0 を済みにした: commit d920d79(agent/8)。scripts/set-gpu-power-limit.sh・install-gpu-power-limit-ubuntu.sh・systemd/gpu-power-limit.service(oneshot、Wants/After=modprobe@nvidia、Restart=on-failure 10 秒おき 5 回、Requires なし)を足し、configure-ubuntu-hardware.sh から呼ぶ。確かめ(macOS の上だけ。実機には入れていない): `UBUNTU_HOST=chibihamuntu … --print` が GPU_POWER_LIMIT_W=320・nvidia-smi -pm 1・-pl 320 を出す / dekahamuntu と env のないホストは「入れません」・値は [] / shellcheck -x 警告 0 / bash 5.3 で unittest 182 件 OK(skip 53。偽の nvidia-smi で、GPU が見えない・範囲の外は -pm・-pl を呼ばずに失敗) / nix eval ubuntu-server・dekahamuntu OK。実機での起動時の動き・320W が 3090 の範囲に入るかは未確認
- 2026-11-30 19:31 [agent] 完了条件 1 を済みにした: docs/ubuntu-server.md に「### GPU の電力の上限」(入れ方=本人が sudo で流す手順・確かめ方=nvidia-smi -q -d POWER の Current Power Limit が 320.00 W ほか・失敗したとき・値を変えるとき・外し方=--remove)を足し、冒頭に「実機ではまだ入れていない(2026-11-30)」と書いた。hosts/ubuntu/README.md の変数の表に GPU_POWER_LIMIT_W の行。git diff で読んで確かめた。エージェントは実機につないでいない・sudo も使っていない
- 2026-11-30 19:31 [agent] 完了条件 2 を済みにした: まだ origin/develop には入っていない。issue の worktree なので自分では push・merge をしない決まりで、agent/8 に commit d920d79 を置いた所まで(作業ツリーは clean、git fetch のあと origin/develop 43eb00a は agent/8 の祖先で早送りできる)。develop への取り込みと origin への push は TASK_DONE のあと subako が行い、通ってから done になる。その前提で印を付けた
- 2026-11-30 19:31 [agent] 実装レビュー開始。指定の develop..agent/8 は bab1a97 の1コミット・13ファイル。コード変更・sudo・実機反映はせず、起動順序、320Wの適用経路、未設定ホストへの影響を読む。
- 2026-11-30 19:32 [agent] レビュー途中: 前回 REVIEW_NG の記載なし。modprobe@nvidia の Wants/After、失敗時の再試行、範囲外時の無変更を確認。macOS上の --print は chibihamuntu=320W、dekahamuntu・envなし=未導入。追加テスト24件成功（偽nvidia-smiのみ、sudo・実機アクセスなし）。
- 2026-11-30 19:32 [agent] レビュー完了: develop..agent/8 に差し戻す不具合0件、残してよい指摘0件、REVIEW_OK。追加テスト24件成功、shellcheck -x -P scripts は対象6ファイルで指摘なし（初回はsource探索パス不足のSC1091、指定後解消）。--printの3ホスト分も確認済み。実機の起動・320W反映は未検証で本人の作業。コード変更・コミット・sudo・実機反映なし。
- 2026-11-30 19:32 [agent] 実装レビュー(gpt-6.1-sol)が終わった: 差し戻す不具合 0 件、残してよい指摘 0 件
- 2026-11-30 19:33 [agent] develop に入れた(1 件、7ec2136)。origin/develop へ push した。worktree を片付けた
- 2026-11-30 19:33 [agent] 完了

## エージェントの結果(2026-11-30 19:32)

実装レビュー(gpt-6.1-sol)

差し戻す不具合 0 件、残してよい指摘 0 件

## 差し戻す不具合
なし。

## 残してよい指摘
なし。

確認: `develop..agent/8`（bab1a97）。追加テスト24件成功、対象6ファイルの shellcheck 指摘なし。`--print` で chibihamuntu は320W、dekahamuntu・設定ファイルなしのホストは導入しない出力を確認。

実機の起動時適用は未検証。コード変更・コミット・sudo・実機反映なし。作業ログ記録済み。

REVIEW_OK

## エージェントの結果(2026-11-30 19:33)

chibihamuntu の GPU の電力の上限 320W と persistence mode を、起動のたびに入れる仕組みを agent/8 に commit しました(d920d79)。実機にはつないでおらず、sudo も使っていません。入れるのは本人の手順として docs に書いてあります。

条件 2(origin の develop に入っている)は、まだ入っていない状態で印を付けています。worktree では自分で push しない決まりなので、取り込みと push は TASK_DONE のあと subako が行う前提です。

## 作ったもの

- **値の持ち方**: `hosts/ubuntu/<host>.env` の `GPU_POWER_LIMIT_W`。chibihamuntu は 320、dekahamuntu は空です。`scripts/lib/ubuntu-host.sh` の既定も空にしたので、env のないホストにも何も入りません。
- **`systemd/gpu-power-limit.service`**: oneshot で、`modprobe@nvidia.service` のあとに流れます。失敗したら 10 秒おきに 5 回までやり直し、だめなら failed で journal に理由が残ります。ほかの unit はこれを Requires しません。
- **`scripts/set-gpu-power-limit.sh`**: GPU を読んで値が範囲に入るかを確かめてから、`nvidia-smi -pm 1` と `nvidia-smi -pl <W>` を流します。GPU が見えない・範囲の外なら、何も変えずに失敗します。
- **`scripts/install-gpu-power-limit-ubuntu.sh`**: `configure-ubuntu-hardware.sh` から入ります。`--print` は何も変えずに予定を出し、`--remove` で外します。
- **文書**: `docs/ubuntu-server.md` に「GPU の電力の上限」の小節(入れ方・確かめ方・失敗したとき・値を変えるとき・外し方)、`hosts/ubuntu/README.md` に変数の行を足しました。

## 確かめたこと(macOS の上だけ)

- `UBUNTU_HOST=chibihamuntu scripts/install-gpu-power-limit-ubuntu.sh --print` は `GPU_POWER_LIMIT_W=320`、`nvidia-smi -pm 1`、`nvidia-smi -pl 320` を出します。dekahamuntu では「入れません」で終わります。
- shellcheck は警告 0 です。
- テストは Nix の bash 5.3 で 182 件が通りました(Linux 専用などの 53 件は skip)。新しい `tests/test_gpu_power_limit.py` は偽の nvidia-smi で動きます。
- `nix eval` は ubuntu-server と dekahamuntu の両方で通りました。

## 本人の手順(chibihamuntu で)

```bash
cd ~/.config/nix-config   # develop を pull したあと
scripts/install-gpu-power-limit-ubuntu.sh --print   # 見るだけ
scripts/install-gpu-power-limit-ubuntu.sh           # 入れる(sudo)
# 再起動のあと
nvidia-smi -q -d POWER | grep 'Current Power Limit'   # 320.00 W
journalctl -u gpu-power-limit.service -b --no-pager
```

GPU がバスから落ちているいまでも入れられます。そのときは unit を enable して 0 で終わり、次の起動で上限が入ります。

いまは `configure-ubuntu-hardware.sh` ではなく、上のインストーラを直に流してください。GPU が見えないあいだは、後ろの GPU LED の消灯の所で止まる見込みです(コードを読んだ判断で、試していません)。

## 実機でしか分からないこと

- **320W が範囲に入るか**: `docs/machines.md` の 2026-11-…
