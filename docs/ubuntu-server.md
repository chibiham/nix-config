# Ubuntu Serverセットアップ

ComfyUI専用機では、CLI環境をNix/Home Manager、OSサービスをapt/systemdで管理する。
NVIDIAドライバ、CUDA、ComfyUIはGPU装着後に追加する。

## ホスト

| ホスト | 構成 | Home Manager | スクリプトの設定 |
|---|---|---|---|
| chibihamuntu | Intel Core i7-13700KF / RTX 3090 24GB ×1 / DDR4 64GB | `$USER@ubuntu-server` | `hosts/ubuntu/chibihamuntu.env` |
| dekahamuntu | AMD Ryzen 7 9700X / RTX 5060 Ti 16GB ×2 / DDR5 64GB | `$USER@dekahamuntu` | `hosts/ubuntu/dekahamuntu.env` |

部品・仕様の正は [machines.md](machines.md)。この表は要約。

`scripts/*-ubuntu.sh` はホスト名（`hostname -s`）から `hosts/ubuntu/<ホスト名>.env` を読み、GPUの割り当て・ドライバの条件・LEDの対象などを決める（変数は `hosts/ubuntu/README.md`、決定は [ADR 0002](adr/0002-ubuntu機ごとの設定.md)）。
ファイルのないホストでは chibihamuntu と同じ既定で動く。ただし `bootstrap-ubuntu.sh` はファイルがないと止まる。
以下の手順は chibihamuntu を例に書いている。dekahamuntu は最初から [dekahamuntu-setup.md](dekahamuntu-setup.md) に従う（第1段・第2段の順と、Blackwell・AMD・2枚のGPUの違い）。

## 初回セットアップ

Ubuntuへログインし、HTTPSでこのリポジトリを取得する。

```bash
sudo apt-get update
sudo apt-get install -y git curl
git clone https://github.com/chibiham/nix-config.git ~/.config/nix-config
```

Nixを導入して一度ログインし直す。

```bash
curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix | sh -s -- install
```

その後、Ubuntu用bootstrapを実行する。Home Managerの対象（`$USER@ubuntu-server` など）とVaultはホストの設定から決まる。

```bash
~/.config/nix-config/scripts/bootstrap-ubuntu.sh
~/.config/nix-config/scripts/install-tailscale-ubuntu.sh
```

前提として、共通のマシン鍵`~/.ssh/id_ed25519`を本人がMacから写しておく（次の章）。bootstrapは鍵がなくても通るが、鍵がないとそのあとの署名つきのcommitと、自分のリポジトリのpull・pushが通らない。

## GitHubの鍵（共通のマシン鍵）

Ubuntu機の前提。どのUbuntu機でもここが正で、[dekahamuntu-setup.md](dekahamuntu-setup.md)からも参照する。

### 何が要るか

共通のマシン鍵`~/.ssh/id_ed25519`（と`~/.ssh/id_ed25519.pub`）。gitの設定は全機共通（`home/common.nix`）で、この1本を次の3つに使う:

| 用途 | 設定 | 鍵がないと |
|---|---|---|
| GitHubの認証 | `~/.ssh/config`の`Host github.com`が`IdentityFile ~/.ssh/id_ed25519`（`IdentitiesOnly yes`、`IdentityAgent none`） | `git@github.com:`へのclone・pull・pushが通らない |
| 自分のリポジトリのpull・push | `home/linux.nix`の`url."git@github.com:chibiham/".insteadOf = "https://github.com/chibiham/"`。httpsでcloneした`chibiham/*`も、gitの通信はSSH（この鍵）になる | `~/.config/nix-config`・`~/ai`などの`git pull`・`git push`・`git fetch`が通らない（`gh auth login`のhttpsの認証では代わりにならない） |
| commit・tagの署名 | `commit.gpgsign = true`・`tag.gpgsign = true`、`gpg.format = ssh`、`user.signingkey = ~/.ssh/id_ed25519` | 署名できず、commitが止まる |

`id_ed25519.pub`はNixが置かない（Macは`bootstrap.sh`が秘密鍵から作る）。`authorized_keys`への公開鍵の追記と、`id_ed25519`があるときの`chmod 600`は`home-manager switch`がする（`home/common.nix`の`setupAuthorizedKeys`）。

### どう置くか（本人が行う）

鍵の正本は1Passwordの`op://MyMachine/chibiham_machine_key`。Ubuntu機のService Accountはその機械専用のVault（`chibihamuntu`・`dekahamuntu`）しか読めないので、Ubuntu機の上で`op read`しても取れない。**鍵を持っている機械（Mac）から写す。** 秘密鍵を動かす操作なので本人が行う（エージェントはしない）。

```bash
# Macで（<ホスト> は dekahamuntu など。Tailscaleの前ならLANのIP）
ssh <ホスト> 'mkdir -p ~/.ssh && chmod 700 ~/.ssh'
scp ~/.ssh/id_ed25519 <ホスト>:.ssh/id_ed25519

# Ubuntu機で
chmod 600 ~/.ssh/id_ed25519
ssh-keygen -y -f ~/.ssh/id_ed25519 > ~/.ssh/id_ed25519.pub
```

秘密鍵の中身は表示しない・ほかの場所へ写さない。

### いつやるか

`bootstrap-ubuntu.sh`はGitHubにつながない（最初のcloneは公開リポジトリをhttpsで取るので、鍵は要らない。bootstrapの中の`home-manager switch`・`update-secrets`・mise・各CLIの導入も鍵を使わない）。鍵がなくても、bootstrapとswitchは通る。

ただし、switchのあとは`url.insteadOf`が効くので、`~/.config/nix-config`の`git pull`もSSHになる。鍵がないと、ここで止まる。なので:

- 置くのはbootstrapの前でもあとでもよい。**遅くとも、switchのあとの最初の`git pull`・`~/ai`のclone・commitの前**に置く
- 迷ったら、OSを入れてMacから入れるようになったら（cloneの前後）すぐ置く。そのあとのswitchが`chmod 600`をかけ直す
- 下の「置いたあとの確かめ」は、switchのあと（`~/.ssh/config`と`allowed_signers`が入ってから）に流す

`gh auth login`（https）は、ghのコマンド（issue・PR・API、`gh repo clone`の名前の解決）に使う。自分のリポジトリのgitの通信（clone・pull・push）は`url.insteadOf`でSSHになり、ghのhttpsの認証は使われない（`gh repo clone chibiham/...`も、中で走るgitはSSHになる）。

### GitHubへの登録

この鍵の公開鍵が、GitHubの本人のアカウントに**認証用（Authentication key）と署名用（Signing key）の両方**で登録されていること。共通の鍵なので登録済みのはず（認証用は、Macからの`ssh -T git@github.com`が通るので登録されている。2026-11-16。署名用はGitHubの側では確かめていない）。鍵を作り直したときや、通らないときに確かめる:

```bash
ssh -T git@github.com    # 「Hi chibiham! You've successfully authenticated ...」（終了コードは1でよい）。認証用の登録の確かめ
gh ssh-key list          # 一覧のKEYが home/common.nix の machinePubKey と同じ行があること
```

- `gh ssh-key list`はgh 2.93.0で、認証用と署名用の両方を取りに行く（helpには列の説明がない。バイナリの中に`user/keys`と`user/ssh_signing_keys`の両方がある）。種類の列で、同じ鍵が`authentication`と`signing`の2行あるかを見る見込み（実際の出力では確かめていない）。権限が足りないと言われたら、ghが出す指示どおりに`gh auth refresh`でスコープを足す
- 確かめられないときは、GitHubの設定画面（Settings > SSH and GPG keys。「Authentication keys」と「Signing keys」の2つの欄）で見る
- 署名用の登録がないと、commitの署名はできてもGitHubの画面で「Verified」にならない。足すなら本人が`gh ssh-key add ~/.ssh/id_ed25519.pub --type signing`（認証用は`--type authentication`、既定）か設定画面で

公開鍵と指紋（`home/common.nix`の`machinePubKey`と同じもの）:

```
ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIB0sBTSjm9KmyYVGjT5FPImrH3izZtM/FegoEPE+bxw/
SHA256:RD+wnU93j6cCT4AEoO5BH0/WGzioZuElWeeVmhcAnXU
```

### 置いたあとの確かめ

switchのあと（読むだけ）:

```bash
ssh-keygen -lf ~/.ssh/id_ed25519.pub      # SHA256:RD+wnU93j6cCT4AEoO5BH0/WGzioZuElWeeVmhcAnXU（Macと同じ）
ssh -T git@github.com                     # Hi chibiham! ...
git -C ~/.config/nix-config fetch         # 通ること（url.insteadOf でSSHになっている）
git config --get-regexp '^url\.'          # url.git@github.com:chibiham/.insteadof https://github.com/chibiham/
```

commitしたあと（署名）:

```bash
git log --format='%G? %GK' -1             # 「G SHA256:RD+wnU…」（G = 正しい署名で、allowed_signers に載った鍵）
git log --show-signature -1               # Good "git" signature for ryuto.chiba@chibiham.com ...
```

2026-11-16の実機: chibihamuntuは前から同じ鍵（Macと指紋が同じ）。dekahamuntuは鍵がなく、`~/ai`でcommitしようとして署名できなかったので、本人がMacから写した（2026-11-16。いまは署名つきのcommitができている）。

### 共通の鍵の注意

1本の鍵を全機に置くので、どれか1台から漏れると全機・GitHubの認証と署名の全部に効く（漏れたら、GitHubの登録を外して鍵を作り直し、全機に置き直す）。機械ごとの鍵に分ける道もあるが、いまの方針は1本（`CLAUDE.md`の設計方針）。

## シークレット（1Password）

Mac用の`MyMachine` Vaultは使わず、このマシン専用の`chibihamuntu` Vaultを参照する。
1Passwordで`chibihamuntu` Vaultだけを読めるService Accountを作り、そのトークンを
`bootstrap-ubuntu.sh`の入力に渡す（`~/.secrets/.env`に保存され、`update-secrets`まで実行される）。

参照するアイテムは`home/linux.nix`の`env.tpl`で管理する。追加する手順は次のとおり:

1. `chibihamuntu` Vaultにアイテムを作る（例: `CIVITAI_TOKEN`、credentialフィールド）
2. `home/linux.nix`の`env.tpl`に`op://chibihamuntu/<アイテム>/credential`を追記してswitchする
3. `update-secrets`を実行する（`op inject`は参照先が1つでも欠けると全体が失敗するため、先にアイテムを作っておく）

1台だけに要るシークレットは、`env.tpl`に直接書かず、そのホストの`home/hosts/<ホスト>.nix`の`chibiham.ubuntu.opExtraSecrets`にアイテム名を足す（環境変数名はアイテム名と同じ、credentialフィールド。ほかのホストの`op inject`を欠けたアイテムで落とさないため）。
いまは chibihamuntu（`home/hosts/chibihamuntu.nix`）と dekahamuntu（`home/hosts/dekahamuntu.nix`）がどちらも `OPENROUTER_API_KEY` を足している。

`.env.secrets` はシェル（zshrc）が読むだけで、systemd の常駐には届かない。ComfyUI に渡すものは下の「ComfyUI にシークレットを渡す（COMFY_SECRET_ENV）」。

既存環境でトークンだけ設定する場合:

```bash
echo 'export OP_SERVICE_ACCOUNT_TOKEN="ops_..."' >> ~/.secrets/.env && chmod 600 ~/.secrets/.env
update-secrets
```

## Claude Code

