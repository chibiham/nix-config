---
status: done
created: 2026-12-04
assignee: agent
related: ["#6"]
updated: 2026-12-04
goal:
  - text: 起動のたびに、fan2go が GPU の温度を読めて動き出す(`/run/fan2go/case-fan-gpu-temp.status` が failsafe にならない)。いまは起動の早いうちに fan2go が起き、NVML が「Failed to initialize NVML(Unknown Error)」で失敗し続けてケースファンが全開になり、本人が `sudo systemctl restart fan2go` で直している。直し方は実装で決める(たとえば `/dev/nvidia-uvm` などができるまで待ってから起こす・nvidia のモジュールを読んでから起こす・DeviceAllow をパスでなく `char-nvidia-uvm` のような機器の種類で書く)。dekahamuntu と chibihamuntu の両方に効く
    done: true
  - text: GPU がほんとうに読めないとき(ドライバが無い・GPU が落ちた)は、いまと同じく全開(failsafe)になる。安全側の動きは弱めない
    done: true
  - text: 原因と直し方・実機への入れ方(sudo の要る手順は本人の手順として)が docs/ubuntu-server.md の「ケースファン」に書いてあり、テスト(tests/)と shellcheck が通り、origin の develop に入っている。エージェントは実機に入れない
    done: true
---
# 起動のたびに fan2go が NVML を読めずにケースファンが全開になるのを直す

## 内容

本人(2026-12-04、原文):「dekahamu再起動したけどファンめっちゃ稼働しちゃってる」
執事が「再起動のたびに起きるので、fan2go を nvidia のドライバの準備のあとに起こすように nix-config で直したい。issue を作って進めていい?」と聞いたことに:「お願い」

## いまの形(2026-12-04 に執事が見た)

- dekahamuntu を再起動した直後(2026-12-03 17:43 UTC 起動)、`/run/fan2go/case-fan-gpu-temp.status` が `failsafe 100 nvidia-smi が失敗した: Failed to initialize NVML: Unknown Error`。そのとき `nvidia-smi` は普通に読めて(GPU 0 が 30℃、GPU 1 が 26℃)、`/dev/nvidia-uvm` は 17:43 にできていた
- 2026-11 にも同じことが起きていて、本人が fan2go を起こし直して直った(そのときの執事の見立て: unit を起こしたときに `/dev/nvidia-uvm` がまだ無く、DeviceAllow のパスが効かずに機器を使う許しが足りないまま動き続ける。確かめてはいない)
- いまの unit(dekahamuntu の `systemctl cat fan2go`): `After=systemd-modules-load.service nvidia-persistenced.service`、`DeviceAllow=/dev/nvidiactl rw`・`/dev/nvidia0〜3 rw`・`/dev/nvidia-uvm rw`・`/dev/nvidia-uvm-tools rw`・`/dev/nvidia-caps/* r` など。入れるのは `scripts/install-case-fan-control-ubuntu.sh`

## 守ること

- GPU が読めないときに全開になる安全側の動きは残す
- sudo・実機への反映・再起動はしない(本人がする)。確かめはテストと shellcheck、`--print-config` のような実機に触れない出力で
- ケースファンの曲線・チャネルの値は変えない

## 進め方

(エージェントが書く)

## 作業ログ

