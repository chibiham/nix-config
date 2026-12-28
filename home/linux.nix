# Linux固有のHome Manager設定
# OSサービス（sshd、Tailscale、GPUドライバ）はNixではなくUbuntu側で管理する。
# 既定はchibihamuntu。ホストごとの差は chibiham.ubuntu.* を home/hosts/<ホスト>.nix で変える。
{
  config,
  lib,
  pkgs,
  ...
}:

let
  # RTX搭載LinuxではCUDA版llama.cppを使う。モデル本体は巨大かつ更新が
  # ネットワーク依存なので、scripts/install-qwen38-ubuntu.shで取得する。
  llama-cpp-cuda = pkgs.llama-cpp.override { cudaSupport = true; };

  cfg = config.chibiham.ubuntu;

  # 3090の24GBを取り合うサービス（Qwen/ComfyUI/Applio）を排他で切り替える。
  # Applio・LoRA学習の排他はunit側のConflicts=で担保する。
  # Qwen RouterはモデルをロードしていなければVRAMを使わないので、ComfyUIと同時に動かし、
  # ComfyUIのノードからLLMをロード→生成→アンロードする。qwenモードではComfyUIを止めて専有する。
  # qwen38.serviceはWantedBy=default.targetで起動のたびに立ち上がる（issue 14。モデルはロードしない）。
  ai-mode = pkgs.writeShellScriptBin "ai-mode" ''
    set -euo pipefail

    usage() {
      echo "usage: ai-mode {qwen|comfy|applio|stop|status}" >&2
      exit 2
    }

    # チャット等でロードしたままのモデルを下ろしてから、ComfyUIへVRAMを渡す
    unload_qwen_models() {
      local models model
      systemctl --user is-active --quiet qwen38.service || return 0
      models=$(${pkgs.curl}/bin/curl -fsS --max-time 5 http://127.0.0.1:8080/models 2>/dev/null \
        | ${pkgs.jq}/bin/jq -r '.data[] | select(.status.value != "unloaded") | .id') || return 0
      for model in $models; do
        echo "Qwenのモデルをアンロード: $model" >&2
        ${pkgs.curl}/bin/curl -fsS --max-time 30 -H 'Content-Type: application/json' \
          -d "{\"model\":\"$model\"}" http://127.0.0.1:8080/models/unload >/dev/null || true
      done
    }

    # LoRA学習（~/ai/scripts/lora-train）もConflicts=で排他にしているため、
    # ここで起動すると学習が止まる。学習中は明示的に止めるまで切り替えさせない。
    guard_training() {
      if systemctl --user is-active --quiet 'lora-train-*.service'; then
        echo "LoRA学習が実行中です。止める場合は lora-train stop <name>" >&2
        systemctl --user list-units --no-legend 'lora-train-*.service' >&2
        exit 1
      fi
    }

    case "''${1:-}" in
      qwen)
        guard_training
        systemctl --user stop comfyui.service
        systemctl --user start qwen38.service
        ;;
      comfy)
        guard_training
        unload_qwen_models
        # qwen38.serviceは起動のたびに立ち上がる（WantedBy=default.target）が、ai-mode stop・学習・Applioで
        # 止まっていることがあるので、ComfyUIと一緒に明示して起こす
        systemctl --user start comfyui.service qwen38.service
        ;;
      applio)
        guard_training
        systemctl --user start applio.service
        ;;
      stop)
        systemctl --user stop qwen38.service comfyui.service applio.service
        ;;
      status)
        systemctl --user --no-pager --full status qwen38.service comfyui.service applio.service 'lora-train-*.service' || true
        ;;
      *) usage ;;
    esac
  '';

  # Civitaiのモデル取得（Claude Codeのcivitai-download skillから使う）
  civitai-download = pkgs.writeShellApplication {
    name = "civitai-download";
    runtimeInputs = with pkgs; [
      curl
      jq
      coreutils
      gnused
    ];
    text = builtins.readFile ../scripts/civitai-download.sh;
  };
in

