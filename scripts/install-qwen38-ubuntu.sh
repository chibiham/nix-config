#!/usr/bin/env bash
# Qwen3.8-27Bの通常版・Uncensored版とQwen3.8-Flash-Nextを取得し、切替可能なuser serviceを構成する。
# ホストの設定で QWEN4_INSTALL=1（chibihamuntu）なら、Qwen4-35B-A3B（UD-Q6_K_XL と mmproj）も取得して
# 同じ Router の preset に足す（issue 11）。0 のホストでは、Qwen4 を足す前と同じ動き（出力・書くファイル・流すコマンド）。
set -euo pipefail

# ホストごとの設定（GPUの割り当て、束ねるunit、取得するモデル、n-cpu-moe）
# shellcheck source=lib/ubuntu-host.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/ubuntu-host.sh"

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

if [[ "$(uname -s)" != "Linux" ]] || ! command -v systemctl >/dev/null; then
  echo "このスクリプトはsystemdを使うLinux専用です" >&2
  exit 1
fi

for command in aria2c llama-server nvidia-smi uv; do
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

# 2 つ目以降の ComfyUI の常駐（COMFY_EXTRA_INSTANCES。install-comfyui-ubuntu.sh が comfyui-<名前>.service を書く）。
# 形が違えば、何も止めないうちに止まる
comfy_extra_list="$(comfy_extra_instances)" || exit 1

# Qwen4-35B-A3B の設定（QWEN4_*）。形が違えば、何も止めない・取らないうちに止まる。
# QWEN4_N_CPU_MOE・QWEN4_MTP_DRAFT_N_MAX は QWEN4_INSTALL=1 のときだけ見る（使わないホストで止めない）
if [[ "$QWEN4_INSTALL" != 0 && "$QWEN4_INSTALL" != 1 ]]; then
  echo "QWEN4_INSTALL は 0 か 1 で書いてください: $QWEN4_INSTALL" >&2
  exit 1
fi
if [[ "$QWEN4_INSTALL" == 1 ]]; then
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
  # build の数が読めなければ、注意を出して進める
  qwen4_llama_server="$HOME/.nix-profile/bin/llama-server"
  [[ -x "$qwen4_llama_server" ]] || qwen4_llama_server="llama-server"
  qwen4_llama_build="$("$qwen4_llama_server" --version 2>&1 | sed -n 's/.*(build \([0-9][0-9]*\).*/\1/p' | head -n 1)" || true
  if [[ -z "$qwen4_llama_build" ]]; then
    warn "llama-server の build を読めませんでした（$qwen4_llama_server --version の「(build <数>」）。Qwen4-35B-A3B には build $QWEN4_MIN_LLAMA_BUILD 以降が要ります。このまま進めます"
  elif ((qwen4_llama_build < QWEN4_MIN_LLAMA_BUILD)); then
    echo "llama-server の build $qwen4_llama_build は Qwen4-35B-A3B には古すぎます（build $QWEN4_MIN_LLAMA_BUILD 以降 = llama.cpp 1.1.1 が要る）" >&2
    echo "先に Home Manager の設定を適用してください: nix run ~/.config/nix-config#home-manager -- switch --flake ~/.config/nix-config#\$USER@$FLAKE_HOST" >&2
    echo "（Qwen4 を入れずに流すなら QWEN4_INSTALL=0）" >&2
    exit 1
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
      cat <<EOF

[$QWEN4_MODEL_NAME]
model = $QWEN4_MODEL_DIR/$QWEN4_MODEL_FILE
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
    fi
  } > "$output"
}
write_presets "$PRESET_FILE" "$FLASH_N_CPU_MOE" "$FLASH_UNCENSORED_N_CPU_MOE"
if [[ -n "$LLM_DUAL_CUDA_DEVICES" ]]; then
  write_presets "$DUAL_PRESET_FILE" "$DUAL_FLASH_N_CPU_MOE" "$DUAL_FLASH_UNCENSORED_N_CPU_MOE"
fi

step "systemd user service"
# --agentはWeb UIの組み込みツール（シェル実行・ファイル編集を含む）を有効にする。
# 公開はtailnet内のみなので許容する。
mkdir -p "$SERVICE_DIR"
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
cat > "$SERVICE_FILE" <<EOF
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
${sleep_idle_line}  --jinja \\
  --agent
Restart=on-failure
RestartSec=5

[Install]
WantedBy=$QWEN_WANTED_BY
EOF

if [[ -n "$LLM_DUAL_CUDA_DEVICES" ]]; then
  # 2枚以上を束ねて1つのモデルを載せる。同じGPUを使うComfyUI・qwen38とは排他（ai-mode llm-dual）。
  # NVLinkがなくPCIe越しなので、層ごとの分割（--split-mode layer）を既定にする。
  # 自動では起動しない（enableしない）。同じポートで待ち受けるので、Tailscale Serveの公開もそのまま使える。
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
  cat > "$DUAL_SERVICE_FILE" <<EOF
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
${sleep_idle_line}  --jinja \\
  --agent
Restart=on-failure
RestartSec=5
EOF
fi

systemctl --user daemon-reload
# Router本体はモデル未ロードならVRAMを使わないので、ComfyUIと同時に動かしてよい。
# ComfyUIのノードがComfyUI側のモデルを退避してからLLMをロードし、生成後にアンロードする。
# 再起動後はComfyUIに連れて起動する（モデルはロードしない）。ai-mode qwenはComfyUIを止めて専有する。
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
