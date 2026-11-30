#!/usr/bin/env bash
# 見えている全部の NVIDIA GPU に、電力の上限（GPU_POWER_LIMIT_W ワット）・クロックの上限の固定（GPU_CLOCK_LOCK_MHZ。
# nvidia-smi -lgc <min>,<max>）と persistence mode を入れる。2 つの設定は独立で、片方だけでも両方でもよい。
# systemd/gpu-power-limit.service が起動のたびに流す（install-gpu-power-limit-ubuntu.sh が /usr/local/sbin/set-gpu-power-limit として置く）。
# 値は /etc/default/gpu-power-limit（同じインストーラが hosts/ubuntu/<ホスト名>.env から書く）。どちらも空・未設定なら何もしない。
#
#   set-gpu-power-limit            # 入れる（root）
#   set-gpu-power-limit --check    # GPU を読み、値が全部の GPU の範囲に入るかだけ確かめる（何も変えない）
#   set-gpu-power-limit --print    # 流す予定のコマンドを出すだけ（nvidia-smi を呼ばない）
#
# 失敗の理由は標準エラーへ 1 行で出す（unit から流すと journal に残る）。終了コード:
#   0 入れた・何もしない  1 nvidia-smi -pm / -pl / -lgc のどれかが失敗  2 値の形が違う・引数が違う  3 GPU が見えない  4 値が範囲の外
# 3 では何も変えない。-pm が失敗しても -pl・-lgc は試し、最後に 1 で終わる。
# 2 つの設定は互いを止めない: 片方の値の形が違う・範囲の外でも、もう片方は入れる（電力の上限は保護なので、クロックの値の
# 間違いで巻き添えにしない）。だめだったほうはその設定について何も変えず、最後に失敗で終わる。
# 違う失敗が重なったら、1 があれば 1（unit がやり直す。やり直しは冪等）、なければ 4、なければ 2。
set -euo pipefail

# 試験のときは偽の nvidia-smi を指す
NVIDIA_SMI="${NVIDIA_SMI:-nvidia-smi}"
GPU_POWER_LIMIT_W="${GPU_POWER_LIMIT_W:-}"
GPU_CLOCK_LOCK_MHZ="${GPU_CLOCK_LOCK_MHZ:-}"
QUERY_FIELDS=index,name,power.min_limit,power.max_limit,power.limit
RESULT_FIELDS=index,name,persistence_mode,power.limit
# クロックが設定されているときだけ結果に足す
CLOCK_RESULT_FIELDS=clocks.max.graphics,clocks.gr
SUPPORTED_CLOCKS_ARGS="--query-supported-clocks=gr --format=csv,noheader,nounits"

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

if [[ -z "$GPU_POWER_LIMIT_W" && -z "$GPU_CLOCK_LOCK_MHZ" ]]; then
  echo "GPU_POWER_LIMIT_W が空なので、GPU の電力の上限は入れません（何もしません）"
  exit 0
fi

# 値の形が違う（2）・範囲の外（4）の失敗。入れられるほうは入れてから、最後にこれで終わる
bad_rc=0
note_bad() {
  if [[ "$1" == 4 || "$bad_rc" == 0 ]]; then
    bad_rc=$1
  fi
}

# 入れる設定（形が正しいものだけ true）
power=false
clock=false
if [[ -n "$GPU_POWER_LIMIT_W" ]]; then
  # 正の整数（ワット）。4 桁まで（nvidia-smi に渡す前に、明らかに違う値を止める）
  if [[ "$GPU_POWER_LIMIT_W" =~ ^[1-9][0-9]{0,3}$ ]]; then
    power=true
  else
    echo "GPU_POWER_LIMIT_W は正の整数（ワット。例 320）にしてください: $GPU_POWER_LIMIT_W" >&2
    note_bad 2
  fi
