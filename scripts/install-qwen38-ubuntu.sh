#!/usr/bin/env bash
# Qwen3.8-27Bの通常版・Uncensored版とQwen3.8-Flash-Nextを取得し、切替可能なuser serviceを構成する。
# ホストの設定で QWEN4_INSTALL=1（chibihamuntu）なら、Qwen4-35B-A3B（UD-Q6_K_XL と mmproj）も取得して
# 同じ Router の preset に足す（issue 11）。0 のホストでは、Qwen4 を足す前と同じ動き（出力・書くファイル・流すコマンド）。
# QWEN4_ABLITERATED_INSTALL=1（chibihamuntu）なら、Qwen4-35B-A3B の abliterated 版（SC117 の UD-Q6_K_XL）も同じ Router に足す（issue 13）。
# 取るのは本体の 1 つ目だけで、2 つ目（n-gram の表）と mmproj は Qwen4 と同じもの（2 つ目はハードリンク）。0 のホストでは、足す前と同じ動き。
#
#   install-qwen38-ubuntu.sh                       Qwen・ComfyUI の停止、モデルの取得、chat template・preset・unit の書き出し、
#                                                  enable（QWEN_WANTED_BY。既定は default.target で、起動のたびに立ち上がる）・起動、
#                                                  Tailscale Serve の公開
#   install-qwen38-ubuntu.sh --unit-only [--force]
#       unit（qwen38.service と、LLM_DUAL_CUDA_DEVICES のあるホストでは qwen38-dual.service）の書き直しだけ。導入済みのホストに使う。
#       止める・取る・preset を書く・Tailscale Serve はしない。新しく enable はしない（enable 済みなら印を [Install] に合わせ直す）。
#       unit が同じなら書かない。違えば差を出し、Router にモデルが載っていない・ComfyUI のキューが空・LoRA 学習が動いていないことを
#       確かめてから（--force で飛ばす）書き、daemon-reload と、書いた unit のうち動いているものだけの try-restart をして、
#       Router が応答するまで待つ。[Install] だけが違う unit は起こし直さない（確かめも応答待ちもしない。書いて daemon-reload だけ）。
#       qwen38.service が enable 済みで、印（<置き場>.wants/・.requires/qwen38.service）の置き場が QWEN_WANTED_BY と違えば、
#       systemctl --user reenable で合わせ直す（起動も停止もしない。unit が同じときも見る）。
#
# ホストの設定に TAILSCALE_DNS_NAME があれば、unit に --cors-origins https://<TAILSCALE_DNS_NAME>:<8443> を付ける（issue 12。下のコメント）。
set -euo pipefail

# ホストごとの設定（GPUの割り当て、束ねるunit、取得するモデル、n-cpu-moe）
# shellcheck source=lib/ubuntu-host.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/ubuntu-host.sh"
# ComfyUI のキューの確かめ（--unit-only）
# shellcheck source=lib/comfyui.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/comfyui.sh"

MODEL_REPO="unsloth/Qwen3.8-27B-GGUF"
MODEL_REVISION="4ca720788d1e01f1bff70c033e0d0028fd02e502"
MODEL_FILE="Qwen3.8-27B-UD-Q4_K_M.gguf"
MODEL_XL_FILE="Qwen3.8-27B-UD-Q4_K_XL.gguf"
MODEL_VISION_FILE="mmproj-BF16.gguf"
UNCENSORED_MODEL_REPO="JonathanColetti/Qwen3.8-27B-Uncensored-GGUF"
UNCENSORED_MODEL_REVISION="b7ff25715ee2ae49c9ff32159bc73de864648aef"
UNCENSORED_MODEL_FILE="Qwen3.8-27B-Uncensored-Q4_K_M.gguf"
UNCENSORED_MODEL_VISION_FILE="Qwen3.8-27B-Uncensored-vision-bf16.gguf"
HERETIC_MODEL_REPO="OS-Software/Qwen3.8-27B-Uncensored-Heretic-v2-GGUF"
HERETIC_MODEL_REVISION="f4dc8fb5115f21b55b0d093660ef32bb7303369a"
HERETIC_MODEL_FILE="Qwen3.8-27B-Uncensored-Heretic-v2-UD-Q4_K_XL.gguf"
HERETIC_MODEL_VISION_REMOTE_FILE="mmproj-BF16.gguf"
HERETIC_MODEL_VISION_FILE="Qwen3.8-27B-Uncensored-Heretic-v2-mmproj-BF16.gguf"
# Qwen3.8-Flash-Next（125B-A6B MoE + 51B n-gram埋め込み）。llama.cpp v0.5.0以降が必要。
# Q3_K_XLはエキスパートの一部をGPU、残りをRAMに置いて62GB RAM + 24GB VRAMに収まる上限。
# n-gram埋め込み（per_layer_token_embd）は1トークンあたり数行しか読まないのでmmapのままでよい。
FLASH_MODEL_REPO="unsloth/Qwen3.8-Flash-Next-GGUF"
FLASH_MODEL_REVISION="38bb39ee97821de2c9009abb7e93950eec396e66"
FLASH_MODEL_QUANT="UD-Q3_K_XL"
FLASH_MODEL_SHARDS=3
FLASH_MODEL_VISION_FILE="mmproj-BF16.gguf"
# orcarouter/Qwen3.8-Flash-Next-Uncensored（元リポジトリはHFログイン必須）のmradermacher imatrix量子化。
# i1-IQ3_Mは非エキスパート部分がUD-Q3_K_XLより小さく、3層多くGPUへ置ける（実測でVRAM 22.6GB、生成約22 tok/s）。
FLASH_UNCENSORED_MODEL_REPO="mradermacher/Qwen3.8-Flash-Next-Uncensored-i1-GGUF"
FLASH_UNCENSORED_MODEL_REVISION="27694ee82244cdac3539501330e9bbde98d5d8b8"
FLASH_UNCENSORED_MODEL_FILE="Qwen3.8-Flash-Next-Uncensored.i1-IQ3_M.gguf"
FLASH_UNCENSORED_VISION_REPO="mradermacher/Qwen3.8-Flash-Next-Uncensored-GGUF"
FLASH_UNCENSORED_VISION_REVISION="61f739cd47b26ba67764deb28c99c92501892e26"
FLASH_UNCENSORED_VISION_FILE="Qwen3.8-Flash-Next-Uncensored.mmproj-f16.gguf"
FLASH_UNCENSORED_N_CPU_MOE="${QWEN_FLASH_UNCENSORED_N_CPU_MOE:-35}"
# エキスパートをRAMへ置く層数（48層中）。ubatch 2048の計算バッファ（約4GB）と128K ctxを含めて
# VRAM 24GBに収まる実測値。ubatchを512から上げるとprompt処理が約100→480 tok/sになる（生成は約21 tok/s）。
FLASH_N_CPU_MOE="${QWEN_FLASH_N_CPU_MOE:-38}"
FLASH_UBATCH_SIZE="${QWEN_FLASH_UBATCH_SIZE:-2048}"
# 2枚を束ねるqwen38-dual.service用（LLM_DUAL_CUDA_DEVICESがあるときだけ使う）。VRAMが増えるぶんGPUへ多く置く
DUAL_FLASH_N_CPU_MOE="${QWEN_DUAL_FLASH_N_CPU_MOE:-$FLASH_N_CPU_MOE}"
DUAL_FLASH_UNCENSORED_N_CPU_MOE="${QWEN_DUAL_FLASH_UNCENSORED_N_CPU_MOE:-$FLASH_UNCENSORED_N_CPU_MOE}"
# Qwen3.8-27B（dense）を取得するか。1枚16GBのGPUには載らない（束ねれば載る）
INSTALL_27B="${QWEN_INSTALL_27B:-1}"
# Qwen4-35B-A3B（MoE 35B、1語ごとに約 3B。40 層、専門家 256・選ぶのは 8 + 共有 1。issue 11）。QWEN4_INSTALL=1 のときだけ使う。
# UD-Q6_K_XL は 2 ファイル: 1 つ目が本体（30.45GB。MTP の層 915MB を含む。MTP を使わなければ読まない）、2 つ目が n-gram の表（engram、
# per_layer_token_embd、Q8_0、21.76GB）だけ。分割の 2 of 2 なので、model に 1 つ目を書けば llama.cpp が 2 つ目も読む。
# llama.cpp の対応は PR 33626（build 12969 から。flake の llama.cpp 1.1.1 = build 12977）。
QWEN4_MODEL_REPO="unsloth/Qwen4-35B-A3B-GGUF"
QWEN4_MODEL_REVISION="85a51187d937d87d799be9a10fa30732ee31432c"
QWEN4_MODEL_QUANT="UD-Q6_K_XL"
QWEN4_MODEL_NAME="Qwen4-35B-A3B-$QWEN4_MODEL_QUANT"
QWEN4_MODEL_FILE="$QWEN4_MODEL_NAME-00001-of-00002.gguf"
QWEN4_MODEL_SHA256="078773c03d4bbedf5461189204de507bb064c3b6e4cfab6b5b3a24a6d53e7b8d"
QWEN4_ENGRAM_FILE="$QWEN4_MODEL_NAME-00002-of-00002.gguf"
QWEN4_ENGRAM_SHA256="537fac733dd303202d4d13e517fd27eb0726b4e6452a45ae6540fa5db067ba0e"
QWEN4_VISION_FILE="mmproj-BF16.gguf"
QWEN4_VISION_SHA256="db3ccef727493272bd338ca87a3e186caaf5fe442118de1c561f7e07ac15a70e"
QWEN4_MIN_LLAMA_BUILD=12969
# Qwen4-35B-A3B の abliterated 版（issue 13）。QWEN4_ABLITERATED_INSTALL=1 のときだけ使う。apache-2.0。
# unsloth の UD-Q6_K_XL の 912 テンソルのうち 78（L8–L33）だけを差し替えたもの（ヘッダー・型は同じなので、chat template も GGUF のものでよい）。
# 2 つ目（n-gram の表）と mmproj は unsloth のものと sha256 まで同じ（QWEN4_ENGRAM_SHA256・QWEN4_VISION_SHA256）。
# llama.cpp は分割の 2 つ目を 1 つ目の名前から探すので、2 つ目は abliterated の名前で本体の隣に置く（Qwen4 の 2 つ目があればハードリンク）。
# mmproj は Qwen4 と同じ mmproj-BF16.gguf を preset から指す（中身が同じなので名前を分けない）
QWEN4_ABLITERATED_MODEL_REPO="SC117/Qwen4-35B-A3B-abliterated-UD-GGUF"
QWEN4_ABLITERATED_MODEL_REVISION="d6cec190754f0c03e18b8e20bb48768f55ab6914"
QWEN4_ABLITERATED_MODEL_NAME="Qwen4-35B-A3B-abliterated-$QWEN4_MODEL_QUANT"
QWEN4_ABLITERATED_MODEL_FILE="$QWEN4_ABLITERATED_MODEL_NAME-00001-of-00002.gguf"
QWEN4_ABLITERATED_MODEL_SHA256="408243acd4cf5ac1f1c9c41086cd64b32d96560347fd5c5685a4dc554497c53e"
QWEN4_ABLITERATED_ENGRAM_FILE="$QWEN4_ABLITERATED_MODEL_NAME-00002-of-00002.gguf"
QWEN4_MODEL_DIR="${QWEN4_MODEL_DIR:-$HOME/models/qwen4-35b-a3b}"
MODEL_DIR="${QWEN_MODEL_DIR:-$HOME/models/qwen3.8-27b}"
FLASH_MODEL_DIR="${QWEN_FLASH_MODEL_DIR:-$HOME/models/qwen3.8-flash-next}"
SERVICE_DIR="$HOME/.config/systemd/user"
SERVICE_FILE="$SERVICE_DIR/qwen38.service"
DUAL_SERVICE_FILE="$SERVICE_DIR/qwen38-dual.service"
PRESET_DIR="$HOME/.config/llama.cpp"
PRESET_FILE="$PRESET_DIR/qwen38-models.ini"
DUAL_PRESET_FILE="$PRESET_DIR/qwen38-dual-models.ini"
CHAT_TEMPLATE_FILE="$PRESET_DIR/qwen38-chat-template.jinja"
FLASH_CHAT_TEMPLATE_FILE="$PRESET_DIR/qwen38-flash-chat-template.jinja"
PORT="${QWEN_PORT:-8080}"
CONTEXT_SIZE="${QWEN_CONTEXT_SIZE:-131072}"
TAILSCALE_HTTPS_PORT="${QWEN_TAILSCALE_HTTPS_PORT:-8443}"