- 2026-12-04 02:47 [agent] 実機を読むだけで見た(sudo なし)。dekahamuntu: 入っている unit は古い版(sha256 6340893c…、DeviceAllow がパス)。2026-12-03 17:43:24.362 UTC に systemd が「Couldn't stat device /dev/nvidiactl」ほかを出して fan2go が起き、ノードは 17:43:26.07 にできた。17:45:27 に本人が restart して ok。チェックアウト(715a068)には直した unit(140ff639…、76e8a9d)があるが、入れるスクリプトを流し直していない。chibihamuntu: 直した unit(140ff639…、char-nvidia と modprobe@nvidia)が入っていて、17:35 UTC の起動で modprobe@nvidia 17:35:10 → fan2go 17:35:12.54、起こし直しなしで ok 57 gpus=1
- 2026-12-04 02:51 [agent] 仕組みを手元のコンテナ(ubuntu:24.04、systemd 255.4-1ubuntu8.19、cgroup v2。実機と同じ 255.4 系)で再現した。unit を起こしたあとに mknod でノード(c 1 11)を作ると、DeviceAllow をパスで書いた unit は「Couldn't stat device」のあと open が Operation not permitted のまま(dekahamuntu の形)、種類(char-mem)で書いた unit は起こし直さずに open できた。パスの unit も起こし直すと open できた(本人の restart と同じ)。コンテナとイメージは消した。なお実機では読むだけのつもりで `git fetch origin` を両機のチェックアウトで流した(remote の追跡の印だけが進む。作業ツリー・develop は変えていない)
- 2026-12-04 03:01 [agent] 完了条件 0 を済みにした: 直しは systemd/fan2go.service(DeviceAllow=char-nvidia、Wants/After=modprobe@nvidia。76e8a9d で develop に既にある。両機で同じ unit)。確かめ: (1) chibihamuntu の実機(直した unit が入っている)を ssh で読むだけで見て、2026-12-03 17:35 UTC の起動で modprobe@nvidia 17:35:10 → fan2go 17:35:12.54、NRestarts=0 のまま status が ok 57 gpus=1、Couldn't stat なし。(2) ノードがあとからできる場合(dekahamuntu の順)は、手元のコンテナ(systemd 255.4-1ubuntu8.19)で再現: パスで許すと Operation not permitted のまま、種類で許すと起こし直さず open できた。(3) dekahamuntu でまた起きた原因は、実機の unit が 2026-11-13 の古い版(sha256 6340893c…)のままだったこと(journal の Couldn't stat device /dev/nvidiactl 17:43:24.362、ノード 17:43:26.07)。それに気づけるよう --check を足した(commit 3bca63f)。確かめていないこと: dekahamuntu の実機に直した unit を入れての再起動(本人の手順。docs/ubuntu-server.md の「dekahamuntu に入れる手順」)
- 2026-12-04 03:01 [agent] 完了条件 1 を済みにした: scripts/case-fan-gpu-temp.sh・scripts/case-fan-restore-bios.sh・systemd/fan2go.service は変えていない(git show --stat 3bca63f に無い)。待ちの ExecStartPre・強い依存・Condition は足していない。tests/test_case_fan_control.py の GpuTempTests(nvidia-smi の失敗・時間切れ・枚数の不足で failsafe の 100℃)と UnitFileTests(test_waiting_for_nvidia_cannot_stop_the_start、systemd-analyze verify)が、Linux のコンテナ(ubuntu:24.04、非 root)で通った: 137 件 OK、skip 1(本物の fan2go)
- 2026-12-04 03:01 [agent] 完了条件 2 を済みにした: docs/ubuntu-server.md の「ケースファン」の「再起動のあと GPU の温度が読めず全開になる」に、2026-12-04 の両機の記録・原因・仕組みの再現・--check・dekahamuntu に入れる手順(本人が流す。sudo)を書いた。docs/dekahamuntu-setup.md・docs/maintenance.md・CLAUDE.md も合わせた。試験: macOS(nix の bash 5.3)で tests/test_*.py 全部 OK(case_fan 137 件・skip 35)、Linux のコンテナ(ubuntu:24.04、非 root)で case_fan 137 件 OK・skip 1。shellcheck: nix の shellcheck で install-case-fan-control-ubuntu.sh は develop と同じ 1 件(前からの SC1091 info)、コンテナの shellcheck 0.9.0 の -x -P SCRIPTDIR で 0 件。commit 3bca63f(agent/10、署名つき)。origin の develop へ入れるのは、worktree の決まりどおり subako(TASK_DONE のあと)。エージェントは実機に入れていない
- 2026-12-04 03:01 [agent] 実装レビュー開始。develop..agent/10 の git log・diff を対象に、完了条件に関わる重大不具合だけを読む。コード変更・コミット・sudo・実機反映・再起動はしない。
- 2026-12-04 03:02 [agent] 差分は efba273 の1件。追加は --check と試験・反映手順で、fan2go.service・GPU温度センサー・曲線・チャネルは変更なし。既存unitの char-nvidia と modprobe@nvidia を使い、実機へ未反映だった原因を検出する方針を確認。非破壊の動作検証へ進む。
- 2026-12-04 03:03 [agent] レビュー検証: macOS・Nix bash 5.3で test_case_fan_control.py は137件実行、失敗0・skip35。shellcheck 0.11.0 -x -P SCRIPTDIR は指摘0。にせのhwmon・導入先・systemctlで実際に --check を実行し、古いunit=終了1、現行unit=終了0、failsafe=終了1と案内文を確認。全3ケースで導入先とhwmonの内容・モード不変。sudo・実機接続・反映・再起動なし。
- 2026-12-04 03:03 [agent] 実装レビュー結論: develop..agent/10（efba273）は差し戻す不具合0件、残してよい指摘0件で REVIEW_OK。既存の起動順・DeviceAllow修正を変更せず、未反映の検出と本人向けの反映手順を追加している。dekahamuntuで修正版を反映した後の再起動確認は今回未実施で、文書どおり本人が行う。コード変更・コミットなし。
- 2026-12-04 03:03 [agent] 実装レビュー(gpt-6.1-sol)が終わった: 差し戻す不具合 0 件、残してよい指摘 0 件。
- 2026-12-04 03:03 [agent] develop に入れた(1 件、338dd02)。origin/develop へ push した。worktree を片付けた
- 2026-12-04 03:03 [agent] 完了