fi
watts=$GPU_POWER_LIMIT_W
clock_min=""
clock_max=""
if [[ -n "$GPU_CLOCK_LOCK_MHZ" ]]; then
  # <min>,<max>（MHz の正の整数 2 つ。5 桁まで。空白なし。min ≤ max）。nvidia-smi が受ける 1 つだけの書き方は受けない
  if [[ "$GPU_CLOCK_LOCK_MHZ" =~ ^([1-9][0-9]{0,4}),([1-9][0-9]{0,4})$ ]] &&
    ((BASH_REMATCH[1] <= BASH_REMATCH[2])); then
    clock=true
    clock_min=${BASH_REMATCH[1]}
    clock_max=${BASH_REMATCH[2]}
  else
    echo "GPU_CLOCK_LOCK_MHZ は <min>,<max>（MHz の正の整数 2 つをカンマで。空白なし。min ≤ max。例 210,1695）にしてください: $GPU_CLOCK_LOCK_MHZ" >&2
    note_bad 2
  fi
fi
clocks="$clock_min,$clock_max"

# 入れられるものが何もなければ、nvidia-smi を呼ばずに終わる
if ! "$power" && ! "$clock"; then
  exit "$bad_rc"
fi

result_fields=$RESULT_FIELDS
if [[ -n "$GPU_CLOCK_LOCK_MHZ" ]]; then
  result_fields="$RESULT_FIELDS,$CLOCK_RESULT_FIELDS"
fi

if [[ "$mode" == print ]]; then
  if "$power"; then
    echo "$NVIDIA_SMI --query-gpu=$QUERY_FIELDS --format=csv,noheader,nounits   # GPU を読み、${watts}W が各 GPU の範囲（min〜max）に入るか確かめる"
  else
    echo "$NVIDIA_SMI --query-gpu=$QUERY_FIELDS --format=csv,noheader,nounits   # GPU を読む"
  fi
  if "$clock"; then
    echo "$NVIDIA_SMI -i <GPU の番号> $SUPPORTED_CLOCKS_ARGS   # GPU ごとに、${clock_min}〜${clock_max} MHz が対応するクロックの範囲（最小〜最大）に入るか確かめる"
  fi
  echo "$NVIDIA_SMI -pm 1"
  if "$power"; then
    echo "$NVIDIA_SMI -pl $watts"
  fi
  if "$clock"; then
    echo "$NVIDIA_SMI -lgc $clocks"
  fi
  echo "$NVIDIA_SMI --query-gpu=$result_fields --format=csv,noheader   # 結果を出す"
  exit "$bad_rc"
fi

# GPU が見えないときの文。電力の上限だけのときは前と同じ文
if "$power" && "$clock"; then
  not_set="電力の上限もクロックの固定も入れていません"
elif "$power"; then
  not_set="電力の上限は入れていません"
else
  not_set="クロックの固定は入れていません"
fi

# (a) GPU を読む。nvidia-smi がない・失敗・0 台なら何も変えずに失敗
if ! gpus="$("$NVIDIA_SMI" --query-gpu="$QUERY_FIELDS" --format=csv,noheader,nounits 2>&1)"; then
  first_line="$(printf '%s\n' "$gpus" | sed -n '1p')"
  echo "GPU が見えません（nvidia-smi --query-gpu が失敗: ${first_line:-出力なし}）。${not_set}" >&2
  exit 3
fi
gpus="$(printf '%s\n' "$gpus" | sed '/^[[:space:]]*$/d')"
if [[ -z "$gpus" ]]; then
  echo "GPU が見えません（nvidia-smi --query-gpu が 0 台）。${not_set}" >&2
  exit 3
fi
printf '%s\n' "$gpus"

# (b) 電力: どれかの GPU で範囲の外なら、電力の上限は入れない。
#     min・max が数でない（[N/A] など）GPU は確かめを飛ばし、nvidia-smi -pl に任せる
if "$power"; then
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
    if "$clock"; then
      echo "電力の上限 ${watts}W は範囲の外です（${outside}）。電力の上限は変えていません" >&2
    else
      echo "電力の上限 ${watts}W は範囲の外です（${outside}）。何も変えていません" >&2
    fi
    power=false
    note_bad 4
  fi
fi