step() { printf '\n\033[1;36m==> %s\033[0m\n' "$1"; }
ok()   { printf '\033[1;32m✓ %s\033[0m\n' "$1"; }
warn() { printf '\033[1;33m⚠ %s\033[0m\n' "$1" >&2; }

usage() {
  echo "usage: install-qwen38-ubuntu.sh [--unit-only [--force]]" >&2
  exit 2
}

unit_only=0
force=0
while (($# > 0)); do
  case "$1" in
    --unit-only) unit_only=1; shift ;;
    --force) force=1; shift ;;
    *) usage ;;
  esac
done
if [[ "$force" == 1 && "$unit_only" == 0 ]]; then
  echo "--force は --unit-only と一緒に使います" >&2
  exit 2
fi

if [[ "$(uname -s)" != "Linux" ]] || ! command -v systemctl >/dev/null; then
  echo "このスクリプトはsystemdを使うLinux専用です" >&2
  exit 1
fi

# --unit-only は何も取らず GPU も使わないので、取得用のコマンドとドライバは見ない
if [[ "$unit_only" == 0 ]]; then
  required_commands=(aria2c llama-server nvidia-smi uv)
  # sha256sum は abliterated 版の共通のファイルの確かめ（下の verify_sha256 の前もっての確かめ）だけに使う。0 のホストでは見ない
  if [[ "$QWEN4_ABLITERATED_INSTALL" == 1 ]]; then
    required_commands+=(sha256sum)
  fi
  for command in "${required_commands[@]}"; do
    if ! command -v "$command" >/dev/null; then
      echo "必要なコマンドがありません: $command" >&2
      echo "先にUbuntu用Home Manager設定を適用してください" >&2
      exit 1
    fi
  done

  if ! nvidia-smi >/dev/null 2>&1; then
    echo "NVIDIAドライバが動作していません" >&2
    exit 1
  fi
fi

# 2 つ目以降の ComfyUI の常駐（COMFY_EXTRA_INSTANCES。install-comfyui-ubuntu.sh が comfyui-<名前>.service を書く）。
# 形が違えば、何も止めないうちに止まる
comfy_extra_list="$(comfy_extra_instances)" || exit 1

# Qwen4-35B-A3B の設定（QWEN4_*）。形が違えば、何も止めない・取らないうちに止まる。
# QWEN4_N_CPU_MOE・QWEN4_MTP_DRAFT_N_MAX と llama-server の版は、QWEN4_INSTALL か QWEN4_ABLITERATED_INSTALL が 1 のときだけ見る
# （使わないホストで止めない。abliterated 版も同じ値・同じ版で動く）
if [[ "$QWEN4_INSTALL" != 0 && "$QWEN4_INSTALL" != 1 ]]; then
  echo "QWEN4_INSTALL は 0 か 1 で書いてください: $QWEN4_INSTALL" >&2
  exit 1
fi
if [[ "$QWEN4_ABLITERATED_INSTALL" != 0 && "$QWEN4_ABLITERATED_INSTALL" != 1 ]]; then
  echo "QWEN4_ABLITERATED_INSTALL は 0 か 1 で書いてください: $QWEN4_ABLITERATED_INSTALL" >&2
  exit 1
