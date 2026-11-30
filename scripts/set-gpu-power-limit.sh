#!/usr/bin/env bash
# 見えている全部の NVIDIA GPU に、電力の上限（GPU_POWER_LIMIT_W ワット）と persistence mode を入れる。
# systemd/gpu-power-limit.service が起動のたびに流す（install-gpu-power-limit-ubuntu.sh が /usr/local/sbin/set-gpu-power-limit として置く）。
# 値は /etc/default/gpu-power-limit（同じインストーラが hosts/ubuntu/<ホスト名>.env から書く）。空・未設定なら何もしない。
#
#   set-gpu-power-limit            # 入れる（root）
#   set-gpu-power-limit --check    # GPU を読み、値が全部の GPU の範囲に入るかだけ確かめる（何も変えない）
#   set-gpu-power-limit --print    # 流す予定のコマンドを出すだけ（nvidia-smi を呼ばない）
#
# 失敗の理由は標準エラーへ 1 行で出す（unit から流すと journal に残る）。終了コード:
#   0 入れた・何もしない  1 nvidia-smi -pm / -pl が失敗  2 値の形が違う・引数が違う  3 GPU が見えない  4 値が範囲の外
# 3 と 4 では何も変えない。-pm が失敗しても -pl は試し、最後に 1 で終わる。
set -euo pipefail

# 試験のときは偽の nvidia-smi を指す
NVIDIA_SMI="${NVIDIA_SMI:-nvidia-smi}"
GPU_POWER_LIMIT_W="${GPU_POWER_LIMIT_W:-}"
QUERY_FIELDS=index,name,power.min_limit,power.max_limit,power.limit
RESULT_FIELDS=index,name,persistence_mode,power.limit

mode=apply
case "${1:-}" in
  "") ;;
  --check) mode=check ;;
  --print) mode=print ;;
  *)
    echo "使い方: set-gpu-power-limit [--check | --print]" >&2
    exit 2
    ;;
esac
if [[ $# -gt 1 ]]; then
  echo "使い方: set-gpu-power-limit [--check | --print]" >&2
  exit 2
fi

if [[ -z "$GPU_POWER_LIMIT_W" ]]; then
  echo "GPU_POWER_LIMIT_W が空なので、GPU の電力の上限は入れません（何もしません）"
  exit 0
fi
# 正の整数（ワット）。4 桁まで（nvidia-smi に渡す前に、明らかに違う値を止める）
if [[ ! "$GPU_POWER_LIMIT_W" =~ ^[1-9][0-9]{0,3}$ ]]; then
  echo "GPU_POWER_LIMIT_W は正の整数（ワット。例 320）にしてください: $GPU_POWER_LIMIT_W" >&2
  exit 2
fi
watts=$GPU_POWER_LIMIT_W

if [[ "$mode" == print ]]; then
  echo "$NVIDIA_SMI --query-gpu=$QUERY_FIELDS --format=csv,noheader,nounits   # GPU を読み、${watts}W が各 GPU の範囲（min〜max）に入るか確かめる"
  echo "$NVIDIA_SMI -pm 1"
  echo "$NVIDIA_SMI -pl $watts"
  echo "$NVIDIA_SMI --query-gpu=$RESULT_FIELDS --format=csv,noheader   # 結果を出す"
  exit 0
fi

# (a) GPU を読む。nvidia-smi がない・失敗・0 台なら何も変えずに失敗
if ! gpus="$("$NVIDIA_SMI" --query-gpu="$QUERY_FIELDS" --format=csv,noheader,nounits 2>&1)"; then
  first_line="$(printf '%s\n' "$gpus" | sed -n '1p')"
  echo "GPU が見えません（nvidia-smi --query-gpu が失敗: ${first_line:-出力なし}）。電力の上限は入れていません" >&2
  exit 3
fi
gpus="$(printf '%s\n' "$gpus" | sed '/^[[:space:]]*$/d')"
if [[ -z "$gpus" ]]; then
  echo "GPU が見えません（nvidia-smi --query-gpu が 0 台）。電力の上限は入れていません" >&2
  exit 3
fi
printf '%s\n' "$gpus"

# (b) どれかの GPU で範囲の外なら、何も変えずに失敗。
#     min・max が数でない（[N/A] など）GPU は確かめを飛ばし、nvidia-smi -pl に任せる
outside="$(printf '%s\n' "$gpus" | awk -F', *' -v w="$watts" '
  function num(s) { return s ~ /^[0-9]+(\.[0-9]+)?$/ }
  {
    index_ = $1; min = $(NF - 2); max = $(NF - 1)
    name = $2
    for (i = 3; i <= NF - 3; i++) name = name ", " $i
    if (num(min) && num(max) && (w + 0 < min + 0 || w + 0 > max + 0)) {
      out = out sep "GPU " index_ " " name " は " min "〜" max "W"
      sep = "、"
    }
  }
  END { printf "%s", out }
')"
if [[ -n "$outside" ]]; then
  echo "電力の上限 ${watts}W は範囲の外です（${outside}）。何も変えていません" >&2
  exit 4
fi
if [[ "$mode" == check ]]; then
  echo "電力の上限 ${watts}W は、見えている全部の GPU の範囲に入っています（min・max が読めない GPU は確かめていません）"
  exit 0
fi

# (c)(d) persistence mode を入れてから上限を入れる。-pm が失敗しても -pl は試す
failed=""
if ! "$NVIDIA_SMI" -pm 1; then
  failed="nvidia-smi -pm 1"
fi
if ! "$NVIDIA_SMI" -pl "$watts"; then
  failed="${failed:+$failed と }nvidia-smi -pl $watts"
fi

# (e) 結果を出す
"$NVIDIA_SMI" --query-gpu="$RESULT_FIELDS" --format=csv,noheader || true
if [[ -n "$failed" ]]; then
  echo "${failed} が失敗しました。上の nvidia-smi の出力を見る" >&2
  exit 1
fi
echo "GPU の電力の上限を ${watts}W にし、persistence mode を入れました"