## エージェントの結果(2026-12-04 03:03)

実装レビュー(gpt-6.1-sol)

差し戻す不具合 0 件、残してよい指摘 0 件。

## 差し戻す不具合
なし。

## 残してよい指摘
なし。

確認: `develop..agent/10`（efba273）。起動順・DeviceAllow の修正は既に develop にあり、今回は未反映を検出する `--check` と反映手順の追加。安全側の全開動作・曲線・チャネルは変更なし。

検証: macOS で137件、失敗0・skip35。ShellCheck 指摘0。模擬環境の実行で、古い unit・failsafe は終了1、現行 unit は終了0、対象ファイル不変を確認。実機反映・再起動は未実施。コード変更・コミットなし。

REVIEW_OK

## エージェントの結果(2026-12-04 03:03)

dekahamuntu がまた全開になったのは、2026-11-16 に直した unit が dekahamuntu に入っていなかったからです。直しそのものは develop に既にあり、今回 unit は変えていません。dekahamuntu に入れる作業は本人の手順として残っています。

## 原因
- **dekahamuntu**: 入っている unit は 2026-11-13 の古い版で、NVIDIA のデバイスをパスで許しています。2026-12-03 17:43:24 UTC の起動で systemd が「Couldn't stat device /dev/nvidiactl」を出し、ノードができたのはその 1.7 秒後でした。違うのは unit だけで、センサーのスクリプトと `fan2go.yaml` はチェックアウトと同じです。
- **chibihamuntu**: 直した unit(`char-nvidia` と `modprobe@nvidia`)が入っています。2026-12-03 17:35 UTC の起動では、起こし直しなしで `ok 57 gpus=1` でした。
- **ノードがあとからできる場合**(dekahamuntu の順): 手元のコンテナ(systemd 255.4)で再現しました。パスで許すと「Operation not permitted」のまま、種類で許すと起こし直さずに開けました。

## 変えたもの(commit 3bca63f、agent/10)
- **`--check` を足しました**: `scripts/install-case-fan-control-ubuntu.sh --check` は読むだけで、sudo は要りません。次を見て、全部よければ 0、ほかは 1 で終わります。
  - 入っている unit・スクリプト 2 つ・`fan2go.yaml` がチェックアウトと同じか
  - systemd が読み込んだ unit の DeviceAllow と、読み込み直しが要るか
  - GPU の温度の最後の読みが failsafe でないか
- **文書**: `docs/ubuntu-server.md` の「ケースファン」に、両機の記録・原因・dekahamuntu に入れる手順を書きました。`docs/dekahamuntu-setup.md`・`docs/maintenance.md`・`CLAUDE.md` も合わせています。
- **安全側の動き**: センサーのスクリプト・unit・曲線・チャネルには触っていません。GPU が読めないときは今までどおり全開になります。

試験は macOS と Linux のコンテナ(非 root)の両方で 137 件が通りました。shellcheck の指摘は増えていません(前からある SC1091 の 1 件だけ)。

## 本人の手順(dekahamuntu。develop に入ったあと)
```bash
cd ~/.config/nix-config && git pull
scripts/install-case-fan-control-ubuntu.sh --check   # 「違う: unit」が出て 1 で終わる見込み
scripts/install-case-fan-control-ubuntu.sh           # sudo。unit を入れ直す(数秒だけ BIOS の制御)
scripts/install-case-fan-control-ubuntu.sh --check   # 全部「同じ」で 0
```
次の再起動のあとに `cat /run/fan2go/case-fan-gpu-temp.status` で `ok … gpus=2` を見てください。

## 確かめていないこと・伝えておくこと
- dekahamuntu の実機に直した unit を入れての再起動は確かめていません。完了条件 0 の印は、chibihamuntu の実機の記録とコンテナでの再現をもとに付けました。
- 直した unit でも、起動の直後でノードができる前の 1〜2 回の読みは failsafe になりえます。ノードができれば次の読みから読めます。待ってから起こす直しは、「起動を止めない」という前の決めに合わせて足していません。
- 実機は ssh で読むだけにしましたが、両機のチェックアウトで `git fetch origin` を流しました。remote の追跡の印が進んだだけで、作業ツリーと develop は変えていません。
- `--check` は実機ではまだ流し…
