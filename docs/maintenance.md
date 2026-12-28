# 定期メンテナンス（更新と脆弱性確認）

月に1回程度、または `update-flake-lock.yml` の自動PRが来たときに行う。
flake update → ビルド/評価 →（vulnix）→ switch → mise upgrade → 不要な版の削除 → Homebrew の順に上げる。どの段階も途中で止めてよい。

以下、`H` は対象ホスト（`mac-mini` / `macbook` / `ubuntu-server`（chibihamuntu） / `dekahamuntu`）。

```bash
cd ~/.config/nix-config
H=mac-mini   # macbookは末尾の「macbook で行う手順」
```

## 1. flake inputsの更新

```bash
nix flake update            # すべて上げる
# 一部だけ上げるなら: nix flake update nixpkgs nixpkgs-unstable home-manager
git diff flake.lock
```

- `omp` はflake.nixでコミット固定なので `nix flake update` では動かない。
  上げるときは、fork（`chibiham/oh-my-pi`）で上流のタグに honest-oauth の 2 commit を載せ直して新しいブランチ（`honest-oauth-<版>`）をpushし、
  flake.nixのrev（とコメント・CLAUDE.mdの版）を書き換えて `nix flake lock` を流す（flake.lockで動くのは `omp` とその下だけ）。
  戻すときは、前の世代の `activate` を流し（`nix run .#home-manager -- generations` で探す）、flakeのcommitをrevertする
- mac-app-util（SBCL）は `nixpkgs-unstable` でビルドしている（理由はflake.nixのコメント）
- `nixpkgs` は `nixos-25.11` などのリリースブランチ。サポート終了後は更新が止まるので、新リリースへの移行を別途検討する

## 2. ビルドと評価（switchの前に）

```bash
# 今のホストはビルドまで
nix build --out-link /tmp/hm-new ".#homeConfigurations.\"chibiham@$H\".activationPackage"
# 他のホストは評価だけ（CIでも実行される）
nix eval --raw '.#homeConfigurations."chibiham@macbook".activationPackage.drvPath'
nix eval --raw '.#homeConfigurations."chibiham@ubuntu-server".activationPackage.drvPath'
nix eval --raw '.#homeConfigurations."chibiham@dekahamuntu".activationPackage.drvPath'
```