fi
if [[ "$QWEN4_INSTALL" == 1 || "$QWEN4_ABLITERATED_INSTALL" == 1 ]]; then
  if [[ ! "$QWEN4_N_CPU_MOE" =~ ^(0|[1-9][0-9]?)$ ]] || ((QWEN4_N_CPU_MOE > 40)); then
    echo "QWEN4_N_CPU_MOE は 0〜40 の整数（専門家を RAM に置く層の数。40 層中）で書いてください: $QWEN4_N_CPU_MOE" >&2
    exit 1
  fi
  if [[ -n "$QWEN4_MTP_DRAFT_N_MAX" && ! "$QWEN4_MTP_DRAFT_N_MAX" =~ ^[1-6]$ ]]; then
    echo "QWEN4_MTP_DRAFT_N_MAX は 1〜6 の整数で書いてください（空なら MTP を使わない）: $QWEN4_MTP_DRAFT_N_MAX" >&2
    exit 1
  fi

  # llama.cpp が Qwen4-35B-A3B に対応した版か（build 12969 以降。PR 33626 が語彙・chat template・parser を足した）。
  # それより前の版でこの GGUF がどうなるか（読み込めない・読めても答えがおかしい）は確かめていない。どちらにしても、
  # サービスを止めて 53GB を取る前に止まり、先に switch するよう伝える。
  # unit が起こすのは ~/.nix-profile/bin/llama-server なので、あればそれを見る。
  # 版の行は stderr に「version: 1.1.1 (build 12977, commit 1579b02)」（0.6.0 は「version: 0.6.0 (build 11429, commit d812350)」）。
  # build の数が読めなければ、注意を出して進める。--unit-only は何も取らないので見ない
  qwen4_llama_server="$HOME/.nix-profile/bin/llama-server"
  [[ -x "$qwen4_llama_server" ]] || qwen4_llama_server="llama-server"
  if [[ "$unit_only" == 0 ]]; then
    qwen4_llama_build="$("$qwen4_llama_server" --version 2>&1 | sed -n 's/.*(build \([0-9][0-9]*\).*/\1/p' | head -n 1)" || true
    if [[ -z "$qwen4_llama_build" ]]; then
      warn "llama-server の build を読めませんでした（$qwen4_llama_server --version の「(build <数>」）。Qwen4-35B-A3B には build $QWEN4_MIN_LLAMA_BUILD 以降が要ります。このまま進めます"
    elif ((qwen4_llama_build < QWEN4_MIN_LLAMA_BUILD)); then
      echo "llama-server の build $qwen4_llama_build は Qwen4-35B-A3B には古すぎます（build $QWEN4_MIN_LLAMA_BUILD 以降 = llama.cpp 1.1.1 が要る）" >&2
      echo "先に Home Manager の設定を適用してください: nix run ~/.config/nix-config#home-manager -- switch --flake ~/.config/nix-config#\$USER@$FLAKE_HOST" >&2
      if [[ "$QWEN4_ABLITERATED_INSTALL" == 0 ]]; then
        echo "（Qwen4 を入れずに流すなら QWEN4_INSTALL=0）" >&2
      elif [[ "$QWEN4_INSTALL" == 1 ]]; then
        echo "（Qwen4 を入れずに流すなら QWEN4_INSTALL=0 QWEN4_ABLITERATED_INSTALL=0）" >&2
      else
        echo "（Qwen4 の abliterated 版を入れずに流すなら QWEN4_ABLITERATED_INSTALL=0）" >&2
      fi
      exit 1
    fi
  fi
fi

# verify_sha256 <パス> <期待する sha256>: 合えば 0。合わない・読めなければ、期待と実際の値を出して 1
verify_sha256() {
  local path="$1" expected="$2" actual
  actual="$(sha256sum "$path" 2>/dev/null)" || actual=""
  actual="${actual%% *}"
  if [[ "$actual" == "$expected" ]]; then
    ok "$path の sha256 は合っています"
    return 0
  fi
  echo "$path の sha256 が期待と違います" >&2
  echo "  期待: $expected" >&2
  echo "  実際: ${actual:-（読めませんでした）}" >&2
  return 1
}

