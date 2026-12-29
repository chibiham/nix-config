# Nix Configuration

method: subako@1eff551

Nix + Home ManagerによるmacOS / Ubuntu環境構築プロジェクト。
複数のMacとUbuntu Serverで同じ開発環境を再現可能にする。

## 設計方針

- **`home-manager switch` は認証・ネットワーク不要で常に冪等**
  （宣言的なファイル配置・パッケージ導入のみ。ローカル完結しない処理はactivationに書かない）
- **命令的な初期構築は `scripts/` のOS別bootstrapに集約**
  （認証、リポジトリclone、OSサービス、macOS設定等）
- **Home Manager CLIはflake.lockでピン留め**
  （`nix run home-manager` はregistry経由でmaster追従になるため使わない。必ず `nix run .#home-manager` を使う）
- **Git認証・署名・authorized_keysは1Password管理の共通マシン鍵 `~/.ssh/id_ed25519` に一本化**

## 確認が要る操作

次の操作は、手前で止まって本人に確かめる。

- 設定の反映（`darwin-rebuild switch` / `home-manager switch`）。反映は本人が行う。エージェントは設定ファイルの編集までにとどめ、下の手順に switch があっても自分では走らせない
- `main` への push、本番への反映や公開につながる push、force push、origin に無いブランチを作る push

確かめなくてよい: origin に既にある統合ブランチ `develop` への早送りの push。

## issue

コードの作業の正本は `docs/issues/`。共通方針（subako の `docs/method.md`）の要点を写す。**doing の issue は常に1つだけ。**

`docs/issues/ に起こす → 1つ選んで doing にする → 要れば issue の「進め方」の節を書く → 実装 → issue を done にする`

- issue は `docs/issues/<番号>-<kebab>.md`。番号は0埋めせず（`#1`）、いちばん大きい番号の次を使う。雛形は `docs/issues/_template.md`
- frontmatter: `status`（`todo | doing | done | dropped`）、`created`（`YYYY-MM-DD`）。任意で `goal`（完了条件。`- { text: 何ができたら済みか, done: false }` の並び）、`blocked_by`（`["#12"]`）、`assignee`（`me | agent`）
- 統合ブランチは `develop`。issue は develop で書き、機能ブランチではコードだけを変える

Claude Code・codex などでこのリポジトリを直接開いて作業するとき:

- 始める前に、issue を doing にして develop に commit する（todo のままだと、subako の自動の消化が同じ issue を始めることがある）
- 元の作業ツリーのブランチは develop から変えない（subako がここの `docs/issues/` を読み書きする）
- コードの作業は別の worktree で行う（`git worktree add -b <ブランチ> <場所> develop`）

## ディレクトリ構成