Ubuntu機でカーネルを含む `apt full-upgrade` をするときは、再起動の前に `scripts/check-nvidia-kernel-modules-ubuntu.sh`（[ubuntu-server.md の「カーネル更新の前に」](ubuntu-server.md#カーネル更新の前に)）。

`CASE_FAN_CONTROL=1` のUbuntu機（chibihamuntu・dekahamuntu）では、`git pull` のあと・再起動の前に `scripts/install-case-fan-control-ubuntu.sh --check`（読むだけ。sudo 不要）。「違う」と出たら入れるスクリプトを流し直す（[ubuntu-server.md の「再起動のあと GPU の温度が読めず全開になる」](ubuntu-server.md#再起動のあと-gpu-の温度が読めず全開になる2026-11-16-に直した)）。

壊れたら、原因のinputだけ戻して他を上げる（`git checkout flake.lock` → `nix flake update <input>...`）。

## 3. 脆弱性確認（vulnix）

```bash
# 今の世代
nix run nixpkgs#vulnix -- -C ~/.local/state/nix/profiles/home-manager
# 新しいビルド
nix run nixpkgs#vulnix -- -C /tmp/hm-new
```

- 新しいビルドで減っていれば更新する価値がある。残ったものはCVSSと内容を見て判断する
- NVDのデータ（直近6年分＋modified）を `~/.cache/vulnix` に取り込む。nvd.nist.govが遅くて
  タイムアウトするときは、`curl -C -` でフィードを手元に落として `python3 -m http.server` で配り、
  `--mirror http://127.0.0.1:8000/` を指定する
- バージョン文字列だけで照合するため、誤検知（別製品の同名CVE、パッチ済み）も多い

## 4. 反映

```bash
nix run .#home-manager -- switch --flake ".#chibiham@$H"
git add flake.lock && git commit -m "chore: flake.lockを更新"
```

switch後に新しいHM環境変数を読むには、新しいターミナルを開く（推奨）か
`unset __HM_SESS_VARS_SOURCED; exec zsh -l` を実行する（単なる `exec zsh` は
`__HM_SESS_VARS_SOURCED=1` を引き継ぐので読み込まれない）。`echo $HOMEBREW_BUNDLE_FILE` で確認する。

## 5. mise

```bash
mise outdated               # 設定の範囲（node = "24" など）で新しい版があるか
mise upgrade                # 範囲内の最新を入れ、置き換えた旧版はアンインストールする
mise prune --dry-run        # どの設定からも使われていない版の一覧（候補）
```

- **plistが `mise/installs/<tool>/<版>` を参照している間は、一括の `mise prune` を実行しない**。
  launchdが絶対パスで使っている版（例: node@24.18.0, python@3.12.12）も「未使用」として候補に出て消される。
  候補から launchd 参照中の版を除き、確認したものだけ個別に消す

  ```bash
  grep -ho 'mise/installs/[^/<"]*/[^/<"]*' ~/Library/LaunchAgents/*.plist | sort -u   # launchdが参照中の版
  mise prune --dry-run                                                               # 候補
  mise uninstall <tool>@<版>                                                         # 参照されていない候補だけ
  ```

  一括の `mise prune` は、plistを版に依存しないパス（`installs/node/24` のsymlinkなど）へ移した後にだけ使う

- `mise upgrade` の前に、launchd などが版の絶対パス（`~/.local/share/mise/installs/node/24.18.0` など）を指していないか確かめる。
  `grep -l mise/installs ~/Library/LaunchAgents/*.plist`。指していれば版を消さない（`mise upgrade` も旧版を消す）か、
  参照を `installs/node/24` のような symlink に直してから上げる
- `mise upgrade` は旧版を消すので、**旧版のNode.jsに `npm install -g` していたコマンドも消える**
  （pnpm、Qwen Code、Pi、agent-browser、neonctlなど）。upgrade前に一覧を控えておき、後で入れ直す

  ```bash
  npm ls -g --depth=0 > /tmp/npm-global-before.txt   # upgrade前
  # upgrade後（Safe Chain経由で入れ直す）
  npm install -g pnpm@latest @qwen-code/qwen-code@latest
  npm install -g --ignore-scripts @earendil-works/pi-coding-agent@latest
  mise reshim
  ```

- プロジェクトの `.node-version` 等で使っている版も、そのディレクトリの外では「未使用」に見える。
  prune前に一覧を確認する

## 6. Homebrew

方針: Homebrewの中身はHomebrew自身が管理し、`Brewfile` はその一覧として扱う（nix-darwinは使わない）。
`Brewfile` は mac-mini / macbook 共通で、両Macで同じ内容にする（マシン別の分割はしない）。
Nixが提供するツール（gh, gnupg, tmux, pinentry-mac など）はbrewで重複して入れない。
`HOMEBREW_BUNDLE_FILE`（darwin.nix）がswitchで設定されるので、どちらのMacでも引数なしの `brew bundle` がリポジトリのBrewfileを使う。

```bash
brew update && brew upgrade
brew bundle                 # Brewfileにあって入っていないものを入れる
brew bundle cleanup         # Brewfileにないもの（ドライラン。--forceは付けない）
```

- アプリを足す・消すときは、`Brewfile` を手で編集するか、
  入れた後に `brew bundle dump --force` で今の状態を書き出し直す（`--describe` は現行brewでは無効）。
  dumpはそのMacの状態で丸ごと上書きするので、`git diff` で意図しない増減がないか確かめる
  （dumpは `npm "..."` 行も書き出すが、npmのグローバルはmiseのNode.jsとbootstrapで管理するので消す。
  Brewfileに残すと `npm install -g` が直接入れたpnpm等と衝突し `EEXIST` で失敗する）
- `brew bundle cleanup` に出たものは、Brewfileへ足すか `brew uninstall` するかを決めて差分をなくす。
  確認せずに `--force` を付けない
- 脆弱性は `brew upgrade` の後に `brew vulns`（OSV.devで導入済みformulaを検査）で確かめる。
  `brew outdated` は新しい版の有無しか見ないので、最新版に残る既知の脆弱性はこちらでしか出ない。
  ```bash
  brew vulns                   # 導入済みのformula全部（Ruby・ffmpegなど）
  brew vulns --fix-available   # 上げれば直るものだけ
  ```
  caskと、他の管理系（mise・npm・uvなど）で入れたものは対象外。caskはアプリ側の自動更新か
  `brew upgrade --cask` で上げ、mise・npmの分は `mise outdated`・`npm outdated -g`、
  Nixの分はvulnixで確かめる。検査されないものが残ることを前提に、それぞれ版を見る

## 7. 画面共有（mac-mini）

mac-mini は MacBook から画面共有（VNC）で操作する。設定は「システム設定 → 一般 → 共有 → 画面共有」で一度オンにすれば再起動後も残る。
システム全体の launchd の設定なので home-manager では宣言しない。消えていないかだけ確かめる。

```bash
nc -z localhost 5900 && echo "画面共有: 有効" || echo "画面共有: 無効"
```

無効になっていたら、システム設定でオンに戻す。ターミナルから戻すなら:

```bash
sudo launchctl enable system/com.apple.screensharing
sudo launchctl bootstrap system /System/Library/LaunchDaemons/com.apple.screensharing.plist
```

MacBook からは Finder で ⌘K → `vnc://chibihammac-mini`（Tailscale の名前。出先からも届く）。
5900 番は外に開けない（Tailscale の tailnet の中だけで使う）。

## macbook で行う手順

flake.lockの更新とコミットはmac-miniで済ませ、macbookではpullして反映する。上から順に貼り付けて実行する。

```bash
cd ~/.config/nix-config
git pull

# 4. 反映
nix run .#home-manager -- switch --flake ".#$USER@macbook"
```

新しいHM環境変数（`HOMEBREW_BUNDLE_FILE` など）は、`exec zsh` では読み込まれない
（`__HM_SESS_VARS_SOURCED=1` が引き継がれ、hm-session-vars.sh が読み込みを飛ばすため）。
新しいターミナルを開く（推奨）か、次を実行してから確認する。

```bash
unset __HM_SESS_VARS_SOURCED; exec zsh -l
echo $HOMEBREW_BUNDLE_FILE   # リポジトリのBrewfileを指していること
```

```bash
# 5. mise: upgradeの前に、launchdが版の絶対パスを指していないか確かめる
cd ~/.config/nix-config
grep -l mise/installs ~/Library/LaunchAgents/*.plist
# 何か出たら、upgradeで旧版が消えるので、後でその版を入れ直す（mise install node@<版>）か、
# plistの参照を installs/node/24 のようなsymlinkに直してから進む

npm ls -g --depth=0 > /tmp/npm-global-before.txt   # 入れ直す対象を控える
mise outdated
mise upgrade

# 旧版に入れていたnpmグローバルを入れ直す（Safe Chain経由）
npm install -g pnpm@latest @qwen-code/qwen-code@latest
npm install -g --ignore-scripts @earendil-works/pi-coding-agent@latest
mise reshim

# 不要な版の削除: plistがmise/installs/<tool>/<版>を参照している間は一括のmise pruneを使わない
grep -ho 'mise/installs/[^/<"]*/[^/<"]*' ~/Library/LaunchAgents/*.plist | sort -u   # launchdが参照中の版
mise prune --dry-run        # 候補。上で出た版を除いたものだけ消す
# mise uninstall <tool>@<版>   # 確認した候補ごとに実行
# （plistを installs/node/24 などのsymlinkへ移し終えた後なら mise prune で一括削除してよい）
```

```bash
# 6. Homebrew
brew update && brew upgrade
brew vulns                       # 既知の脆弱性（formulaのみ。caskは対象外）
brew bundle                 # Brewfileにあって入っていないものを入れる
brew bundle cleanup         # Brewfileにないもの（ドライラン）
```

`brew bundle cleanup` に出たものごとに、両Macで使うなら `Brewfile` に足してコミットし（mac-miniでも `brew bundle` で入る）、
不要なら `brew uninstall` する。確認せずに `brew bundle cleanup --force` を実行しない。