# abliterated 版が使う、すでにある共通のファイル（Qwen4 の 2 つ目、abliterated の名前の 2 つ目、mmproj）の sha256 を、
# サービスを止める・何か取る・リンクを作るより前に確かめる。どれかが合わなければ、何も変えずに止まる。
# download_model は置いてあるファイルを確かめずに飛ばすので、壊れた・別のファイルを abliterated 版に使わないよう、流すたびに確かめる
# （印のファイルは作らない。2 つ目は 21.76GB あり、ディスクの速さによって十数秒〜1,2 分かかる）。
# abliterated の名前の 2 つ目が Qwen4 の 2 つ目と同じファイル（ハードリンク）なら 1 回だけ読む。
# --unit-only は何も取らず preset も書かないので確かめない
if [[ "$unit_only" == 0 && "$QWEN4_ABLITERATED_INSTALL" == 1 ]]; then
  qwen4_engram="$QWEN4_MODEL_DIR/$QWEN4_ENGRAM_FILE"
  qwen4_ab_engram="$QWEN4_MODEL_DIR/$QWEN4_ABLITERATED_ENGRAM_FILE"
  qwen4_vision="$QWEN4_MODEL_DIR/$QWEN4_VISION_FILE"
  qwen4_check=()
  if [[ -e "$qwen4_engram" ]]; then
    qwen4_check+=("$qwen4_engram" "$QWEN4_ENGRAM_SHA256")
  fi
  if [[ -e "$qwen4_ab_engram" ]] && ! [[ -e "$qwen4_engram" && "$qwen4_ab_engram" -ef "$qwen4_engram" ]]; then
    qwen4_check+=("$qwen4_ab_engram" "$QWEN4_ENGRAM_SHA256")
  fi
  if [[ -e "$qwen4_vision" ]]; then
    qwen4_check+=("$qwen4_vision" "$QWEN4_VISION_SHA256")
  fi
  if ((${#qwen4_check[@]} > 0)); then
    step "Qwen4-35B-A3B abliterated: すでにある共通のファイル（n-gramの表・Vision Projector）のsha256を確かめる（22GBで十数秒〜1,2分）"
    for ((i = 0; i < ${#qwen4_check[@]}; i += 2)); do
      if ! verify_sha256 "${qwen4_check[$i]}" "${qwen4_check[$((i + 1))]}"; then
        if [[ "${qwen4_check[$i]}" == "$qwen4_engram" && -e "$qwen4_ab_engram" && "$qwen4_ab_engram" -ef "$qwen4_engram" ]]; then
          echo "$qwen4_ab_engram は同じファイル（ハードリンク）です。消すなら両方の名前を消します" >&2
        fi
        echo "何も変えずに止めます。壊れているか別のファイルです。消してから流し直してください（要るものは取り直します）: rm ${qwen4_check[$i]}" >&2
        exit 1
      fi
    done
  fi
fi

# comfy_extra_units [GPU の並び]: 2 つ目以降の ComfyUI の unit の名前を空白区切りで出す。
# GPU の並び（例: 0,1）を渡すと、そのどれかを見せる常駐だけ
comfy_extra_units() {
  local only="${1:-}" name port devices dev units=""
  while read -r name port devices; do
    [[ -n "$name" ]] || continue
    if [[ -n "$only" ]]; then
      local hit=0
      for dev in ${devices//,/ }; do
        [[ ",$only," == *",$dev,"* ]] && hit=1
      done
      ((hit)) || continue
    fi
    units+=" comfyui-$name.service"
  done <<<"$comfy_extra_list"
  printf '%s' "${units# }"
}

# download_model <repo> <revision> <リポジトリの中のパス> [置く名前] [置き場] [sha256]
# sha256 を渡すと、aria2c が取り終えたファイルを確かめる（合わなければ失敗し、.part は mv しない）。
# 前の回で取り終えた .part が残っていれば、取り直す前にそれを確かめ、壊れていれば初めから取り直す（--check-integrity）。
# 置いたあとのファイルは、これまでどおり確かめずに飛ばす
download_model() {
  local repo="$1" revision="$2" file="$3" output="${4:-$3}" dir="${5:-$MODEL_DIR}" sha256="${6:-}"
  local path="$dir/$output"
  local checksum=()
  if [[ -s "$path" ]]; then
    ok "$path は取得済みです"
    return
  fi
  if [[ -n "$sha256" ]]; then
    checksum=(--checksum="sha-256=$sha256" --check-integrity=true)
  fi

  aria2c --continue=true --max-connection-per-server=16 --split=16 \
    --min-split-size=16M --max-tries=0 --retry-wait=5 \
    --dir="$dir" --out="$output.part" \
    ${checksum[@]+"${checksum[@]}"} \
    "https://huggingface.co/$repo/resolve/$revision/$file"
  mv "$path.part" "$path"
  ok "$path を取得しました"
}

# --- unit の中身（導入と --unit-only が同じものを使う） ---

# tailnet の DNS 名の形: 英小文字・数字・- のラベル（頭と終わりは - でない）を . でつないだもの（. が 1 つ以上）。
# 文字は並べて書く（[a-z] はロケールによって英小文字以外にも当たることがある）
dns_label_chars='abcdefghijklmnopqrstuvwxyz0123456789'
dns_label="[$dns_label_chars]([-$dns_label_chars]*[$dns_label_chars])?"
dns_name_re="^($dns_label\.)+$dns_label\$"

# cors_origin: Router に許す origin（https://<TAILSCALE_DNS_NAME>:<TAILSCALE_HTTPS_PORT>）を出す。443 ならポートを書かない
# （ブラウザは既定のポートを Origin に書かない）。TAILSCALE_DNS_NAME が空なら何も出さない。
# 形が違えば注意を出して何も出さない。ほかの設定の確かめと違って止めない: この値のせいで Router が起動しなくなることがないように
cors_origin() {
  [[ -n "$TAILSCALE_DNS_NAME" ]] || return 0
  if [[ ! "$TAILSCALE_DNS_NAME" =~ $dns_name_re ]]; then
    warn "TAILSCALE_DNS_NAME（${TAILSCALE_DNS_NAME}）は tailnet の DNS 名の形（例: chibihamuntu.tailded45d.ts.net。英小文字・数字・- のラベルを . でつなぐ。https://・ポート・末尾の . は書かない）ではありません。--cors-origins を付けずに進めます。llama.cpp 1.1.1 以降では、これがないと tailnet の ${TAILSCALE_HTTPS_PORT} 番からの要求が 403 になります"
    return 0
  fi
  if [[ ! "$TAILSCALE_HTTPS_PORT" =~ ^[1-9][0-9]{0,4}$ ]] || ((TAILSCALE_HTTPS_PORT > 65535)); then
    warn "QWEN_TAILSCALE_HTTPS_PORT（${TAILSCALE_HTTPS_PORT}）は 1〜65535 の整数（既定 8443）ではありません。--cors-origins を付けずに進めます。llama.cpp 1.1.1 以降では、これがないと tailnet からの要求が 403 になります"
    return 0
  fi
  if [[ "$TAILSCALE_HTTPS_PORT" == 443 ]]; then
    printf 'https://%s' "$TAILSCALE_DNS_NAME"
  else
    printf 'https://%s:%s' "$TAILSCALE_DNS_NAME" "$TAILSCALE_HTTPS_PORT"
  fi
}

# prepare_unit_vars: unit に差し込む行を決める（形が違う QWEN_SLEEP_IDLE_SECONDS では止まる）
prepare_unit_vars() {
  # GPUが複数あるホストでは、qwen38.serviceに見せるGPUを絞る（chibihamuntuでは書かない）
  llm_cuda_lines=""
  if [[ -n "$LLM_CUDA_DEVICES" ]]; then
    llm_cuda_lines="Environment=CUDA_DEVICE_ORDER=PCI_BUS_ID
Environment=CUDA_VISIBLE_DEVICES=$LLM_CUDA_DEVICES
"
  fi
  # 使われないモデル（Routerの子プロセス）を sleeping にしてVRAMを空ける（次の要求で読み込み直す）。
  # 空なら書かない（chibihamuntu）。qwen38.service・qwen38-dual.service の両方に効く
  sleep_idle_line=""
  if [[ -n "$QWEN_SLEEP_IDLE_SECONDS" ]]; then
    if [[ ! "$QWEN_SLEEP_IDLE_SECONDS" =~ ^[1-9][0-9]*$ ]]; then
      echo "QWEN_SLEEP_IDLE_SECONDS は正の整数（秒）で書いてください: $QWEN_SLEEP_IDLE_SECONDS" >&2
      exit 1
    fi
    sleep_idle_line="  --sleep-idle-seconds $QWEN_SLEEP_IDLE_SECONDS \\
"
  fi
  # --cors-origins（issue 12）。llama.cpp 1.1.1 から、--agent（やツール・MCP）があると --cors-origins の既定が * から localhost に変わる。
  # Tailscale Serve 越しの要求は Host が <ホスト>.<tailnet>.ts.net:8443 なので、Origin のない要求（/v1/models・/props）まで
  # 全部 403 になり、Web UI は API キーを聞いてくる。許すのは、このホストの tailnet の公開の origin 1 つだけにする。
  # * には戻さない: --agent はシェル実行・ファイル編集を含むので、tailnet の端末のブラウザで開いたどのページからでも Router を呼べてしまう。
  # 値は hosts/ubuntu/<ホスト名>.env の TAILSCALE_DNS_NAME（導入のときに tailscale status に聞かない: unit がチェックアウトだけで決まり、
  # テストでき、tailscaled が動いているかによらない。設定ファイルのないホストでは付ける前と同じ unit になる）。空・形が違えば書かない
  cors_origin_value="$(cors_origin)"
  cors_line=""
  if [[ -n "$cors_origin_value" ]]; then
    cors_line="  --cors-origins $cors_origin_value \\
"
  fi
  if [[ -n "$LLM_DUAL_CUDA_DEVICES" ]]; then
    # 同じ GPU を見せる 2 つ目以降の ComfyUI の常駐（dekahamuntu の comfyui-gpu1.service）とも排他にする
    dual_conflicts="qwen38.service comfyui.service"
    dual_extra_units="$(comfy_extra_units "$LLM_DUAL_CUDA_DEVICES")"
    if [[ -n "$dual_extra_units" ]]; then
      dual_conflicts+=" $dual_extra_units"
    fi
    dual_split_args="--split-mode $LLM_DUAL_SPLIT_MODE"
    if [[ -n "$LLM_DUAL_TENSOR_SPLIT" ]]; then
      dual_split_args="$dual_split_args --tensor-split $LLM_DUAL_TENSOR_SPLIT"
    fi
  fi
}

# write_qwen_unit: qwen38.service の中身を標準出力に書く（prepare_unit_vars のあとに呼ぶ）。
# --agentはWeb UIの組み込みツール（シェル実行・ファイル編集を含む）を有効にする。
# 公開はtailnet内のみで、ブラウザから呼べる origin もこのホストの tailnet の公開だけ（--cors-origins。上の prepare_unit_vars）なので許容する。
write_qwen_unit() {
  cat <<EOF
[Unit]
Description=Qwen3.8 model router (llama.cpp)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
Environment=LD_LIBRARY_PATH=$HOME/.local/lib/nvidia
${llm_cuda_lines}ExecStart=$HOME/.nix-profile/bin/llama-server \\
  --models-preset $PRESET_FILE \\
  --models-max 1 \\
  --host 127.0.0.1 \\
  --port $PORT \\
  --ctx-size $CONTEXT_SIZE \\
  --n-gpu-layers 99 \\
  --flash-attn on \\
  --cache-type-k q8_0 \\
  --cache-type-v q8_0 \\
  --parallel 1 \\
${sleep_idle_line}${cors_line}  --jinja \\
  --agent
Restart=on-failure
RestartSec=5

[Install]
WantedBy=$QWEN_WANTED_BY
EOF
}

# write_qwen_dual_unit: qwen38-dual.service の中身（LLM_DUAL_CUDA_DEVICES があるときだけ使う）。
# 2枚以上を束ねて1つのモデルを載せる。同じGPUを使うComfyUI・qwen38とは排他（ai-mode llm-dual）。
# NVLinkがなくPCIe越しなので、層ごとの分割（--split-mode layer）を既定にする。
# 自動では起動しない（enableしない）。同じポートで待ち受けるので、Tailscale Serveの公開もそのまま使える。
write_qwen_dual_unit() {
  cat <<EOF
[Unit]
Description=Qwen3.8 model router across GPUs $LLM_DUAL_CUDA_DEVICES (llama.cpp)
After=network-online.target
Wants=network-online.target
Conflicts=$dual_conflicts

[Service]
Type=simple
Environment=LD_LIBRARY_PATH=$HOME/.local/lib/nvidia
Environment=CUDA_DEVICE_ORDER=PCI_BUS_ID
Environment=CUDA_VISIBLE_DEVICES=$LLM_DUAL_CUDA_DEVICES
ExecStart=$HOME/.nix-profile/bin/llama-server \\
  --models-preset $DUAL_PRESET_FILE \\
  --models-max 1 \\
  --host 127.0.0.1 \\
  --port $PORT \\
  --ctx-size $CONTEXT_SIZE \\
  --n-gpu-layers 99 \\
  $dual_split_args \\
  --flash-attn on \\
  --cache-type-k q8_0 \\
  --cache-type-v q8_0 \\
  --parallel 1 \\
${sleep_idle_line}${cors_line}  --jinja \\
  --agent
Restart=on-failure
RestartSec=5
EOF
}

# router_is_idle: Router（/models）に、降ろした（unloaded）でないモデルがなければ 0。あれば 1。
# 起こし直すと、載っているモデルが降り、生成の途中なら切れる。loading・sleeping なども「使っている」とみなす。
# 止まっているとみなして 0 を返すのは、つながらなかった（curl の終了コード 7）ときだけ。
# タイムアウト・HTTP の誤り・読めない応答は、確かめられなかったとして 1（comfy_queue_is_idle と同じ考え方）
router_is_idle() {
  local url="http://127.0.0.1:$PORT/models" body busy rc=0 parsed=0
  if ! command -v curl >/dev/null; then
    echo "curl がないので Router のモデルの状態を確かめられません（確かめずに進めるなら --force）" >&2
    return 1
  fi
  body="$(curl -fsS --max-time 5 "$url" 2>/dev/null)" || rc=$?
  if ((rc == 7)); then
    echo "Router（${url}）につながらないので、止まっているものとして進みます"
    return 0
  fi
  if ((rc != 0)); then
    echo "Router のモデルの状態（${url}）を確かめられませんでした（curl の終了コード ${rc}。28 はタイムアウト、22 は HTTP の誤り）。" >&2
    echo "何も変えずに止めます。確かめずに進めるなら --force" >&2
    return 1
  fi
  # data が配列のときだけ読む。unloaded でないモデルを「名前(状態)」で 1 行ずつ
  if command -v jq >/dev/null; then
    busy="$(jq -r 'if (.data | type) == "array"
      then .data[] | select(.status.value != "unloaded") | "\(.id // "?")(\(.status.value // "不明"))"
      else error("no data") end' <<<"$body" 2>/dev/null)" && parsed=1
  elif command -v python3 >/dev/null; then
    busy="$(python3 -I -c '
import json, sys
d = json.load(sys.stdin)
if not (isinstance(d, dict) and isinstance(d.get("data"), list)):
    sys.exit("no data")
for m in d["data"]:
    s = m.get("status") if isinstance(m, dict) else None
    v = s.get("value") if isinstance(s, dict) else None
    if v != "unloaded":
        print("%s(%s)" % (m.get("id", "?") if isinstance(m, dict) else "?", v if v is not None else "不明"))
' <<<"$body" 2>/dev/null)" && parsed=1
  else
    echo "jq も python3 もないので Router の応答を読めません（確かめずに進めるなら --force）" >&2
    return 1
  fi
  if ((parsed == 0)); then
    echo "Router のモデルの状態（${url}）の応答を読めませんでした（確かめずに進めるなら --force）" >&2
    return 1
  fi
  if [[ -n "$busy" ]]; then
    echo "Router に降ろしていないモデルがあります: $(tr '\n' ' ' <<<"$busy")" >&2
    echo "起こし直すとモデルが降ります（生成の途中なら切れます）。何も変えずに止めます" >&2
    echo "降ろしてから流し直すか、--force で確かめずに進めます" >&2
    return 1
  fi
  echo "Router に載っているモデルはありません"
}

# qwen_enable_dirs: qwen38.service の enable の印（$SERVICE_DIR/<置き場>.wants/qwen38.service・<置き場>.requires/qwen38.service）の
# 置き場の名前を、並べて空白区切りで出す（印がなければ何も出さない）。systemctl is-enabled には頼らず、ファイルで見る
qwen_enable_dirs() {
  local link dirs=""
  for link in "$SERVICE_DIR"/*.wants/qwen38.service "$SERVICE_DIR"/*.requires/qwen38.service; do
    # 当たらなかった glob はそのまま残るので、あるものだけ（印はふつう symlink）
    if [[ -L "$link" || -e "$link" ]]; then
      dirs+="$(basename "$(dirname "$link")")"$'\n'
    fi
  done
  printf '%s' "$dirs" | LC_ALL=C sort -u | tr '\n' ' ' | sed 's/ $//'
}

# qwen_wanted_dirs: QWEN_WANTED_BY（空白区切りで複数もありうる）から決まる印の置き場（<値>.wants）を、並べて空白区切りで出す
qwen_wanted_dirs() {
  local target
  for target in $QWEN_WANTED_BY; do
    printf '%s.wants\n' "$target"
  done | LC_ALL=C sort -u | tr '\n' ' ' | sed 's/ $//'
}

# sync_qwen_enable: qwen38.service が enable 済み（印がある）で、印の置き場が QWEN_WANTED_BY と違えば、
# systemctl --user reenable で unit の [Install] に合わせ直す（unit を書いて daemon-reload したあとか、unit が書く中身と同じときに呼ぶ）。
# 合わせ直したあとも印を読み直し、まだ違えば 1。
# reenable は印を書き直すだけで、起動も停止もしない（モデルが載っていても学習中でもよい）。
# 印がなければ（enable されていない）何もしない（--unit-only は新しく enable しない）。失敗したら 1
sync_qwen_enable() {
  local have want after
  have="$(qwen_enable_dirs)"
  if [[ -z "$have" ]]; then
    echo "qwen38.service は enable されていないので、印は合わせ直しません（--unit-only は新しく enable しません）"
    return 0
  fi
  want="$(qwen_wanted_dirs)"
  if [[ "$have" == "$want" ]]; then
    return 0
  fi
  echo "qwen38.service の enable の印の置き場（${have}）が [Install] の WantedBy=${QWEN_WANTED_BY} と違うので、合わせ直します（起動・停止はしません）"
  if ! systemctl --user reenable qwen38.service; then
    echo "systemctl --user reenable qwen38.service が失敗しました。unit は書いてあります。流し直すと、印の合わせ直しからやり直します" >&2
    return 1
  fi
  after="$(qwen_enable_dirs)"
  if [[ "$after" != "$want" ]]; then
    echo "reenable のあとも印の置き場（${after:-なし}）が ${want} になっていません。ls $SERVICE_DIR/*.wants/qwen38.service で確かめてください" >&2
    return 1
  fi
  ok "qwen38.service の印を合わせ直しました: ${have} → ${want}（reenable。起動・停止はしていません）"
}

if [[ "$unit_only" == 1 ]]; then
  if [[ ! -f "$SERVICE_FILE" || ! -f "$PRESET_FILE" ]]; then
    echo "${SERVICE_FILE} か ${PRESET_FILE} がありません。--unit-only は導入済みの Router にだけ使えます（先に引数なしで流してください）" >&2
    exit 1
  fi
  if [[ -n "$LLM_DUAL_CUDA_DEVICES" && ! -f "$DUAL_PRESET_FILE" ]]; then
    echo "${DUAL_PRESET_FILE} がありません。--unit-only は導入済みの Router にだけ使えます（先に引数なしで流してください）" >&2
    exit 1
  fi
  warn "--unit-only: Qwen・ComfyUI の停止、モデルの取得、chat template・preset の書き出し、新しい enable、Tailscale Serve は飛ばします（enable 済みなら印を [Install] に合わせ直します）"
  prepare_unit_vars
  unit_names=(qwen38.service)
  unit_files=("$SERVICE_FILE")
  if [[ -n "$LLM_DUAL_CUDA_DEVICES" ]]; then
    unit_names+=(qwen38-dual.service)
    unit_files+=("$DUAL_SERVICE_FILE")
  fi
  # write_unit_at <番号>: 0 は qwen38.service、1 は qwen38-dual.service の中身
  write_unit_at() {
    if (($1 == 0)); then
      write_qwen_unit
    else
      write_qwen_dual_unit
    fi
  }
  # before_install: unit の [Install] の行より前だけ（[Install] は enable の印にだけ効き、動いている unit には効かない）
  before_install() { sed '/^\[Install\]/,$d'; }
  # changed: 書く unit の番号。restart: そのうち [Install] より前も違う（起こし直す）unit の番号。
  # [Install] だけが違う unit は書いて daemon-reload するが、起こし直さない
  changed=""
  restart=""
  for ((i = 0; i < ${#unit_names[@]}; i++)); do
    if [[ -f "${unit_files[$i]}" ]] && cmp -s <(write_unit_at "$i") "${unit_files[$i]}"; then
      continue
    fi
    changed+=" $i"
    if [[ -f "${unit_files[$i]}" ]] &&
      cmp -s <(write_unit_at "$i" | before_install) <(before_install <"${unit_files[$i]}"); then
      continue
    fi
    restart+=" $i"
  done
  if [[ -z "$changed" ]]; then
    for ((i = 0; i < ${#unit_names[@]}; i++)); do
      ok "${unit_files[$i]} は書く中身と同じです。何もしません"
    done
    # 前の回が印を合わせ直す前に止まっていても、流し直せば直る
    sync_qwen_enable || exit 1
    exit 0
  fi
  for i in $changed; do
    if [[ -f "${unit_files[$i]}" ]]; then
      diff -u "${unit_files[$i]}" <(write_unit_at "$i") || true
      if [[ " $restart " != *" $i "* ]]; then
        echo "${unit_names[$i]} は [Install] だけの違いなので起こし直しません"
      fi
    else
      warn "${unit_files[$i]} はまだありません。書きます（動いていないので起動はしません）"
    fi
  done
  # 書き換える前に、Router を使っている・使いそうなものがないかを確かめる（起こし直す unit がなければ何も止めないので確かめない）
  if [[ -z "$restart" ]]; then
    echo "起こし直す unit はないので、Router のモデル・ComfyUI のキュー・LoRA 学習は確かめません"
  elif [[ "$force" == 1 ]]; then
    warn "Router のモデル・ComfyUI のキュー・LoRA 学習を確かめません（--force）"
  else
    router_is_idle || exit 1
    # ComfyUI のワークフローは、生成の途中で Router を呼ぶ（全部の常駐のキューを見る）
    if [[ -n "$comfy_extra_list" ]]; then
      echo "comfyui.service（127.0.0.1:8188）:"
    fi
    comfy_queue_is_idle 8188 || exit 1
    while read -r name port _devices; do
      [[ -n "$name" ]] || continue
      echo "comfyui-${name}.service（127.0.0.1:${port}）:"
      comfy_queue_is_idle "$port" || exit 1
    done <<<"$comfy_extra_list"
    # LoRA 学習（ai-mode と同じ確かめ）
    if systemctl --user is-active --quiet 'lora-train-*.service'; then
      echo "LoRA 学習（lora-train-*.service）が動いています。何も変えずに止めます" >&2
      echo "終わってから流し直すか、--force で確かめずに進めます" >&2
      exit 1
    fi
    echo "LoRA 学習は動いていません"
  fi
  written=()
  for i in $changed; do
    write_unit_at "$i" > "${unit_files[$i]}"
    written+=("${unit_names[$i]}")
  done
  systemctl --user daemon-reload
  cors_summary="--cors-origins なし"
  if [[ -n "$cors_origin_value" ]]; then
    cors_summary="--cors-origins $cors_origin_value"
  fi
  if [[ -z "$restart" ]]; then
    ok "unit を書き直しました: ${written[*]}（${cors_summary}）"
    echo "[Install] だけの違いなので、${written[*]} は起こし直していません"
    sync_qwen_enable || exit 1
    exit 0
  fi
  # 印を書いた [Install] に合わせ直す（起動も停止もしないので、起こし直す前にする。このあと起こし直しや応答待ちで止まっても印は直っている）
  sync_qwen_enable || exit 1
  restarted=()
  for i in $restart; do
    restarted+=("${unit_names[$i]}")
  done
  # 書いた unit のうち、[Install] より前も違って動いているものだけを起こし直す（止まっているものは起こさない）
  systemctl --user try-restart "${restarted[@]}"
  ok "unit を書き直しました: ${written[*]}（${cors_summary}）"
  active=""
  for name in "${restarted[@]}"; do
    if systemctl --user is-active --quiet "$name"; then
      active="$name"
    fi
  done
  if [[ -z "$active" ]]; then
    echo "${restarted[*]} は動いていないので、起動し直していません（次に起動したときに新しい unit で動きます）"
    exit 0
  fi
  ready_url="http://127.0.0.1:$PORT/health"
  ready_timeout="${QWEN_READY_TIMEOUT:-60}"
  start=$SECONDS
  while ((SECONDS - start < ready_timeout)); do
    if curl -fsS --max-time 5 "$ready_url" >/dev/null 2>&1; then
      ok "${active} を起動し直し、Router が応答しました（$((SECONDS - start)) 秒）: http://127.0.0.1:$PORT"
      exit 0
    fi
    sleep 2
  done
  echo "Router が ${ready_timeout} 秒たっても応答しません（${ready_url}）。journalctl --user -u ${active%.service} -n 50 で確かめてください" >&2
  exit 1
fi

if [[ "$QWEN_STOP_COMFY_ON_INSTALL" == 1 ]]; then
  step "ComfyUIとQwenを停止"
  systemctl --user stop comfyui.service 2>/dev/null || true
  for unit in $(comfy_extra_units); do
    systemctl --user stop "$unit" 2>/dev/null || true
  done
else
  # ComfyUIは別のGPUで動いているので止めない
  step "Qwenを停止"
fi
systemctl --user stop qwen38.service 2>/dev/null || true
systemctl --user stop qwen38-dual.service 2>/dev/null || true

if [[ "$INSTALL_27B" == 1 ]]; then
  step "通常版Q4_K_M・Q4_K_XL、Uncensored 2種とVision Projectorを取得"
  mkdir -p "$MODEL_DIR"
  download_model "$MODEL_REPO" "$MODEL_REVISION" "$MODEL_FILE"
  download_model "$MODEL_REPO" "$MODEL_REVISION" "$MODEL_XL_FILE"
  download_model "$MODEL_REPO" "$MODEL_REVISION" "$MODEL_VISION_FILE"
  download_model "$UNCENSORED_MODEL_REPO" "$UNCENSORED_MODEL_REVISION" "$UNCENSORED_MODEL_FILE"
  download_model "$UNCENSORED_MODEL_REPO" "$UNCENSORED_MODEL_REVISION" "$UNCENSORED_MODEL_VISION_FILE"
  download_model "$HERETIC_MODEL_REPO" "$HERETIC_MODEL_REVISION" "$HERETIC_MODEL_FILE"
  download_model "$HERETIC_MODEL_REPO" "$HERETIC_MODEL_REVISION" "$HERETIC_MODEL_VISION_REMOTE_FILE" "$HERETIC_MODEL_VISION_FILE"
else
  step "Qwen3.8-27B（dense）は取得しません（QWEN_INSTALL_27B=0）"
fi

step "Qwen3.8-Flash-Next $FLASH_MODEL_QUANT、Uncensored i1-IQ3_MとVision Projectorを取得"
mkdir -p "$FLASH_MODEL_DIR"
flash_shard() { printf 'Qwen3.8-Flash-Next-%s-%05d-of-%05d.gguf' "$FLASH_MODEL_QUANT" "$1" "$FLASH_MODEL_SHARDS"; }
for ((i = 1; i <= FLASH_MODEL_SHARDS; i++)); do
  shard="$(flash_shard "$i")"
  download_model "$FLASH_MODEL_REPO" "$FLASH_MODEL_REVISION" "$FLASH_MODEL_QUANT/$shard" "$shard" "$FLASH_MODEL_DIR"
done
download_model "$FLASH_MODEL_REPO" "$FLASH_MODEL_REVISION" "$FLASH_MODEL_VISION_FILE" "$FLASH_MODEL_VISION_FILE" "$FLASH_MODEL_DIR"
download_model "$FLASH_UNCENSORED_MODEL_REPO" "$FLASH_UNCENSORED_MODEL_REVISION" "$FLASH_UNCENSORED_MODEL_FILE" "$FLASH_UNCENSORED_MODEL_FILE" "$FLASH_MODEL_DIR"
download_model "$FLASH_UNCENSORED_VISION_REPO" "$FLASH_UNCENSORED_VISION_REVISION" "$FLASH_UNCENSORED_VISION_FILE" "$FLASH_UNCENSORED_VISION_FILE" "$FLASH_MODEL_DIR"

if [[ "$QWEN4_INSTALL" == 1 ]]; then
  step "Qwen4-35B-A3B $QWEN4_MODEL_QUANT（本体とn-gramの表）とVision Projectorを取得（約53GB、sha256を確かめる）"
  mkdir -p "$QWEN4_MODEL_DIR"
  download_model "$QWEN4_MODEL_REPO" "$QWEN4_MODEL_REVISION" "$QWEN4_MODEL_QUANT/$QWEN4_MODEL_FILE" "$QWEN4_MODEL_FILE" "$QWEN4_MODEL_DIR" "$QWEN4_MODEL_SHA256"
  download_model "$QWEN4_MODEL_REPO" "$QWEN4_MODEL_REVISION" "$QWEN4_MODEL_QUANT/$QWEN4_ENGRAM_FILE" "$QWEN4_ENGRAM_FILE" "$QWEN4_MODEL_DIR" "$QWEN4_ENGRAM_SHA256"
  download_model "$QWEN4_MODEL_REPO" "$QWEN4_MODEL_REVISION" "$QWEN4_VISION_FILE" "$QWEN4_VISION_FILE" "$QWEN4_MODEL_DIR" "$QWEN4_VISION_SHA256"
fi

if [[ "$QWEN4_ABLITERATED_INSTALL" == 1 ]]; then
  step "Qwen4-35B-A3B abliterated $QWEN4_MODEL_QUANT（本体。n-gramの表とVision ProjectorはQwen4と同じもの）を取得（約30.5GB、sha256を確かめる）"
  mkdir -p "$QWEN4_MODEL_DIR"
  download_model "$QWEN4_ABLITERATED_MODEL_REPO" "$QWEN4_ABLITERATED_MODEL_REVISION" "$QWEN4_MODEL_QUANT/$QWEN4_ABLITERATED_MODEL_FILE" \
    "$QWEN4_ABLITERATED_MODEL_FILE" "$QWEN4_MODEL_DIR" "$QWEN4_ABLITERATED_MODEL_SHA256"
  # 2 つ目（n-gram の表）: Qwen4 の 2 つ目があれば取らずに、abliterated の名前のハードリンクを作る（QWEN4_INSTALL=1 なら上の段が置いている）。
  # 同じファイルシステムの中なので ln は失敗しない見込み。失敗したら止まる（21.76GB をコピーに落とさない）。
  # すでに abliterated の名前があれば作り直さない（sha256 は上の前もっての確かめで見た）。
  # Qwen4 の 2 つ目がないとき（QWEN4_INSTALL=0 のホスト）だけ、SC117 から abliterated の名前で取る
  qwen4_engram="$QWEN4_MODEL_DIR/$QWEN4_ENGRAM_FILE"
  qwen4_ab_engram="$QWEN4_MODEL_DIR/$QWEN4_ABLITERATED_ENGRAM_FILE"
  if [[ -e "$qwen4_engram" ]]; then
    if [[ "$qwen4_ab_engram" -ef "$qwen4_engram" ]]; then
      ok "$qwen4_ab_engram は $QWEN4_ENGRAM_FILE と同じファイル（ハードリンク）です"
    elif [[ -e "$qwen4_ab_engram" ]]; then
      warn "$qwen4_ab_engram は $QWEN4_ENGRAM_FILE と中身が同じ別のファイルです（21.76GB を 2 重に持っています）。使えますが、空けるなら rm $qwen4_ab_engram して流し直すとハードリンクにします"
    else
      if ! ln "$qwen4_engram" "$qwen4_ab_engram"; then
        echo "$qwen4_ab_engram のハードリンクを作れませんでした（ln $qwen4_engram $qwen4_ab_engram）。取り直さずに止めます" >&2
        exit 1
      fi
      ok "$qwen4_ab_engram を $QWEN4_ENGRAM_FILE のハードリンクにしました（取得しない）"
    fi
  else
    download_model "$QWEN4_ABLITERATED_MODEL_REPO" "$QWEN4_ABLITERATED_MODEL_REVISION" "$QWEN4_MODEL_QUANT/$QWEN4_ABLITERATED_ENGRAM_FILE" \
      "$QWEN4_ABLITERATED_ENGRAM_FILE" "$QWEN4_MODEL_DIR" "$QWEN4_ENGRAM_SHA256"
  fi
  # mmproj: Qwen4 と同じファイルを使う。なければ（QWEN4_INSTALL=0 のホスト）SC117 から取る
  download_model "$QWEN4_ABLITERATED_MODEL_REPO" "$QWEN4_ABLITERATED_MODEL_REVISION" "$QWEN4_VISION_FILE" "$QWEN4_VISION_FILE" \
    "$QWEN4_MODEL_DIR" "$QWEN4_VISION_SHA256"
fi

step "Router model presets"
mkdir -p "$PRESET_DIR"

# Uncensored版の埋め込みテンプレートは複数system messageを拒否するため、
# Codexで動作する通常版GGUF（unsloth）のテンプレートを共用する。27B・Flash-Nextとも同じ事情。
extract_chat_template() {
  local gguf="$1" output="$2"
  uvx --from gguf python -c '
import sys
from gguf import GGUFReader

field = GGUFReader(sys.argv[1]).fields["tokenizer.chat_template"]
sys.stdout.write(bytes(field.parts[-1]).decode("utf-8"))
' "$gguf" > "$output.tmp"
  mv "$output.tmp" "$output"
}
if [[ "$INSTALL_27B" == 1 ]]; then
  extract_chat_template "$MODEL_DIR/$MODEL_FILE" "$CHAT_TEMPLATE_FILE"
fi
extract_chat_template "$FLASH_MODEL_DIR/$(flash_shard 1)" "$FLASH_CHAT_TEMPLATE_FILE"

# write_presets <出力> <Flash-Nextのn-cpu-moe> <Flash-Next-Uncensoredのn-cpu-moe>
write_presets() {
  local output="$1" flash_n_cpu_moe="$2" flash_uncensored_n_cpu_moe="$3"
  {
    printf 'version = 1\n\n'
    if [[ "$INSTALL_27B" == 1 ]]; then
      cat <<EOF
[Qwen3.8-27B-UD-Q4_K_M]
model = $MODEL_DIR/$MODEL_FILE
mmproj = $MODEL_DIR/$MODEL_VISION_FILE

[Qwen3.8-27B-UD-Q4_K_XL]
model = $MODEL_DIR/$MODEL_XL_FILE
mmproj = $MODEL_DIR/$MODEL_VISION_FILE

[Qwen3.8-27B-Uncensored-Q4_K_M]
model = $MODEL_DIR/$UNCENSORED_MODEL_FILE
mmproj = $MODEL_DIR/$UNCENSORED_MODEL_VISION_FILE
chat-template-file = $CHAT_TEMPLATE_FILE

[Qwen3.8-27B-Uncensored-Heretic-v2-UD-Q4_K_XL]
model = $MODEL_DIR/$HERETIC_MODEL_FILE
mmproj = $MODEL_DIR/$HERETIC_MODEL_VISION_FILE

EOF
    fi
    cat <<EOF
[Qwen3.8-Flash-Next-$FLASH_MODEL_QUANT]
model = $FLASH_MODEL_DIR/$(flash_shard 1)
mmproj = $FLASH_MODEL_DIR/$FLASH_MODEL_VISION_FILE
n-cpu-moe = $flash_n_cpu_moe
batch-size = $FLASH_UBATCH_SIZE
ubatch-size = $FLASH_UBATCH_SIZE

[Qwen3.8-Flash-Next-Uncensored-i1-IQ3_M]
model = $FLASH_MODEL_DIR/$FLASH_UNCENSORED_MODEL_FILE
mmproj = $FLASH_MODEL_DIR/$FLASH_UNCENSORED_VISION_FILE
chat-template-file = $FLASH_CHAT_TEMPLATE_FILE
n-cpu-moe = $flash_uncensored_n_cpu_moe
batch-size = $FLASH_UBATCH_SIZE
ubatch-size = $FLASH_UBATCH_SIZE
EOF
    # Qwen4-35B-A3B（QWEN4_INSTALL=1 のときだけ。束ねる preset にも同じ値で入る）。鍵の名前は llama.cpp 1.1.1 の Router で確かめた
    # （2026-12-05、Mac で重みなし）。1.1.1 の Router は preset に知らない鍵が 1 つでもあると起動しない（全部のモデルが使えなくなる）ので、
    # 鍵を足すときはその版の llama-server --help で確かめる。
    # ctx 128K・Q8 の KV・flash-attn は unit の引数を引き継ぐ（Router の引数が preset の節より勝つので、モデルごとには変えられない）。
    # chat template は GGUF のものを使う（27B の通常版と同じ）。
    # override-tensor: n-gram の表（per_layer_token_embd、21.76GB）を VRAM に載せず RAM（mmap）に置く（unsloth の手順）。
    # n-cpu-moe: 前から N 層の専門家を RAM に置く。sampling は unsloth の勧める値（thinking のとき。既定は thinking）。
    # batch・ubatch は既定（512）のまま: VRAM に余裕がなく、Flash-Next のように 2048 に上げると計算用の場所が増える。
    # MTP（QWEN4_MTP_DRAFT_N_MAX）は既定で切: 出力の質は変わらないが VRAM を使い（MTP の層 873MiB と draft の KV 約 320MiB と計算用。専門家 2〜3 層ぶんの見積もり）、
    # unsloth の約 1.3 倍は全部を GPU に置いたときの値。ここでは専門家の約 4 割が RAM にあり、速くなるかは実機で計るまで分からない
    if [[ "$QWEN4_INSTALL" == 1 ]]; then
      qwen4_preset_section "$QWEN4_MODEL_NAME" "$QWEN4_MODEL_FILE"
    fi
    # abliterated 版（QWEN4_ABLITERATED_INSTALL=1 のときだけ。issue 13）。model のほかは Qwen4 の節と同じ（同じ関数で書く）。
    # mmproj も Qwen4 と同じファイル。n-cpu-moe・MTP は Qwen4 の値を共有する。chat template は GGUF のもの（ヘッダーは unsloth と同じ）
    if [[ "$QWEN4_ABLITERATED_INSTALL" == 1 ]]; then
      qwen4_preset_section "$QWEN4_ABLITERATED_MODEL_NAME" "$QWEN4_ABLITERATED_MODEL_FILE"
    fi
  } > "$output"
}

# qwen4_preset_section <節の名前> <本体の 1 つ目のファイル名>: Qwen4-35B-A3B（と abliterated 版）の preset の節を、頭の空行から書く
qwen4_preset_section() {
  cat <<EOF

[$1]
model = $QWEN4_MODEL_DIR/$2
mmproj = $QWEN4_MODEL_DIR/$QWEN4_VISION_FILE
override-tensor = per_layer_token_embd=CPU
n-cpu-moe = $QWEN4_N_CPU_MOE
temp = 1.0
top-p = 0.95
top-k = 20
min-p = 0.0
EOF
  if [[ -n "$QWEN4_MTP_DRAFT_N_MAX" ]]; then
    printf 'spec-type = draft-mtp\nspec-draft-n-max = %s\n' "$QWEN4_MTP_DRAFT_N_MAX"
  fi
}
write_presets "$PRESET_FILE" "$FLASH_N_CPU_MOE" "$FLASH_UNCENSORED_N_CPU_MOE"
if [[ -n "$LLM_DUAL_CUDA_DEVICES" ]]; then
  write_presets "$DUAL_PRESET_FILE" "$DUAL_FLASH_N_CPU_MOE" "$DUAL_FLASH_UNCENSORED_N_CPU_MOE"
fi

step "systemd user service"
mkdir -p "$SERVICE_DIR"
prepare_unit_vars
write_qwen_unit > "$SERVICE_FILE"
if [[ -n "$LLM_DUAL_CUDA_DEVICES" ]]; then
  write_qwen_dual_unit > "$DUAL_SERVICE_FILE"
fi

systemctl --user daemon-reload
# Router本体はモデル未ロードならVRAMを使わないので、ComfyUIと同時に動かしてよい。
# ComfyUIのノードがComfyUI側のモデルを退避してからLLMをロードし、生成後にアンロードする。
# 再起動後は [Install] の WantedBy=（QWEN_WANTED_BY。既定の default.target なら起動のたび）に従って起動する（モデルはロードしない）。
# disable で前の印（例: 前の WantedBy=comfyui.service の comfyui.service.wants/）を消してから enable する。
# ai-mode qwenはComfyUIを止めて専有する。
systemctl --user disable qwen38.service >/dev/null 2>&1 || true
systemctl --user enable qwen38.service >/dev/null
systemctl --user start qwen38.service

ok "Qwen3.8 model routerを起動しました: http://127.0.0.1:$PORT"

if command -v tailscale >/dev/null && tailscale status >/dev/null 2>&1; then
  step "Qwen Web UIをTailscale Serveで公開"
  tailscale serve --bg --https="$TAILSCALE_HTTPS_PORT" "http://127.0.0.1:$PORT"
  ok "tailnet内のHTTPS $TAILSCALE_HTTPS_PORT 番で公開しました"
else
  echo "Tailscaleが未接続のため、Web UIのtailnet公開はスキップしました" >&2
fi

echo "状態: ai-mode status"
echo "Qwenへ切替: ai-mode qwen"
echo "ComfyUIへ切替: ai-mode comfy"
echo "ログ: journalctl --user -u qwen38 -f"
if [[ "$QWEN4_INSTALL" == 1 ]]; then
  echo "Qwen4-35B-A3B: Web UIのモデル一覧で $QWEN4_MODEL_NAME を選ぶ（codex -p qwen-local-qwen4）。確かめ方は docs/ubuntu-server.md"
fi
if [[ "$QWEN4_ABLITERATED_INSTALL" == 1 ]]; then
  echo "Qwen4-35B-A3B abliterated: Web UIのモデル一覧で $QWEN4_ABLITERATED_MODEL_NAME を選ぶ（codex -p qwen-local-qwen4-abliterated）。確かめ方は docs/ubuntu-server.md"
fi
