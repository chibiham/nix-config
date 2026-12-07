# 共通設定
#
# 方針:
# - このファイル（と OS別モジュール）の適用 = `home-manager switch` は
#   ネットワーク・1Password認証・sudo に依存せず、常に冪等であること
# - 命令的な初期構築は scripts/ のOS別bootstrapに分離
{
  config,
  pkgs,
  lib,
  ...
}:

let
  # 1Password管理の共通マシン鍵（公開鍵）
  # 認証・Git署名・authorized_keys すべてこの鍵に一本化
  machinePubKey = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIB0sBTSjm9KmyYVGjT5FPImrH3izZtM/FegoEPE+bxw/";
  gitEmail = "ryuto.chiba@chibiham.com";

  # シークレット再生成コマンド（activationではなく明示実行）
  update-secrets = pkgs.writeShellScriptBin "update-secrets" ''
    set -euo pipefail
    if [ -z "''${OP_SERVICE_ACCOUNT_TOKEN:-}" ] && [ -f "$HOME/.secrets/.env" ]; then
      source "$HOME/.secrets/.env"
    fi
    if [ -z "''${OP_SERVICE_ACCOUNT_TOKEN:-}" ]; then
      echo "⚠ OP_SERVICE_ACCOUNT_TOKEN が未設定です（~/.secrets/.env に設定してください）" >&2
      exit 1
    fi
    ${pkgs._1password-cli}/bin/op inject -i "$HOME/.secrets/env.tpl" > "$HOME/.secrets/.env.secrets.tmp"
    mv "$HOME/.secrets/.env.secrets.tmp" "$HOME/.secrets/.env.secrets"
    chmod 600 "$HOME/.secrets/.env.secrets"
    echo "✓ ~/.secrets/.env.secrets を更新しました（新しいシェルで反映）"
  '';

  # Aikido Safe Chain（パッケージ取得をマルウェア判定・公開から72時間未満の版を除外）
  # nixpkgs未収録のため公式リリースのビルド済みバイナリをハッシュ固定で取得する。
  # sha256は公式 install-safe-chain.sh に埋め込まれた値と同じ。
  safeChainVersion = "1.5.25";
  safeChainAssets = {
    aarch64-darwin = {
      name = "macos-arm64";
      sha256 = "5bd4896868e214f6bdeaa600dc8df9721501176686888513eb46d3ad51d22d86";
    };
    x86_64-darwin = {
      name = "macos-x64";
      sha256 = "9ec0af06f6bbbe0d416dd8c03727930edabe39720361cda1b398c32ad769c378";
    };
    # Linuxは動的リンカに依存しない静的版
    x86_64-linux = {
      name = "linuxstatic-x64";
      sha256 = "3462a8395f822b392b7c0808c70116ef90e17a5a1479e604cfc41d57bfbd827c";
    };
    aarch64-linux = {
      name = "linuxstatic-arm64";
      sha256 = "c180f262f935f2167a63798ab195709f2f92f1c5818fd1192c07c22c1169d9df";
    };
  };
  safeChainAsset = safeChainAssets.${pkgs.stdenv.hostPlatform.system};
  safe-chain = pkgs.stdenvNoCC.mkDerivation {
    pname = "safe-chain";
    version = safeChainVersion;
    src = pkgs.fetchurl {
      url = "https://github.com/AikidoSec/safe-chain/releases/download/${safeChainVersion}/safe-chain-${safeChainAsset.name}";
      inherit (safeChainAsset) sha256;
    };
    dontUnpack = true;
    # 単一実行ファイルに埋め込まれたペイロードを壊さないよう、strip等は行わない
    dontFixup = true;
    # 実体を bin/ 以外に置く。親ディレクトリ名が bin だとその1つ上（読み取り専用の
    # store）をデータ置き場とみなすため。こうすると証明書等は ~/.safe-chain に作られる。
    installPhase = ''
      install -Dm755 $src $out/libexec/safe-chain/safe-chain
      mkdir -p $out/bin
      ln -s $out/libexec/safe-chain/safe-chain $out/bin/safe-chain
    '';
  };

  # Safe Chainで包むパッケージマネージャー
  safeChainCommands = [
    "npm"
    "npx"
    "pnpm"
    "pnpx"
    "yarn"
    "bun"
    "bunx"
    "rush"
    "rushx"
    "pip"
    "pip3"
    "uv"
    "uvx"
    "poetry"
    "pipx"
    "pdm"
  ];
  # 公開から72時間経っていない版は入れない（Safe Chainの既定は48時間）
  safeChainMinAgeHours = "72";
  # PATH先頭に置く同名ラッパー。非対話シェル（エージェント・スクリプト）でも効く。
  # PATHは変えずに `safe-chain <cmd>` を呼ぶ（npm run の子のnpm等も再捕捉する）。
  # safe-chainが直接起動した呼び出しだけ、全世代のshimを除いて実体をexecする。
  safeChainPathFirst = ''
    path=(${safe-chain-shims}/bin ''${path:#${safe-chain-shims}/bin})
  '';
  # 上と同じ並べ直しのbash版（Ubuntuのログインシェル用。docs/adr/0003）
  safeChainPathFirstBash = ''
    _safe_chain_path_first() {
      local shims=${safe-chain-shims}/bin rest=":$PATH:"
      while [[ $rest == *":$shims:"* ]]; do rest=''${rest//":$shims:"/:}; done
      rest=''${rest#:}
      rest=''${rest%:}
      PATH="$shims''${rest:+:$rest}"
    }
  '';

  safe-chain-shims = pkgs.runCommandLocal "safe-chain-shims" { } (
    ''
      mkdir -p $out/bin
    ''
    + lib.concatMapStrings (cmd: ''
      cat > $out/bin/${cmd} <<'EOF'
      #!/bin/sh
      # safe-chain-shim-marker
      # safe-chainが本物の${cmd}を起動したときだけ、shimを除いたPATHで実体を探してexecする。
      # 判定: 自分が設定した_SAFE_CHAIN_SHIM_PIDが親PIDと一致する、または親プロセスが
      # safe-chain本体（旧世代shim経由で起動された場合はPID変数が消えているため）。
      # PATHは変えないので、npm run等の子プロセス（親はsh）は再びshimを通る。
      from_safe_chain=
      if [ "''${_SAFE_CHAIN_SHIM_PID:-}" = "$PPID" ]; then
        from_safe_chain=1
      else
        case "$(ps -o comm= -p "$PPID" 2>/dev/null)" in
          safe-chain | */safe-chain) from_safe_chain=1 ;;
        esac
      fi
      if [ -n "$from_safe_chain" ]; then
        unset _SAFE_CHAIN_SHIM_PID
        set -f
        IFS=:
        for p in $PATH; do
          [ -n "$p" ] || continue
          [ -x "$p/${cmd}" ] && [ ! -d "$p/${cmd}" ] || continue
          # 全世代のshimを除外（ディレクトリ名・シンボリックリンク先・中身で判定。
          # 旧世代はマーカーを持たないので名前とsafe-chain本体の参照で見分ける）
          case "$p" in */safe-chain-shims | */*-safe-chain-shims/bin) continue ;; esac
          case "$(cd -P -- "$p" 2>/dev/null && pwd)" in */*-safe-chain-shims/bin) continue ;; esac
          grep -q -e 'safe-chain-shim-marker' -e '/libexec/safe-chain/safe-chain ' "$p/${cmd}" 2>/dev/null && continue
          unset IFS
          set +f
          exec "$p/${cmd}" "$@"
        done
        unset IFS
        set +f
        echo "${cmd}: command not found (safe-chain shim)" >&2
        exit 127
      fi
      # 想定外の再帰でハングしないよう、入れ子の深さに上限を設ける
      _SAFE_CHAIN_SHIM_DEPTH=$((''${_SAFE_CHAIN_SHIM_DEPTH:-0} + 1))
      if [ "$_SAFE_CHAIN_SHIM_DEPTH" -gt 32 ]; then
        echo "${cmd}: safe-chain shim recursion detected" >&2
        exit 126
      fi
      export _SAFE_CHAIN_SHIM_DEPTH
      export _SAFE_CHAIN_SHIM_PID=$$
      export SAFE_CHAIN_MINIMUM_PACKAGE_AGE_HOURS="''${SAFE_CHAIN_MINIMUM_PACKAGE_AGE_HOURS:-${safeChainMinAgeHours}}"
      # yao-pkg製バイナリが引数をスクリプトパスと誤認しないように
      unset PKG_EXECPATH
      exec ${safe-chain}/libexec/safe-chain/safe-chain ${cmd} "$@"
      EOF
      chmod +x $out/bin/${cmd}
    '') safeChainCommands
  );
in
{
  # Home Managerのバージョン（変更しないで）
  home.stateVersion = "24.05";

  # Home Manager自身を有効化
  programs.home-manager.enable = true;

  # ===================
  # Nixガベージコレクション（launchdで週次実行）
  # 古い世代のstore pathを自動削除してディスクを節約
  # ===================
  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 30d";
  };

  # ===================
  # パッケージ
  # ===================
  home.packages = with pkgs; [
    # 開発ツール
    git
    gh # GitHub CLI
    jq # JSON処理
    ripgrep # 高速grep
    fd # 高速find
    fzf # ファジーファインダー
    eza # モダンなls (旧exa)
    bat # モダンなcat
    # delta は programs.delta で管理

    # バージョン管理
    mise # Polyglot runtime version manager
    uv # Fast Python package installer and resolver
    python3Packages.huggingface-hub # Hugging Face Hub CLI (hf)

    # シークレット管理
    _1password-cli # op コマンド
    update-secrets # ~/.secrets/.env.secrets を1Passwordから再生成
    safe-chain # Aikido Safe Chain（npm/pip等のマルウェア・新着版ブロック）

    # インフラ・クラウドツール
    awscli # AWS CLI
    terraform # Infrastructure as Code
    flyctl # Fly.io CLI
    cloudflared # Cloudflare Tunnel

    # ビルドツール
    cmake # クロスプラットフォームビルドシステム

    # アーカイブ
    unrar # RAR解凍

    # セキュリティ
    gnupg # GPG（暗号化用途。Git署名はSSH形式に移行済み）

    # その他
    htop
    tree
    curl
    wget

    # LSPサーバー
    nodePackages.typescript-language-server # TypeScript/JavaScript
    nil # Nix
    lua-language-server # Lua
    pyright # Python
    gopls # Go
    rust-analyzer # Rust
    nodePackages.vscode-langservers-extracted # JSON/HTML/CSS/ESLint
    yaml-language-server # YAML
    marksman # Markdown

    # フォーマッター
    stylua # Lua
    nodePackages.prettier # JS/TS/JSON/YAML
    black # Python
    gofumpt # Go
    rustfmt # Rust

    # 追加ツール
    tree-sitter # パーサー（Treesitter用）
    gcc # Treesitterコンパイル用

    # フォント（ターミナル用）
    pkgs.nerd-fonts.jetbrains-mono
  ];

  # ===================
  # Git設定
  # 認証: SSH（~/.ssh/id_ed25519、1Passwordからbootstrapで取得）
  # 署名: 同じ鍵でSSH署名（commit/tagとも常時署名）
  # ===================
  programs.git = {
    enable = true;

    # Git LFS
    lfs.enable = true;

    # 設定 (25.11ではsettingsを使用)
    settings = {
      user = {
        name = "chibiham";
        email = gitEmail;
        # 鍵ファイルパスを指定（インラインの公開鍵だとGPGにフォールバックしてcommitがブロックされる）
        signingkey = "~/.ssh/id_ed25519";
      };
      commit.gpgsign = true;
      tag.gpgsign = true;
      gpg.format = "ssh";
      # 自分のコミットの署名検証用（git log --show-signature）
      gpg.ssh.allowedSignersFile = "~/.config/git/allowed_signers";

      alias = {
        co = "checkout";
      };

      init.defaultBranch = "main";
      pull.rebase = true;

      core.editor = "nvim";
    };
  };

  # delta（gitのdiff表示。25.11からgit外のトップレベルオプション）
  programs.delta = {
    enable = true;
    enableGitIntegration = true;
    options = {
      navigate = true; # n/N でファイル間移動
      line-numbers = true;
    };
  };

  # SSH署名の検証用 allowed_signers
  # bootstrap（bash）がsafe-chainのshimを参照する固定パス
  home.file.".local/share/safe-chain-shims".source = "${safe-chain-shims}/bin";

  home.file.".config/git/allowed_signers".text = ''
    ${gitEmail} ${machinePubKey}
  '';

  # ===================
  # SSH設定
  # github.com: 1Passwordから取得した鍵ファイルで認証（agentはバイパス）
  #   → Git認証と署名が常に同じ鍵・同じ経路になり、端末間で挙動が揃う
  # その他ホスト: darwin.nix の Host * で1Password SSH agentを適用
  # ===================
  # 既存の ~/.ssh/config を強制上書き（checkLinkTargets対策）
  home.file.".ssh/config".force = true;

  programs.ssh = {
    enable = true;
    # デフォルト値は matchBlocks."*"（darwin.nix）で明示管理
    enableDefaultConfig = false;
    matchBlocks = {
      "deka" = {
        hostname = "dekahamuntu";
        user = "chibiham";
      };
      "chibi" = {
        hostname = "chibihamuntu";
        user = "chibiham";
      };
      "mini" = {
        hostname = "chibihammac-mini";
        user = "chibiham";
      };
      "github.com" = {
        hostname = "github.com";
        user = "git";
        identityFile = "~/.ssh/id_ed25519";
        identitiesOnly = true;
        # 1Password agentをバイパスして鍵ファイルを直接使用
        identityAgent = "none";
        extraOptions = {
          # 初回接続（bootstrapのclone等）でホスト鍵確認に止められない
          StrictHostKeyChecking = "accept-new";
        };
      };
    };
  };

  # ===================
  # Zsh設定
  # ===================
  programs.zsh = {
    enable = true;
    autosuggestion.enable = true;
    enableCompletion = true;
    syntaxHighlighting.enable = true;

    # ヒストリ設定
    history = {
      size = 10000;
      save = 10000;
      ignoreDups = true;
      ignoreAllDups = true;
      share = true;
    };

    # エイリアス
    shellAliases = {
      # Docker
      dcom = "docker compose";

      # モダンコマンド置き換え
      ls = "eza";
      ll = "eza -l";
      la = "eza -la";
      cat = "bat";

      # tmux
      ta = "tmux attach -t"; # セッションにアタッチ
      tl = "tmux list-sessions"; # セッション一覧
      tn = "tmux new -s"; # 新規セッション作成

      # Git
      g = "git";
      gs = "git status";
      gd = "git diff";
      ga = "git add";
      gc = "git commit";
      gp = "git push";
      gl = "git pull";
    };

    # Safe Chainのラッパーを常にPATH先頭へ置く。hm-session-vars.shは
    # __HM_SESS_VARS_SOURCED で子シェルでは再実行されず、ログインシェルでは
    # /etc/zprofile（path_helper）と ~/.zprofile（brew shellenv）が前へ割り込むため、
    # .zshenv（zsh -c 用）と .zlogin（zprofileより後、zsh -lc 用）で毎回並べ直す。
    envExtra = safeChainPathFirst;
    loginExtra = safeChainPathFirst;

    # 追加の初期化スクリプト（.zshrc の末尾に追加される）
    initContent = ''
      # シークレット環境変数の読み込み（update-secretsで生成）
      [[ -f ~/.secrets/.env ]] && source ~/.secrets/.env
      [[ -f ~/.secrets/.env.secrets ]] && source ~/.secrets/.env.secrets

      # BRAVE_API_KEY → BRAVE_SEARCH_API_KEY エイリアス（移行期暫定）
      [[ -n "$BRAVE_API_KEY" ]] && export BRAVE_SEARCH_API_KEY="$BRAVE_API_KEY"

      # GPG TTY設定
      export GPG_TTY=$(tty)

      # SSH先でterminfoが見つからない場合のフォールバック
      if [[ -n "$SSH_CONNECTION" ]] && ! infocmp "$TERM" &>/dev/null 2>&1; then
        export TERM=xterm-256color
      fi

      # mise（runtime version manager）
      if command -v mise &> /dev/null; then
        eval "$(mise activate zsh)"
      fi

      # Aikido Safe Chain: mise activateがPATH先頭へnode等を足すため、
      # 対話シェルでは関数でもラッパーへ向ける（公式の手動セットアップと同じ方式）
      ${lib.concatMapStrings (cmd: ''
        ${cmd}() { ${safe-chain-shims}/bin/${cmd} "$@"; }
      '') safeChainCommands}
      ${safeChainPathFirst}
      # miseのprecmd/chpwdフックが毎回node等をPATH先頭へ戻すため、その後で並べ直す。
      # これがないと npm run の子（npm/npx/pnpm等）が実体を直接起動してSafe Chainを迂回する。
      # miseは自分のフックを配列の先頭へ入れるので、こちらは末尾に置けば必ず後に走る。
      _safe_chain_path_first() { ${lib.trim safeChainPathFirst}; }
      typeset -ag precmd_functions chpwd_functions
      precmd_functions=(''${precmd_functions:#_safe_chain_path_first} _safe_chain_path_first)
      chpwd_functions=(''${chpwd_functions:#_safe_chain_path_first} _safe_chain_path_first)'';
  };

  # ===================
  # Bash設定（Linuxだけ。docs/adr/0003）
  # Ubuntu機のログインシェルは /bin/bash で、エージェント（Claude Code・Codex）もbashで
  # コマンドを動かす。zshと同じPATH（sessionPath、mise、Safe Chainのshimが先頭）を通す。
  # macOSのログインシェルはzshなので触らない。
  #
  # 読まれる経路:
  #   bash -l（ssh、bash -lc）: ~/.bash_profile → ~/.profile（hm-session-vars）→ ~/.bashrc
  #   ssh host 'cmd'          : /etc/bash.bashrc → ~/.bashrc（対話の判定より前の bashrcExtra だけ）
  #   bash -i                 : ~/.bashrc
  #   bash -c                 : 何も読まない（親の環境を受け継ぐ。BASH_ENVは使わない）
  # ===================
  programs.bash = lib.mkIf pkgs.stdenv.isLinux {
    enable = true;
    # ログインシェルはUbuntuの /bin/bash のまま。PATHの bash を差し替えない
    package = null;
    # 補完・履歴・shoptはUbuntu標準の /etc/skel/.bashrc に任せる（下のinitExtra）
    enableCompletion = false;
    shellOptions = [ ];
    historySize = null;
    historyFileSize = null;
    historyControl = [ ];

    # 非対話（ssh host 'cmd'、bash -lc）でも読まれる部分。
    # ssh の非対話コマンドは ~/.profile を読まないので、ここでも hm-session-vars を読む
    # （二度目以降は __HM_SESS_VARS_SOURCED で何もしない）。
    bashrcExtra = ''
      . "${config.home.sessionVariablesPackage}/etc/profile.d/hm-session-vars.sh"
      ${safeChainPathFirstBash}
      _safe_chain_path_first
    '';

    initExtra = lib.mkMerge [
      # Ubuntu標準の対話設定（プロンプト・色・補完・履歴）。HMが ~/.bashrc を持つ前と同じにする。
      # starship等の統合より先に読む
      (lib.mkOrder 50 ''
        [ -f /etc/skel/.bashrc ] && . /etc/skel/.bashrc
      '')
      # mise と Safe Chain。zshの initContent と同じ。direnv等の統合（mkAfter）より後に置く
      (lib.mkOrder 2000 ''
        # mise（runtime version manager）
        if command -v mise &> /dev/null; then
          eval "$(mise activate bash)"
        fi

        # Aikido Safe Chain: mise activateがPATH先頭へnode等を足すため、
        # 対話シェルでは関数でもラッパーへ向ける
        ${lib.concatMapStrings (cmd: ''
          ${cmd}() { ${safe-chain-shims}/bin/${cmd} "$@"; }
        '') safeChainCommands}
        _safe_chain_path_first
        # miseはプロンプトごと（PROMPT_COMMANDの先頭）とcdのたび（chpwd_functions）に
        # node等をPATH先頭へ戻すので、そのあとで並べ直す。
        if [[ ";''${PROMPT_COMMAND:-};" != *";_safe_chain_path_first;"* ]]; then
          PROMPT_COMMAND="''${PROMPT_COMMAND:+$PROMPT_COMMAND;}_safe_chain_path_first"
        fi
        _scf_hooks=()
        for _scf_hook in "''${chpwd_functions[@]}"; do
          [[ $_scf_hook == _safe_chain_path_first ]] || _scf_hooks+=("$_scf_hook")
        done
        chpwd_functions=("''${_scf_hooks[@]}" _safe_chain_path_first)
        unset _scf_hooks _scf_hook
      '')
    ];
  };

  # macOSの `bash -lc`（エージェントやスクリプトが使う）にもzshと同じPATHを通す（docs/adr/0004）。
  # 対話のbashまでは持たないので programs.bash は有効にせず、~/.bash_profile だけを置く。
  # /etc/profile（path_helper）のあとに読まれるので、最後にshimを先頭へ並べ直す。
  # macOSの /bin/bash は3.2。3.2で動く書き方だけを使う。シークレットは読まない。
  home.file.".bash_profile" = lib.mkIf pkgs.stdenv.isDarwin {
    text = ''
      # 手置きの ~/.profile（Home Managerの外）を、これまでどおり bash -l で読む
      [ -r "$HOME/.profile" ] && . "$HOME/.profile"
      . "${config.home.sessionVariablesPackage}/etc/profile.d/hm-session-vars.sh"
      ${safeChainPathFirstBash}
      _safe_chain_path_first
    '';
  };

  # ===================
  # Starship（プロンプト）
  # ===================
  programs.starship = {
    enable = true;
    enableZshIntegration = true;
    settings = {
      # プロンプトのフォーマット
      format = "$directory$git_branch$git_status$nodejs$python$rust$golang$nix_shell$cmd_duration$line_break$character";

      character = {
        success_symbol = "[❯](bold green)";
        error_symbol = "[❯](bold red)";
      };

      directory = {
        truncation_length = 3;
        truncate_to_repo = true;
      };

      git_branch = {
        symbol = " ";
        format = "[$symbol$branch]($style) ";
      };

      git_status = {
        format = "[$all_status$ahead_behind]($style) ";
      };

      nodejs = {
        symbol = " ";
        format = "[$symbol($version )]($style)";
      };

      nix_shell = {
        symbol = " ";
        format = "[$symbol$state]($style) ";
      };

      cmd_duration = {
        min_time = 2000;
        format = "[$duration]($style) ";
      };
    };
  };

  # ===================
  # fzf（ファジーファインダー）
  # ===================
  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
    defaultOptions = [
      "--height 40%"
      "--layout=reverse"
      "--border"
    ];
  };

  # ===================
  # direnv
  # ===================
  programs.direnv = {
    enable = true;
    enableZshIntegration = true;
    nix-direnv.enable = true; # nix-direnv統合（高速化）

    # mise統合
    stdlib = ''
      if command -v mise &> /dev/null; then
        eval "$(mise direnv activate)"
      fi
    '';
  };

  # ===================
  # フォント設定
  # ===================
  fonts.fontconfig.enable = true;

  # ===================
  # tmux
  # ===================
  programs.tmux = {
    enable = true;
    terminal = "tmux-256color"; # 256色対応
    mouse = true; # マウス操作（スクロール、ペイン選択、リサイズ）
    baseIndex = 1; # ウィンドウ番号を1から開始（0は押しにくい）
    escapeTime = 0; # Escキーの遅延をなくす（Vim用）
    historyLimit = 10000; # スクロールバック行数

    # プレフィックスキーを Ctrl+a に変更（Ctrl+bより押しやすい）
    prefix = "C-a";

    extraConfig = ''
      # --- ペイン分割（直感的なキー） ---
      # | で縦分割、- で横分割（現在のディレクトリを引き継ぐ）
      bind | split-window -h -c "#{pane_current_path}"
      bind - split-window -v -c "#{pane_current_path}"

      # --- ペイン移動（Vim風: hjkl） ---
      bind h select-pane -L
      bind j select-pane -D
      bind k select-pane -U
      bind l select-pane -R

      # --- ペインリサイズ（Shift + 矢印キー） ---
      bind -r S-Left  resize-pane -L 5
      bind -r S-Right resize-pane -R 5
      bind -r S-Down  resize-pane -D 5
      bind -r S-Up    resize-pane -U 5

      # --- 新しいウィンドウは現在のディレクトリで開く ---
      bind c new-window -c "#{pane_current_path}"

      # --- 設定リロード ---
      bind r source-file ~/.tmux.conf \; display "Config reloaded!"

      # --- ステータスバー ---
      set -g status-position top
      set -g status-style "bg=default,fg=white"
      set -g status-left "#[fg=cyan,bold] #S "
      set -g status-right "#[fg=white]%m/%d %H:%M "
      set -g status-left-length 20
      set -g window-status-current-format "#[fg=cyan,bold] #I:#W "
      set -g window-status-format " #I:#W "

      # --- ペインの境界線 ---
      set -g pane-border-style "fg=brightblack"
      set -g pane-active-border-style "fg=cyan"

      # --- コピーモード（Vim風） ---
      setw -g mode-keys vi
      bind -T copy-mode-vi v send -X begin-selection
      bind -T copy-mode-vi y send -X copy-selection-and-cancel

      # --- ウィンドウ番号の自動振り直し ---
      set -g renumber-windows on

      # --- フォーカスイベント（Vim/NeoVim連携用） ---
      set -g focus-events on
    '';
  };

  # ===================
  # NeoVim
  # ===================
  programs.neovim = {
    enable = true;
    defaultEditor = true; # EDITORをnvimに設定
    viAlias = true; # vi -> nvim
    vimAlias = true; # vim -> nvim
    vimdiffAlias = true; # vimdiff -> nvim -d

    package = pkgs.neovim-unwrapped;

    extraPackages = with pkgs; [
      git
      # nodejs_22 は mise で管理
    ];
  };

  # NeoVim設定ファイル（ディレクトリ全体をリンク）
  xdg.configFile."nvim" = {
    source = ./nvim;
    recursive = true;
  };

  # mise global configuration
  # auto_install = true なので、bootstrap後は各ツールが必要時に自動インストールされる
  xdg.configFile."mise/config.toml".text = ''
    [settings]
    auto_install = true
    # .node-version等の言語固有バージョンファイルを検出（旧legacy_version_file）
    idiomatic_version_file_enable_tools = ["node"]
    experimental = true

    [tools]
    # グローバルデフォルト（bootstrapの mise install で導入）
    # pnpmはmise/Aquaのasset解決に依存させず、bootstrapでnpmから導入する。
    node = "24"
    python = "3.12"
  '';

  # Codexからtailnet内のOpenAI Responses互換llama.cppサーバーを利用する。
  # 通常のOpenAIプロバイダーは変更せず、`codex -p qwen-local`で明示的に選ぶ。
  home.file.".codex/qwen-local.config.toml".text = ''
    model = "Qwen3.8-27B-UD-Q4_K_M"
    model_provider = "qwen-local"
    model_context_window = 131072
    analytics.enabled = false
    feedback.enabled = false

    [tui]
    status_line = ["model-name", "context-remaining", "context-window-size", "used-tokens", "current-dir"]

    [otel]
    exporter = "none"
    metrics_exporter = "none"
    trace_exporter = "none"
    log_user_prompt = false

    [model_providers.qwen-local]
    name = "Qwen local (Ubuntu)"
    base_url = "https://chibihamuntu.tailded45d.ts.net:8443/v1"
    wire_api = "responses"
    requires_openai_auth = false
  '';

  home.file.".codex/qwen-local-uncensored.config.toml".text = ''
    model = "Qwen3.8-27B-Uncensored-Q4_K_M"
    model_provider = "qwen-local"
    model_context_window = 131072
    analytics.enabled = false
    feedback.enabled = false

    [tui]
    status_line = ["model-name", "context-remaining", "context-window-size", "used-tokens", "current-dir"]

    [otel]
    exporter = "none"
    metrics_exporter = "none"
    trace_exporter = "none"
    log_user_prompt = false

    [model_providers.qwen-local]
    name = "Qwen local (Ubuntu)"
    base_url = "https://chibihamuntu.tailded45d.ts.net:8443/v1"
    wire_api = "responses"
    requires_openai_auth = false
  '';

  home.file.".codex/qwen-local-flash.config.toml".text = ''
    model = "Qwen3.8-Flash-Next-UD-Q3_K_XL"
    model_provider = "qwen-local"
    model_context_window = 131072
    analytics.enabled = false
    feedback.enabled = false

    [tui]
    status_line = ["model-name", "context-remaining", "context-window-size", "used-tokens", "current-dir"]

    [otel]
    exporter = "none"
    metrics_exporter = "none"
    trace_exporter = "none"
    log_user_prompt = false

    [model_providers.qwen-local]
    name = "Qwen local (Ubuntu)"
    base_url = "https://chibihamuntu.tailded45d.ts.net:8443/v1"
    wire_api = "responses"
    requires_openai_auth = false
  '';
  home.file.".codex/qwen-local-flash-uncensored.config.toml".text = ''
    model = "Qwen3.8-Flash-Next-Uncensored-i1-IQ3_M"
    model_provider = "qwen-local"
    model_context_window = 131072
    analytics.enabled = false
    feedback.enabled = false

    [tui]
    status_line = ["model-name", "context-remaining", "context-window-size", "used-tokens", "current-dir"]

    [otel]
    exporter = "none"
    metrics_exporter = "none"
    trace_exporter = "none"
    log_user_prompt = false

    [model_providers.qwen-local]
    name = "Qwen local (Ubuntu)"
    base_url = "https://chibihamuntu.tailded45d.ts.net:8443/v1"
    wire_api = "responses"
    requires_openai_auth = false
  '';

  # Qwen4-35B-A3B（MoE。chibihamuntu の qwen38.service に QWEN4_INSTALL=1 のときだけ入る。issue 11）
  home.file.".codex/qwen-local-qwen4.config.toml".text = ''
    model = "Qwen4-35B-A3B-UD-Q6_K_XL"
    model_provider = "qwen-local"
    model_context_window = 131072
    analytics.enabled = false
    feedback.enabled = false

    [tui]
    status_line = ["model-name", "context-remaining", "context-window-size", "used-tokens", "current-dir"]

    [otel]
    exporter = "none"
    metrics_exporter = "none"
    trace_exporter = "none"
    log_user_prompt = false

    [model_providers.qwen-local]
    name = "Qwen local (Ubuntu)"
    base_url = "https://chibihamuntu.tailded45d.ts.net:8443/v1"
    wire_api = "responses"
    requires_openai_auth = false
  '';

  # Qwen4-35B-A3B の abliterated 版（SC117。chibihamuntu の qwen38.service に QWEN4_ABLITERATED_INSTALL=1 のときだけ入る。issue 13）
  home.file.".codex/qwen-local-qwen4-abliterated.config.toml".text = ''
    model = "Qwen4-35B-A3B-abliterated-UD-Q6_K_XL"
    model_provider = "qwen-local"
    model_context_window = 131072
    analytics.enabled = false
    feedback.enabled = false

    [tui]
    status_line = ["model-name", "context-remaining", "context-window-size", "used-tokens", "current-dir"]

    [otel]
    exporter = "none"
    metrics_exporter = "none"
    trace_exporter = "none"
    log_user_prompt = false

    [model_providers.qwen-local]
    name = "Qwen local (Ubuntu)"
    base_url = "https://chibihamuntu.tailded45d.ts.net:8443/v1"
    wire_api = "responses"
    requires_openai_auth = false
  '';

  # ===================
  # 環境変数
  # ===================
  home.sessionVariables = {
    # EDITOR = "code --wait";  # NeoVimのdefaultEditor = trueで自動設定される
    LANG = "ja_JP.UTF-8";

    # 基本設定（.zprofileから移行）
    PAGER = "less";
    LESS = "-g -i -M -R -S -w -X -z-4";

    # pnpm グローバルストア設定
    PNPM_HOME = "$HOME/.local/share/pnpm";

    # mise設定
    MISE_DATA_DIR = "$HOME/.local/share/mise";
    MISE_CONFIG_DIR = "$HOME/.config/mise";
    MISE_CACHE_DIR = "$HOME/.cache/mise";
    MISE_AUTO_INSTALL = "1"; # バージョンファイル検出時に自動インストール
    MISE_TRUSTED_CONFIG_PATHS = "$HOME"; # ホームディレクトリ配下を信頼

    # Aikido Safe Chain: 公開から72時間未満の版を除外（ラッパーにも同じ既定値を埋め込み済み）
    SAFE_CHAIN_MINIMUM_PACKAGE_AGE_HOURS = safeChainMinAgeHours;
  };

  # ===================
  # Claude Code ステータスライン
  # ===================
  home.file.".claude/statusline.sh" = {
    executable = true;
    text = ''
      #!/bin/bash
      input=$(cat)
      MODEL=$(echo "$input" | jq -r '.model.display_name // "?"')
      USED=$(echo "$input" | jq -r '.context_window.used_percentage // 0' | cut -d. -f1)
      IN=$(echo "$input" | jq -r '.context_window.total_input_tokens // 0')
      OUT=$(echo "$input" | jq -r '.context_window.total_output_tokens // 0')
      COST=$(echo "$input" | jq -r '.cost.total_cost_usd // 0')
      # 使用制限(Claude.ai の購読のとき渡される)。subako が読めるようにファイルにも書き出す(rate_limits があるときだけ。無いときは前の値を残す)
      if echo "$input" | jq -e '.rate_limits != null' >/dev/null 2>&1; then
        _tmp=$(mktemp "$HOME/.claude/.statusline-last.XXXXXX" 2>/dev/null) &&
          echo "$input" | jq -c '{at: now, rate_limits: .rate_limits}' > "$_tmp" 2>/dev/null &&
          mv "$_tmp" "$HOME/.claude/statusline-last.json" || rm -f "$_tmp"
      fi
      H5=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty' | cut -d. -f1)
      D7=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty' | cut -d. -f1)
      LIMITS=""
      [ -n "$H5" ] && LIMITS=" | 5h:$H5%"
      [ -n "$D7" ] && LIMITS="$LIMITS 7d:$D7%"

      if [ "$USED" -gt 80 ]; then COLOR="\033[91m"
      elif [ "$USED" -gt 50 ]; then COLOR="\033[93m"
      else COLOR="\033[92m"; fi
      RESET="\033[0m"

      echo -e "''${COLOR}[$MODEL] in:''${IN} out:''${OUT} | ctx:''${USED}% | \$''${COST}''${LIMITS}''${RESET}"
    '';
  };

  # ===================
  # シークレット用ディレクトリ・テンプレート
  # ===================
  home.file.".secrets/.env.template".text = ''
    # シークレット環境変数設定
    # このファイルをコピーして .env を作成してください
    # cp ~/.secrets/.env.template ~/.secrets/.env
    # （scripts/bootstrap.sh / bootstrap-ubuntu.sh を使えば対話的に作成されます）

    # 必須: 1Password Service Account Token
    # https://my.1password.com/developer/serviceaccounts から取得
    # export OP_SERVICE_ACCOUNT_TOKEN="..."

    # 他のシークレットは `update-secrets` コマンドで
    # ~/.secrets/.env.secrets に展開されます（env.tpl参照）
    # 注意: env.tpl が参照するVault（macOS: MyMachine / Ubuntu: chibihamuntu）に
    #       該当アイテムが存在する必要があります
  '';

  # op inject用テンプレート ~/.secrets/env.tpl はOSごとに参照するVaultが違うため
  # darwin.nix（MyMachine）/ linux.nix（chibihamuntu）に置く

  # ===================
  # 追加のPATH
  # ===================
  # Safe Chainのラッパーはmiseやpnpmのbinより前に置く
  home.sessionPath = lib.mkMerge [
    (lib.mkBefore [ "${safe-chain-shims}/bin" ])
    [
      "$HOME/.local/bin" # claude-code等
      "$HOME/.opencode/bin" # opencode（公式インストーラの置き場所）
      "$HOME/bin"
      "$HOME/bin/gamadv-xtd3" # Google Workspace管理ツール
      "$HOME/go/bin"
      "$HOME/.local/share/pnpm" # pnpm グローバルbin
      "$HOME/.local/share/mise/shims" # mise shims
    ]
  ];

  # ===================
  # アクティベーション（home-manager switch時に実行）
  # ここに置くのは「ローカル完結・冪等・認証不要」なものだけ。
  # ネットワークや1Password認証が必要な処理は scripts/bootstrap.sh へ。
  # ===================

  # SSH authorized_keys（1Password管理の共通鍵）
  # シンボリックリンクだとsshdのStrictModesで拒否されるため実ファイルに追記管理
  home.activation.setupAuthorizedKeys = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    mkdir -p "$HOME/.ssh"
    chmod 700 "$HOME/.ssh"
    touch "$HOME/.ssh/authorized_keys"
    if ! grep -qxF "${machinePubKey}" "$HOME/.ssh/authorized_keys"; then
      echo "${machinePubKey}" >> "$HOME/.ssh/authorized_keys"
    fi
    chmod 600 "$HOME/.ssh/authorized_keys"
    if [ -f "$HOME/.ssh/id_ed25519" ]; then
      chmod 600 "$HOME/.ssh/id_ed25519"
    fi
  '';

  # ~/.agents/skills の各スキルを ~/.claude/skills にシンボリックリンク
  # （~/.agents/skills 自体のcloneは bootstrap.sh が行う）
  home.activation.linkAgentSkills = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ -d "$HOME/.agents/skills" ]; then
      mkdir -p "$HOME/.claude/skills"
      for skill in "$HOME/.agents/skills"/*/; do
        name=$(basename "$skill")
        ln -sfn "$skill" "$HOME/.claude/skills/$name"
      done
    fi
  '';

  # Claude Code settings.json に statusLine 設定をマージ
  home.activation.setupClaudeStatusLine = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    SETTINGS_FILE="$HOME/.claude/settings.json"
    if [ -f "$SETTINGS_FILE" ]; then
      # 既存の settings.json に statusLine をマージ
      ${pkgs.jq}/bin/jq '. + {"statusLine": {"type": "command", "command": "~/.claude/statusline.sh"}}' "$SETTINGS_FILE" > "$SETTINGS_FILE.tmp" \
        && mv "$SETTINGS_FILE.tmp" "$SETTINGS_FILE"
    else
      mkdir -p "$HOME/.claude"
      echo '{"statusLine": {"type": "command", "command": "~/.claude/statusline.sh"}}' | ${pkgs.jq}/bin/jq . > "$SETTINGS_FILE"
    fi
  '';

  # Pi（pi.dev）からtailnet内のllama.cppルーター（chibihamuntuのQwen3.8）を利用する。
  # compat・thinking設定はPi組み込みのllama.cppプロバイダーと同じ値。
  # models.jsonはPi自身は書き換えないためNix管理にする。
  home.file.".pi/agent/models.json".text = builtins.toJSON {
    providers.qwen-local =
      let
        qwenModel = id: name: {
          inherit id name;
          reasoning = true;
          thinkingLevelMap = {
            off = "off";
            minimal = null;
            low = null;
            medium = "medium";
            high = null;
            xhigh = null;
          };
          input = [
            "text"
            "image"
          ];
          contextWindow = 131072;
          maxTokens = 32768;
          cost = {
            input = 0;
            output = 0;
            cacheRead = 0;
            cacheWrite = 0;
          };
        };
      in
      {
        baseUrl = "https://chibihamuntu.tailded45d.ts.net:8443/v1";
        api = "openai-completions";
        apiKey = "not-needed";
        compat = {
          supportsStore = false;
          supportsDeveloperRole = false;
          supportsReasoningEffort = false;
          supportsUsageInStreaming = true;
          supportsStrictMode = false;
          maxTokensField = "max_tokens";
          thinkingFormat = "qwen-chat-template";
        };
        models = [
          (qwenModel "Qwen3.8-27B-UD-Q4_K_M" "Qwen3.8 27B (Ubuntu)")
          (qwenModel "Qwen3.8-27B-Uncensored-Q4_K_M" "Qwen3.8 27B Uncensored (Ubuntu)")
          (qwenModel "Qwen3.8-Flash-Next-UD-Q3_K_XL" "Qwen3.8 Flash Next (Ubuntu)")
          (qwenModel "Qwen3.8-Flash-Next-Uncensored-i1-IQ3_M" "Qwen3.8 Flash Next Uncensored (Ubuntu)")
        ];
      };
  };

  # Oh My Pi（omp）。本体と~/.omp/agent/config.ymlはforkのHome Managerモジュールが配る。
  # ClaudeとChatGPTは組み込みプロバイダー（`/login anthropic` / `/login openai-codex`）。
  # forkのAnthropic OAuthはClaude Codeを装わず、拒否されたらAPIキーを案内して止まる。
  programs.omp = {
    enable = true;
    settings = {
      startup.quiet = true;
      disabledProviders = [ "llama.cpp" ];
      # 既定はChatGPTサブスクのGPT-6.1 Sol。ompの曖昧一致は最新版を選ぶ保証がないのでIDで固定する。
      # （偽装しないAnthropic OAuthはHaiku 4.5以外が429になるため、Claudeは既定にしない）
      # smolは軽い下請け（scout等）、slowは重い作業（reviewer等）と --smol / --slow で使う。
      modelRoles = {
        default = "openai-codex/gpt-6.1-sol";
        smol = "openai-codex/gpt-6-luna";
        slow = "openai-codex/gpt-6.1-sol:xhigh";
      };
    };
  };

  # ローカルのllama.cpp。モデルはサーバーから自動で列挙する（Qwen系はopenai-completions）。
  # - qwen-ubuntu: tailnet内のchibihamuntuのRouter（3090）
  # - qwen-dekahamuntu: tailnet内のdekahamuntuのRouter（GPU 1に常駐。Flash-NextのUD-Q3_K_XLとUncensored。
  #   --models-max 1 なので、選んだモデルに載せ替わる）
  # 既存のqwen-ubuntuと同じく4台すべてに入れる（1つのattrsetから作るのでOSでは分けない）。
  # Macでモデルを動かすとメモリが足りなくなるので、このマシンのllama-serverは使わない
  # （ompが既定で足す127.0.0.1:8080のllama.cppはsettingsのdisabledProvidersで止める）。
  # ompはmodels.ymlを書き換えないのでNix Storeへのリンクでよい。
  home.file.".omp/agent/models.yml".source = (pkgs.formats.yaml { }).generate "omp-models.yml" {
    providers.qwen-ubuntu = {
      baseUrl = "https://chibihamuntu.tailded45d.ts.net:8443";
      api = "openai-completions";
      auth = "none";
      discovery.type = "llama.cpp";
    };
    providers.qwen-dekahamuntu = {
      baseUrl = "https://dekahamuntu.tailded45d.ts.net:8443";
      api = "openai-completions";
      auth = "none";
      discovery.type = "llama.cpp";
    };
  };

  # settings.jsonはPi自身も更新する（/modelのCtrl+S等）ため、既定モデルが
  # 未設定のときだけローカルQwenを既定にする。
  # AWS認証情報の環境変数でBedrockが大量に出るので、enabledModelsで
  # /modelとCtrl+Pの候補をローカルQwenに絞る（/model内のTabで全件表示）。
  home.activation.setupPiDefaultModel = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    SETTINGS_DIR="$HOME/.pi/agent"
    SETTINGS_FILE="$SETTINGS_DIR/settings.json"
    mkdir -p "$SETTINGS_DIR"

    if [ ! -f "$SETTINGS_FILE" ]; then
      echo '{}' > "$SETTINGS_FILE"
    fi

    ${pkgs.jq}/bin/jq '
      if .defaultProvider == null then
        .defaultProvider = "qwen-local" | .defaultModel = "Qwen3.8-27B-UD-Q4_K_M"
      else . end
      | if .enabledModels == null then .enabledModels = ["qwen-local/*"] else . end
    ' "$SETTINGS_FILE" > "$SETTINGS_FILE.tmp" \
      && mv "$SETTINGS_FILE.tmp" "$SETTINGS_FILE"
  '';

  # Qwen Codeからtailnet内のOpenAI互換llama.cppサーバーを利用する。
  # settings.jsonはQwen Code自身も更新するため、Nix Storeへのリンクではなく
  # activationで対象項目だけを冪等にマージする。
  home.activation.setupQwenCodeLocalModels = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    SETTINGS_DIR="$HOME/.qwen"
    SETTINGS_FILE="$SETTINGS_DIR/settings.json"
    BASE_URL="https://chibihamuntu.tailded45d.ts.net:8443/v1"
    mkdir -p "$SETTINGS_DIR"

    if [ ! -f "$SETTINGS_FILE" ]; then
      echo '{}' > "$SETTINGS_FILE"
    fi

    ${pkgs.jq}/bin/jq --arg baseUrl "$BASE_URL" '
      .modelProviders.openai = (
        ((.modelProviders.openai // []) | map(select(.baseUrl != $baseUrl)))
        + [
          {
            "id": "Qwen3.8-27B-UD-Q4_K_M",
            "name": "Qwen3.8 27B (Ubuntu)",
            "description": "Local Qwen3.8 via Tailscale",
            "envKey": "LOCAL_QWEN_API_KEY",
            "baseUrl": $baseUrl,
            "generationConfig": {
              "timeout": 300000,
              "maxRetries": 1,
              "contextWindowSize": 131072
            }
          },
          {
            "id": "Qwen3.8-Flash-Next-UD-Q3_K_XL",
            "name": "Qwen3.8 Flash Next (Ubuntu)",
            "description": "Local Qwen3.8-Flash-Next via Tailscale",
            "envKey": "LOCAL_QWEN_API_KEY",
            "baseUrl": $baseUrl,
            "generationConfig": {
              "timeout": 300000,
              "maxRetries": 1,
              "contextWindowSize": 131072
            }
          },
          {
            "id": "Qwen3.8-Flash-Next-Uncensored-i1-IQ3_M",
            "name": "Qwen3.8 Flash Next Uncensored (Ubuntu)",
            "description": "Local uncensored Qwen3.8-Flash-Next via Tailscale",
            "envKey": "LOCAL_QWEN_API_KEY",
            "baseUrl": $baseUrl,
            "generationConfig": {
              "timeout": 300000,
              "maxRetries": 1,
              "contextWindowSize": 131072
            }
          },
          {
            "id": "Qwen3.8-27B-Uncensored-Q4_K_M",
            "name": "Qwen3.8 27B Uncensored (Ubuntu)",
            "description": "Local uncensored Qwen3.8 via Tailscale",
            "envKey": "LOCAL_QWEN_API_KEY",
            "baseUrl": $baseUrl,
            "generationConfig": {
              "timeout": 300000,
              "maxRetries": 1,
              "contextWindowSize": 131072
            }
          }
        ]
      )
      | .env.LOCAL_QWEN_API_KEY = "not-needed"
      | .security.auth.selectedType = "openai"
      | .model.name = "Qwen3.8-27B-UD-Q4_K_M"
    ' "$SETTINGS_FILE" > "$SETTINGS_FILE.tmp" \
      && mv "$SETTINGS_FILE.tmp" "$SETTINGS_FILE"
  '';
}