```
.
├── flake.nix          # エントリーポイント（OS別のHome設定）
├── flake.lock
├── nix/               # 包みの上書き（llama-cpp-1.1.1.nix: Ubuntu機の llama.cpp を 1.1.1 に。unstableOverlay から呼ぶ）
├── home/
│   ├── common.nix     # 共通設定
│   ├── darwin.nix     # macOS共通設定
│   ├── linux.nix      # Linux固有設定
│   └── hosts/         # ホストごとの固有設定（macbook.nix / mac-mini.nix / chibihamuntu.nix / dekahamuntu.nix）
├── hosts/ubuntu/      # Ubuntu機ごとのスクリプトの設定（<ホスト名>.env。ADR 0002）
├── Brewfile           # Homebrew一覧（両Mac共通・同じ内容）
├── udev/             # Ubuntuへ配るudevルール（RAPL読み取り権限）
├── systemd/          # Ubuntuへ配るsystem unit（GPU LED消灯、GPUの電力の上限・クロックの固定、fan2go）
├── claude/skills/     # Nixで ~/.claude/skills に配るClaude Code skill（civitai-download）
└── scripts/
    ├── bootstrap.sh       # 新しいMacの初期セットアップ
    ├── lib/ubuntu-host.sh # Ubuntu機ごとの設定を読む（各*-ubuntu.shがsource）
    ├── lib/comfyui.sh     # ComfyUIのキューの確かめ・起動の待ち（update-comfyui・install-comfyui --unit-only）
    ├── bootstrap-ubuntu.sh # Ubuntu Serverの初期セットアップ（第1段）
    ├── install-tailscale-ubuntu.sh # Tailscale導入・認証
    ├── install-nvidia-driver-ubuntu.sh # Ubuntu推奨NVIDIAドライバ
    ├── configure-ubuntu-hardware.sh # HWE・GPUの電力の上限・クロックの固定・GPU起動時消灯・RAPL権限を反映（再起動なし）
    ├── install-hwe-kernel-ubuntu.sh # HWE・対応NVIDIAモジュール
    ├── check-nvidia-kernel-modules-ubuntu.sh # カーネル更新・再起動の前にNVIDIAモジュールの版を確かめる（読むだけ）
    ├── install-gpu-led-off-ubuntu.sh # OpenRGBと消灯サービスの導入
    ├── turn-off-gpu-led.sh # ホストの設定で決めたGPUだけを消灯（既定はGigabyte RTX 3090）
    ├── install-gpu-power-limit-ubuntu.sh # GPUの電力の上限（GPU_POWER_LIMIT_W）・クロックの上限の固定（GPU_CLOCK_LOCK_MHZ、-lgc。どちらも空なら入れない）とpersistence modeを起動のたびに入れる（systemd/gpu-power-limit.service。--print は何も変えない。--remove で外す）
    ├── set-gpu-power-limit.sh # 上のunitが流す: nvidia-smi -pm 1・-pl <W>・-lgc <min>,<max>（範囲の外の設定は入れずに失敗。片方がだめでももう片方は入れる。GPUが見えなければ何も変えずに失敗）
    ├── install-rapl-power-access-ubuntu.sh # RAPL energy_ujをpowerグループへ（udev）
    ├── install-case-fan-control-ubuntu.sh # ケースファンをGPUの温度で回す（fan2go。CASE_FAN_RAD_* で簡易水冷のラジエーターのファンも max(GPU, CPU) で。--probe は読むだけ。--identify <N> [--stop] で見分ける。--check は入っているものがチェックアウトと同じかを読むだけで確かめる。systemd/fan2go.service）
    ├── case-fan-gpu-temp.sh # fan2goのセンサー: GPUの温度の最大（読めなければ全開側）
    ├── case-fan-restore-bios.sh # fan2goが止まったときにBIOSの制御へ戻す
    ├── install-comfyui-ubuntu.sh # ComfyUI・専用Python環境・自動起動（--unit-only はsudoなしでunitだけ書き直す。COMFY_EXTRA_INSTANCES で GPU ごとの 2 つ目以降の常駐も。--remove で消す。COMFY_SECRET_ENV の名前のシークレットだけを comfyui.service に渡す）
    ├── comfyui-secret-env.sh # 上が ~/.local/libexec/comfyui-secret-env に置く。comfyui.service の ExecStartPre= が .env.secrets から挙げた名前だけを %t/comfyui-secret.env に書く
    ├── install-diffusion-pipe-ubuntu.sh # Anima LoRA学習環境
    ├── install-applio-ubuntu.sh # Applio（RVC学習・リアルタイム音声変換）
    ├── update-comfyui-ubuntu.sh # ComfyUIの明示的更新（COMFY_REF・--ref で版を固定。控えを取り --restore で戻す。全部の常駐のキューが空でなければ止まる）
    ├── install-minimax-h3-image-ubuntu.sh # MiniMax H3 Imageの重み（revision・sha256固定。GGUF版はComfyUI-GGUFも）
    ├── civitai-download.sh # Civitaiモデル取得（linux.nixがコマンド化）
    ├── install-qwen38-mac-mini.sh # Mac mini用Qwen3.8モデル取得
    ├── install-qwen38-ubuntu.sh # Qwen3.8モデル・Router user service（QWEN4_INSTALL=1 のホスト（chibihamuntu）は Qwen4-35B-A3B も。issue 11。QWEN4_ABLITERATED_INSTALL=1（chibihamuntu）はその abliterated 版も（本体の 1 つ目だけ取り、2 つ目は Qwen4 のハードリンク、mmproj は共有。止める前に共通のファイルの sha256 を確かめる。issue 13）。unit に --cors-origins https://<TAILSCALE_DNS_NAME>:8443 を付ける（空なら付けない。issue 12）。--unit-only は止めず・取らずに unit だけ書き直し、動いている Router だけ起こし直す（モデル・キュー・学習を確かめる。--force で飛ばす。[Install] だけの違いなら起こし直さず、確かめもしない）。enable 済みなら印を [Install] に合わせ直す（reenable。新しく enable はしない）。WantedBy は QWEN_WANTED_BY、既定 default.target で起動のたびに立ち上がる（issue 14））
    ├── configure-comfyui-tailscale-serve.sh # tailnet内だけにHTTPS公開
    ├── install-vcclient-mac.sh # VCClient（Macローカルのリアルタイム音声変換）
    └── macos-defaults.sh  # macOSシステム設定（sudo必要、冪等）
```