# (b') クロック: GPU ごとに対応するクロックを読み、min と max の両方が最小〜最大に入るか。
#      どれか 1 台でも外なら、クロックはどの GPU にも固定しない。
#      読めない GPU（コマンドが失敗・数の行がない。[N/A] など）は確かめを飛ばし、nvidia-smi -lgc に任せる
if "$clock"; then
  outside=""
  # 「番号<TAB>名前」（名前にカンマがあっても電力の確かめと同じに読む）
  gpu_names="$(printf '%s\n' "$gpus" | awk -F', *' '{
    name = $2
    for (i = 3; i <= NF - 3; i++) name = name ", " $i
    print $1 "\t" name
  }')"
  while IFS=$'\t' read -r gpu_index gpu_name; do
    # shellcheck disable=SC2086 # SUPPORTED_CLOCKS_ARGS は空白で分けて渡す
    if supported="$("$NVIDIA_SMI" -i "$gpu_index" $SUPPORTED_CLOCKS_ARGS 2>&1 </dev/null)"; then
      range="$(printf '%s\n' "$supported" | awk '
        { gsub(/[[:space:]]/, "") }
        /^[0-9]+$/ { v = $0 + 0; if (n == 0 || v < lo) lo = v; if (n == 0 || v > hi) hi = v; n++ }
        END { if (n > 0) print lo, hi }
      ')"
    else
      range=""
    fi
    if [[ -z "$range" ]]; then
      echo "GPU $gpu_index $gpu_name の対応するクロックが読めません。範囲は確かめずに nvidia-smi -lgc に任せます"
      continue
    fi
    lo=${range% *}
    hi=${range#* }
    if ((clock_min < lo || clock_max > hi)); then
      outside="${outside:+$outside、}GPU $gpu_index $gpu_name は ${lo}〜${hi} MHz"
    fi
  done <<<"$gpu_names"
  if [[ -n "$outside" ]]; then
    if "$power"; then
      echo "クロックの上限 ${clock_min}〜${clock_max} MHz は範囲の外です（${outside}）。クロックは固定していません" >&2
    else
      echo "クロックの上限 ${clock_min}〜${clock_max} MHz は範囲の外です（${outside}）。何も変えていません" >&2
    fi
    clock=false
    note_bad 4
  fi
fi

if [[ "$mode" == check ]]; then
  if [[ "$bad_rc" == 0 && -n "$GPU_POWER_LIMIT_W" ]]; then
    echo "電力の上限 ${watts}W は、見えている全部の GPU の範囲に入っています（min・max が読めない GPU は確かめていません）"
  fi
  if [[ "$bad_rc" == 0 && -n "$GPU_CLOCK_LOCK_MHZ" ]]; then
    echo "クロックの上限 ${clock_min}〜${clock_max} MHz は、見えている全部の GPU の対応するクロックの範囲に入っています（読めない GPU は確かめていません）"
  fi
  exit "$bad_rc"
fi

# 入れられるものが残っていなければ（範囲の外）、何も変えずに終わる
if ! "$power" && ! "$clock"; then
  exit "$bad_rc"
fi

# (c)(d) persistence mode を入れてから上限を入れる。-pm が失敗しても -pl・-lgc は試す
#     （persistence mode がないと、GPU を使うプロセスがないあいだにドライバが GPU を手放し、上限・固定が消えうる）
failed=""
if ! "$NVIDIA_SMI" -pm 1; then
  failed="nvidia-smi -pm 1"
fi
if "$power" && ! "$NVIDIA_SMI" -pl "$watts"; then
  failed="${failed:+$failed と }nvidia-smi -pl $watts"
fi
# -i は付けない: 見えている全部の GPU
if "$clock" && ! "$NVIDIA_SMI" -lgc "$clocks"; then
  failed="${failed:+$failed と }nvidia-smi -lgc $clocks"
fi

# (e) 結果を出す
"$NVIDIA_SMI" --query-gpu="$result_fields" --format=csv,noheader || true
if [[ -n "$failed" ]]; then
  echo "${failed} が失敗しました。上の nvidia-smi の出力を見る" >&2
  exit 1
fi
if "$power" && "$clock"; then
  echo "GPU の電力の上限を ${watts}W、クロックの上限を ${clock_min}〜${clock_max} MHz に固定し、persistence mode を入れました"
elif "$power"; then
  echo "GPU の電力の上限を ${watts}W にし、persistence mode を入れました"
else
  echo "GPU のクロックを ${clock_min}〜${clock_max} MHz に固定し、persistence mode を入れました"
fi
exit "$bad_rc"