{
  options.chibiham.ubuntu = {
    opVault = lib.mkOption {
      type = lib.types.str;
      default = "chibihamuntu";
      description = "env.tpl が参照する、このマシン専用の1Password Vault（hosts/ubuntu/<ホスト>.env の OP_VAULT と揃える）";
    };
    opExtraSecrets = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "OPENROUTER_API_KEY" ];
      description = "このホストだけの env.tpl に足すアイテム名。アイテム名をそのまま環境変数名にし、credential フィールドを参照する（opVault の Vault に先に作っておく）";
    };
    aiMode = lib.mkOption {
      type = lib.types.package;
      default = ai-mode;
      defaultText = lib.literalMD "GPU 1枚を排他で切り替える ai-mode（chibihamuntu）";
      description = "GPUを使うサービスを切り替える ai-mode コマンド";
    };
  };

  config = {
    targets.genericLinux.enable = true;

    home.packages = [
      llama-cpp-cuda
      pkgs.cudaPackages.cuda_nvcc
      pkgs.aria2
      pkgs.rclone
      cfg.aiMode
      civitai-download
    ];

    # op inject用テンプレート（update-secretsコマンドで展開）
    # Mac用の MyMachine Vault は読ませず、このマシン専用の Service Account が
    # 読める "chibihamuntu" Vault だけを参照する（ホストごとに cfg.opVault）。
    # 1台だけに要るシークレットは cfg.opExtraSecrets でそのホストにだけ足す（ほかのホストの op inject を欠けたアイテムで落とさない）
    home.file.".secrets/env.tpl" = {
      force = true;
      text = ''
        export CIVITAI_TOKEN="op://${cfg.opVault}/CIVITAI_TOKEN/credential"
        export RCLONE_CONFIG_R2_ACCESS_KEY_ID="op://${cfg.opVault}/R2_CHIBIHAM_AI/access_key_id"
        export RCLONE_CONFIG_R2_SECRET_ACCESS_KEY="op://${cfg.opVault}/R2_CHIBIHAM_AI/secret_access_key"
        export RCLONE_CONFIG_R2_ENDPOINT="op://${cfg.opVault}/R2_CHIBIHAM_AI/endpoint"
      ''
      + lib.concatMapStrings (item: ''
        export ${item}="op://${cfg.opVault}/${item}/credential"
      '') cfg.opExtraSecrets;
    };

    # AI作業の方針・資産は private repo（chibiham/chibiham-ai を ~/ai にclone）で管理する。
    # どのディレクトリで起動しても読まれるよう、Claude Code / Codex のグローバル指示として配る。
    # clone前はリンク切れになるだけで、switchは失敗しない。
    # 順: ~/ai を docs/chibihamuntu.md のある新しい develop にしてから switch する（先に switch するとリンク切れになる）。
    home.file.".claude/CLAUDE.md".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/ai/docs/chibihamuntu.md";
    home.file.".codex/AGENTS.md".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/ai/docs/chibihamuntu.md";

    # Claude Code skill（~/.claude/skills はマシン横断のskills repoと共存するため
    # ディレクトリ単位で置く）
    home.file.".claude/skills/civitai-download".source = ../claude/skills/civitai-download;

    # generic Linux上のNix製CUDAアプリから、Ubuntu/apt管理のNVIDIA driverだけを
    # 参照する。LD_LIBRARY_PATHへ/usr/lib全体を入れるとglibcが衝突するため、
    # libcudaだけをユーザー領域へ公開する。
    home.file.".local/lib/nvidia/libcuda.so.1".source =
      config.lib.file.mkOutOfStoreSymlink "/usr/lib/x86_64-linux-gnu/libcuda.so.1";
    home.file.".local/lib/nvidia/libcuda.so".source =
      config.lib.file.mkOutOfStoreSymlink "/usr/lib/x86_64-linux-gnu/libcuda.so.1";

    # GUIなしのサーバーではURLを表示するだけにする。
    home.sessionVariables.BROWSER = "echo";

    programs.ssh.matchBlocks."*" = {
      forwardAgent = false;
    };

    # 自分のリポジトリは https の URL で clone してあっても SSH（~/.ssh/id_ed25519）で通す。
    # Ubuntu機は手順どおり https で clone するので、そのままだと private repo の pull・push が
    # 認証情報を聞けずに失敗する。上流（他人）のリポジトリは https のまま
    programs.git.settings.url."git@github.com:chibiham/".insteadOf = "https://github.com/chibiham/";
  };
}