## 使い方

### 新しいMacの初期構築

```bash
# 1. Nixインストール（未導入なら）
curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix | sh -s -- install

# 2. このリポジトリをclone（初回はHTTPSで）
git clone https://github.com/chibiham/nix-config.git ~/.config/nix-config

# 3. ブートストラップ実行（対話的にOP_SERVICE_ACCOUNT_TOKENを聞かれる）
~/.config/nix-config/scripts/bootstrap.sh
```

bootstrap.shがやること（すべて冪等、途中失敗しても再実行すればよい）:
1. `home-manager switch -b backup`（既存dotfileは `*.backup` に退避）
2. 1Password Service Account Token を `~/.secrets/.env` に保存
3. SSH鍵を1Passwordから取得（`op://MyMachine/chibiham_machine_key`）
4. `update-secrets` でシークレット展開
5. プライベートリポジトリのclone（memo, clawd, affairs, skills）
6. mise ランタイム（node/python、macOSはrustも）、pnpm と pnpm グローバルパッケージ導入
7. Homebrew導入 + `brew bundle`（GUIアプリ）
8. macOSシステム設定（任意、sudo必要）

### 日常の設定反映

```bash
nix run ~/.config/nix-config#home-manager -- switch --flake ~/.config/nix-config#$USER@mac-mini
```

Ubuntu Serverは `docs/ubuntu-server.md` に従い、ターゲットを `$USER@ubuntu-server`（chibihamuntu）または `$USER@dekahamuntu` にする。
dekahamuntu の初期構築は `docs/dekahamuntu-setup.md`、モデルの置き場所の叩き台は `docs/ai-server-placement.md`。
4 台の機械の部品・仕様の正は `docs/machines.md`。

定期的な更新（flake update → ビルド → vulnix → switch → mise → Homebrew）は `docs/maintenance.md` の手順で行う。

**注意**: `$USER` のflake.nix該当エントリが必要（`mkDarwinHome` で追加）。

### 変更時の検証

```bash
# 全構成が評価できるか確認（switchする前に）
nix eval --raw '.#homeConfigurations."chibiham@mac-mini".activationPackage.drvPath'
nix eval --raw '.#homeConfigurations."chibiham@macbook".activationPackage.drvPath'
nix eval --raw '.#homeConfigurations."chibiham@ubuntu-server".activationPackage.drvPath'
nix eval --raw '.#homeConfigurations."chibiham@dekahamuntu".activationPackage.drvPath'
```

スクリプトのテスト（にせのコマンドの環境で流れ、実機には触らない。bash 4 以降が要り、macOS の `/bin/bash` では落ちる）:

```bash
nix shell nixpkgs#bash -c python3 -m unittest discover -s tests
```

Ubuntu機のスクリプトを変えたら、chibihamuntu の挙動（`hosts/ubuntu/chibihamuntu.env` の既定）が変わっていないかを確かめる。
ComfyUI・Qwen・art-studio のスクリプトなら `tests/test_comfyui_instances.py`（`BASE_REPO` に origin/develop の worktree を渡すと前と比べる。ComfyUI へのシークレットの受け渡しは `tests/test_comfyui_secret_env.py`）。

push/PR時はGitHub Actions CI（`.github/workflows/ci.yml`）が全ユーザー分の評価を実行。
`flake.lock` は毎週月曜に自動更新PRが作られる（`update-flake-lock.yml`）。
`.nix` の整形は `nix fmt`（nixfmt-rfc-style）。

### unstableパッケージ

更新の速いツール（flyctl, llama-cpp）は `flake.nix` の `unstableOverlay` で
nixpkgs-unstableから取得。追加するときはoverlayの `inherit` リストに足す。

Ubuntu機の llama-cpp だけは、`unstableOverlay` から `nix/llama-cpp-1.1.1.nix` を呼んで 1.1.1（build 12977。Qwen4 に要る）へ上書きしている
（issue 11。ほかの包みは上げない。Macは unstable の 0.6.0 のまま）。flake.lock の unstable が 1.1.1 以降になったら使わなくなるので、
そのときはファイルと呼び出しを消す。

## 1Password連携

