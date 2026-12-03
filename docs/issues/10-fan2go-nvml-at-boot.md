---
status: doing
created: 2026-12-04
assignee: agent
related: ["#6"]
goal:
  - text: 起動のたびに、fan2go が GPU の温度を読めて動き出す(`/run/fan2go/case-fan-gpu-temp.status` が failsafe にならない)。いまは起動の早いうちに fan2go が起き、NVML が「Failed to initialize NVML(Unknown Error)」で失敗し続けてケースファンが全開になり、本人が `sudo systemctl restart fan2go` で直している。直し方は実装で決める(たとえば `/dev/nvidia-uvm` などができるまで待ってから起こす・nvidia のモジュールを読んでから起こす・DeviceAllow をパスでなく `char-nvidia-uvm` のような機器の種類で書く)。dekahamuntu と chibihamuntu の両方に効く
    done: false
  - text: GPU がほんとうに読めないとき(ドライバが無い・GPU が落ちた)は、いまと同じく全開(failsafe)になる。安全側の動きは弱めない
    done: false
  - text: 原因と直し方・実機への入れ方(sudo の要る手順は本人の手順として)が docs/ubuntu-server.md の「ケースファン」に書いてあり、テスト(tests/)と shellcheck が通り、origin の develop に入っている。エージェントは実機に入れない
    done: false
updated: 2026-12-04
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