`bootstrap-ubuntu.sh`で[公式ネイティブインストーラ](https://code.claude.com/docs/en/quickstart)を使い、
Claude Codeを`~/.local/bin/claude`へ導入する。PATHはHome Managerで設定済み。
既存のUbuntu環境へClaude Codeだけを追加する場合:

```bash
curl -fsSL https://claude.ai/install.sh | bash
~/.local/bin/claude --version
claude
```

初回起動時は表示される案内に従って認証する。

## NVIDIAドライバ

GPUを装着した後、Ubuntuが推奨するドライバを導入する。

```bash
~/.config/nix-config/scripts/install-nvidia-driver-ubuntu.sh
sudo reboot
```

再起動後にGPU名、VRAM、ドライバを確認する。

```bash
nvidia-smi
nvidia-smi --query-gpu=name,memory.total,driver_version --format=csv
```

スクリプトは既にドライバが正常動作していれば何も変更せず終了する。ドライバの導入後も自動では再起動しない。Secure Bootが有効な環境でMOK登録画面が出た場合は、再起動時に画面の指示に従う。

CUDA Toolkitはこの段階では導入しない。ComfyUI/PyTorchが必要とするCUDA runtimeは、ComfyUI専用Python環境で管理する。管理境界を決めた理由は [ADR 0001](adr/0001-ubuntu-serverの管理境界.md) を参照。

## HWEカーネル・GPU LED・RAPL

HWEカーネルの追加、GPUの電力の上限・クロックの上限の固定（ホストの設定の `GPU_POWER_LIMIT_W` か `GPU_CLOCK_LOCK_MHZ` が空でなければ）、GPU LEDの起動時消灯、RAPL（CPU消費電力）の読み取り権限（ホストの設定が `CASE_FAN_CONTROL=1` ならケースファンの制御も）をまとめて反映する:

```bash
~/.config/nix-config/scripts/configure-ubuntu-hardware.sh
```

sudo認証が必要。スクリプトは再実行可能で、OSの再起動やNVIDIAドライバの再ロードは行わない。
LEDはその場で消灯し、カーネルの切り替えは次回の手動再起動時になる。
カーネル・OSサービスはこのリポジトリのスクリプトからapt/systemdで管理し、
`home-manager switch`のactivationには含めない。

### カーネル更新の前に

カーネルが上がっても、同じ版の `linux-modules-nvidia-<世代>-open` が入らないと、再起動後にGPUが見えなくなる
（2026-10-23のchibihamuntu。メタパッケージ `linux-modules-nvidia-595-open-generic-hwe-24.04` が古い版のまま止まっていた）。
`apt full-upgrade` の前と、再起動の前に確かめる。読むだけで、何も変えない:

```bash
sudo apt-get update
~/.config/nix-config/scripts/check-nvidia-kernel-modules-ubuntu.sh
```

導入済みの各カーネル、メタパッケージ（`linux-image-generic-hwe-24.04` と `linux-modules-nvidia-<世代>-generic-hwe-24.04` の版）、
`full-upgrade` で入る予定のカーネルについて、同じ版のNVIDIAモジュールがあるかを出す。✗ があれば非0で終わる。
そのときは、モジュールが届くまで更新・再起動を待つか、足りないモジュールを入れる
（`sudo apt-get install linux-modules-nvidia-<世代>-<カーネル>`）。稼働中より古いカーネルに欠けているものは ⚠ で知らせるだけ（GRUBで選ばない限り起動しない）。
unattended-upgradesがカーネルを入れることもあるので、再起動の前には毎回流す。

### HWEカーネル

2026-09-10のクラッシュは、RTL8852BEの`rtw89_pci`で送信完了報告の番号を配列範囲外参照し、
NULL参照からカーネルパニックに至ったもの。
[CVE-2026-43213](https://ubuntu.com/security/CVE-2026-43213)の説明と一致し、
確認時点でUbuntu 24.04の標準6.8系は影響あり、HWE 7.0系は影響なしとされている。

カーネルだけを導入する場合:

```bash
# 現在のAPTキャッシュを使って依存関係を確認するだけ
~/.config/nix-config/scripts/install-hwe-kernel-ubuntu.sh --dry-run

# インストールする。再起動はしない
~/.config/nix-config/scripts/install-hwe-kernel-ubuntu.sh
```

`linux-generic-hwe-24.04`と、導入済みのNVIDIAドライバ世代に対応する
`linux-modules-nvidia-<世代>-generic-hwe-24.04`を追加する。
2026-09-10の環境ではHWE `7.0.0-31`とNVIDIA `595-open`。
HWEメタパッケージを使うため、以後の更新はUbuntuのHWEに追従する。
インストール時に動作中のカーネルとGPUモジュールを手動導入扱いにし、
`autoremove`で復旧用カーネルが削除されるのを防ぐ。パッケージ削除は許可しない。

後日、手動で再起動したら`uname -r`、`nvidia-smi`、Wi-Fi/SSH接続を確認する。
起動に問題があれば、本体でGRUBメニューの「Advanced options for Ubuntu」から残した6.8系を選ぶ。
メニューが非表示の場合は起動時にEsc（UEFI）またはShift（BIOS）で表示する。

### GPU LEDの起動時消灯

```bash
~/.config/nix-config/scripts/install-gpu-led-off-ubuntu.sh
systemctl status gpu-led-off.service --no-pager
journalctl -u gpu-led-off.service -b --no-pager
```

以前の`~/turn-off-gpu-led.sh`と同じOpenRGB `1.0rc3.1`を使う。
`~/OpenRGB.AppImage`があれば再利用し、なければ公式リリースから取得する。
どちらも固定SHA256で検証してから`/opt/openrgb-1.0rc3.1`へ展開する。

`systemd/gpu-led-off.service`がOS起動時にNVIDIAと`i2c-dev`をロードし、
`/usr/local/sbin/turn-off-gpu-led`を一度実行する。Gigabyte RTX 3090を名前で検出して
`Off`を設定し、機器番号・I2Cバス番号は固定しない。GPUが未検出・複数一致なら変更せず失敗し、
初期化遅延に備えてサービス側で再試行する。

対象はホストの設定の `GPU_LED_MATCH`（OpenRGBの一覧の行に当てる正規表現）と `GPU_LED_COUNT`（台数）で、
インストーラが `/etc/default/gpu-led-off` に書く（ないときはGigabyte RTX 3090 1台）。
同じ名前のカードが複数あるときは、一覧の番号で全部を一度に消す。`GPU_LED_OFF=0` のホストでは
`configure-ubuntu-hardware.sh` が消灯を入れない（dekahamuntuはカードがPalitと分かった（2026-11-13）。OpenRGBで消せるかを確かめるまで0）。

root所有のsystem serviceとして動くため、SSHログインやユーザー領域の実行ファイルに依存しない。
I2Cデバイスを全ユーザーへ開放する設定も不要。OpenRGBの設定は`/var/lib/gpu-led-off`に分離する。
電源投入直後からサービス実行までの間は、GPU本体の既定の点灯状態になる場合がある。

### GPU の電力の上限

**本人が実機に入れた（2026-11-30 15:08 UTC。再起動のあとも 320.00 W・persistence mode Enabled）。入れるのは本人（sudo が要る）。** issue 8。
同じ仕組みでクロックの上限も固定できる（下の「[GPU のクロックの上限の固定](#gpu-のクロックの上限の固定)」。issue 9）。

起動のたびに、見えている全部の NVIDIA GPU に電力の上限（ワット）と persistence mode を入れる。
値はホストの設定の `GPU_POWER_LIMIT_W`（`hosts/ubuntu/<ホスト名>.env`）。chibihamuntu は `320`
（本人が手で入れていた `nvidia-smi -pl 320` の値。手で入れた上限は再起動で消える）。dekahamuntu と env のないホストは空で、何も入れない。

`nvidia-smi -pl` で入れた上限は、ドライバが GPU を手放す（使うプロセスがなくなり、ドライバの状態が片づけられる）と消えることがあるので、
先に persistence mode（`nvidia-smi -pm 1`）を入れてドライバの状態を保たせる。どちらも再起動では消えるので、起動のたびに入れる。

仕組み:

- `systemd/gpu-power-limit.service`（oneshot）が起動のたびに `/usr/local/sbin/set-gpu-power-limit`（`scripts/set-gpu-power-limit.sh`）を流す。
  値は `/etc/default/gpu-power-limit`（インストーラが env から書く。`GPU_POWER_LIMIT_W=…` と `GPU_CLOCK_LOCK_MHZ=…` の 2 行）
- スクリプトは GPU を読み（`nvidia-smi --query-gpu=index,name,power.min_limit,power.max_limit,power.limit`）、値がどれかの GPU の設定できる範囲（min〜max）の外なら何も変えずに失敗する。
  範囲に入れば `nvidia-smi -pm 1` → `nvidia-smi -pl <W>`（`-i` なし。全部の GPU）を流し、結果を出す。
  クロックの固定も設定されていれば、`-pl` のあとに `nvidia-smi -lgc <min>,<max>` を流す（下の節）
- unit は NVIDIA のドライバを先に読み込ませる（`Wants=`・`After=modprobe@nvidia.service`。起動の早い時点では nvidia-smi が GPU を読めないことがある。下の「[再起動のあと GPU の温度が読めず全開になる](#再起動のあと-gpu-の温度が読めず全開になる2026-11-16-に直した)」）。
  それでも読めなければ 10 秒おきにやり直す（300 秒に 5 回まで。GPU LED の消灯と同じ）。何度やってもだめなら failed で残り、理由が journal に残る。起動は止めない
- 値の形が違う・範囲の外のときは、やり直しても変わらないのでやり直さない

#### 入れ方（本人が流す。sudo が要る）

```bash
cd ~/.config/nix-config
# 1. 置く予定のファイルと流すコマンドを見る（sudo 不要。何も変えない）。GPU_POWER_LIMIT_W=320 と nvidia-smi -pl 320 が出る
#    （chibihamuntu は GPU_CLOCK_LOCK_MHZ=210,1695 と nvidia-smi -lgc 210,1695 も出る。下の「GPU のクロックの上限の固定」）
scripts/install-gpu-power-limit-ubuntu.sh --print
# 2. 入れる（sudo）。configure-ubuntu-hardware.sh を流しても、GPU_POWER_LIMIT_W が空でないのでこれが流れる
#    （GPU_CLOCK_LOCK_MHZ も空でなければ、クロックの固定も一緒に入る）
scripts/install-gpu-power-limit-ubuntu.sh
```

インストーラは、置く前にいまの GPU で値が範囲に入るかを確かめ、範囲の外なら何も置かずに止まる。
入ったら unit を enable して、その場で一度流す（`systemctl restart`）。

**GPU がバスから落ちているとき（2026-11-28〜30 の再起動待ちのときのように）でも入れられる。** GPU が見えない（nvidia-smi が失敗する・30 秒で返らない）ときは、
範囲は確かめずに unit を入れて enable し、「いまは入れられなかった。次の起動で入る」と出して 0 で終わる。次の起動で入る。
ただし `configure-ubuntu-hardware.sh` は、電力の上限を入れたあとの GPU LED の消灯で、消灯サービスの起動が失敗して止まる見込み（GPU が見えないため。試していない）。
いま入れるなら `install-gpu-power-limit-ubuntu.sh` を直に流す。

#### 確かめ方

```bash
nvidia-smi -q -d POWER | grep -E 'Current Power Limit|Default Power Limit|Min Power Limit|Max Power Limit'
                                                    # Current Power Limit が 320.00 W
nvidia-smi --query-gpu=persistence_mode,power.limit --format=csv   # Enabled, 320.00 W
systemctl status gpu-power-limit.service --no-pager                # active (exited)、enabled
journalctl -u gpu-power-limit.service -b --no-pager                # 「GPU の電力の上限を 320W にし、persistence mode を入れました」
                                                    # （クロックの固定も入れたら「GPU の電力の上限を 320W、クロックの上限を 210〜1695 MHz に固定し、…」）
```

再起動のあとにも同じものを見る（起動のたびに入っているか）。

#### 失敗したとき

`systemctl status gpu-power-limit.service` が failed になり、理由は `journalctl -u gpu-power-limit.service -b` に 1 行で残る:

- GPU が見えない: 「GPU が見えません（nvidia-smi --query-gpu が失敗: …）。電力の上限は入れていません」。10 秒おきに 5 回までやり直したあとで failed。
  GPU が見えるようになってから `sudo systemctl restart gpu-power-limit.service` で入れ直せる
- 範囲の外: 「電力の上限 <W>W は範囲の外です（GPU 0 … は <min>〜<max>W）。何も変えていません」。やり直さない。env の値を範囲に入れて入れ直す
- `nvidia-smi -pm 1` か `-pl` が失敗: 「nvidia-smi -pl 320 が失敗しました」など。-pm が失敗しても -pl は試す

電力の上限とクロックの固定の両方が設定されているときは、片方がだめでももう片方は入る（下の節）。

320W は 3090 の範囲に入った（2026-11-30 に入れて 320.00 W。2026-11-13 に読んだ上限は 370W、設定できる最大は 390W。[machines.md](machines.md)）。
ほかの値で入れるときに範囲の外なら、上のとおりインストーラが止まる。

#### 値を変えるとき

`hosts/ubuntu/<ホスト名>.env` の `GPU_POWER_LIMIT_W` を変えて、もう一度 `scripts/install-gpu-power-limit-ubuntu.sh` を流す（`/etc/default/gpu-power-limit` を書き直し、その場で入れ直す）。

#### 外し方

```bash
scripts/install-gpu-power-limit-ubuntu.sh --remove   # unit を止めて disable し、置いた 3 つのファイルを消す（sudo）
```

`--remove` は、いま入っている上限と persistence mode を nvidia-smi では元へ戻さない（次の起動から入れなくなるだけ）。
既定へ戻すなら再起動するか、`nvidia-smi -q -d POWER` の `Default Power Limit` の値を `sudo nvidia-smi -pl <W>` で入れる（persistence mode を切るなら `sudo nvidia-smi -pm 0`）。
env の `GPU_POWER_LIMIT_W` も空にしておく（値が残っていると、次に `configure-ubuntu-hardware.sh` を流したときに入れ直される）。
`--remove` はクロックの固定も外さない（下の節の「外し方」）。

### GPU のクロックの上限の固定

**実機ではまだ入れていない（2026-12-01）。入れるのは本人（sudo が要る）。** issue 9。

起動のたびに、見えている全部の NVIDIA GPU のクロック（graphics）を `nvidia-smi -lgc <min>,<max>` で決めた範囲に固定する。
値はホストの設定の `GPU_CLOCK_LOCK_MHZ`（`<min>,<max>` MHz。正の整数 2 つをカンマで、空白なし、min ≤ max）。
chibihamuntu は `210,1695`（RTX 3090 の定格のブースト 1695 MHz を上限にする。下限 210 は対応するクロックの最小）。
dekahamuntu と env のないホストは空で、固定しない。1 つだけの書き方（`1695`）は受けない（形が違うとして失敗）。

なぜ: chibihamuntu の RTX 3090 は、320W の電力の上限を入れていても、SDXL の LoRA 学習を起こして数十秒で PCIe から落ちた
（`Xid 79`。2026-11-28 21:19 UTC と 2026-11-30 15:42 UTC）。見立ては、学習の立ち上がりの一瞬の電力の跳ね上がりで、平均を抑える `-pl` では止まらない、というもの。
クロックの上限を固定すると跳ね上がりが小さくなる見込み。**見立ても、固定で Xid 79 が減るかも、学習がどれだけ遅くなるかも確かめていない（未確認）。**

仕組み（電力の上限と同じもの）:

- 同じ unit（`gpu-power-limit.service`）・同じスクリプト（`/usr/local/sbin/set-gpu-power-limit`）・同じ `/etc/default/gpu-power-limit`（`GPU_CLOCK_LOCK_MHZ=…` の行）で入る
- 電力の上限とは独立: 片方だけ・両方・どちらもなし、のどれでもよい。persistence mode は、どちらか 1 つでも入れるなら入れる
  （persistence mode がないと、GPU を使うプロセスがないあいだにドライバが GPU を手放して固定が消えうる）。`-lgc` も再起動で消えるので、起動のたびに入れる
- スクリプトは GPU ごとに対応するクロック（`nvidia-smi -i <番号> --query-supported-clocks=gr --format=csv,noheader,nounits`）を読み、
  min と max の両方が最小〜最大に入るかを確かめる。どれか 1 台でも外なら、クロックはどの GPU にも固定しない。
  対応するクロックが読めない GPU（`[N/A]` など）は確かめを飛ばし、`nvidia-smi -lgc` に任せる
- 流す順: GPU を読む → 範囲を確かめる → `nvidia-smi -pm 1` → `nvidia-smi -pl <W>`（電力の上限があれば）→ `nvidia-smi -lgc <min>,<max>`（`-i` なし。全部の GPU）→ 結果を出す（`clocks.max.graphics,clocks.gr` も）
- 起動のときは、2 つの設定は互いを止めない: クロックの値の形が違う・範囲の外でも電力の上限は入り、逆も同じ。だめだったほうはその設定について何も変えず、
  理由を journal に 1 行残して失敗で終わる（電力の上限は保護なので、クロックの値の間違いで巻き添えにしない）
- インストーラ（人が流す）は厳しい: どちらかの値の形が違う・GPU が見えていて範囲の外なら、何も置かずに止まる

2026-11-30 19:20 UTC に chibihamuntu で読んだ事実（ドライバ 595.99.02）: 対応するクロックは 210〜2115 MHz・15 MHz 刻み（128 個。210 と 1695 は一覧にある）、
負荷なしで `clocks.max.graphics` は 2115 MHz・`clocks.gr` は 210 MHz。
確かめていないこと: `-lgc` のあと `clocks.max.graphics` の表示が 1695 に変わるか（変わらないかもしれない）、`-lgc` が範囲の外・一覧にない値を断るか丸めるか、
dekahamuntu（5060 Ti）で対応するクロックが読めるか。

#### 入れ方（本人が流す。sudo が要る）

```bash
cd ~/.config/nix-config
git pull --ff-only   # この変更（issue 9）を取り込む
# 1. 置く予定のファイルと流すコマンドを見る（sudo 不要。何も変えない）。GPU_CLOCK_LOCK_MHZ=210,1695 と nvidia-smi -lgc 210,1695 が出る
scripts/install-gpu-power-limit-ubuntu.sh --print
# 2. 入れる（sudo。再起動は要らない。unit を起こし直すので、その場で入る。電力の上限も入れ直す）
scripts/install-gpu-power-limit-ubuntu.sh
```

#### 確かめ方

```bash
nvidia-smi --query-supported-clocks=gr --format=csv,noheader,nounits   # 対応するクロック（大きい順。nvidia-smi -q -d SUPPORTED_CLOCKS でも読める）
nvidia-smi --query-gpu=clocks.max.graphics,clocks.gr --format=csv      # clocks.max.graphics が 1695 に変わるかは未確認（いまは 2115）
systemctl status gpu-power-limit.service --no-pager                    # active (exited)、enabled
journalctl -u gpu-power-limit.service -b --no-pager                    # 「…クロックの上限を 210〜1695 MHz に固定し、persistence mode を入れました」
# 負荷中（学習・生成中）に clocks.gr が 1695 MHz を超えないこと（Ctrl-C で止める）
nvidia-smi --query-gpu=clocks.gr,power.draw --format=csv -l 1
```

確かなのは「負荷中の `clocks.gr` が上限を超えない」ほう。`clocks.max.graphics` の表示は変わらないかもしれないので、それだけで判断しない。
再起動のあとにも同じものを見る（起動のたびに入っているか）。

#### 失敗したとき

理由は `journalctl -u gpu-power-limit.service -b` に 1 行で残る。電力の上限は入る（電力の上限のほうもだめでなければ）:

- 形が違う: 「GPU_CLOCK_LOCK_MHZ は <min>,<max>（…）にしてください: …」。やり直さない
- 範囲の外: 「クロックの上限 <min>〜<max> MHz は範囲の外です（GPU 0 … は 210〜2115 MHz）。クロックは固定していません」。やり直さない
- `nvidia-smi -lgc` が失敗: 「nvidia-smi -lgc 210,1695 が失敗しました」。unit が 10 秒おきにやり直す
- GPU が見えない: 電力の上限の節と同じ

形が違う・範囲の外のときは、env の値を直して入れ直す（下の「値を変えるとき」）。

#### 値を変えるとき

`hosts/ubuntu/<ホスト名>.env` の `GPU_CLOCK_LOCK_MHZ` を変えて、もう一度 `scripts/install-gpu-power-limit-ubuntu.sh` を流す（その場で入れ直す）。

#### 外し方

クロックの固定だけ外す（電力の上限は残す）:

```bash
# 1. hosts/ubuntu/<ホスト名>.env の GPU_CLOCK_LOCK_MHZ を空にしてから
scripts/install-gpu-power-limit-ubuntu.sh   # 次の起動から固定しない。「前に固定したクロックはそのまま残っています」と出る
# 2. いますぐ外すなら（再起動でも外れる）
sudo nvidia-smi -rgc
```

インストーラは `-rgc` を流さない。電力の上限もクロックの固定も全部外すなら、上の節の `--remove`（これも `-rgc` は流さないので、いま外すなら `sudo nvidia-smi -rgc` か再起動）。

### RAPL（CPU消費電力）の読み取り

```bash
~/.config/nix-config/scripts/install-rapl-power-access-ubuntu.sh
# 確認（新しいSSHログインで）
ls -l /sys/class/powercap/intel-rapl:0/energy_uj   # -r--r----- root power
cat /sys/class/powercap/intel-rapl:0/energy_uj
```

`energy_uj`（積算エネルギー、µJ）はカーネル既定でroot専用
（CVE-2020-8694の電力サイドチャネル対策）。全ユーザーには開放せず、
systemグループ`power`を作って実行ユーザー（sudo元、または引数のユーザー）だけを加える。

`udev/99-rapl-power.rules`を`/etc/udev/rules.d/`へ置き、powercapデバイスの追加時に
`energy_uj`を`root:power 0440`にする。sysfsの権限は起動ごとに戻るのでudevで毎回設定し、
インストール時は`udevadm trigger --action=add`で既存デバイスにも即座に反映する。
グループ所属は新しいログインから有効（SSHは毎回新しいログインなのでMacからはすぐ読める）。

AMD（Zen）でも `intel_rapl_msr` が同じ `intel-rapl:0` に積算エネルギーを出す（Zen 5はカーネル6.12以降。HWEなら入っている）。
ゾーンが1つもないCPU・カーネルでは、スクリプトは何も変えずに警告だけ出して終わる。読めないホストはホストの設定で `CPU_POWER_READ=0` にする。

### ケースファン（GPU の温度で回す）

**2026-12-13 にマザーボードを替えてから動いていない（fan2go は落ちて起動し直しを繰り返し、ファンは BIOS の制御）。env は `CASE_FAN_CONTROL=0` にした。新しいボードに入れる手順は下の「マザーボードの交換（2026-12-13）」。** 以下の 2026-11 の記録は前のボード（ASUS、nct6798）のもの。

**本人が実機に入れた（2026-11-15 19:09 JST = 10:09 UTC。チャネル 5、GPU の曲線は dekahamuntu と同じ値）。そのあと本人が GPU の曲線を前へ寄せ、ラジエーターのファン（pwm2）も操ると決め、22:59 JST（13:59 UTC）に入れ直した（写し `~/nix-config-issue6`、commit b15ddf3 と同じ中身から）。2026-11-16 に本人の決めで 19:09 JST の形に戻した（env。下の「戻した（2026-11-16）」）。** env の上では、fan2go が操るのは pwm5（ケースファン）だけで、GPU の曲線は dekahamuntu と同じ値、pwm2（ラジエーターのファン）は BIOS の制御。実機に入れ直すのは本人（入れ直すまでは、実機は前へ寄せた曲線とラジエーターの組のまま）。前へ寄せた曲線とラジエーターの組の値と結果は、試した記録として下の表・「ラジエーターのファン（pwm2）も操る」・「入れ直しの結果」に残す。

ケースファンを GPU の温度に合わせて回す（issue 6）。仕組み（fan2go、ケースファン = max(GPU の曲線, CPU の曲線)、GPU の温度が読めないときは全開側に倒す、止めたとき・落ちたときは BIOS の制御へ戻す、初回の解析）は dekahamuntu と同じスクリプトで、説明は [dekahamuntu-setup.md の「ケースファン（GPU の温度で回す）」](dekahamuntu-setup.md#ケースファンgpu-の温度で回す)。ここには chibihamuntu に固有のことだけを書く。値は `hosts/ubuntu/chibihamuntu.env` の `CASE_FAN_*`（意味は `hosts/ubuntu/README.md`）。

`configure-ubuntu-hardware.sh` は、env が `CASE_FAN_CONTROL=1` のときだけ `install-case-fan-control-ubuntu.sh` を流す。chibihamuntu の env は 1 なので、`configure-ubuntu-hardware.sh` を流すと入れるスクリプトも流れる（入れたあとは、流すたびに fan2go を止めて入れ直す。下の「入れ直しでスクリプトがすること」）。

| 項目 | chibihamuntu |
|---|---|
| ボード・チップ | **2026-12-13 に GIGABYTE B760M AORUS ELITE DDR4 GEN5 に替えた（下の「マザーボードの交換（2026-12-13）」）。この表は前のボードのもの。** 前: ASUS TUF GAMING B760M-PLUS D4（BIOS 1220）、Nuvoton NCT6798D。ドライバは `nct6775`、hwmon の name は `nct6798`（2026-11-15 に実機で確かめた）。ASUS WMI のボード一覧にあり、`acpi_enforce_resources=lax` は要らなかった（`CASE_FAN_ACPI_LAX=0`） |
| 操るチャネル | 5（env。2026-11-16 に戻した形）。2026-11-15 22:59 JST から一晩は 5 と 2（どちらも enable=1）。<br>5 = ケースファンの組（`CASE_FAN_CHANNELS=5`。回転数も fan5）。ケースの付属ファン 120mm ×6 が付属のハブ 1 つで 5 にまとまっている、という見立て（本人・執事）。6 つ全部が 5 につながっているかは未確認。操れる幅は約 475〜1,070 RPM（pwm=0 で約 475、全開で最大 1,071。2026-11-15 の `--identify`）。<br>2 = ラジエーターの組（試したが戻した。2026-11-15 22:59 JST 〜 2026-11-16。そのときは `CASE_FAN_RAD_CHANNELS=2`。いまの env は空。回転数も fan2）。簡易水冷（Cooler Master MasterLiquid 360L Core）のラジエーター（天面）のファン 120mm ×3（本人が確かめた）。仕様は 650〜1,750 RPM。pwm=0 でも約 680 RPM で回り続ける（初回の解析で、pwm 0〜64 のあいだ 681〜773 RPM。全開で 1,541〜1,711 RPM）。前に書いた「pwm=0 で止まる」（本人が `--identify 2 --stop` で「止まってるみたい」と見た）は、回転数の上では当たらなかった |
| 操らないチャネル | pwm2（ラジエーターのファン）は、2026-11-16 から操らない（BIOS の制御。SmartFan IV、`pwm2_enable=5`。下の「戻した（2026-11-16）」）。<br>pwm6（ポンプと見られる。BIOS の曲線が全点 255、約 2,600 RPM。未確認）は操らない（BIOS の制御のまま全開。入れ直しのあとも 255・約 2,580〜2,610 RPM で変わらず）。pwm1・pwm4（何もつながっていない見込み。enable=5）、pwm7（確かめていない。enable=0）も入れない。<br>はじめは CPU のクーラーのチャネル（pwm2・pwm6）を両方とも入れないことにしていた（issue 6 の「CPU_OPT は入れない」を執事が「CPU のクーラーを操らない」と読み替えた。本人・執事）。issue の本文の「CPU のクーラーは操らない」「操るのはケースファンのチャネルだけ」は、本人の決め（2026-11-15 19:25 JST ごろ）で上書きした: ラジエーターのファン（pwm2）は操る。ポンプ（pwm6）は操らない。2026-11-16 に、本人の決めで pwm2 も操らない形へ戻した。<br>pwm5 は BIOS の曲線が pwm2 と同じなので、ボードの上では CPU_OPT のヘッダーかもしれない（pwm5 がボードのどのヘッダーかは未確認）が、つながっているのはケースファンなので操る |
| 最低のデューティ | ケースファン 30%（`CASE_FAN_MIN_DUTY`）、ラジエーターのファン 20%（`CASE_FAN_RAD_MIN_DUTY`。BIOS の最低 51 と同じ。組を使っていたときの値。env に残してある）。どの pwm も mode=1（PWM、4pin の制御）。fan5 は pwm=0 でも約 475 RPM で回り続けるので、30% は「止めない」ための下限というより曲線の下の値。30%（pwm5 77）のときは fan5 約 520〜531 RPM（学習の合間、2026-11-15 23:20 JST ごろ） |
| GPU の温度 | RTX 3090 1 枚。`NVIDIA_EXPECTED_GPUS=0` なので枚数は確かめない |
| CPU の温度 | ケースファン: coretemp の temp1（Package id 0。`CASE_FAN_CPU_HWMON=coretemp`、`CASE_FAN_CPU_TEMP_CHANNEL=1`）。ラジエーターのファン（組を使っていたとき）: 主は nct6798 の temp9（BIOS と同じ源）、保険は coretemp の temp1 |
| ケースファンの曲線 | GPU `45:30 60:45 70:65 78:85 83:100`、CPU `60:30 75:45 85:65 95:100`（℃:デューティ%）。どちらも dekahamuntu と同じ値（2026-11-16 に戻した）。<br>試したが戻した: 最初にこの値で入れ（2026-11-15 19:09 JST）、同じ日の 19:20 JST ごろに本人が GPU の曲線を前へ寄せると決め、`45:30 55:50 65:75 72:90 78:100`（PWM は 45℃ 77・55℃ 128・65℃ 191・72℃ 230・78℃ 255）で 22:59 JST に入れ直した。本人の言葉は「もう少し曲線を前にしよう。GPUは冷やしたいし、上部はCPUのラジエーターのファンにしているから排気が弱いとおもうんだよね」。ファンは上がったが学習中の GPU の温度はほとんど変わらず（下の「入れ直しの結果」）、2026-11-16 に戻した。fan5 は全開で約 1,070 RPM |
| ラジエーターの組の曲線（試したが戻した。値は env に残してある） | GPU `45:30 55:50 65:75 72:90 78:100`（ケースファンの前へ寄せた曲線と同じ）、CPU（主）`17:20 42:40 62:70 67:100`（nct6798 の temp9）、CPU（保険）`40:35 60:50 75:65 85:85 92:100`（coretemp の temp1 = Package）。ファン = max(この 3 本)。理由は下の「ラジエーターのファン（pwm2）も操る」 |
| 最初の曲線のとき（実機） | 学習中（GPU 100%・約 335〜340W。2026-11-15 19:13〜19:15 JST、20 秒ごと 6 回）に GPU 66〜67℃、CPU Package 70〜76℃、pwm5 149〜150（enable=1）、fan5 767〜776 RPM。曲線の計算（67℃ → 約 59% = 150）と合う。BIOS のままのほかのチャネルは pwm2 151〜158・fan2 1,248〜1,291 RPM、fan6 約 2,570 RPM。`case-fan-gpu-temp.status` は「<時刻> ok 67 gpus=1」 |
| BIOS の制御のとき | 学習中（GPU 100%・約 340W、GPU 65〜66℃）に pwm5 が 124〜143、fan5 が 650〜750 RPM（本人、2026-11-15）。ラジエーターのファンは、学習中（Package 70〜76℃）に pwm2 151〜158（fan2 1,246〜1,291 RPM）、合間（Package 39〜58℃。1 秒単位で上下する）に temp9 38〜45℃、pwm2 87〜109、fan2 927〜1,032 RPM（2026-11-15、読むだけ） |

チャネルごとの回転数・pwm・BIOS の曲線と、どれが何かの見立て（未確認）は [machines.md の「ファン（2026-11-15）」](machines.md#ファン2026-11-15)。

#### マザーボードの交換（2026-12-13）

**2026-12-13 にマザーボードを替えた。新しいボードではまだ入れていない（env は `CASE_FAN_CONTROL=0`）。it87（DKMS）は読み込めた。次はケースファンのチャネルを見分ける（下の手順の 5）。** この節より上・下の表と記録（nct6798、pwm2・pwm5・pwm6、BIOS の曲線）は前のボードのもの。

- 前: ASUS TUF GAMING B760M-PLUS D4（Nuvoton NCT6798D、ドライバ `nct6775`、hwmon の name `nct6798`）
- 後: GIGABYTE B760M AORUS ELITE DDR4 GEN5（DMI の board_name。BIOS F6、2026-09-29）。CPU（i7-13700KF）・GPU（RTX 3090）は同じ

交換のあと読んだこと（2026-12-13、sudo なし。カーネル 7.0.0-44-generic）:

- hwmon は acpitz・r8169_0_400:00・nvme・gigabyte_wmi（温度 6 つだけ。ファンと pwm はない）・coretemp だけ。Super I/O の hwmon がない
- `fan2go.service` は「no hwmon fan matched fan config」「FATAL: No valid fan configurations」で落ち、10 秒ごとに起動し直していた。`ExecStopPost` の `case-fan-restore-bios` も「hwmon nct6798 が見つかりません」で 1 を返していた（ボードが変わったので、記録の `nct6798 5 5` を戻す先がない）。ファンは BIOS の制御のまま回っている
- `/etc/modules-load.d/case-fan-control.conf` は前のボードの `nct6775`（読み込まれるが、チップを見つけない）
- カーネルの `it87` は、IT8689E を知らない（`modinfo` の中の名前の一覧にない。IT87952E はある）。カーネルのドキュメントでは IT8689E の対応は 7.1 から。`it87` のオプションは `force_id`・`ignore_resource_conflict`・`update_vbat`・`fix_pwm_polarity`
- ACPI に `\_SB_.PC00.LPCB.SIO1`（PNP0C02。Super I/O の場所の予約と見られる）がある。予約している I/O の範囲は root でないと読めず、未確認
- USB に「ITE Tech. Inc. GIGABYTE Device」（048d:5711）がある。これは LED の制御器の見込みで、ファンの Super I/O ではない
- Secure Boot は入（`mokutil --sb-state`）。自分の MOK の鍵はまだない（`/var/lib/shim-signed/mok/` は空）。NVIDIA のドライバは Ubuntu の署名済みのモジュール（`linux-modules-nvidia-595-open-*`）で、DKMS は使っていない（`dkms` は入っていない）
- カーネルを作ったコンパイラ（gcc 13.3.0）と `/usr/bin/gcc`（gcc-13）は同じ。ヘッダー（`linux-headers-7.0.0-44-generic`、`linux-headers-generic-hwe-24.04`）は入っている

交換の直後の見立て（下で確かめた）: Super I/O は ITE の IT8689E（同じ世代の GIGABYTE のボードの例。IT87952E がもう 1 つ載っていることもある）。カーネル 7.0 の `it87` では掴めないので、[frankcrawford/it87](https://github.com/frankcrawford/it87)（IT8689E・IT87952E に対応。新しい GIGABYTE のボードのファンの制御に要る MMIO も既定で使う）を DKMS で入れる。ACPI とのぶつかりは、GRUB の `acpi_enforce_resources=lax` でなく、it87 だけに許す `ignore_resource_conflict=1`（env の `CASE_FAN_MODULE_OPTIONS`。`/etc/modprobe.d/case-fan-control.conf` に書く）。同じ世代の GIGABYTE のボードでは要ったという報告がある。要るかどうかはこの機械では未確認

DKMS で入れたあと実機で読んだこと（2026-12-13 22:12 JST に本人が読み込み、23:05 JST ごろ sudo なしで読んだ）:

- DKMS: `it87/v2.0-28-g894c410.20261211, 7.0.0-44-generic, x86_64: installed`、`modinfo -n it87` は `/lib/modules/7.0.0-44-generic/updates/dkms/it87.ko.zst`。MOK は登録済み（`mokutil --test-key` で「already enrolled」）
- カーネルのログ: 「it87: Gigabyte SIV ID = 90040607」「Gigabyte LID ID = 2030015F」「Found IT8689E chip at 0xa40 [MMIO at 0x00000000fc000000], revision 2」。見つかったチップは 1 つ（IT87952E はない）。ACPI とのぶつかりのログはない（`ignore_resource_conflict=1` を付けて読み込んだかは sudo なしでは読めず、要るかは未確認）
- hwmon の name は **`it8689_90040607`**（`/sys/class/hwmon/hwmon5`、デバイスは `/sys/devices/platform/it87.2624`）。frankcrawford/it87 は GIGABYTE のボードで、name の後ろに「_<SIV ID の 8 桁>」を付ける（`it87_probe`）。SIV はボードの作りを表す値（frankcrawford/it87 の読み方で、上から platform 9・special 0・ファン 4・温度 6・電圧 7）で、ボードごとに決まる
- pwm は 1〜5、fan の入力は 1〜4（`fan5_input` はない）。BIOS の制御のとき: pwm1=66・pwm2=63・pwm3=63・pwm4=63・pwm5=0、どれも `pwmN_enable=2`（自動）。回転は fan1=0、fan2 約 1,056、fan3 約 581、fan4=0 RPM。`pwmN_mode` と、BIOS の曲線の PWM（`pwmN_auto_pointM_pwm`）はない（温度の点と `pwmN_auto_slope` だけ）。なので `--identify --stop` のポンプの守りは BIOS の曲線で判定できず、注意を出して進む
- fan2go 0.15.0 の `fan2go detect`（`/tmp` に置いた公式のバイナリ、sudo なし）: `Platform: it8689_90040607-isa-0a40`、ファンは 1〜4（pwm と rpm のチャネルは同じ番号）、温度は 1〜6（gigabyte_wmi の 6 つと同じ値）

`CASE_FAN_HWMON` は接尾辞まで書く（`it8689_90040607`。前方一致で探さない）。理由: hwmon を探す所（`find_hwmon`）、BIOS の制御へ戻す記録（`case-fan-restore.conf`）と戻すスクリプト、fan2go の `platform` が、みな同じ 1 つの name を鍵にする。前方一致の決まりを 3 か所に足すより、確かめた name をそのまま書くほうが食い違わない。fan2go 0.15.0 の `platform` は正規表現で、大文字小文字を区別せず、部分一致で libsensors のチップの名前（`<name>-isa-<番地>`）に当てる（`internal/hwmon/hwmon.go` の `UpdateFanConfigFromHwMonControllers`）ので、`it8689_90040607` は `it8689_90040607-isa-0a40` に当たる。SIV が変わったら（BIOS・ドライバの更新などで。変わらない見込み）fan2go が起動しなくなり、ファンは BIOS の制御のまま。`--probe` で新しい name を見て env を直す。

スクリプトの変更（2026-12-13、2 回目）: Super I/O の name の判定（`is_superio_name`）が、it87 の系統の「_<8 桁の 16 進>」の接尾辞を受け付ける（`--probe` の見立てと、`CASE_FAN_HWMON` が空のときの `--identify` の選び方）。そのほかは name の完全一致のままなので変えていない。dekahamuntu の `--print-config` の出力は変わらない。

env の値（2026-12-13）: `CASE_FAN_CONTROL=0`、`CASE_FAN_MODULE=it87`、`CASE_FAN_MODULE_OPTIONS=ignore_resource_conflict=1`、`CASE_FAN_HWMON=it8689_90040607`（確かめた）、`CASE_FAN_CHANNELS` は空（未確認。手順の 5 で決める）。曲線と CPU の温度（coretemp の temp1）は前のまま。

スクリプトの変更（2026-12-13）: `CASE_FAN_MODULE_OPTIONS`（modprobe.d に書く。`--probe --load-module` も付けて読み込む。`--uninstall` で消す。`--check` で比べる）、it87 の系統の hwmon の name（`it87`・`it8689`・`it87952` など）を Super I/O として数える、`--probe` にドライバのファイル（DKMS のものか）と it87 向けの見立てを出す、`--check` で modules-load.d・modprobe.d の中身も比べる。dekahamuntu は `CASE_FAN_MODULE_OPTIONS` が空なので、書くものは変わらない（`--check` の比べが 2 行増えるだけ）。

##### 新しいボードに入れる手順（本人が chibihamuntu で流す。sudo）

0〜4 は済んだ（2026-12-13。4 は `--probe --load-module` でなく、本人が読み込んだ。結果は上の「DKMS で入れたあと実機で読んだこと」）。

0. Mac の変更を origin の develop に入れてから、chibihamuntu で取る

```bash
cd ~/.config/nix-config
git pull --ff-only
```

1. 落ち続けている fan2go を外す（前のボードの記録と、`/var/lib/fan2go` の解析の結果も消す。解析の結果はファンの id だけが鍵なので、新しいボードでもチャネルが 5 なら前のボードの結果を使ってしまう）

```bash
scripts/install-case-fan-control-ubuntu.sh --uninstall   # sudo。戻すスクリプトの「hwmon nct6798 が見つかりません」は出てよい（続く）
scripts/install-case-fan-control-ubuntu.sh --check       # 「同じ: 何も入っていない」
```

2. frankcrawford/it87 を DKMS で入れる（commit を固定する。2026-12-11 の 894c410）

```bash
sudo apt-get update && sudo apt-get install -y dkms
git clone https://github.com/frankcrawford/it87.git ~/src/it87   # ディレクトリの名前は it87 のまま（dkms-install.sh が名前に使う）
cd ~/src/it87 && git checkout --detach 894c4107d329563d8871cbab5709bc9b267e7711
sudo ./dkms-install.sh
```

- Secure Boot が入なので、DKMS は初めてのとき MOK の鍵（`/var/lib/shim-signed/mok/MOK.der`）を作り、登録の合言葉を聞いてくる（`update-secureboot-policy --enroll-key`。次の起動の画面で同じ合言葉を打つ）。聞かれなかったら `sudo mokutil --import /var/lib/shim-signed/mok/MOK.der`
- 最後の `modprobe it87` は、鍵を登録して起動し直すまで「Key was rejected by service」などで失敗してよい
- 確かめる: `dkms status`（`it87/…, 7.0.0-44-generic, x86_64: installed`）、`modinfo -n it87`（`/lib/modules/7.0.0-44-generic/updates/dkms/it87.ko…`）、`mokutil --test-key /var/lib/shim-signed/mok/MOK.der`（まだ「not enrolled」）

3. 起動し直す（**画面とキーボードが要る**。青い MokManager の画面で Enroll MOK → Continue → Yes → 合言葉 → Reboot。10 秒で何もしないと登録せずに起動する）。起動したら `mokutil --test-key /var/lib/shim-signed/mok/MOK.der` が「already enrolled」

4. 調べる（it87 を `ignore_resource_conflict=1` 付きで一時的に読み込む。ファンは変えない）

```bash
cd ~/.config/nix-config
scripts/install-case-fan-control-ubuntu.sh --probe --load-module
```

見るところ: 「ドライバ it87 のファイル」が `updates/dkms`、カーネルのログの「it87: Found IT8689E chip at …」、hwmon の name（`it8689` か。`it87952` もあるか）、pwm と fan の番号と回転数、`pwmN_enable`。ここで出た name が `it8689` でなければ env を直す。チップが見つからないとき・署名で断られたときは、ここで止めて出力を残す

4 の読み込みは一時的（`CASE_FAN_CONTROL=0` なので、起動のたびに読み込む設定はまだない）。起動し直したら、5 の前にもう一度 `--probe --load-module` を流す。

5. どのチャネルがケースファンかを見分ける（10 秒だけ全開にして戻す。CPU_FAN・ポンプは env に入れない）

```bash
cd ~/.config/nix-config && git pull --ff-only
scripts/install-case-fan-control-ubuntu.sh --probe         # 「--identify が使う hwmon: it8689_90040607（hwmon5。…の CASE_FAN_HWMON）」
scripts/install-case-fan-control-ubuntu.sh --identify 2    # fan2（約 1,056 RPM）。10 秒だけ全開にして戻す
scripts/install-case-fan-control-ubuntu.sh --identify 3    # fan3（約 581 RPM）
scripts/install-case-fan-control-ubuntu.sh --identify 1    # 念のため（fan1 は 0 RPM。何もつながっていない見込み）
scripts/install-case-fan-control-ubuntu.sh --identify 4    # 念のため（fan4 は 0 RPM）
```

見るところ: どの fan の RPM が上がったか（pwm と fan の番号が同じか）、どのファンの音が変わったか（ケースファン・ラジエーターのファン・ポンプ）。CPU のクーラー（ラジエーターのファン）とポンプはケースファンの組に入れない。pwm5 は fan の入力がないので、`--identify 5` では回転で見分けられない（音だけ）。

6. 結果（hwmon の name・ケースファンのチャネル）を env（`CASE_FAN_HWMON`・`CASE_FAN_CHANNELS`・`CASE_FAN_CONTROL=1`）に書き、origin の develop に入れてから、chibihamuntu で入れる

```bash
cd ~/.config/nix-config && git pull --ff-only
scripts/install-case-fan-control-ubuntu.sh --print-config   # fans の platform が it8689_90040607、pwmChannel が 5 で見分けた番号
scripts/install-case-fan-control-ubuntu.sh                  # sudo。fan2go の初回の解析が走る（数分。ファンの回転が上下する）
scripts/install-case-fan-control-ubuntu.sh --check          # 「全部同じです。」
```

7. 起動し直して、起動のたびに効くかを確かめる（modules-load.d の it87、modprobe.d の `ignore_resource_conflict=1`、DKMS の it87）

確かめ方:

```bash
systemctl status fan2go --no-pager                   # active (running)、起動し直しが続いていない
journalctl -u fan2go -b --no-pager | tail -30        # FATAL・no hwmon fan matched がない
cat /run/fan2go/case-fan-gpu-temp.status             # 「<時刻> ok <ミリ度> gpus=1」
cat /etc/modprobe.d/case-fan-control.conf /etc/modules-load.d/case-fan-control.conf /etc/fan2go/case-fan-restore.conf
d=$(grep -l '^it8689_90040607$' /sys/class/hwmon/hwmon*/name | xargs dirname)
watch -n 2 "grep -H . $d/pwm<N> $d/pwm<N>_enable $d/fan<N>_input"   # enable=1（止めると記録の値、BIOS の自動は 2）、GPU に負荷をかけると pwm と回転数が上がる
sudo systemctl stop fan2go && grep -H . $d/pwm<N>_enable && sudo systemctl start fan2go   # 止めると記録の値（BIOS の制御）に戻る
```

`sensors` は入っていない（`lm-sensors` の道具はない。`libsensors-config` だけ）。見たければ `sudo apt-get install lm-sensors` のあと `sensors`。

残っている未確認（2026-12-13 23:05 JST）: `ignore_resource_conflict` が要るか、どのチャネルにケースファン・ラジエーターのファン・ポンプがつながっているか、IT8689E（revision 2）で pwm を書いて回転が変わるか（版によって効かないという報告がある。frankcrawford/it87 は 2026-08 に手動の制御を直した。5 の `--identify` で確かめる）、fan2go が `enable=1` にして操れるか・止めたとき `enable=2` に戻るか（入れたあとに確かめる）。確かめた: チップ（IT8689E rev 2、1 つ）、DKMS（894c410）がカーネル 7.0.0-44 で作れて読み込めること、hwmon の name、fan2go の platform の当たり方（`fan2go detect`）。

#### ラジエーターのファン（pwm2）も操る

**2026-11-16 に戻した（下の「戻した（2026-11-16）」）。この節は、試したときの決め・仕組み・守り方の記録。** スクリプトの組の機能（`CASE_FAN_RAD_*`）と、その守り・試験は残してある。

経緯（2026-11-15 19:25 JST ごろ）: 本人の言葉は「GPUは冷やしたいし、上部はCPUのラジエーターのファンにしているから排気が弱いとおもうんだよね」。執事が「天面のラジエーターのファン（pwm2）は CPU の温度だけで回っていて、学習中は GPU が熱くても天面の排気が上がらない。ここも GPU と CPU の高いほうで回すようにすれば排気が増える。高いほうに合わせる形なら CPU の冷却は弱くならない。やる?」と聞き、本人が「やっとこう」と答えた。ポンプ（pwm6）は操らない。22:59 JST に入れた。

仕組み: ケースファンの組とは別の「ラジエーターの組」（`CASE_FAN_RAD_*`。意味は `hosts/ubuntu/README.md`）。fan2go の設定には、ファン `rad_pwm2`（曲線 `rad_fans` = maximum(`rad_gpu_curve`, `rad_cpu_curve`, `rad_cpu_backup_curve`)）と、センサー `rad_cpu`（nct6798 の temp9）・`rad_cpu_backup`（coretemp の temp1）が足される。ケースファンの `case_pwm5`・`gpu_max`・`cpu`・`gpu_curve`・`cpu_curve`・`case_fans` は、id も中身も変えない。組がないホスト（dekahamuntu）では、出力は 1 バイトも変わらない。

決まり: **CPU の冷却を BIOS より弱くしない。** 守り方:

- **同じ温度の源**: BIOS の pwm2 の入力は nct6798 の **temp9（ラベル「PECI Agent 0 Calibration」）**。`pwm2_temp_sel=9` で、nct6775 のドライバとドキュメントでは temp_sel の値は sysfs の tempN の N（「Value is temperature sensor index. For example, select '1' for temp1_input」）。実測でも合う（読むだけ。2026-11-15）: temp9 40.5℃ → BIOS の曲線の計算 92.8・実測 pwm2 93、38.0℃ → 87.7・87、36.0℃ → 83.6・83、50.5℃ → 122.9・120。coretemp の Package（= nct6798 の temp8「PECI Agent 0」）そのものではない。主の CPU の曲線は temp9 で引く
- **BIOS の曲線を 3℃ 前へ寄せた**: BIOS の曲線は 20℃:51、45℃:102、65℃:178、70℃:255（5 点目 125℃:255）。点の間は直線で、`pwm2_step_up_time=0`・`pwm2_step_down_time=0`・`pwm2_temp_tolerance=0`。主の CPU の曲線 `17:20 42:40 62:70 67:100` は、PWM で 17℃ 51、42℃ 102、62℃ 179、67℃ 255
- **機械の確かめ**: 入れるスクリプト（と `--print-config`）は、温度の源が BIOS と同じ（`CASE_FAN_RAD_CPU_HWMON` が `CASE_FAN_HWMON` と同じで、`pwm2_temp_sel` が `CASE_FAN_RAD_CPU_TEMP_CHANNEL` と同じ）なら、sysfs の BIOS の曲線（`pwm2_auto_point*`。fan2go が動いていても読める。今の enable には依らない）と主の CPU の曲線を、両方の点の温度の全部で比べる（2 本の折れ線の差は、どちらかの点の温度で最小になる）。1 か所でも BIOS より小さければ、どの温度で BIOS がいくつ・こちらがいくつかを出して止まる。源が違う・BIOS の曲線のファイルがないときは、比べられないと注意を出して進める（標準エラー）。`--probe` の見立てにも比べの結果が出る
- **BIOS のモード**: 曲線を比べる前に、fan2go が止まったときに戻る `pwm2_enable`（BIOS のモード）を見る。いまの値が 1 以外ならその値、1（fan2go が操っている）なら `/etc/fan2go/case-fan-restore.conf` の記録の値。5（SmartFan IV）のときだけ曲線を比べる。0（全開）は、どの温度でも 255 なので fan2go で操れば必ず弱くなる。温度の源が違っても止まる。2〜4（Thermal Cruise・Fan Speed Cruise・SmartFan III）やほかの値は `auto_point` の曲線を使わず、比べるものがないので止まる。いま 1 で記録がない（分からない）ときも止まる。通ったときの文に、モードとその出所（いまの値か、記録か）が出る（例「BIOS のモード: SmartFan IV（pwm2_enable=5。いまは pwm2_enable=1 なので、/etc/fan2go/case-fan-restore.conf の記録）」）
- **BIOS の曲線の段差**: BIOS の曲線は、同じ温度に点が 2 つ以上あってよい（段差。例 `62:178 62:255`）。その温度ちょうどでは、その温度の点の PWM の最大と比べる（最初の点より下・最後の点より上も、端の温度の最大）。点の間は、すぐ左の点（同じ温度が複数あれば最後）とすぐ右の点（同じ温度が複数あれば最初）を結ぶ直線。こちらの曲線は連続なので、段差の温度で高いほうと比べれば、段差のすぐ右も覆える
- **既知の限界**: 戻し先の記録は、入れたときの BIOS のモード。fan2go が動いたまま BIOS の設定を変えた（たとえば全開にした）場合は気づけない。fan2go が止まるたびに unit の `ExecStopPost` が記録の値を書き戻すので、入れ直しでも記録は前のまま。`--uninstall` も記録の値へ戻してから記録を消すので、そのあとすぐ入れ直しても前のモードを読む。BIOS の設定を変えるときは、先に `--uninstall` し、BIOS の設定を変えて起動し直して（BIOS が起動のときに自分のモードを入れる見込み）から入れ直す
- **Package に BIOS の数字をそのまま当てない理由**: Package は temp9 より高く出る（Package 40℃ のとき temp9 36.0、64℃ のとき 50.5）。学習中は Package 70〜76℃ なので、BIOS の数字を当てると、ラジエーターのファンが学習中ずっと全開になる
- **平均の遅れの判断**: fan2go は温度を約 10 秒の指数移動平均でならす（下の「fan2go の動き」）。窓はセンサーごとには変えられず、全体の窓を短くすると dekahamuntu の設定も変わるので変えない。BIOS は遅れなし。3℃ の寄せは、毎秒 0.3℃ までの上がり方なら、ならした温度の遅れ（速さ × 約 10 秒）を埋める。それより速い上がり（CPU の負荷の急な立ち上がり）では、全開に届くのが BIOS より約 10 秒遅れうる。簡易水冷は冷却水とラジエーターの熱容量があり、ファンの 10 秒ほどの遅れで冷却水の温度はほとんど変わらない（250W で 10 秒 = 2.5kJ。冷却水とラジエーターの熱容量を約 1〜1.5kJ/K と見て、放熱がまったくなくても 2℃ ほど。見積もり）。ポンプは BIOS のまま全開。入れたあとの記録で、この遅れのぶん BIOS をわずかに下回った所が 3 回あった（下の「入れ直しの結果」）
- **保険の曲線（Package）**: 主の源（temp9。ラベルに undocumented とある源）が固まる・0 を返すようになっても、Package の温度でファンが上がる。値 `40:35 60:50 75:65 85:85 92:100` は、観測した BIOS の動き（Package 40℃ → pwm2 83、64℃ → 120、70〜76℃ → 151〜158）以上になるようにした: PWM は 40℃ 89、60℃ 128、75℃ 166、85℃ 217、92℃ 255（64℃ → 138、70℃ → 153、76℃ → 171）。入れる前は「合間のファンは BIOS より少し（PWM で 10〜20）高く回る」と見込んでいたが、入れたあとの合間の pwm2 は平均 98 で、BIOS のときの合間（平均 94）とほぼ同じだった
- GPU の曲線は、まずケースファンと同じ（本人・執事）。ラジエーターのファンはケースファンよりうるさくなりうるので、音と効き目を見て、曲線を戻す・変えるのは本人が決める

fan2go の動き（fan2go 0.15.0 のソースを別の作業者が読んだもの。実機で確かめた所はそう書く。ほかは見込み）:

- `function: maximum` に 3 本以上の曲線を渡せる。同じセンサー（`gpu_max`）を複数の曲線が使ってよい。同じ platform（nct6798）をファンとセンサーの両方に使ってよい。hwmon のセンサーの `channel: 9` は `temp9_input`。実機で確かめた: この形の設定（3 本の maximum、nct6798 の channel 9 のセンサー）が、入れるスクリプトの中の root での `fan2go config validate`（本物の 0.15.0）を通り、そのまま動いている
- 温度の平均は指数移動平均（1 秒ごとに `avg ← avg + (x − avg)/10`。時定数 約 9.5 秒）。50→80℃ のステップで平均が 70℃ に届くのは約 10.4 秒。PWM は 200ms に 3（毎秒 15）まで動く
- センサーが読めないとき（見込み。実機では確かめていない）: 動いている間の読みの失敗は、前の平均を保ったまま固まる（毎秒の警告だけ。制御は続く）。0 や負の値はそのまま平均に入り、その曲線は最初の点の値まで下がる（そのときは保険の曲線と GPU の曲線が支える）。起動時にセンサーが見つからないと、それを使う曲線の評価がエラーになり、そのファンの controller が止まって BIOS へ戻る（ほかのファンは動き続ける）
- 止まる・落ちるとき: ファンごとに `onExit: restore` が元の mode（BIOS なら enable=5）を書き戻す。強制終了のときは、unit の `ExecStopPost`（`case-fan-restore-bios`）が `/etc/fan2go/case-fan-restore.conf` の行ごとに戻す。入れるスクリプトは pwm2 の行もそこに書く（実機の記録は 2 行。下の「入れ直しの結果」）

#### 入れ方（本人が実機で流した。sudo が要る）

済んだこと（2026-11-15 JST、本人）:

1. `scripts/install-case-fan-control-ubuntu.sh --probe --load-module`（17:00 JST ごろ。nct6775 を一時的に読み込んで調べた。再起動で消える）
2. `--identify 5`（18:25 ごろ。10 秒だけ全開）: fan5 だけが 685 → 最大 1,071 RPM に上がった。`--identify 5 --stop`（19:00 ごろ。10 秒だけ pwm=0）: fan5 が 676 → 475 RPM に下がったが止まらなかった。どちらも終わると元（enable=5 pwm=124）へ戻った。pwm2 はラジエーターのファン（音で確かめた。止めたら止まって見えたが、回転数の上では pwm=0 でも約 680 RPM で回る。上の表）。pwm1・pwm4 は止めても目に見えて止まったファンはなかった。値は [machines.md の「ファン（2026-11-15）」](machines.md#ファン2026-11-15)
3. `hosts/ubuntu/chibihamuntu.env` を `CASE_FAN_CHANNELS=5`・`CASE_FAN_CONTROL=1` にした
4. 入れた（19:09 JST = 10:09 UTC。実機の写し `~/nix-config-issue6`、commit 551a83a と同じ中身で `scripts/install-case-fan-control-ubuntu.sh`）。GPU の曲線は dekahamuntu と同じ `45:30 60:45 70:65 78:85 83:100`。読むだけで確かめたこと:
   - `fan2go.service` は 19:09:26 JST に起動。active・enabled、再起動 0 回、メモリ約 13MB（19:13:54 JST）
   - `/etc/fan2go/fan2go.yaml` の sha256 は `--print-config` の出力と同じ。`/etc/modules-load.d/case-fan-control.conf` に nct6775。`/etc/fan2go/case-fan-restore.conf` は「nct6798 5 5」（入れる前の BIOS の pwm5_enable は 5）
   - 操っているのは pwm5 だけ（enable=1）。pwm1・2・4・6 は enable=5（BIOS の自動）、pwm7 は enable=0 のまま
   - カーネルのログに NVIDIA の Xid はない（起動 16:37 JST から 19:13 JST まで）
   - 入れたあとの値は上の表の「最初の曲線のとき（実機）」
5. GPU の曲線を `45:30 55:50 65:75 72:90 78:100` にした（env。19:20 JST ごろ、本人が決めた）
6. ラジエーターのファン（pwm2）も操ることにした（env とスクリプト。19:25 JST ごろ、本人が決めた。上の「ラジエーターのファン（pwm2）も操る」）
7. 入れ直した（22:59 JST = 13:59 UTC。学習中。GPU 100%・約 338W・65℃。写し `~/nix-config-issue6`、commit b15ddf3 と同じ中身で `scripts/install-case-fan-control-ubuntu.sh`）。結果は下の「入れ直しの結果」
8. 19:09 JST の形に戻した（env。2026-11-16。下の「戻した（2026-11-16）」）。実機への入れ直しは本人

入れ方の手順（次に入れ直すとき。本人が流す。sudo）:

```bash
cd ~/.config/nix-config

# 1. 書く予定の fan2go.yaml を見る（sudo 不要。ファンは変えない）。いまの env では fans は case_pwm5 の 1 つ。
#    （ラジエーターの組を使う env なら、fans が case_pwm5 と rad_pwm2 の 2 つか、標準エラーに
#    「ラジエーターの pwm2: CASE_FAN_RAD_CPU_CURVE は、BIOS の曲線（temp9。5 点）より弱い所がない」が出るかを見る）
scripts/install-case-fan-control-ubuntu.sh --print-config

# 2. 入れ直す（sudo）
#    （configure-ubuntu-hardware.sh を流しても、env が 1 なのでこれが流れる）
scripts/install-case-fan-control-ubuntu.sh
```

入れ直しでスクリプトがすること（`do_install` を読んだ）: 設定を確かめる（BIOS の曲線との比べを含む。弱ければ何も変えずに止まる）→ ラジエーターの組があれば、初回の解析でファンが止まる時間がある旨の注意を出す（止めはしない）→ fan2go が動いていれば止める（落ちて起動し直しを待っている `activating` も止める。fan2go 自身の `onExit: restore` と unit の `ExecStopPost` が、**前の** `case-fan-restore.conf` の行ごとに BIOS の制御へ戻す）→ fan2go の実行ファイル（SHA256 が合えばそのまま）・センサーと戻しのスクリプトを置き直す → 前の記録にあって新しい設定にないチャネル（組から外したチャネル。2026-11-16 の戻しでは pwm2）がまだ手動（enable=1）なら、前の記録の値へ戻して読み戻す（戻せなければ記録を書き直さずに止まる）→ 新しい設定のチャネルの BIOS の `pwmN_enable` を `case-fan-restore.conf` に書き直す（止めたあとも enable=1 のままなら前の記録を使う）→ 設定を `fan2go config validate` で確かめてから置き換える → unit を置き直して起動し直す（`systemctl restart`）。止めてから起動するまでの短いあいだは BIOS の制御。

スクリプトが出す「初回の解析でラジエーターのファンが止まる時間がある」の注意は、pwm=0 で止まるファンのためのもの。chibihamuntu の fan2 は pwm=0 でも止まらなかった（下）。

解析の結果は `/var/lib/fan2go/fan2go.db` に残る（入れ直しでは消さない）。DB の鍵はファンの `id` だけなので、id を変えなければ入れ直しでは解析し直さない（22:59 の入れ直しで case_pwm5 について確かめた）。`--uninstall` は `/var/lib/fan2go` を消すので、外してから入れると解析はやり直しになる。

#### 初回の解析

見込みは別の作業者が fan2go 0.15.0 のソースを読んだもの。ログは `journalctl -u fan2go`、時刻は JST。

- 見込み: 失敗せずに通る。止まる点がなければ start の境界は PWM 0 になるが、使われるのは設定の `minPwm`・`startPwm`・`maxPwm`（設定に書いた値は解析の結果で上書きされない。`internal/fans/hwmon.go` の `SetStartPwm` など）。ログには「Analysis boundaries detected (before config overrides)」と出る
  - 実機で確かめた（case_pwm5、19:09 に入れたとき）: 見込みどおり。19:09:29「Fan 'case_pwm5' has not yet been analyzed, starting initialization sequence...」→ 19:10:06「start/min boundary detected at PWM 0」→ 19:10:39「max boundary confirmed at PWM 255 (threshold 1022.2 RPM)」→ 19:11:12「RPM curve analysis finished in 1m43.695s」「Analysis boundaries detected (before config overrides): Start 1, Max 255」「PWM settings of fan 'case_pwm5': Min 77, Start 77, Max 255」「Starting controller loop」
  - 実機で確かめた（rad_pwm2、22:59 に入れ直したとき）: 見込みどおり。22:59:55「Fan 'rad_pwm2' has not yet been analyzed, starting initialization sequence...」→ 23:00:32「start/min boundary detected at PWM 0」（36.835 秒）→ 23:01:05「max boundary confirmed at PWM 255 (threshold 1627.3 RPM)」（32.408 秒）→ 23:01:38「Interior coarse sampling captured 7 points」（33.643 秒）「RPM curve analysis finished in 1m42.887s」「Analysis boundaries detected (before config overrides): Start 1, Max 255」「PWM settings of fan 'rad_pwm2': Min 51, Start 51, Max 255」「Starting controller loop」
- 見込み: 入れ直しでは、id の変わらない case_pwm5 は解析し直さない
  - 実機で確かめた: 見込みどおり。22:59:55 に解析なしで「PWM settings of fan 'case_pwm5': Min 77, Start 77, Max 255」「Starting controller loop」
- 見込み: 解析のあいだ、pwm は曲線と関係なく動く: 127 → 63 → 31 → 15 → 7 → 3 → 1 → 0（止まる所の探索）、255〜191（最大の探索と確認）、32〜224（間の点）。1 点あたり約 5〜30 秒（`analysis.settleTimeout` の既定 30 秒）。合計はおそらく 1.5〜3 分、上限は約 11 分。GPU 自身のファンは別に動く
  - 実機で確かめた（case_pwm5）: 合計 1 分 43.7 秒（見込みの幅の中）。止まる所の探索は 37.582 秒、最大の探索は 33.046 秒（ログの値）
  - 実機で確かめた（rad_pwm2。5 秒ごとの記録）: 合計 1 分 42.9 秒。pwm2 は 63 → 15 → 7 → 3 → 1 → 0 と置かれ（約 25 秒、23:00:05〜23:00:32）、そのあと 223〜255、間の点 32・64・96・160・192・224
- 見込み（外れた）: fan2 は pwm=0 で止まるので、止まる所の探索のあいだ、ラジエーターのファンが止まる時間が合わせて 30 秒〜1 分、最悪 3 分前後ある
  - 実機で確かめた: **ラジエーターのファンは止まらなかった。** pwm2 が 63 → 0 と置かれた約 25 秒のあいだ、fan2 は 767 → 681〜684 RPM で回り続けた。最大の探索の 223〜255 では 1,541〜1,711 RPM、間の点は 32 で 767 RPM、64 で 773、96 で 978、160 で 1,146、192 で 1,424、224 で 1,577。fan2 は pwm=0 でも約 680 RPM（仕様の最低 650 RPM 付近）で回り続けるファンで、pwm 0〜64 では回転数がほぼ変わらない（681〜773 RPM）。解析のあいだの CPU Package は 65〜72℃、temp9 は 55〜57℃ で、直前（67〜70℃・55〜56℃）と変わらなかった
- 見込み（実機では確かめていない）: 解析の途中で fan2go を止めると、解析が終わるまで終わらず（systemd の既定の 90 秒で SIGKILL）、そのときは unit の `ExecStopPost`（case-fan-restore-bios）が BIOS の制御へ戻す。測った結果は最後にまとめて保存するので、途中で止めると次の起動で解析は最初からやり直し
- 見込み: 動いている間の RPM の検査（平均が 0 なら minPwm を上げる・全開でも 0 なら止まる）には、fan5（いつも約 475 RPM 以上）も fan2（いつも約 680 RPM 以上）も当たらない。入れ直しのあと 23:33 JST まで fan2go の再起動は 0 回

#### 入れ直しの結果（2026-11-15 22:59 JST。読むだけで確かめた）

- `fan2go.service` は 22:59:52 JST に起動し直した。active・enabled、再起動 0 回、メモリ約 14MB（23:33 JST）。入れ直しのとき、前の fan2go は SIGTERM で止まり、「case-fan-restore-bios: nct6798 pwm5 を pwm5_enable=5（BIOS の制御）へ戻しました」が出てから新しい設定で起動した
- `/etc/fan2go/fan2go.yaml` の sha256 は `--print-config`（b15ddf3）の出力と同じ。入れるスクリプトの中の root での `fan2go config validate` を通った
- `/etc/fan2go/case-fan-restore.conf` は「nct6798 5 5」「nct6798 2 5」の 2 行
- 操っているのは pwm5 と pwm2（enable=1）。pwm1・pwm4・pwm6 は enable=5（BIOS）、pwm7 は enable=0 のまま。pwm6（ポンプと見られる）は 255・約 2,580〜2,610 RPM で変わらず
- 入れ直しから 23:33 JST まで、fan2go のログに警告・エラーは 0 行。`case-fan-gpu-temp.status` は「ok 65 gpus=1」。カーネルのログに NVIDIA の Xid は 0 行（起動 16:37 JST から）

学習中（GPU 100%・約 339W）の前後:

| | 回数 | GPU | CPU Package | temp9 | pwm5 | fan5 | pwm2 | fan2 |
|---|---|---|---|---|---|---|---|---|
| 最初の曲線・前半（19:44〜21:39 JST、10 秒ごと） | 555 | 平均 66.3℃（最大 68） | 平均 71.1℃（最大 79） | 平均 58.9℃ | 平均 147 | 平均 763 RPM | 平均 153（BIOS） | 平均 1,271 RPM |
| 最初の曲線・入れ直しの直前（21:40〜22:59 JST、20 秒ごと） | 196 | 平均 64.4℃ | 平均 67.8℃ | 平均 55.5℃ | 平均 137 | 平均 726 RPM | 平均 140（BIOS） | 平均 1,209 RPM |
| 新しい設定（23:01〜23:32 JST、5〜8 秒ごと） | 235 | 平均 64.2℃（最大 65） | 平均 65.1℃（最大 71） | 平均 52.8℃ | 平均 185 | 平均 863 RPM | 平均 185 | 平均 1,423 RPM |

読み方:

- ファンは計算どおり上がった（65℃ で PWM 191。直前と比べて fan5 は約 +140 RPM、fan2 は約 +210 RPM）
- **GPU の温度は、直前と比べてほとんど変わっていない**（64.4℃ → 64.2℃。nvidia-smi の 1℃ 刻みの中）。夜になって、最初の曲線のままでも 66.3 → 64.4℃ に下がっていた（部屋の温度の変化と見られる。未確認）ので、前半の 66.3℃ と比べて「2℃ 下がった」とは言えない
- CPU は下がった（Package 67.8 → 65.1℃、temp9 55.5 → 52.8℃）
- GPU 自身のファンは、最初の曲線のとき（19:13 JST、GPU 67℃）77%、新しい設定（23:33 JST、GPU 65℃）73%（どちらも 1 回の読み）。GPU のファンが自分で温度を保つので、ケースの風が増えたぶんは GPU の温度でなく GPU のファンの回転に出る見込み（確かめるには GPU のファンの回転も記録する必要がある。していない）
- 音と効き目を見て、曲線を戻す・変えるのは本人が決める

学習の合間（新しい設定。23:19:54〜23:28 JST、GPU 0%）:

- GPU 53 → 39〜42℃。pwm5 163 → 77（約 50 秒で）・fan5 833 → 520〜531 RPM、pwm2 163 → 89〜103・fan2 1,366 → 904〜1,017 RPM。合間の平均は GPU 41.6℃、Package 40.4℃、temp9 38.0℃、pwm5 82、fan5 543 RPM、pwm2 98、fan2 973 RPM
- 学習に戻ると（23:28:14 JST〜）、pwm5・pwm2 は 91・108 → 122 → 約 4 分後に 191 へ上がり、fan5 878 RPM・fan2 1,459 RPM（23:32:34 JST）
- 最初の曲線での合間（20:43〜20:55 JST）は pwm5 平均 79・fan5 548 RPM、pwm2（BIOS）平均 94・fan2 967 RPM。新しい設定の合間の pwm2（平均 98）は、BIOS のとき（平均 94）とほぼ同じ
- 「GPU に負荷がかかるとケースファン（とラジエーターのファン）の pwm と回転数が上がり、負荷を止めると下がる」（issue 6 の完了条件）を、最初の曲線（19:19〜19:29 JST の合間）と新しい設定（23:19〜23:28 JST の合間）の両方で確かめた

pwm2 と BIOS の曲線（記録から）:

- 入れ直しのあとの 344 回の記録（23:01:45〜23:32 JST）で、temp9 の値を BIOS の曲線（20:51 45:102 65:178 70:255）に入れた値と pwm2 を比べた。**341 回は BIOS の値以上。3 回だけ下回った**: 23:27:51（temp9 39.5℃、BIOS 90.8、pwm2 89）、23:27:56（43.0℃、97.9、96）、23:28:02（44.5℃、101.0、100）。差は最大 1.9（PWM 0..255。約 0.7%）
- 3 回とも、学習が合間から戻って temp9 が 10 秒ほどで 35 → 44.5℃ に上がったとき。fan2go の温度の平均（約 10 秒）の遅れによる。入れる前に見込んでいた遅れで、3℃ の寄せではこれより急な上がりは埋まらない
- 学習中は GPU の曲線が決めるので、pwm2 は BIOS の値（temp9 52.8℃ で約 132）より大きく上（平均 185）
- 直す案（していない。本人が決める）: 主の CPU の曲線の寄せを 3℃ から 5〜6℃ に広げると、この大きさの上がりは埋まる（合間の pwm2 が 10 前後上がる。入れ直しが要る）。それでも、もっと急な上がりでは 10 秒ほどの遅れは残る（窓はセンサーごとに変えられない）

入れたあとの確かめ方:

```bash
systemctl status fan2go                           # active (running)
cat /run/fan2go/case-fan-gpu-temp.status          # 「<時刻> ok <GPU の℃> gpus=1」
scripts/install-case-fan-control-ubuntu.sh --probe   # pwm5 の enable=1（fan2go が操っている）、pwm2・pwm6 などは BIOS のまま。RPM。（組を使う env なら pwm2 も 1 で、見立てに BIOS の曲線との比べ）
cat /etc/fan2go/case-fan-restore.conf             # 「nct6798 5 5」の 1 行（組を使っていたときは「nct6798 2 5」との 2 行）
journalctl -u fan2go -b --no-pager | grep -E "analyzed|boundar|PWM settings"   # 解析の有無と PWM settings
```

`case-fan-gpu-temp.status` の行は、chibihamuntu では `NVIDIA_EXPECTED_GPUS=0` なので枚数で failsafe にはならず、見えた枚数がそのまま `gpus=1` と出る（dekahamuntu は 2 枚を期待して `gpus=2`）。`nvidia-smi` が失敗する・1.2 秒で返らない・GPU が 1 枚も見えない・数でない値のときは「failsafe 100 <理由>」で、ケースファンとラジエーターのファンは全開になる。

#### 戻した（2026-11-16）

本人の決めで、19:09 JST に入れた最初の形に戻した: ケースファン（pwm5）だけを fan2go で `max(GPU の曲線, CPU の曲線)` で回し、GPU の曲線は dekahamuntu と同じ `45:30 60:45 70:65 78:85 83:100`。ラジエーターのファン（pwm2）は fan2go で操らず、BIOS の制御（SmartFan IV、`pwm2_enable=5`）に戻す。CPU の曲線・最低のデューティ・チャネルは変えない。

- 理由: 執事が「ファンは上がった（ケースファン 726 → 863 RPM、ラジエーター 1,209 → 1,423 RPM）が、学習中の GPU の温度は平均 64.4℃ → 64.2℃ でほとんど変わらなかった。曲線をこのままにするか戻すか」と聞き、本人が「fan, そうなんだ。じゃあ戻そうかな。わりと音が変わったし。」と答えた（上の「入れ直しの結果」）
- env: `CASE_FAN_GPU_CURVE` を最初の値へ、`CASE_FAN_RAD_CHANNELS` を空に。ほかの `CASE_FAN_RAD_*` は試した値のまま残す（`CASE_FAN_RAD_CHANNELS` が空なら読まれない）。もう一度試すなら `CASE_FAN_RAD_CHANNELS` を 2 にして入れ直す
- 書き出す fan2go の設定は、19:09 JST に入れたとき（commit 551a83a・9845cca の env とスクリプト）の `--print-config` とバイト単位で同じ（sha256 `9bb0261a8f62e38318050765904d918c9ed40808c3b14c743726c2cf7e75b21f`。2026-11-16 に実機で sudo なしで比べた）。fans は `case_pwm5` の 1 つ
- スクリプトのラジエーターの組の機能・`--identify --stop`・試験は残す

入れ直しのときの pwm2 の戻り方（スクリプトとソースを読んだ。実機ではまだ）:

1. 入れるスクリプトが fan2go を止める。このとき fan2go 自身（`rad_pwm2` の `onExit: restore`）と unit の `ExecStopPost`（`case-fan-restore-bios`）が、前の記録（`nct6798 5 5`・`nct6798 2 5`）で pwm5・pwm2 を `enable=5` へ戻す。記録を書き直すのはこのあと
2. 記録を書き直す前に、前の記録にあって新しい設定にないチャネル（pwm2）を読む。enable が 5 ならそのまま記録から外す。1（手動）のまま残っていれば、前の記録の 5 へ戻して読み戻す。戻せなければ記録を書き直さずに止まる（前の記録が残るので、次に fan2go が止まるときにも ExecStopPost が pwm2 を戻しに行く）。この確かめは 2026-11-16 に足した。前は、戻しが効かなかったときに pwm2 が手動のまま（固定の値で）取り残されても気づけなかった
3. 新しい記録は `nct6798 5 5` の 1 行。新しい fan2go は pwm2 に触らない

見込み:

- 初回の解析は走らない（`case_pwm5` の id は変わらず、解析の結果は `/var/lib/fan2go/fan2go.db` に残っている）。ラジエーターの組がないので、解析の注意も出ない
- 入れ直しのあいだ、ラジエーターのファンは fan2go が止まった時点で BIOS の曲線（temp9 で引く）へ戻り、そのあとずっと BIOS のまま。学習中なら pwm2 は約 190 から BIOS の値（temp9 55℃ ごろで約 140）へ、fan2 は約 1,420 → 約 1,210 RPM へ下がる見込み（BIOS は遅れなしで値を置く）。ケースファンは止めてから起動するまでの数秒だけ BIOS の制御で、そのあと最初の曲線へ毎秒 15 ずつ寄る（学習中 GPU 64〜66℃ なら pwm5 約 135〜150）
- 2026-11-16 02:51 JST の再起動のあと、fan2go は GPU の温度を読めずに全開になっていた（下の「再起動のあと GPU の温度が読めず全開になる」）。本人が 02:59:47 JST に写し `~/nix-config-issue6`（commit 03afbf9 の中身。unit は直す前の版）で入れ直し、止めた時点で `case-fan-restore-bios` が pwm5・pwm2 を `enable=5` へ戻し、起動し直した fan2go は GPU を読めた（`ok 31 gpus=1`）。`/etc/fan2go/fan2go.yaml` は上の sha256、記録は「nct6798 5 5」になった（執事が読むだけで確かめた）。unit は直す前の版のままなので、次の再起動でまた全開になりうる。直した unit は、同じ入れるスクリプトの流し直しで入る

入れたあとに読むだけで確かめること:

```bash
systemctl is-active fan2go; systemctl show fan2go -p NRestarts     # active、0
cat /run/fan2go/case-fan-gpu-temp.status                            # 「<時刻> ok <GPU の℃> gpus=1」（failsafe でない）
cat /etc/fan2go/case-fan-restore.conf                               # 「nct6798 5 5」の 1 行
d=$(grep -l '^nct6798$' /sys/class/hwmon/hwmon*/name | xargs dirname)
for c in 2 5 6; do echo "pwm$c enable=$(cat $d/pwm${c}_enable) pwm=$(cat $d/pwm$c) fan=$(cat $d/fan${c}_input)"; done
#   pwm2 enable=5（BIOS）、pwm5 enable=1（fan2go）、pwm6 enable=5 pwm=255
sha256sum /etc/fan2go/fan2go.yaml                                   # 9bb0261a…b21f（上の値）
journalctl -u fan2go -b --no-pager | grep -E "restore-bios|analyzed|PWM settings" | tail   # pwm2・pwm5 を戻した行、解析なし、case_pwm5 だけ
```

#### 再起動のあと GPU の温度が読めず全開になる（2026-11-16 に直した）

起きたこと（2026-11-16 02:51 JST の再起動。読むだけで確かめた）: nct6775 は自動で読み込まれ（`/etc/modules-load.d/case-fan-control.conf`）、fan2go も自分で立ち上がった（active・enabled、再起動 0 回）。ただし `case-fan-gpu-temp.status` が「failsafe 100 nvidia-smi が失敗した: Failed to initialize NVML: Unknown Error」のままで、ケースファンとラジエーターのファンが全開（pwm5・pwm2 とも 255。fan5 約 1,025 RPM、fan2 約 1,690 RPM）。ログインした端末からの `nvidia-smi` は読めた（43℃）。このとき pwm5・pwm2 の `enable` は 0（全開）と読めた（fan2go が操っているときの 1 ではなかった。理由は確かめていない）。

原因（確かめた）:

- unit は NVIDIA のデバイスを `DeviceAllow=/dev/nvidiactl rw`・`/dev/nvidia0`〜`3`・`/dev/nvidia-uvm` などのパスで許していた。`man systemd.resource-control`（systemd 255）では、パスの指定は起動の時点でノードを読んでメジャー・マイナーに直す（ないものは許す一覧に入らない）。`DeviceAllow` があると、一覧にないデバイスは eBPF で拒まれ、`+` の付いた実行でも外れない
- `journalctl -b`: nvidia.ko は 02:51:33.12 に読み込まれた（`/proc/devices` の「nvidia」はこのときできる）。fan2go の起動の 02:51:34.842 に systemd が「Couldn't stat device /dev/nvidiactl: No such file or directory」（`/dev/nvidia0`〜`3`・`/dev/nvidia-uvm`・`/dev/nvidia-uvm-tools`・`/dev/nvidia-caps/*` も）を出し、02:51:34.843 に fan2go が起動した。ノードは udev の `71-nvidia.rules`（ドライバが GPU を掴んだあとの `ub-device-create`）が作り、時刻は 02:51:34.87 ごろ（nvidia-persistenced の起動 02:51:34.871 と同じころ）。`After=nvidia-persistenced.service` は、nvidia-persistenced が udev からあとで呼ばれるので、起動の順を縛っていなかった
- `nvidia-smi` を strace の inject で `/dev/nvidiactl` の open だけ EPERM にすると、同じ「Failed to initialize NVML: Unknown Error」（終了コード 255）になった。`/dev/nvidia0` だけだと「No devices were found」。`/dev/nvidia-uvm` と `/dev/nvidia-caps/*` の作成は拒んでも温度を読めた（chibihamuntu、sudo なし）
- 入れ直し（fan2go の起動し直し）では、ノードがもうあるので許しに入り、読める（02:59:47 JST の本人の入れ直しで `ok 31 gpus=1` になった）
- `/dev/nvidia-caps/*` は、もともと効いていなかった（パスの指定にワイルドカードは使えない）

直し方（`systemd/fan2go.service`）:

- NVIDIA のデバイスはデバイスの種類で許す: `DeviceAllow=char-nvidia rw`（`/proc/devices` の「nvidia」= メジャー 195。`/dev/nvidia0`〜N・`/dev/nvidiactl`・`/dev/nvidia-modeset`）。メジャー番号で許すので、ノードがあとからできても読める。古いドライバで 195 の名前が「nvidia-frontend」のときのために `char-nvidia-frontend rw` も書く（名前がなければ何も足さない）。メジャー番号は機械で違う（nvidia-uvm は chibihamuntu 510・dekahamuntu 507、nvidia-caps は 235・234）が、名前は両方とも同じ（595.99.02 の open）
- 種類の指定も、起動の時点で `/proc/devices` にあるものだけが効く。man が勧めるとおり `Wants=`・`After=modprobe@nvidia.service` で nvidia.ko を先に読み込ませる。`modprobe@.service` は `ExecStart=-/sbin/modprobe -abq %i` で、失敗しても成功で終わるので、GPU もドライバもない機械・GPU がバスから落ちた機械でも fan2go は起動し、読めなければいままでどおり全開側（100℃）で回る。`Requires=`・`ExecStartPre` の待ち・`Condition` は足さない（起動を止めない）。ノードを待つ `ExecStartPre` は効かない（eBPF は ExecStartPre の前に決まる）。modprobe@ は `Before=sysinit.target` なので、nvidia.ko の読み込みが sysinit の前に寄る（ふだんも udev がこのころ読み込んでいる）。modprobe が固まったときの上限は systemd の既定の 90 秒で、そのあいだファンは BIOS の制御
- 許しは広げすぎない: 種類のワイルドカード（`char-nvidia*` は nvidia-uvm・nvlink・nvswitch まで入る）は使わない。`nvidia-smi` に要らない `/dev/nvidia-uvm`・`/dev/nvidia-uvm-tools`・`/dev/nvidia-caps/*` は外した。広がったのはメジャー 195 の残り（`/dev/nvidia-modeset` と `/dev/nvidia4` 以降）だけ
- 起動の直後、ノードができる前の読み（1 回か 2 回）は failsafe になりうる。ノードができれば、起動し直さなくても次の読み（1 秒ごと）から読める
- ほかの締め（`ExecStopPost` で BIOS へ戻す、`ProtectSystem=strict` など）は変えていない。試験（`tests/test_case_fan_control.py` の `UnitFileTests`）が、パスで NVIDIA を許していないこと・ワイルドカードがないこと・modprobe@ の順・強い依存がないこと・締めが残っていること・`systemd-analyze verify` が通ることを見る

入れ直しのあと・再起動のあとに読むだけで確かめること（sudo なし）:

```bash
scripts/install-case-fan-control-ubuntu.sh --check                               # 全部「同じ」で終了コード 0（下の「入っているものの確かめ」）
systemctl show fan2go -p Wants -p After | tr ' ' '\n' | grep modprobe@nvidia    # 2 行（Wants と After）
systemctl show fan2go -p DeviceAllow                                             # char-nvidia rw があり、/dev/nvidia… がない
cat /run/fan2go/case-fan-gpu-temp.status                                         # 「<時刻> ok <℃> gpus=1」（dekahamuntu は gpus=2）。時刻が今
journalctl -b -o short-precise --no-pager | grep -E "modprobe@nvidia|Couldn't stat|Started fan2go"   # modprobe@nvidia が fan2go の前、/dev/nvidia の Couldn't stat がない
d=$(grep -l '^nct6798$' /sys/class/hwmon/hwmon*/name | xargs dirname); echo "pwm5 enable=$(cat $d/pwm5_enable) pwm=$(cat $d/pwm5)"   # enable=1、pwm は 255 でない（曲線の値）
```

2026-12-04（日本時間）の記録（issue 10 のエージェントが両機を ssh で読むだけで見た。sudo なし。時刻は UTC）:

- chibihamuntu: 直した unit（sha256 `140ff639…`、2026-11-30 11:17 に入れたもの）が入っている。起動は 2026-12-03 17:35:03。`journalctl -b` では、17:35:09.94 に `modprobe@nvidia.service` が始まり、17:35:10.16 に終わり、17:35:10.26 に NVRM（nvidia.ko）の読み込み、ノード（`/dev/nvidiactl` ほか）は 17:35:12.468、fan2go の起動は 17:35:12.541。「Couldn't stat device」は出ていない。起こし直しなし（`NRestarts=0`、`ActiveEnterTimestamp` 17:35:12）で `ok 57 gpus=1`。**直した unit は再起動をまたいで効いた**（この起動では、ノードは fan2go の起動の 0.07 秒前にできていた）
- dekahamuntu: **また起きた。** `/etc/systemd/system/fan2go.service` が古い版のまま（sha256 `6340893c…`、2026-11-13 10:42 に入れたもの。`DeviceAllow=/dev/nvidiactl rw`・`/dev/nvidia0`〜`3` などパスで許す版。`modprobe@nvidia` なし）。起動は 2026-12-03 17:43:20。`journalctl -b` では、17:43:22.768 に NVRM（nvidia.ko 595.99.02）の読み込み、17:43:24.362 に systemd が「Couldn't stat device /dev/nvidiactl: No such file or directory」（`/dev/nvidia0`〜`3`・`/dev/nvidia-uvm`・`/dev/nvidia-uvm-tools`・`/dev/nvidia-caps/*` も）を出して fan2go が起動。`/dev/nvidiactl`・`/dev/nvidia0`・`/dev/nvidia1`・`/dev/nvidia-uvm` ができたのは 17:43:26.07（nvidia-persistenced の起動 17:43:26.10 と同じころ）で、fan2go の起動はノードの 1.7 秒前だった。`case-fan-gpu-temp.status` は「failsafe 100 nvidia-smi が失敗した: Failed to initialize NVML: Unknown Error」で全開。本人が 17:45:27 に `sudo systemctl restart fan2go` して `ok … gpus=2` になった
- dekahamuntu でまた起きたのは、直した unit を入れていなかったから。実機のチェックアウト（`~/.config/nix-config`、develop の 715a068）には直した unit（sha256 `140ff639…`）があったが、入れるスクリプトを流し直していなかった。`/usr/local/sbin/case-fan-gpu-temp`・`case-fan-restore-bios` はチェックアウトと同じ、`/etc/fan2go/fan2go.yaml` は `--print-config` の出力と同じで、違うのは unit だけ
- リポジトリでは直っているのに、実機に入っている unit が古いままで、それに気づく手段がなかった。そのために `--check` を足した（下）

直した unit でも、起動の直後、ノードができる前の読みは failsafe になりうる（上の「直し方」。直した unit では fan2go は `modprobe@nvidia` のあとに起動するが、ノードは udev があとで作るので、前後はその起動しだい）。ノードができれば、起こし直さなくても次の読み（1 秒ごと）から読める。古い unit では、起こし直すまで読めない。

この仕組みの確かめ（2026-12-04、issue 10 のエージェントが手元のコンテナで再現した。ubuntu:24.04、systemd 255.4-1ubuntu8.19、cgroup v2。実機は 255.4-1ubuntu8.18。実機では確かめていない。chibihamuntu の 2026-12-03 の起動は、ノードのほうが先だった）:

- やり方: `DeviceAllow=/dev/null rw` に加えて、まだないノード `/dev/latedev` を (a) パス `DeviceAllow=/dev/latedev rw` で許す unit と、(b) 種類 `DeviceAllow=char-mem rw` で許す unit を起こし、そのあとで `mknod /dev/latedev c 1 11`（メジャー 1 = mem。DevicePolicy が閉じていても常に許される `/dev/null`・`/dev/zero` などでない番号）を作って、unit の中から 1 秒ごとに open した
- 結果: (a) は systemd が「Couldn't stat device /dev/latedev: No such file or directory」を出し、ノードができたあとも open が「Operation not permitted」のまま（dekahamuntu の形）。(b) は起こし直さずに open できた。(a) も、ノードがある状態で起こし直すと open できた（本人の `systemctl restart fan2go` と同じ）

入っているものの確かめ（`--check`。読むだけ。sudo 不要。何も書かない）:

- 比べるもの: `/etc/systemd/system/fan2go.service` ↔ `systemd/fan2go.service`、`/usr/local/sbin/case-fan-gpu-temp` ↔ `scripts/case-fan-gpu-temp.sh`、`/usr/local/sbin/case-fan-restore-bios` ↔ `scripts/case-fan-restore-bios.sh`、`/etc/fan2go/fan2go.yaml` ↔ `--print-config` の出力（いまの env と sysfs から書くもの）。違えば sha256 の頭 8 桁と、差を見る `diff -u` のコマンドを出す
- systemd が読み込んでいる unit（`systemctl show fan2go`）: `NeedDaemonReload=yes`（ファイルを替えたのに読み込み直していない）、`DeviceAllow` に `/dev/nvidia` で始まるパスがある、`char-nvidia` がない、を「違う」とする。あわせて `UnitFileState=enabled`・`ActiveState=active` も見る。`systemctl show` が失敗したときは「読めない」（同じとは言わない）。`systemctl show fan2go.service -p … -p DeviceAllow` の出力の形（`DeviceAllow=<指定> <rw>` が 1 行ずつ、`LoadState=loaded` など）は、2026-12-04 に両機の実物で見て、`--check` の読み方と合っている
- GPU の温度の最後の読み（`/run/fan2go/case-fan-gpu-temp.status`）を 1 行出す。failsafe なら「全開側」と出し、0 でない終了にする（入っているものの差ではないが、「いま正しく動いているか」を見る道具なので）
- 1 行ごとに「同じ」「違う」「読めない」（読みは「読めている」「全開側」）。終了コードは、全部同じなら 0、違う・読めない・全開側が 1 つでもあれば 1。違うものがあれば、最後に次の一手（`scripts/install-case-fan-control-ubuntu.sh` を流し直す。sudo）を出す
- `CASE_FAN_CONTROL=0` のホストでは、何も入っていなければその旨を出して 0。unit などが残っていれば、それを出して 1（次の一手は `--uninstall`）
- fan2go の実行ファイルは比べない（版と SHA256 は入れるスクリプトが入れるときに確かめる）
- いつ流すか: `git pull` のあと、再起動の前。再起動の直後に流して「全開側」と出たら、少し待ってからもう一度（上のとおり、ノードができれば次の読みから読める）
- 試験は `tests/test_case_fan_control.py` の `CheckTests`（にせの `/etc`・`/usr/local`・`/run` の木と、にせの `systemctl`。macOS でも流れる。Linux（ubuntu:24.04 のコンテナ、systemd 255.4）でも全件通した（2026-12-04））

dekahamuntu に入れる手順（本人が流す。sudo が要る。2026-12-04 の時点で、エージェントは実機に入れていない）:

```bash
cd ~/.config/nix-config && git pull    # 2026-12-04 の時点で origin/develop より 58 commit 遅れ。--check はこの変更（issue 10）が develop に入ってから使える

# 1. 比べる（sudo 不要）。「違う: unit」「違う: 読み込まれた DeviceAllow が NVIDIA のデバイスをパスで許している」が出て、終了コード 1 の見込み
scripts/install-case-fan-control-ubuntu.sh --check

# 2. 入れ直す（sudo で自分を起動し直す）。unit を入れ直して daemon-reload し、fan2go を起こし直す。
#    fan2go.yaml は変わらない（ファンの id も変わらない）ので、初回の解析は走らない。
#    止めてから起動するまでの数秒は、ケースファンが BIOS の制御
scripts/install-case-fan-control-ubuntu.sh

# 3. もう一度比べる。全部「同じ」で終了コード 0
scripts/install-case-fan-control-ubuntu.sh --check
```

そのあと、次に再起動したときに、上の「入れ直しのあと・再起動のあとに読むだけで確かめること」の手順で `gpus=2` を見る（dekahamuntu には pwm5 がないので、最後の行は `nct6799` の pwm1・3・4・6 に読み替える）。

#### 外し方（止めると BIOS の制御へ戻る）

```bash
sudo systemctl stop fan2go            # 一時的に BIOS の制御へ（起動すればまた操る）
sudo systemctl disable --now fan2go   # 次の起動からも操らない
scripts/install-case-fan-control-ubuntu.sh --uninstall   # 全部外す（unit・設定・fan2go・modules-load）
```

`--uninstall` のあとは env の `CASE_FAN_CONTROL` を 0 に戻す（1 のままだと、次に `configure-ubuntu-hardware.sh` を流したときに入れ直される）。

#### 残っていること

- 実機のチェックアウト（`~/.config/nix-config`）は origin/develop のまま（env は `CASE_FAN_CONTROL=0` の古い版）。この変更が develop に入ったら、実機で `git pull` する。それまで実機のチェックアウトで入れるスクリプトを流すと「切ってあります。何も変えていません」で終わる（外しはしない）。pull のあと、写し `~/nix-config-issue6` は消してよい
- **再起動のあと、fan2go が GPU の温度を読めず全開になる（2026-11-16 02:51 JST の起動で見た）。unit は直した（上の「[再起動のあと GPU の温度が読めず全開になる](#再起動のあと-gpu-の温度が読めず全開になる2026-11-16-に直した)」）。** chibihamuntu は、直した unit で 2026-12-03 17:35 UTC の起動をまたいで `ok 57 gpus=1` になったのを確かめた（2026-12-04 の記録）。dekahamuntu は直した unit を入れていなかったので、2026-12-03 17:43 UTC の起動でまた全開になった。残りは、本人が dekahamuntu に入れること（上の「dekahamuntu に入れる手順」）と、そのあとの再起動で `gpus=2` を見ること。全開のときに pwm5・pwm2 の `enable` が 0 と読めた理由は確かめていない
- `systemctl stop fan2go` で pwm2・pwm5 が BIOS の制御（enable=5）へ戻ること。入れ直しのときに pwm5 が戻ったのはログで見た。pwm2 は、2026-11-16 の戻しの入れ直しで確かめる（上の「戻した（2026-11-16）」）
- （ラジエーターの組をやめたので、いまは要らない。もう一度試すときに）CPU だけに強い負荷がかかったとき（GPU が冷えているとき）の pwm2。記録は学習と合間だけ。BIOS の曲線をわずかに下回った 3 回（上の「pwm2 と BIOS の曲線」）を受けて、主の CPU の曲線の寄せを広げるかは本人が決める
- ケースの付属ファン 6 つが全部 pwm5 につながっているか
- GPU のファンの回転の前後の比べ（ケースの風が増えたぶんが GPU のファンの回転に出ているか）
- ラジエーターのファンとケースファンの音: 前へ寄せた曲線とラジエーターの組で「わりと音が変わった」（本人）ので、2026-11-16 に戻した

## ComfyUI

NVIDIAドライバの再起動後、専用uv環境へComfyUIを導入する。

```bash
~/.config/nix-config/scripts/install-comfyui-ubuntu.sh
```

インストーラは次を行う。

- `~/ComfyUI`へ公式リポジトリをclone（ホストの設定の `COMFY_REF` が空でなければ、cloneしたあとその版を `checkout --detach` する。取得済みなら触らない）
- Python 3.12の`.venv`を作成
- NVIDIA向けPyTorchとComfyUI依存を導入
- PyTorchからGPUの名前・世代（sm_86 / sm_120）とVRAM、既定のデバイス（`cuda:0`）を確認
- ホストの設定に `COMFY_CUDA_DEVICES` があれば、unitに `CUDA_VISIBLE_DEVICES` を書いてそのGPUだけを使う（chibihamuntuでは書かない）。複数を書くと最初のGPUが既定のデバイスになり、ほかのGPUはノード（`Select CLIP Device` など）で指定したときだけ使われる（dekahamuntuは `0,1`。[dekahamuntu-setup.md の 2-9](dekahamuntu-setup.md#2-9-comfyui-の更新v0452と-minimax-h3-image)）
- `comfyui.service`をsystemd user serviceとして登録・起動
- ホストの設定に `COMFY_EXTRA_INSTANCES` があれば、2 つ目以降の常駐（`comfyui-<名前>.service`）も書いて enable・起動する（下の「2 つ目以降の常駐」。chibihamuntuでは書かない）
- ホストの設定に `COMFY_SECRET_ENV` があれば、`comfyui.service` に `~/.secrets/.env.secrets` からその名前の変数だけを渡す（下の「ComfyUI にシークレットを渡す」。dekahamuntuでは渡さない）
- lingerを有効にし、ログイン前から自動起動

ComfyUIは`127.0.0.1:8188`だけで待ち受ける。インストール後、Tailscale Serveを設定する。

```bash
~/.config/nix-config/scripts/configure-comfyui-tailscale-serve.sh
```

ホストで公開するものが決まっていれば、`hosts/ubuntu/<ホスト名>.env` の `TAILSCALE_SERVE`（「HTTPSのポート=127.0.0.1のポート」の一覧）にまとめて書き、こちらで揃えてもよい（何度流してもよい。一覧にないServeは `--prune` のときだけ外す。`--dry-run` で変えるコマンドだけ表示）:

```bash
~/.config/nix-config/scripts/configure-tailscale-serve-ubuntu.sh --dry-run
~/.config/nix-config/scripts/configure-tailscale-serve-ubuntu.sh
```

`install-tailscale-ubuntu.sh` が `tailscale set --operator=$USER` を設定するので、serve の変更に sudo は要らない（operator が無い機械では sudo に落ちる）。

表示された`https://<hostname>.<tailnet>.ts.net`を、同じtailnetへ登録した端末から開く。`--bg`で登録したServe設定はTailscale daemonへ保存され、UbuntuやTailscaleの再起動後も復帰する。

Tailscale Serveはtailnet内だけの公開であり、インターネット公開するFunnelは使用しない。LAN全体へ公開する`--listen 0.0.0.0`も使用しない。tailnetのAccess Controlsを変更している場合は、接続元からUbuntuのHTTPSへの通信が許可されている必要がある。

Serveの状態:

```bash
sudo tailscale serve status
```

Serveを利用できない場合の代替として、SSHトンネルでも接続できる。

```bash
ssh -N -L 8188:127.0.0.1:8188 chibiham@<TAILSCALE_IP>
```

この場合はトンネルを開いたまま、ブラウザで <http://127.0.0.1:8188> を開く。

状態とログ:

```bash
systemctl --user status comfyui --no-pager
journalctl --user -u comfyui -f
```

モデルはインストール時には自動取得しない。チェックポイントは`~/ComfyUI/models/checkpoints/`へ配置する。
Civitaiのモデルは`civitai-download <URL>`（Claude Codeからは`civitai-download` skill）で、
種別に応じた`~/ComfyUI/models/`以下へ取得できる。`CIVITAI_TOKEN`は上記のchibihamuntu Vaultから展開する。モデルごとにVAE、text encoder、diffusion modelなどの配置先が異なる場合は、そのモデルの公式手順に従う。
MiniMax H3 Image（画像）の重みは `scripts/install-minimax-h3-image-ubuntu.sh` が revision と sha256 を固定して置く（版はホストの設定の `H3_IMAGE_MODELS` か引数。[dekahamuntu-setup.md の 2-9](dekahamuntu-setup.md#2-9-comfyui-の更新v0452と-minimax-h3-image)）。

unitだけを書き直す場合（`COMFY_CUDA_DEVICES`・`COMFY_EXTRA_ARGS` を変えたとき。sudoなし）:

```bash
~/.config/nix-config/scripts/install-comfyui-ubuntu.sh --unit-only
```

- CUDAの動作確認とunitの書き出しだけをする（apt・clone・venv・PyTorch・依存・lingerは飛ばす）。導入済みの `~/ComfyUI/.venv` がなければ止まる
- 何もしないのは、今のunitと同じで、前回の適用の途中の印がなく、`comfyui.service` が動いているときだけ。どれかが欠ければ（unitが違えば差（`diff -u`）を表示し）、ComfyUIのキューが空なのを確かめてから、印を置き、（違えば）書き、`daemon-reload` と `restart` をして、起動を待ち、印を消す（下の「更新」と同じ確かめ。`--force` でキューを確かめない）
- 途中（書き出し・`daemon-reload`・`restart`・起動の待ち）で失敗したら、失敗した段を表示して終了コード 1 で止まり、印 `~/.local/state/comfyui-update/unit-apply-pending`（`XDG_STATE_HOME` があればその下）が残る。原因を直して同じコマンドを流し直せば、ファイルが同じでも続きから適用する
- 2 つ目以降の常駐があれば、常駐ごとに同じ決まりで見る（下の「2 つ目以降の常駐」）

### ComfyUI にシークレットを渡す（COMFY_SECRET_ENV）

第三者のノードが API キーを ComfyUI のプロセスの環境変数から読むときに使う（chibiham-ai #138。chibihamuntu の `OPENROUTER_API_KEY`）。
`hosts/ubuntu/<ホスト名>.env` の `COMFY_SECRET_ENV` に環境変数の名前を空白区切りで書く（chibihamuntu は `OPENROUTER_API_KEY`。既定と dekahamuntu は空）。

- 挙げた名前だけを `~/.secrets/.env.secrets`（`update-secrets` が書く）から渡す。ほかのシークレット（`CIVITAI_TOKEN`・`RCLONE_CONFIG_R2_*` など）は ComfyUI に渡さない。ComfyUI のノードは任意のコードを動かせるので、要るものだけにする
- 渡すのは `comfyui.service`（8188）だけ。2 つ目以降の常駐（`COMFY_EXTRA_INSTANCES`）には渡さない
- `install-comfyui-ubuntu.sh`（`--unit-only` も）が `scripts/comfyui-secret-env.sh` を `~/.local/libexec/comfyui-secret-env` に置き、unit に次の 3 行を足す。値は unit に書かない:

  ```ini
  ExecStartPre=-/home/chibiham/.local/libexec/comfyui-secret-env %t/comfyui-secret.env OPENROUTER_API_KEY
  EnvironmentFile=-%t/comfyui-secret.env
  ExecStopPost=-/bin/rm -f %t/comfyui-secret.env
  ```

  起動のたびに、ヘルパーが `%t/comfyui-secret.env`（`/run/user/<uid>`。tmpfs、0600）を空にしてから挙げた名前の行だけを `名前=値` で書き、systemd がそれを ExecStart の直前に読む（systemd.exec(5) の EnvironmentFile=）。止めたら消す
- `.env.secrets` がない・その名前の行がないときは、渡さずに ComfyUI を起動する（journal に「…にないので渡しません」）。`.env.secrets` から消した値は、次の起動で消える
- 値は英数字と `_ . : / + = @ -` だけを受け付ける（EnvironmentFile が引用符・`\`・`$` などを読み替えるため）。ほかの文字があればその名前を渡さず、名前だけを journal に出す。値は journal に出さない
- 空なら unit も出力も足す前と同じで、ヘルパーも置かない。ヘルパーだけが変わったときは `--unit-only` が書き直すが、起こし直さない（次の起動から効く）
- 確かめ: `systemctl --user show comfyui.service -p EnvironmentFiles`、`journalctl --user -u comfyui | grep comfyui-secret-env`（「ComfyUI に渡す変数: OPENROUTER_API_KEY（値は出しません）」）。値そのものは表示しない

#### chibihamuntu への入れ方（本人が流す。sudo は要らない）

```bash
# 1. 1Password の chibihamuntu Vault に、アイテム OPENROUTER_API_KEY（credential フィールドにキー）を作る。
#    作る前に 3 を流すと op inject が全体で失敗する（前の .env.secrets はそのまま残る）

# 2. 取り込んで Home Manager を適用する（env.tpl に OPENROUTER_API_KEY の参照が足される）
cd ~/.config/nix-config && git pull
nix run ~/.config/nix-config#home-manager -- switch --flake ~/.config/nix-config#$USER@ubuntu-server

# 3. .env.secrets を作り直す
update-secrets

# 4. ComfyUI のキューが空なのを確かめてから、unit を書き直して ComfyUI を起こし直す（差が出る。キューが空でなければ止まる）
~/.config/nix-config/scripts/install-comfyui-ubuntu.sh --unit-only
```

1 を後に回しても、4 は通り ComfyUI は渡さずに起動する。あとから 1・3 をしたら、`systemctl --user restart comfyui.service`（キューが空なとき）で渡る。
外すときは `COMFY_SECRET_ENV` を空にして `--unit-only`（`~/.local/libexec/comfyui-secret-env` は残るので、要らなければ手で消す）。

### 2 つ目以降の常駐（COMFY_EXTRA_INSTANCES）

ComfyUI は 1 つの常駐で 1 度に 1 つの job しか回さない。GPU が 2 枚以上ある機械では、GPU ごとに常駐を 1 つずつ立てて、art-studio が空いているほうへ投げる（dekahamuntu。chibiham-ai の ADR 0016）。ホストの設定に「名前:ポート:見せるGPU」を空白区切りで書く:

```bash
# hosts/ubuntu/dekahamuntu.env
: "${COMFY_EXTRA_INSTANCES:=gpu1:8189:1}"
```

- `install-comfyui-ubuntu.sh`（`--unit-only` も）が `comfyui-<名前>.service` を書き、enable して起こす。中身は `comfyui.service` と同じ置き場（`WorkingDirectory`・venv・`main.py`。models・custom_nodes・user・input・output も共有）で、違うのは次だけ:
  - `CUDA_DEVICE_ORDER=PCI_BUS_ID`・`CUDA_VISIBLE_DEVICES=<見せるGPU>`（中では `cuda:0` がそのGPU）
  - `--port <ポート>`（`--listen 127.0.0.1` は同じ）
  - `--temp-directory <ComfyUI>/temp-<名前>`。ComfyUI（v0.45.2）は `<D>/temp` を temp にし、起動のたびに消す（`main.py` の `start_comfyui` → `app/assets/lifecycle.py` の `cleanup_temp_filesystem`）。temp は `~/ComfyUI/temp-gpu1/temp` になり、`comfyui.service` の `~/ComfyUI/temp` と消し合わない。`temp-<名前>/` は `~/ComfyUI` の git から見て未追跡のファイルになる（`update-comfyui-ubuntu.sh` は未追跡のファイルでは止まらない）
  - `--enable-manager` を付けない（ノードの入れ替えは `comfyui.service` の画面でする）
  - unit の頭に印のコメント（`# install-comfyui-ubuntu.sh が COMFY_EXTRA_INSTANCES から書く`）。`--remove` はこの印のある unit だけを消す
  - `COMFY_EXTRA_ARGS` は 2 つ目以降にも足す（同じ絵にするため）
- `--unit-only` は常駐ごとに「同じなら何もしない・違えば差を出す・キューが空か確かめる・書く」を見る。起こし直すのは、unit が違う・動いていない常駐だけ（前回の適用の途中の印があれば全部）。新しく足した常駐は `enable` もする。キューを確かめるのは起こし直す常駐だけ
- 形が違う（`名前:ポート:GPU` でない、名前が英小文字・数字・- でない、ポートが 8188 や別の常駐と重なる）と、何も変えずに止まる
- 設定から外した常駐の unit が残っていれば、`--unit-only` が警告を出す。止めて消すのは明示的に:

  ```bash
  ~/.config/nix-config/scripts/install-comfyui-ubuntu.sh --remove gpu1   # キューを確かめてから disable --now・unit を消す・daemon-reload
  ```

  設定に残したまま消すと警告を出す（次の `--unit-only` でまた足される）。temp の置き場（`~/ComfyUI/temp-<名前>`）は残すので、要らなければ手で消す
- 2 つ目以降の画面は tailnet に出さない（art-studio が同じ機械の中から呼ぶ）。開きたくなったら `TAILSCALE_SERVE` に `8444=8189` のように足して `configure-tailscale-serve-ubuntu.sh` を流す（operator がなければ sudo に落ちる）
- `install-qwen38-ubuntu.sh` は、`LLM_DUAL_CUDA_DEVICES` と GPU が重なる常駐を `qwen38-dual.service` の `Conflicts=` に入れる（束ねる Qwen を起こすと止まる）
- 状態とログ: `systemctl --user status comfyui-gpu1 --no-pager`、`journalctl --user -u comfyui-gpu1 -f`（2 つ目のログは journald だけ。`~/ComfyUI/user/comfyui_<ポート>.log` は ComfyUI-Manager が書くもので、Manager を付けない 2 つ目にはできない。dekahamuntu で確かめた、2026-11-27）
- 試験: `tests/test_comfyui_instances.py`（にせの systemctl・curl などで流す。`BASE_REPO=<変更の前のリポジトリ>` で chibihamuntu・設定のないホストの unit・出力が前と同じかも見る。書き方はファイルの頭）

### ComfyUIの更新と戻し

ComfyUIは自動では更新しない。上げるときは明示的に流す。

```bash
~/.config/nix-config/scripts/update-comfyui-ubuntu.sh                 # COMFY_REF の版（空なら master を pull）
~/.config/nix-config/scripts/update-comfyui-ubuntu.sh --ref <タグ|commit>  # 版を指定（COMFY_REF より優先）
```

- **版**: ホストの設定の `COMFY_REF`（タグかcommit）。空なら今までどおり `git pull --ff-only`（masterに追従）。値があれば `git fetch --tags origin` のあと、そのcommitを `git checkout --detach` する。chibihamuntuは空（master）、dekahamuntuは `v0.45.2`（[dekahamuntu-setup.md の 2-9](dekahamuntu-setup.md#2-9-comfyui-の更新v0452と-minimax-h3-image)）。dekahamuntuは2026-11-14にv0.45.2へ上げたので、2台の版は分かれている
- HEADがブランチから外れている（`COMFY_REF`・`--ref`・`--restore` で固定した）ときに `COMFY_REF` を空にして流すと、pullせずに止まる。masterに追従し直すなら `git -C ~/ComfyUI checkout master`
- **控え**: 変える前に、いまの状態を `~/.local/state/comfyui-update/<UTC時刻>-<短いcommit>/` に控える（`commit`・`describe`（`git describe --tags --always`）・`freeze.txt`（`uv pip freeze`）・`comfy_dir`（対象のComfyUIの絶対パス））。置き場所は `COMFY_SNAPSHOT_DIR` で変えられる。終わりに（起動の待ちで失敗したときも）戻すコマンドを表示する
- 戻すコマンドは今回の対象と方針を引き継ぐ: `COMFY_DIR`・`COMFY_PORT` が既定（`~/ComfyUI`・8188）でなければ `COMFY_DIR=…` などを頭に付け、`--no-restart` で流したなら `--no-restart` を付ける（写しで流したときに表示されたコマンドをそのまま貼っても、本番を変えない）
- 追跡しているファイルに未コミットの変更があれば、何もせずに止まる。未追跡のファイル（例: dekahamuntuの `~/ComfyUI/.chibihamuntu-freeze.txt`）では止まらない（前の版は止まっていた）
- 依存は `requirements.txt`（あれば `manager_requirements.txt` も）を `uv pip install` する
- **キューの確かめ**: 起動し直す前に、ComfyUIのキュー（`/queue`）に実行中・待ちがないことを確かめ、あれば何も変えずに止まる（`--force` で確かめない）。進むのは、ComfyUIにつながらない（止まっている。curl の終了コード 7）ときだけ。タイムアウト（生成中で応答が遅い）やHTTPの誤り、読めない応答では、何も変えずに止まる
- スクリプトが見るのはキューだけ。art-studioのループは項目の合間にキューが空になるので、流す前に、art-studioに実行待ち・実行中のループがないことを自分で確かめる（art-studioの画面のループの一覧か、`~/.local/share/art-studio/studio.db` の `loops` に `state` が `running`・`stopping` のものがないこと）
- **起動の待ち**: 起動し直したあと、`/system_stats` が返るまで待ち（既定180秒、`COMFY_READY_TIMEOUT`）、`comfyui_version` を表示する。返らなければ戻すコマンドを表示して失敗する
- `--no-restart`: gitとvenvだけを変え、systemctlを呼ばない（キューも確かめない）。サービスでない写し（`COMFY_DIR` で別の場所を指す）で試す用
- **2 つ目以降の常駐**（`COMFY_EXTRA_INSTANCES`）はコードと venv を共有するので、全部の常駐のキューを確かめ（どれかが空でなければ何も変えずに止まる）、全部を 1 度に `restart` し、全部の起動を待つ。対象が本番（`COMFY_DIR` が `~/ComfyUI`、`COMFY_PORT` が 8188）のときだけで、写しで流すときは 2 つ目以降に触らない（警告を出す）。unit のない常駐（設定に足したが `--unit-only` をまだ流していない）は飛ばす。`--restore` も同じ

```bash
# キューと art-studio のループを先に見る（どちらも 0 であること。2 つ目以降の常駐があれば、そのポートも）
curl -fsS http://127.0.0.1:8188/queue | jq '[.queue_running, .queue_pending] | map(length)'
sqlite3 ~/.local/share/art-studio/studio.db "select count(*) from loops where state in ('running','stopping');"
```

戻す（控えのパスは更新の最後に表示される）:

```bash
~/.config/nix-config/scripts/update-comfyui-ubuntu.sh --restore ~/.local/state/comfyui-update/<控え>
```

- 控えのcommitに `checkout --detach` し、`freeze.txt` で依存を入れ直す。freezeにはPyTorchのindexにしかない `torch==…+cu130` とPyPIにしかない版が混ざるので、`--extra-index-url https://download.pytorch.org/whl/cu130 --index-strategy unsafe-best-match` を付けている（付けないと「certifi was found on …/whl/cu130, but not at the requested version」で失敗する。dekahamuntuで見た）
- 戻す前にも控えを取るので、戻しを戻せる。`--force`・`--no-restart` は更新と同じ
- 控えの `comfy_dir` がいまの `COMFY_DIR` と違えば、git・キュー・新しい控えより前に、何も変えずに止まる（「この控えは <dir> のもの」と表示する。その場所を戻すなら `COMFY_DIR=<dir>` を付けて流す）。`comfy_dir` のない控え（この確かめを足す前のもの。dekahamuntu の `20261114T222702Z-e3bee7ffc`）は、警告を出していまの `COMFY_DIR` のものとして戻す
- 戻らないもの: `freeze.txt` にない（新しい版で足された）パッケージは消さない。ComfyUIの `user/`（設定・ワークフロー）は触らない（拡張の `custom_nodes/` とモデルもスクリプトは触らない）
- 戻したままにするなら、ホストの設定の `COMFY_REF` も戻した版に直す（直さないと、次の `update-comfyui-ubuntu.sh` でまた `COMFY_REF` の版に上がる）

chibihamuntu（`COMFY_REF` が空）では、`git pull --ff-only` → 依存 → restart の流れは前と同じ。足されたのは、控えを取る・キューを確かめる・起動を待つ・未追跡のファイルで止まらない、の4つ。

## Qwen3.8（27B / Flash-Next）

chibihamuntu では Qwen4-35B-A3B も同じ Router に足す（下の「[Qwen4-35B-A3B](#qwen4-35b-a3bchibihamuntuissue-11)」）。

Home Manager設定を適用すると、CUDA対応llama.cppと、ComfyUI/Qwenを切り替える
`ai-mode`コマンドが導入される。Ubuntu管理のNVIDIAドライバから`libcuda`だけを
ユーザー領域へリンクするため、Nix製CUDAアプリのための追加sudo設定は不要。
その後、モデル取得とuser service作成を行う。

```bash
nix run ~/.config/nix-config#home-manager -- switch --flake ~/.config/nix-config#$USER@ubuntu-server
~/.config/nix-config/scripts/install-qwen38-ubuntu.sh
```

インストーラは、固定したリビジョンからQwen3.8-27B UD-Q4_K_M、UD-Q4_K_XLと
Qwen3.8-27B-Uncensored Q4_K_M、Uncensored-Heretic-v2 UD-Q4_K_XLを
`~/models/qwen3.8-27b/`へaria2で並列・再開可能な形で取得する。
あわせてQwen3.8-Flash-Next（125B-A6B MoE、llama.cpp v0.5.0以降）のUD-Q3_K_XLを
`~/models/qwen3.8-flash-next/`へ取得する。VRAMに収まらないエキスパートは`n-cpu-moe`で
RAMへ置き（48層中38層）、n-gram埋め込み（約29GB）はmmapのまま使う。ubatchを2048にして
prompt処理を速くしている（実測: prompt約480 tok/s、生成約21 tok/s。ロード直後はページキャッシュが
温まるまで遅い）。`codex -p qwen-local-flash`で選べる。無検閲版として
Qwen3.8-Flash-Next-Uncensoredのmradermacher i1-IQ3_M（`n-cpu-moe`は35）も取得し、
`codex -p qwen-local-flash-uncensored`で選べる。各モデルのVision Projectorも
取得してRouter presetで関連付け、画像入力を有効にする。
128K context、Q8 KV cache、単一モデルだけをVRAMへロードするRouterモードの
`qwen38.service`を作成する。`--agent`でWeb UIの組み込みツール（シェル実行・ファイル編集を含む）とMCPプロキシを有効にしている（tailnet内のみ公開。ブラウザから呼べる origin はこのホストの 8443 だけ: 下の「[Tailscale Serve 越しの 403 と `--cors-origins`](#tailscale-serve-越しの-403-と---cors-originsllamacpp-111-以降issue-12)」）。内蔵Web UIでモデルを切り替えられ、再実行しても取得済みファイルは再取得しない。

GPUが1枚のchibihamuntuでは、RTX 3090を共有するため、`applio.service`はComfyUI・Qwenとunitの`Conflicts=`で排他的に起動する
（GPUが2枚のdekahamuntuの割り当てと `ai-mode` は [dekahamuntu-setup.md](dekahamuntu-setup.md) の「GPU」の節）。
LoRA学習も private repo（`~/ai`）の`lora-train`が同じ`Conflicts=`を持つ一時unitとして起動し、
学習中は`ai-mode`での切替を拒否する。

Qwen Router（`qwen38.service`）の親プロセスはモデル未ロードならVRAMを使わないため、
ComfyUIと同時に動かす。`WantedBy=default.target`（ホストの設定の `QWEN_WANTED_BY`）で起動のたびに立ち上がる
（chibihamuntu は issue 14 で `comfyui.service` から変えた。下の「[起動のたびに Router を立ち上げる](#起動のたびに-router-を立ち上げるissue-14)」）。ComfyUIのノードからLLMを使うときは、
ノードがComfyUI側のモデルを退避 → `/models/load` → 生成 → `/models/unload` の順に
VRAMを受け渡す（ノード自体は private repo 側）。チャット等でQwenを専有するときは`ai-mode qwen`。

Routerは、一度読み込んだモデルを自分では降ろさない。ホストの設定の `QWEN_SLEEP_IDLE_SECONDS` に秒数を書くと、`qwen38.service`・`qwen38-dual.service` の llama-server に `--sleep-idle-seconds <秒>` を付け、その秒数だけ問いのなかったモデルを降ろす（Routerの `/models` の status が `sleeping` になり、次の問いで読み込み直す）。chibihamuntuは空（付けない。unitは前と同じ）、dekahamuntuは `600`（Qwenのモデルが GPU 1 に載ったままだと、MiniMax H3 Image のテキストエンコーダーの計算（GPU 1）がOutOfMemoryErrorになるため。[dekahamuntu-setup.md の 2-9](dekahamuntu-setup.md#2-9-comfyui-の更新v0452と-minimax-h3-image)）。

```bash
ai-mode qwen    # ComfyUIを止めてQwenを専有
ai-mode comfy   # Qwenのロード済みモデルを下ろし、ComfyUIとQwen Router（モデル未ロード）を起動
ai-mode applio  # 他を止めてApplioを起動
ai-mode stop    # すべて停止（LoRA学習は止めない）
ai-mode status  # 各サービスと学習の状態
```

再起動後はQwen Router（モデル未ロード）が起動する（ComfyUIは、comfyui.service が enabled のホストだけ。chibihamuntu では disabled）。APIは
`http://127.0.0.1:8080/v1`で待ち受ける。Tailscale接続済みの場合、内蔵Web UIは
HTTPS 8443番でもtailnet内限定で公開する。公開ポートは
`QWEN_TAILSCALE_HTTPS_PORT`で変更できる。

Home Managerだけを再適用する場合:

```bash
nix run ~/.config/nix-config#home-manager -- switch --flake ~/.config/nix-config#$USER@ubuntu-server
```

bashの設定（[ADR 0003](adr/0003-ubuntuのbashにもpathを通す.md)）を含む世代へ初めて上げるときは、Ubuntu標準の`~/.bashrc`・`~/.profile`とぶつかるので`-b backup`を付ける（元のファイルは`~/.bashrc.backup`・`~/.profile.backup`に残る）。上げたらログインし直し、`which pnpm node`と`ssh <ホスト> 'command -v pnpm node'`で両方が出ることを確かめる。

`bootstrap-ubuntu.sh`はsshdを有効化するが、UFWは自動で有効化しない。先にLANまたはTailscale経由のSSH接続を別端末から確認する。ファイアウォールを使う場合は、現在の接続経路を許可してから有効化する。

### 起動のたびに Router を立ち上げる（issue 14）

chibihamuntu の `qwen38.service`（Qwen4-35B-A3B を含む Router）は、前は `WantedBy=comfyui.service` で、ComfyUI に連れて起動していた。
いまは chibihamuntu の `comfyui.service` が disabled（ComfyUI・art-studio の画面は dekahamuntu へ移した）なので、起動時に何も qwen38 を引っぱらず、
2026-12-09 の再起動で qwen38 が上がらなかった。melomemo の setlist_stock は `https://chibihamuntu.tailded45d.ts.net:8443` の
`Qwen4-35B-A3B-UD-Q6_K_XL` を 30 分おきに呼ぶので、Router が止まっていると失敗する。

見たこと（2026-12-09、chibihamuntu を ssh で読んだ）:

- journal: 2026-12-05 16:07:33 UTC の起動で、`Started qwen38.service` が `Reached target default.target` の直前に出ている（同じ起動で comfyui.service は起きていない）。
  12-03・12-05 のほかの起動でも起きていた
- `~/.config/systemd/user/default.target.wants/` の更新時刻は 2026-12-07 00:14 UTC（中に残っているのは 11-23 の art-studio.service の印だけ）。
  `comfyui.service.wants/qwen38.service` は 2026-12-07 08:42 UTC
- journal: qwen38 は 2026-12-07 00:05:24 に止まり 00:14:21 に起き、08:36:42 に止まり 08:42:07 に起きている（`install-qwen38-ubuntu.sh` を引数なしで流した時刻と合う）
- 2026-12-09 の時点で、印は `comfyui.service.wants/qwen38.service` だけ。comfyui.service は disabled、Linger=yes

推測: 12-05 までは印が `default.target.wants/` にもあり、12-07 00:14 の導入の末尾の `systemctl --user disable qwen38.service` → `enable` が
それを消して `comfyui.service.wants/` だけにしたとみられる（印そのものは見ていない）。

それで `QWEN_WANTED_BY` を `default.target` にした（`hosts/ubuntu/chibihamuntu.env` と、設定ファイルのないホストの既定 `scripts/lib/ubuntu-host.sh`）。
dekahamuntu は前から `default.target`（印は `default.target.wants/`）で、何も変わらない

#### 実機への入れ方（sudo は要らない。chibihamuntu だけ。dekahamuntu は何も要らない）

```bash
cd ~/.config/nix-config && git pull
scripts/install-qwen38-ubuntu.sh --unit-only
```

出るもの: `WantedBy=` の 1 行の差（`-WantedBy=comfyui.service` / `+WantedBy=default.target`）、
「qwen38.service は [Install] だけの違いなので起こし直しません」（Router は起こし直さないので、モデルが載っていても・学習中でもよい。確かめもしない）、
`systemctl --user reenable qwen38.service` で印が `comfyui.service.wants` から `default.target.wants` へ移った、の 3 つ。
`--unit-only` は新しく enable はしない（enable されていなければ印は作らない）。enable 済みなら、印の置き場を `[Install]` に合わせ直す。
途中で止まっても、流し直せば合わせ直しからやり直す。確かめ方:

```bash
systemctl --user cat qwen38.service | grep WantedBy          # WantedBy=default.target
ls ~/.config/systemd/user/*.wants/qwen38.service             # default.target.wants/ だけ
systemctl --user list-dependencies default.target | grep qwen38
systemctl --user is-active qwen38.service                    # active のまま（起こし直していない）
```

最後の確かめは、次の再起動のあと `systemctl --user is-active qwen38.service` が active になること（実機ではまだ入れていない・再起動でも確かめていない、2026-12-09）。
Linger=yes なのでログインしなくても起きる。`home-manager switch` は要らない（`ai-mode` はコメントだけの違い。次の switch で入る）。

#### 変わること・変わらないこと

- ComfyUI だけを `systemctl --user start comfyui.service` で起こしても、qwen38 は連れて起きなくなる（`ai-mode comfy` は今までどおり両方を起こす）
- `ai-mode stop`・学習・Applio で止まった qwen38 は、次の起動か `ai-mode qwen` / `ai-mode comfy` / `systemctl --user start qwen38.service` まで止まったまま（前と同じ）
- 排他は変えていない: LoRA 学習（`lora-train` の一時 unit の `Conflicts=comfyui.service qwen38.service applio.service`）・Applio（`Conflicts=`）・
  `ai-mode` の `guard_training` と `unload_qwen_models` はそのまま。`Restart=on-failure` は `Conflicts=` や `stop` で止まったときには起こし直さない。
  起動の 7 分後に lora-charactor.timer（`OnBootSec=7min`）が学習を始めれば、そこで qwen38 は止まる

#### 学習のあと qwen38 は戻るか（調べた結果。2026-12-09、chibihamuntu の `~/ai` 09470869）

戻らない。この issue（起動時）では直していない。

- `lora-train` は止めるだけで戻さない。戻すのは `lora-auto`・`lora-charactor` が学習を全部終えたときに呼ぶ `restore_comfy()`（= `ai-mode comfy`。comfyui と qwen38 を起こす）
- ただし chibihamuntu には学習専用モードの印 `~/.local/state/lora-auto/no-comfy`（2026-10-11。`lora-auto comfy off`）があり、`restore_comfy()` は何もしない。
  なので chibihamuntu では、学習で止まった qwen38 は学習のあとも戻らない（journal: 2026-12-05 16:14:19 UTC に学習が始まって止まり、次に起きたのは 2026-12-07 00:00:37 UTC の手の作業）
- 戻す道の案:
  1. chibiham-ai の `lora-auto` の `restore_comfy()` を、学習専用モードでも qwen38 だけは起こすようにする（`systemctl --user start qwen38.service`。
     学習が全部終わったときだけ呼ばれるので、続けて学習するあいだは起きない）
  2. 手で `ai-mode qwen`（学習中は `guard_training` が断る）

  直すかは本人が決める。

### Tailscale Serve 越しの 403 と `--cors-origins`（llama.cpp 1.1.1 以降。issue 12）

`--agent`（やツール・MCP）を付けると、`--cors-origins` の既定は localhost になる（1.1.1 の help: 「for security reasons, this will limit --cors-origins to localhost by default」。1.1.1 の起動のログ: 「server tools, MCP servers or MCP proxy are enabled, using localhost as default CORS origin (change via --cors-origins)」）。

- 0.6.0 もすでに既定は localhost（起動のログ: 「server tools or MCP servers are enabled, using localhost as default CORS origin (change via --cors-origins)」）。ただし要求は断らない: `--cors-origins` があってもなくても、Host が `<ホスト>.<tailnet>.ts.net:8443` の要求は Origin がなくても何でも 200 を返し、どの `Access-Control-Allow-Origin` を返すかを決めるだけ（ログ: 「(CORS) skip non-localhost origin: …」）。なので 0.6.0 では tailnet の Web UI（同じ origin）は動いていた（Mac の 0.6.0、build 11429 で確かめた。2026-12-07）
- 1.1.1 は、Host・Origin が localhost でも `--cors-origins` のどれでもなければ 403 で断る。Tailscale Serve 越しの要求は Host が `<ホスト>.<tailnet>.ts.net:8443` なので、Origin のない要求（`/v1/models`・`/props`）まで全部 403 になり、Web UI は API キーを聞いてくる。壊れたのはこれ

`install-qwen38-ubuntu.sh` は、`qwen38.service` と `qwen38-dual.service` の ExecStart に `--cors-origins https://<TAILSCALE_DNS_NAME>:8443` を 1 行足す（ポートは `QWEN_TAILSCALE_HTTPS_PORT`、既定 8443。443 なら `:443` を書かない）。`--agent` はそのまま。

- 値は `hosts/ubuntu/<ホスト名>.env` の `TAILSCALE_DNS_NAME`（chibihamuntu は `chibihamuntu.tailded45d.ts.net`、dekahamuntu は `dekahamuntu.tailded45d.ts.net`）。調べ方: `tailscale status --json | jq -r '.Self.DNSName'` の末尾の `.` を除く
- 導入のときに `tailscale status` に聞かず env に書くのは、unit がチェックアウトだけで決まる（テストでき、流したときに tailscaled が動いているかによらない）ため。設定ファイルのないホストでは前と同じ unit になる
- 空なら付けない（何も言わない）。形が違う（英小文字・数字・`-` のラベルを `.` でつないだ名前でない。`*`・`https://`・ポート・末尾の `.`・大文字・空白・カンマなど）か、ポートが 1〜65535 でなければ、注意を出して付けずに進む。ほかの設定の誤りと違ってここでは止めない（この値のせいで Router が起動しなくなることがないように）。付かなければ 1.1.1 以降では tailnet から 403 になる
- `*` には戻さない。`--agent` はシェル実行・ファイル編集を含むので、`*` にすると tailnet の端末のブラウザで開いたどのページからでも Router を呼べてしまう。許すのはこのホストの 8443 の origin 1 つだけ

動いているホストで unit だけを書き直すとき（引数なしで流すと、ComfyUI を止め、モデルを確かめ・取り、preset を書き直す）:

```bash
~/.config/nix-config/scripts/install-qwen38-ubuntu.sh --unit-only
```

- unit（`qwen38.service`、`LLM_DUAL_CUDA_DEVICES` のあるホストでは `qwen38-dual.service` も）を、引数なしと同じ中身で作って今のファイルと比べる。同じなら何もしない。違えば差（`diff -u`）を出す
- 書く前に確かめる: Router の `/models` に `unloaded` でないモデル（loaded・loading・sleeping など）がない、ComfyUI のキュー（comfyui.service と 2 つ目以降の常駐の全部）が空、LoRA 学習（`lora-train-*.service`）が動いていない。どれかがだめ・確かめられなければ（Router につながらないのは「止まっている」として進む）何も変えずに終了コード 1 で止まる。`--force` で確かめずに進む
- 書いたら `daemon-reload` と、書いた unit のうち動いているものだけの `try-restart`（止まっているものは起こさない。載っていたモデルは降りる。ComfyUI には触らない）。起こし直したら Router が応答するまで待つ（60 秒。応答しなければ終了コード 1 で、`journalctl --user -u qwen38 -n 50` を見る）
- 止める・取る・chat template と preset を書く・Tailscale Serve・enable はしない。導入済みでない（`qwen38.service` か preset がない）ホストでは何もせずに止まる

確かめ方（`<ホスト>` は chibihamuntu か dekahamuntu）:

```bash
systemctl --user cat qwen38.service | grep cors-origins    # dekahamuntu は qwen38-dual.service も
U=https://<ホスト>.tailded45d.ts.net:8443
curl -sS -o /dev/null -w '%{http_code}\n' "$U/props"                                  # 200（Origin なし）
curl -sS -o /dev/null -w '%{http_code}\n' "$U/v1/models"                              # 200（Origin なし）
curl -sS -o /dev/null -w '%{http_code}\n' -H "Origin: $U" "$U/v1/models"              # 200（同じ origin）
curl -sS -o /dev/null -w '%{http_code}\n' -H 'Origin: https://evil.example' "$U/v1/models"   # 403
```

403 は 1.1.1 から。0.6.0 では `Origin: https://evil.example` も 200 になる（返す `Access-Control-Allow-Origin` が許した origin で evil.example ではないので、ブラウザが読ませない）。evil.example → 403 の確かめは、1.1.1 以降の Router でだけ意味がある。

chibihamuntu では、急ぎで drop-in（`~/.config/systemd/user/qwen38.service.d/cors-origins.conf`、`Environment=LLAMA_ARG_CORS_ORIGINS=…`。2026-12-07 に置いた）で直していた。unit に `--cors-origins` が入ったら、drop-in を消して `systemctl --user daemon-reload` し、`systemctl --user restart qwen38.service` して上の確かめ方を流す。
drop-in の片付け: 済み（2026-12-07 01:47 UTC。drop-in を消して `--unit-only` で unit を書き直した。`systemctl --user show qwen38.service -p DropInPaths` は空で、tailnet から `/props`・`/v1/models` が 200、`Origin: https://evil.example` は 403）。

### Qwen4-35B-A3B（chibihamuntu。issue 11）

`Qwen/Qwen4-35B-A3B`（MoE 35B、1語ごとに約 3B。画像も読める。40 層、専門家 256 のうち 8 + 共有 1 を使う）を、chibihamuntu の `qwen38.service` の Router に足す。量子化は unsloth の UD-Q6_K_XL（速さより質を取る、本人の決め。2026-12-05）。

- 取るもの（`unsloth/Qwen4-35B-A3B-GGUF`、revision `85a51187…` に固定、sha256 を確かめる）: 本体 `Qwen4-35B-A3B-UD-Q6_K_XL-00001-of-00002.gguf`（30.45GB。MTP の層 915MB を含む。MTP を使わなければ読まない）、n-gram の表（engram、`per_layer_token_embd`、Q8_0）だけの `…-00002-of-00002.gguf`（21.76GB）、`mmproj-BF16.gguf`（0.90GB）。合わせて約 53.1GB、置き場は `~/models/qwen4-35b-a3b/`（`QWEN4_MODEL_DIR` で変えられる）
- 本体の専門家は、`n-cpu-moe`（前から N 層の専門家を RAM に置く。`QWEN4_N_CPU_MOE`、初めの値は 16）で VRAM と RAM に分ける。n-gram の表は `override-tensor = per_layer_token_embd=CPU` で VRAM に載せず、RAM（mmap）に置く（unsloth の手順。1 語ごとに表の数行しか読まない）
- 128K ctx・Q8 の KV・flash-attn は unit の引数を引き継ぐ（Qwen4 のために unit は変えていない）。Router の引数は preset の節より勝つので、Qwen4 だけ ctx や KV の型を変えることはできない（1.1.1 で確かめた: 節に書いた `ctx-size` は無視された）。sampling は unsloth の勧める値（`temp 1.0`・`top-p 0.95`・`top-k 20`・`min-p 0.0`。thinking のとき。既定は thinking）を preset に書く。chat template は GGUF のもの。batch・ubatch は既定（512）
- MTP の投機的デコード（`QWEN4_MTP_DRAFT_N_MAX`）は既定で切。出力の質は変わらないが、VRAM を使う（MTP の層 873MiB、draft の KV 約 320MiB（主の KV が q8_0 でも f16）と計算用。unsloth は約 2GB の余裕を見るよう書いている）。unsloth の約 1.3 倍は全部を GPU に置いたときの値で、ここでは専門家の約 4 割が RAM にある。速くなるかは実機で計るまで分からないので、入れたあとに試す（下の「MTP を試す手順」）
- dekahamuntu には足さない（本人: dekahamuntu は art-studio で使うので chibihamuntu で動かす）。入れるかはホストの設定の `QWEN4_INSTALL` で決まる: chibihamuntu の env は `1`、dekahamuntu の env と設定ファイルのないホストは `0`（0 のホストでは、スクリプトの動きは前と同じ）
- llama.cpp は build 12969 以降が要る（PR 33626 が、Qwen4-35B-A3B の語彙・chat template・parser を足した）。flake の llama.cpp は 1.1.1（build 12977）。スクリプトは `QWEN4_INSTALL=1` のとき、何も止める前に `llama-server --version` の `(build <数>` を見て、古ければ止まる（読めなければ注意を出して進む）。それより前の版でこの GGUF がどうなるか（読み込めない・読めても答えがおかしい）は確かめていないが、どちらにしてもサービスを止めて約 53GB を取る前に止め、先に switch してもらう。preset の Qwen4 の節に書く鍵は、0.6.0 の help にも全部ある

置き方の見積もり（**見積もり。実機で確かめていない**、2026-12-05。`n-cpu-moe 16`、128K ctx、MTP 切）。大きさは GGUF のヘッダー（テンソルの合計がデータの範囲と合うのを確かめた）と、Mac で重みなしで読み込ませた llama.cpp 1.1.1 のログから:

| もの | VRAM | RAM | 計算 |
|---|---|---|---|
| 専門家（GPU に 24 層） | 14.77GiB | — | `n-cpu-moe` が動かす `blk.<i>.ffn_{gate,up,down}_exps`（Q6_K）は 1 層 660,602,880 バイト = 630.0MiB。× 24 = 15,854,469,120 バイト。共有の専門家は動かない |
| 専門家（RAM に 16 層） | — | 9.84GiB（mmap） | 630.0MiB × 16 = 10,569,646,080 バイト |
| 本体のほかの重み | 2.38〜2.89GiB | 0〜0.50GiB | MTP の層を除いて 3,100,709,376 バイト（2.89GiB）。うち `token_embd`（540,344,320 バイト）は llama.cpp ではふつう CPU 側に残る（CUDA では確かめていない） |
| MTP の層（`blk.40`、自分の専門家を含む） | 0（切のときは読まない） | — | 915,168,256 バイト = 872.8MiB。`spec-type` がなければログに使わないと出る |
| n-gram の表（`per_layer_token_embd`） | — | 20.27GiB（mmap） | [128, 160003584] の Q8_0 = 21,760,487,424 バイト。触ったページだけが RAM に載る |
| KV（Q8、128K） | 1.66GiB | — | 読み込みのログ: 主の KV（attention の 10 層）1360MiB + indexer の KV 340MiB = 1700MiB（f16 なら 3200MiB）。ctx に比例 |
| recurrent の状態 | 0.06GiB | — | 63MiB（ctx によらない） |
| mmproj | 0.84GiB | — | llama-server の見積もり「worst-case memory usage of mmproj is 860.98 MiB」 |
| 計算用・CUDA の初期化 | 分からない | — | Mac の CPU の値は使えない。CUDA の初期化はふつう数百 MiB |
| 合計 | 19.7〜20.2GiB + 計算用・CUDA の初期化 | 約 30.1GiB（mmap）+ llama-server 自身 | 3090 は 24GiB（24,576MiB）。計算用と初期化で 1〜2GiB なら 2〜3GiB 残る |

初めの値を控えめにした理由: 3090 は負荷の立ち上がりで PCIe から落ちたことがある（2026-11-28〜12-03、Xid 79）。初回の読み込みが OOM で落ちるより、余るほうがよい。詰めると 14〜15 になる見込み（1 層 630MiB）で、値は下の「n-cpu-moe を実機で調べる手順」で決める。

ほかの数字（モデルのメタデータ）: context_length 1,048,576、block_count 41（40 + MTP）、専門家 256・使うのは 8、full_attention_interval 4（attention 10 層、recurrent 30 層）。

#### 入れ方（本人が流す）

実機での作業はすべて本人がする。エージェントは実機では何も流していない（2026-12-05）。

確かめたこと・確かめていないこと（2026-12-05）:

- Mac mini（aarch64-darwin）で、同じ上書きの llama.cpp 1.1.1（Metal 版）をビルドした（ctest 60/60 が通った）。重みは本物でなく、GGUF のヘッダーを HTTP の range で取り、ファイルを sparse で伸ばしたもの。CPU だけで、生成はしていない
- そのうえで、Qwen3.8-27B UD-Q4_K_M + mmproj（arch `qwen35`）、Qwen3.8-Flash-Next UD-Q3_K_XL の 3 分割（n-cpu-moe 38・batch 2048、arch `qwen4exp`）、Qwen4-35B-A3B UD-Q6_K_XL の 2 分割 + mmproj（`override-tensor per_layer_token_embd=CPU`・`n-cpu-moe 16`、arch `qwen4exp`、912 テンソル）が、どれも「model loaded」まで進んだ。Qwen4 は `spec-type draft-mtp`・`spec-draft-n-max 1` でも進んだ（「creating MTP draft context against the target model」）
- unit の引数は全部 1.1.1 にあり、意味も同じ。Router の `/models`（`.data[].id`、`.data[].status.value` が unloaded → loading → loaded、`--sleep-idle-seconds` で `sleeping`）・`/models/load`・`/models/unload` は `ai-mode` の使い方どおりに動く。unload は子プロセスが終わる前に返る（0.6.0 と同じ）
- preset の鍵（`model`・`mmproj`・`n-cpu-moe`・`batch-size`・`ubatch-size`・`override-tensor = per_layer_token_embd=CPU`・`temp`・`top-p`・`top-k`・`min-p`・`spec-type = draft-mtp`・`spec-draft-n-max`）は 1.1.1 の Router で通った
- 確かめていない: x86_64-linux の CUDA 版のビルド（derivation の評価だけ。GGML_CUDA が入り、LLAMA_BUILD_NUMBER が 12977、buildInputs に cuda_nvml_dev がある）、本物の重み、生成、VRAM の使用量、速さ、2 枚に分ける形

```bash
cd ~/.config/nix-config && git pull

# 1. Home Manager を適用する。llama.cpp 1.1.1 を CUDA つきでソースからビルドするので時間がかかる
nix run ~/.config/nix-config#home-manager -- switch --flake ~/.config/nix-config#$USER@ubuntu-server

# 2. 版を確かめる（stderr に version: 1.1.1 (build 12977, commit 1579b02) と出ること）
llama-server --version

# 3. Router を起こし直し、今の Qwen3.8 のモデルが新しい llama.cpp でも読めて答えるのを確かめる（27B と Flash-Next）
ai-mode qwen    # ComfyUI を止めて Qwen を専有
systemctl --user restart qwen38.service
for m in Qwen3.8-27B-UD-Q4_K_M Qwen3.8-Flash-Next-UD-Q3_K_XL; do
  curl -fsS -H 'Content-Type: application/json' -d "{\"model\":\"$m\"}" http://127.0.0.1:8080/models/load
  curl -fsS http://127.0.0.1:8080/v1/chat/completions -H 'Content-Type: application/json' \
    -d "{\"model\":\"$m\",\"messages\":[{\"role\":\"user\",\"content\":\"1+1は?\"}],\"max_tokens\":256}" \
    | jq -r '.choices[0].message.content, .timings'
done
curl -fsS http://127.0.0.1:8080/models | jq -r '.data[] | "\(.id) \(.status.value)"'

# 4. 空きを確かめる（約 53GB 要る）
df -h ~/models

# 5. 入れる（ComfyUI と Qwen を止め、約 53GB を sha256 を確かめながら取り、preset を書き直し、Router を起こす）
~/.config/nix-config/scripts/install-qwen38-ubuntu.sh
```

- 2 で古い版（`version: 0.6.0 (build 11429, commit d812350)`）が出れば、1 が終わっていない。5 のスクリプトも、build が 12969 より前なら何も止めずに止まる
- 3 で今のモデルが読めない・答えないなら、5 に進まない。ビルド（1）が失敗したとき・3 で戻したいときは、Home Manager の前の世代に戻す（`nix run ~/.config/nix-config#home-manager -- generations` で前の世代のパスを見て `<パス>/activate` を流し、`systemctl --user restart qwen38.service`）か、llama.cpp を上げた commit を revert して switch し直す
- 5 は流し直しても、置いたファイルは取り直さない。途中で切れたら流し直せば続きから取る（取り終えた `.part` は sha256 を確かめ、合わなければ初めから取り直す）
- 5 の最後で Router を起こす。ComfyUI は止まったままなので、戻すときは `ai-mode comfy`

#### 選び方

- Router の Web UI（`https://chibihamuntu.tailded45d.ts.net:8443`）のモデルの一覧で `Qwen4-35B-A3B-UD-Q6_K_XL` を選ぶ。Router は `--models-max 1` なので、前のモデルは降ろされる
- Codex: `codex -p qwen-local-qwen4`（`~/.codex/qwen-local-qwen4.config.toml`、Home Manager が配る。128K ctx）
- API: `http://127.0.0.1:8080/v1`（tailnet からは上の 8443）で `"model": "Qwen4-35B-A3B-UD-Q6_K_XL"`
- Pi・Qwen Code の一覧には足していない。omp は Router の一覧を読むので、そのまま出る見込み（確かめていない）

#### 確かめ方

ComfyUI が VRAM を持っていると数字が変わるので、`ai-mode qwen` にしてから計る。

```bash
M=Qwen4-35B-A3B-UD-Q6_K_XL
free -h; nvidia-smi --query-gpu=memory.used,memory.total --format=csv   # 読み込む前

# 読み込みと状態（loaded になるまで待つ）
curl -fsS -H 'Content-Type: application/json' -d "{\"model\":\"$M\"}" http://127.0.0.1:8080/models/load
curl -fsS http://127.0.0.1:8080/models | jq -r '.data[] | "\(.id) \(.status.value)"'
nvidia-smi --query-gpu=memory.used,memory.total --format=csv            # 読み込んだ直後

# 答えが返るか。timings の prompt_per_second（入力）・predicted_per_second（生成）が速さ
curl -fsS http://127.0.0.1:8080/v1/chat/completions -H 'Content-Type: application/json' \
  -d "{\"model\":\"$M\",\"messages\":[{\"role\":\"user\",\"content\":\"日本の県庁所在地を5つ挙げて\"}],\"max_tokens\":1024}" \
  | jq '{content: .choices[0].message.content, timings}'

# 画像（任意）
curl -fsS http://127.0.0.1:8080/v1/chat/completions -H 'Content-Type: application/json' \
  -d "{\"model\":\"$M\",\"max_tokens\":512,\"messages\":[{\"role\":\"user\",\"content\":[{\"type\":\"text\",\"text\":\"何が写っている?\"},{\"type\":\"image_url\",\"image_url\":{\"url\":\"data:image/png;base64,$(base64 -w0 ~/test.png)\"}}]}]}" \
  | jq -r '.choices[0].message.content'

# 長い問い（数万トークン）のあとにもう一度 VRAM を見る。KV と計算用の場所が増えた一番高いところを読む
nvidia-smi --query-gpu=memory.used,memory.total --format=csv

# RAM: Router の子プロセス（--model に Qwen4 のパスがある llama-server）の RSS
PID=$(pgrep -f 'llama-server.*Qwen4-35B-A3B' | head -n 1)
grep -E 'VmRSS|RssAnon|RssFile' /proc/$PID/status
free -h

# 速さはログにも出る（eval time … tokens per second）。3090 が落ちていないか（Xid）も見る
journalctl --user -u qwen38 --since '10 min ago' | grep -E 'eval time|out of memory|failed'
journalctl -k --since '1 hour ago' | grep -i xid
```

- mmap した重み（RAM に置いた専門家と n-gram の表）は、`free` では `buff/cache` に、RSS では触ったページだけが `RssFile` に出る。どちらか一方では足りないので、両方を書き留める
- 読み込みの直後はページキャッシュが温まっていないので遅い。速さは、同じ問いを 2〜3 回流したあとの値を使う
- 読み込みのログに `tensor overrides to CPU are used with mmap enabled – consider using --load-mode none` と出るのは、この形では出るもの（1.1.1 で確かめた）。`per_layer_token_embd.weight`（20752MiB）は「lazy read enabled」と出て、要るところだけ読まれる（`--lazy-mode` の既定 auto は 4GiB を超えるテンソルで有効。`--load-mode` の既定も auto）。既定のまま使う（Flash-Next と同じく mmap とページキャッシュ）
- 生成がディスクの読みで止まる（問いのあいだも `iostat` などで読みが続き、遅い）ときだけ、`load-mode = none` を試す。RAM 側の重み（専門家約 9.8GiB と表 20.3GiB）をプロセスのメモリに読み込むので、読み込みは遅くなるが、ページキャッシュに頼らない。設定は足していないので、`~/.config/llama.cpp/qwen38-models.ini` の Qwen4 の節に手で 1 行足して `systemctl --user restart qwen38.service`。次に `install-qwen38-ubuntu.sh` を流すと preset は書き直される。鍵を書き間違えると Router 全体が起動しない（Qwen3.8 のモデルも使えなくなる。1.1.1 で確かめた: `failed to initialize router models: option '…' not recognized in preset`）ので、起こし直したら `systemctl --user status qwen38` と `/models` を見る

書き留める値（`docs/ai-server-placement.md` の chibihamuntu の LLM の表と、`hosts/ubuntu/chibihamuntu.env` のコメントへ写す）:

| 項目 | 値 |
|---|---|
| 日付・llama.cpp の build・`n-cpu-moe`・MTP | |
| VRAM（読み込んだ直後 / 長い問いのあと、MiB） | |
| RAM（`free` の used・buff/cache、子プロセスの VmRSS・RssFile） | |
| 入力の速さ（prompt_per_second、短い問い / 長い問い） | |
| 生成の速さ（predicted_per_second） | |
| 画像の問いが通ったか | |
| `journalctl -k` の Xid（件数） | |

#### n-cpu-moe を実機で調べる手順

1. 上の「確かめ方」で読み込み、長い問いのあとの VRAM（一番高いところ）を読む。空き = 24,576MiB − `memory.used`
2. 専門家 1 層は 630MiB（GGUF のヘッダーから）。`n-cpu-moe` を 1 下げると VRAM が約 630MiB 増え、1 上げると減る。16 から詰めると 14〜15 になる見込み
3. 決まり: 一番高いところで 1GiB 以上空けておく。空きが約 1.7GiB 以上なら 1 下げて読み込み直す。ジャーナルに `out of memory` が出る・読み込みが失敗するなら 2 上げる
4. 値は `hosts/ubuntu/chibihamuntu.env` の `QWEN4_N_CPU_MOE` に書くか、一度だけなら `QWEN4_N_CPU_MOE=15 ~/.config/nix-config/scripts/install-qwen38-ubuntu.sh` で流す（流し直してもモデルは取り直さない。preset を書き直して Router を起こし直す）
5. 決まった値・計った日・VRAM の空きを、env のコメントと `docs/ai-server-placement.md` に書いてコミットする

#### MTP を試す手順

1. `n-cpu-moe` を 2〜3 上げる（まず 3。MTP の層 873MiB・draft の KV 約 320MiB・その計算用を空ける。見積もり）
2. `QWEN4_MTP_DRAFT_N_MAX=1 QWEN4_N_CPU_MOE=<今の値 + 3> ~/.config/nix-config/scripts/install-qwen38-ubuntu.sh`（preset に `spec-type = draft-mtp`・`spec-draft-n-max = 1` が入る。この 2 つの鍵は 1.1.1 で読み込めることを Mac で確かめた。preset を手で直すときは、1.1.1 の Router は知らない鍵 1 つで全体が起動しなくなることに気をつける）
3. 上の「確かめ方」と同じ問いで `predicted_per_second` を比べる（MTP 切の値と、同じ温まり方で）。VRAM の空きも見る
4. 速ければ `2` でも試す。速くなった値だけを env に書く（`QWEN4_MTP_DRAFT_N_MAX` と、上げた `QWEN4_N_CPU_MOE`）。速くならなければ空のまま

#### 外し方

`hosts/ubuntu/chibihamuntu.env` の `QWEN4_INSTALL` を `0` にして（一度だけなら `QWEN4_INSTALL=0` を付けて）`install-qwen38-ubuntu.sh` を流す。preset から Qwen4 の節が消える。ファイルは消さないので、53GB を空けるなら `rm -r ~/models/qwen4-35b-a3b` を手で流す。
下の abliterated 版も入れているなら、同じ置き場にあるので `rm -r` はしない（abliterated 版が 2 つ目と mmproj を使う）。Qwen4 だけを外すなら、消してよいのは `Qwen4-35B-A3B-UD-Q6_K_XL-00001-of-00002.gguf` だけ。

#### abliterated 版（chibihamuntu。issue 13）

Qwen4-35B-A3B の abliterated 版（`SC117/Qwen4-35B-A3B-abliterated-UD-GGUF` の UD-Q6_K_XL、apache-2.0）を、同じ Router に 2 つ目の Qwen4 として足す。unsloth の UD-Q6_K_XL の 912 テンソルのうち 78（L8–L33）だけを差し替えたもので、GGUF のヘッダー・型は同じ。chat template も GGUF のものを使う。

- 入れるかはホストの設定の `QWEN4_ABLITERATED_INSTALL` で決まる: chibihamuntu の env は `1`、dekahamuntu の env と設定ファイルのないホストは `0`（0 のホストでは、スクリプトの動きは前と同じ）。0・1 以外は、何も止めずに止まる（`--unit-only` でも）
- 取るもの（revision `d6cec190…` に固定、sha256 を確かめる）は本体の 1 つ目 `Qwen4-35B-A3B-abliterated-UD-Q6_K_XL-00001-of-00002.gguf`（30.45GB）だけ。2 つ目（n-gram の表）と `mmproj-BF16.gguf` は unsloth のものと sha256 まで同じなので取らない。増えるのは約 30.5GB
- llama.cpp は分割の 2 つ目を 1 つ目の名前から探すので、2 つ目は abliterated の名前（`Qwen4-35B-A3B-abliterated-UD-Q6_K_XL-00002-of-00002.gguf`）で同じ置き場（`~/models/qwen4-35b-a3b/`）に置く。Qwen4 の 2 つ目があれば、それのハードリンク（`ln`）にする（コピーしない。`ln` が失敗すればスクリプトは止まる）。Qwen4 の 2 つ目がないホスト（`QWEN4_INSTALL=0`）でだけ、SC117 から abliterated の名前で取る。mmproj は Qwen4 の `mmproj-BF16.gguf` を preset からそのまま指す（ないホストでは SC117 から取る）
- 前もっての確かめ: サービスを止める・何か取る・リンクを作るより前に、すでにある共通のファイル（Qwen4 の 2 つ目、abliterated の名前の 2 つ目（Qwen4 の 2 つ目と同じファイルなら 1 回だけ）、mmproj）の sha256 を `sha256sum` で確かめる。合わなければ、どのファイルか・期待と実際の値を出して、何も変えずに止まる（そのファイルを消して流し直すと、要るものは取り直す）。印のファイルは作らず、流すたびに確かめる。2 つ目は 21.76GB あるので、ディスクの速さによって十数秒〜1,2 分かかる
- 流し直しても何も取り直さない（aria2c を呼ばない）。ハードリンクも作り直さない。abliterated の名前の 2 つ目が Qwen4 の 2 つ目と別のファイルで置いてある（2 重に持っている）ときは、sha256 を確かめて使い、注意を出す（空けるなら abliterated の名前のほうを消して流し直すと、ハードリンクにする）
- llama.cpp の版（build 12969 以降）の確かめは Qwen4 と同じ（`QWEN4_INSTALL` か `QWEN4_ABLITERATED_INSTALL` のどちらかが 1 なら見る）
- preset の節（`[Qwen4-35B-A3B-abliterated-UD-Q6_K_XL]`）は Qwen4 の節のすぐ後ろに入る。model のほかは Qwen4 の節と同じ鍵・同じ値（同じ関数で書く）。`n-cpu-moe`（`QWEN4_N_CPU_MOE`）と MTP（`QWEN4_MTP_DRAFT_N_MAX`）は Qwen4 と共有し、別の値にはできない。束ねる preset のあるホストでは、そちらにも入る
- `--unit-only` は確かめも取得もしない（preset も書かない）。unit（`--cors-origins` を含む）は abliterated 版で変わらない

入れ方（本人が流す。Qwen4 を入れたあとなら、上の 1〜3 は済んでいる）:

```bash
cd ~/.config/nix-config && git pull
df -h ~/models    # 約 30.5GB 要る
~/.config/nix-config/scripts/install-qwen38-ubuntu.sh
ls -li ~/models/qwen4-35b-a3b/   # 2 つの 00002 の inode（左の数）が同じで、リンクの数が 2 であること
```

- Qwen4 とまとめて初めて入れるときは、Qwen4 の段が 2 つ目と mmproj を取って（sha256 を確かめて）から、abliterated の段がリンクする。合わせて約 83.6GB

選び方:

- Router の Web UI（`https://chibihamuntu.tailded45d.ts.net:8443`）のモデルの一覧で `Qwen4-35B-A3B-abliterated-UD-Q6_K_XL` を選ぶ（`--models-max 1` なので、前のモデルは降ろされる）
- Codex: `codex -p qwen-local-qwen4-abliterated`（`~/.codex/qwen-local-qwen4-abliterated.config.toml`、Home Manager が配る。128K ctx）
- API: `http://127.0.0.1:8080/v1`（tailnet からは 8443）で `"model": "Qwen4-35B-A3B-abliterated-UD-Q6_K_XL"`
- Pi・Qwen Code・omp の一覧には足していない（元の Qwen4 と同じ扱い）
- 確かめ方は上の「確かめ方」の `M=` を `Qwen4-35B-A3B-abliterated-UD-Q6_K_XL` にする

実機で計った値（2026-12-07（日本時間）、chibihamuntu（RTX 3090 24GB）、llama.cpp 1.1.1（build 12977）、`n-cpu-moe = 16`、MTP なし、ComfyUI は止まっている状態）:

- 入れたとき: 本体の取得は aria2c の平均 100MiB/s で、スクリプト全体は約 7 分。置き場（`~/models/qwen4-35b-a3b`）の増えは 30,450,999,392 バイト（本体ちょうど）。2 つの 00002 は同じ inode（リンクの数 2）
- 止める前の sha256 の確かめ（00002 と mmproj）は、ページキャッシュに載っていれば速い。載っていないとき、置き場の 5 つの gguf（約 105GB ぶん。ハードリンクは 2 回読む）を `sha256sum` で読むのに 4 分 50 秒かかった。ここから、22GB なら 1 分前後と見積もる（22GB だけを計ってはいない）
- `POST /models/load` から loaded まで 100 秒（元の Qwen4 は 94 秒）
- VRAM（`nvidia-smi` の memory.used）: 読み込んだあと 21,456 MiB、短い問い（31 トークンの入力、448 トークンの出力）のあと 21,474 MiB / 24,576 MiB。元の Qwen4 も同じ値（21,456 → 21,474 MiB）
- 速さ（timings）: 入力 79.2 tok/s（31 トークンだけなので目安）、生成 48.9 tok/s。元の Qwen4 は同じ問いで入力 36.0 tok/s、生成 52.4 tok/s（どちらも 1 回だけ計った値）
- RAM: 子プロセスの RSS は 30.3GB（うち RssFile 29.5GB）
- `journalctl -k` に Xid なし
- 短い問い 1 つだけの値で、長い問い（数万トークン）のあとの VRAM の一番高いところは計っていない（計るなら上の「確かめ方」と同じやり方で）

外し方: `hosts/ubuntu/chibihamuntu.env` の `QWEN4_ABLITERATED_INSTALL` を `0` にして（一度だけなら `QWEN4_ABLITERATED_INSTALL=0` を付けて）`install-qwen38-ubuntu.sh` を流す。preset から abliterated の節が消える。ファイルは消さないので、空けるなら次の 2 つを手で消す。元の 2 つ目（`Qwen4-35B-A3B-UD-Q6_K_XL-00002-of-00002.gguf`）と `mmproj-BF16.gguf` は Qwen4 が使うので消さない。abliterated の名前の 2 つ目はハードリンクなので、消しても元は残る（空くのは本体の約 30.5GB）。

```bash
rm ~/models/qwen4-35b-a3b/Qwen4-35B-A3B-abliterated-UD-Q6_K_XL-0000{1,2}-of-00002.gguf
```

#### dekahamuntu

dekahamuntu も次の `home-manager switch`（`$USER@dekahamuntu`）で llama.cpp 1.1.1 になる。preset は変わらない（`QWEN4_INSTALL=0`）。unit の引数と、`ai-mode` が使う Router の API（`/models`・`/models/load`・`/models/unload`）は、1.1.1 で同じように動くことを Mac で確かめた（2026-12-05。2 枚に分ける形と CUDA 版は確かめていない）。

unit（`qwen38.service`・`qwen38-dual.service`）には `--cors-origins https://dekahamuntu.tailded45d.ts.net:8443` の 1 行が足される（上の「[Tailscale Serve 越しの 403 と `--cors-origins`](#tailscale-serve-越しの-403-と---cors-originsllamacpp-111-以降issue-12)」。1.1.1 では、これがないと tailnet の 8443 が 403 になる）。`git pull` → switch のあと、unit だけを書き直す:

```bash
~/.config/nix-config/scripts/install-qwen38-ubuntu.sh --unit-only
```

qwen38 と qwen38-dual のうち動いているほうだけを起こし直す（載っているモデルは降りる）。ComfyUI には触らない。モデルが載っている・ComfyUI のキューが空でない・学習中なら、何も変えずに止まる（`--force` で確かめずに進む）。書き直したら、上の確かめ方を `https://dekahamuntu.tailded45d.ts.net:8443` に向けて流す。
Mac の llama.cpp 0.6.0（build 11429）で、Router を `--models-preset … --jinja --cors-origins https://dekahamuntu.tailded45d.ts.net:8443 --agent` で起こし、`/props`・`/v1/models` が Host `127.0.0.1` でも Host `dekahamuntu.tailded45d.ts.net:8443` でも 200 を返すのを確かめた（2026-12-07。dekahamuntu の CUDA 版では試していない）。なので Router が起動するかについては、switch と `--unit-only` はどちらを先にしてもよい。勧める順は `git pull` → switch → `--unit-only` のまま。evil.example → 403 の確かめは switch（1.1.1）のあとでだけ意味がある。

dekahamuntu では GPU 1 にふだん Qwen のモデルが載っているので、`--unit-only` は「降ろしていないモデルがあります」で止まることが多い。そのときはどちらか:

- 先に降ろす: `curl -fsS -H 'Content-Type: application/json' -d '{"model":"<名前>"}' http://127.0.0.1:8080/models/unload` を流し、`curl -fsS http://127.0.0.1:8080/models | jq -r '.data[] | "\(.id) \(.status.value)"'` が `unloaded` になるまで待ってから流し直す（unload は降り終わる前に返る）
- `--force` を付ける（モデルは降り、次の問いで読み込み直す）

switch のあと、Flash-Next が読めて答えるのを確かめる:

```bash
systemctl --user restart qwen38.service
curl -fsS -H 'Content-Type: application/json' -d '{"model":"Qwen3.8-Flash-Next-UD-Q3_K_XL"}' http://127.0.0.1:8080/models/load
curl -fsS http://127.0.0.1:8080/v1/chat/completions -H 'Content-Type: application/json' \
  -d '{"model":"Qwen3.8-Flash-Next-UD-Q3_K_XL","messages":[{"role":"user","content":"1+1は?"}],"max_tokens":256}' \
  | jq -r '.choices[0].message.content, .timings'
```

GPU 1 に Qwen のモデルが載ったままだと MiniMax H3 Image のエンコードが OutOfMemoryError になるので、確かめたら降ろす（`ai-mode split` か `/models/unload`）。

## 管理境界

| 対象 | 管理方法 |
|---|---|
| CLI、Zsh・Bashの設定、Neovim、mise、llama.cpp | Nix / Home Manager |
| Codex CLI、Claude Code | Ubuntu用bootstrap / 公式インストーラ |
| Python、Node.js | mise |
| sshd、Tailscale daemon | apt / systemd |
| NVIDIAドライバ | Ubuntuの推奨ドライバ |
| HWEカーネル・対応NVIDIAモジュール | `scripts/install-hwe-kernel-ubuntu.sh` / apt。更新前の確認は `scripts/check-nvidia-kernel-modules-ubuntu.sh` |
| ホストごとの差（GPUの割り当て・ドライバの条件・LED・電力） | `hosts/ubuntu/<ホスト名>.env`（スクリプト）、`home/hosts/<ホスト名>.nix`（Home Manager） |
| GPU LED消灯 | 固定版OpenRGB / systemd system service |
| GPUの電力の上限・クロックの上限の固定・persistence mode | systemd system service（`scripts/install-gpu-power-limit-ubuntu.sh`、値は `GPU_POWER_LIMIT_W`・`GPU_CLOCK_LOCK_MHZ`） |
| RAPL読み取り権限 | `power`グループ / udevルール（`scripts/install-rapl-power-access-ubuntu.sh`） |
| ComfyUIとPython依存 | ComfyUI専用venvまたはuv環境 |
| Qwenモデル、Qwen user service | 専用の冪等インストールスクリプト |
| ComfyUIのモデル台帳・ワークフロー・custom_nodes、LoRAプロジェクト、機械の指示書（`docs/chibihamuntu.md`） | private repo（`~/ai`）。自作モデルの実体はCloudflare R2 |

## private repo（~/ai）とR2

モデル名やワークフロー、データセットなど個人的な資産はこのpublic repoに入れず、
private repoを`~/ai`へcloneして管理する。`~/.claude/CLAUDE.md`と`~/.codex/AGENTS.md`は
`~/ai/docs/chibihamuntu.md`へのリンクとしてHome Managerが配置する（clone前はリンク切れになるだけ）。
既にある機械では、`~/ai`を新しいdevelopにしてからswitchする（先にswitchするとリンク切れになる）。

自作モデルのバックアップ先はCloudflare R2（rclone、S3互換）。認証情報は`chibihamuntu` Vaultの
`R2_CHIBIHAM_AI`アイテム（`access_key_id`・`secret_access_key`・`endpoint`フィールド）から
`RCLONE_CONFIG_R2_*`として展開する。rcloneの設定ファイルは使わない。

GUIなしでもTailscaleは使える。`sudo tailscale up`が表示するURLをMacのブラウザで開いて認証する。CodexやClaude Codeも同様に、SSHセッションへ表示されたURLをMac側で開く方式を使える。