- **1Password CLIのみNix管理**（GUIはHomebrew/手動）
- 認証は **Service Account Token**（`~/.secrets/.env` の `OP_SERVICE_ACCOUNT_TOKEN`、git管理外）
- `home-manager switch` は1Password認証不要
- シークレットの実体は `update-secrets` コマンド（Nixが配布）で
  `~/.secrets/env.tpl` から `~/.secrets/.env.secrets` に展開され、zshrcが読み込む
- `env.tpl` はOS別: macOSは `darwin.nix`（`MyMachine` Vault）、Ubuntuは `linux.nix`
  （`chibihamuntu` Vault、専用Service Account）。Mac用Vaultをサーバーに読ませない
- シークレットを追加するときは該当OSの `env.tpl` にop参照を追記 → switch → `update-secrets`
  （`op inject` は参照先が1つでも欠けると全体失敗するので、先にVaultへアイテムを作る）

```bash
# シークレットを更新したいとき
update-secrets
```

## Git / SSH の構成

- **認証**: github.com は `~/.ssh/id_ed25519`（鍵ファイル直接、`IdentityAgent none`）
- **署名**: 同じ鍵でSSH署名（`gpg.format = ssh`、commit/tag常時署名）。
  検証用に `~/.config/git/allowed_signers` もNixが配置
- **その他ホスト**: 1Password SSH Agent（darwin.nixの `Host *`）
- github.com は `StrictHostKeyChecking accept-new` で初回接続も非対話で通る
- Ubuntu機では `https://github.com/chibiham/` のURLを `git@github.com:chibiham/` に読み替える（`url.insteadOf`、`home/linux.nix`）。
  httpsでcloneした自分のリポジトリも同じ鍵でpull・pushできる（鍵がない機械では、自分のリポジトリのpull・pushも署名も通らない）
- 1本の鍵を全機に置くので、どれか1台から漏れると全機に効く（機械ごとの鍵に分ける道もあるが、いまの方針は1本）

## 手動設定（Nix管理外）

macOSのセキュリティ制約により自動化できないもの:

- **Ghosttyにフルディスクアクセスを付与**: システム設定 > プライバシーとセキュリティ > フルディスクアクセス > Ghosttyを追加して有効化

Ubuntu機で手で行うもの:

- **共通のマシン鍵 `~/.ssh/id_ed25519` をMacから写す**: Ubuntu機のService Accountは `MyMachine` Vaultを読めないので、bootstrapでは取れない。本人が `scp` で写し、`.pub` を `ssh-keygen -y` で作る。手順・GitHubへの登録（認証用・署名用）・確かめは `docs/ubuntu-server.md` の「GitHubの鍵（共通のマシン鍵）」

## 管理対象

### パッケージ

- 開発ツール: git, gh, jq, ripgrep, fd, fzf, eza, bat, delta
- バージョン管理: mise（Node.js、Python等。pnpmはmise管理のNode.jsへnpmで導入）
- LSPサーバー: Nix管理（typescript-language-server, pyright, gopls等 - 全8言語）
- pnpm グローバルパッケージ: clawdbot（bootstrap.shで導入）
- コーディングエージェント: Qwen Code, Pi（pi.dev）をmise管理のNode.jsへnpmで導入（bootstrap）。
  Piは `~/.pi/agent/models.json`（Nix管理）でchibihamuntuのQwen3.8（tailnet経由）を既定モデルにする
- opencode: 公式インストーラ（`--no-modify-path`）で `~/.opencode/bin` に導入（bootstrap）。PATHは `home.sessionPath`（common.nix）で通す
- Oh My Pi（omp）: flake input `omp`（fork `chibiham/oh-my-pi` の honest-oauth-19.8.14 = 上流 v19.8.14 + 2 commit をコミット固定）のHome Managerモジュールで導入。
  Anthropic OAuthはClaude Codeを装わない（偽装は `PI_ANTHROPIC_OAUTH_CLAUDE_CODE_FINGERPRINT=1` のときだけ）。
  MCPは `CLAUDE_CONFIG_DIR/mcp.json` を読まない（omp 19）。外から渡すときは `.mcp.json` を置いたフォルダを `--extension` で渡す。
  `~/.omp/agent/models.yml`（Nix管理）でchibihamuntu（`qwen-ubuntu`）とdekahamuntu（`qwen-dekahamuntu`。Flash-Nextの2つ）を宣言（Macのローカルllama.cppはメモリ不足になるので無効）。Claude/ChatGPTは `/login` で各自認証
- Aikido Safe Chain: 公式リリースのバイナリをNixでハッシュ固定導入（common.nix）。
  npm/npx/pnpm/pnpx/yarn/bun/bunx/rush/rushx/pip/pip3/uv/uvx/poetry/pipx/pdm を
  PATH先頭のラッパー（非対話シェルや `npm run` の子プロセスにも効く）と対話zshの関数で包み、マルウェアと公開72時間未満の版を拒否
  （`SAFE_CHAIN_MINIMUM_PACKAGE_AGE_HOURS=72`）。`python -m pip` と絶対パス呼び出しは対象外。
  証明書等は `~/.safe-chain/` に初回実行時に作られる。確認は `npm safe-chain-verify`
- シークレット管理: 1password-cli + update-secretsコマンド
- その他: htop, tree, curl, wget, awscli, terraform, flyctl, cloudflared
- Linux AI推論: CUDA対応llama.cpp + ai-mode（モデル取得は明示スクリプト）。chibihamuntu の Router には Qwen4-35B-A3B（UD-Q6_K_XL、`QWEN4_INSTALL=1`）も足す（issue 11。手順は `docs/ubuntu-server.md` の「Qwen4-35B-A3B」）。その abliterated 版（SC117 の UD-Q6_K_XL、`QWEN4_ABLITERATED_INSTALL=1`、`codex -p qwen-local-qwen4-abliterated`）も足す（issue 13。n-cpu-moe・MTP は Qwen4 と共有）
- ai-modeの排他対象: qwen38 / comfyui / applio。3090の24GBを取り合うため、applioはunitの `Conflicts=` で同時起動を禁止している。
  qwen38（Router）はモデル未ロードならVRAMを使わないのでComfyUIと同時に動かし、VRAMの受け渡しはComfyUIノードと `ai-mode` が行う。
  以上はchibihamuntu（3090 1枚）の話。dekahamuntu（5060 Ti 16GB ×2）は既定が `ai-mode split`（GPU 0 = ComfyUI、GPU 1 = qwen38 を常駐）で、2枚を束ねるときだけ `ai-mode llm-dual`（qwen38-dual。ComfyUI・qwen38と排他）に切り替える。GPU 1 には 2 つ目の ComfyUI（comfyui-gpu1、8189。art-studio が 2 つへ振り分ける。chibiham-ai の issue 96、2026-11-27（日本時間）に実機へ入れた）も置き、split・image-dual が起こし、llm-dual・stop が止める。MiniMax H3 Image のテキストエンコーダーは `Select CLIP Device`（gpu:1）で GPU 1 で計算するが VRAM には常駐しない（重みはRAM）。Qwen のモデルが GPU 1 に載っているとその計算が OutOfMemoryError になるので、`ai-mode image-dual` で Qwen のモデルを降ろす（Router の unload は頼むだけなので、status が `unloaded` になるまで待ってから戻り、確かめられなければ失敗で終わる。600秒の放置でも降りる）。`ai-mode split` は ComfyUI のモデルを降ろして RAM を Qwen に空ける

### macOS統合

- **Spotlight統合**: mac-app-util（トランポリンアプリ作成、switch時に自動実行）
- **Karabiner-Elements**: karabiner.jsonをNix管理（GUI変更はswitchで上書きされる）
- **Ghostty**: 設定（`~/.config/ghostty/config`）をNix管理。アプリ本体はHomebrew cask
- **Homebrew**: `Brewfile` が両Mac共通の一覧（マシン別の分割はしない）。`HOMEBREW_BUNDLE_FILE`（darwin.nix）で引数なしの `brew bundle` がこれを使う（bootstrap.shも同じ）。macbookでの更新手順は `docs/maintenance.md`。Nix提供ツールはbrewで入れない
- **Nix GC**: 週次で30日超の世代を自動削除（`nix.gc`、launchd）

### シェル設定

- Zsh（autosuggestion, syntax-highlighting, completion）
- Starship（プロンプト）
- direnv + nix-direnv + mise
- fzf, tmux, NeoVim
- 対話でないシェル・launchdの常駐のPATHも `home.sessionPath` の1か所で決める（macOSはdocker・mise・nixを `darwin.nix` で末尾に足す）。
  macOSの `bash -lc` はNixが置く `~/.bash_profile` で、launchdの常駐は `/bin/zsh -c 'exec "$@"' zsh <プログラム>` で起こして `~/.zshenv` を通す。詳しくは `docs/adr/0004`
