#!/usr/bin/env bash
# GPU の電力の上限（GPU_POWER_LIMIT_W ワット）と persistence mode を、起動のたびに入れる system service を導入する。
# 値はホストの設定（hosts/ubuntu/<ホスト名>.env の GPU_POWER_LIMIT_W）。空なら何も入れない（dekahamuntu）。
# 入れるのは見えている全部の GPU（nvidia-smi -pl を -i なしで流す）。
#
#   install-gpu-power-limit-ubuntu.sh            # 入れる・入れ直す（sudo）
#   install-gpu-power-limit-ubuntu.sh --print    # 置く予定のファイルと流すコマンドを出すだけ（sudo 不要。Linux でなくても動く。何も変えない）
#   install-gpu-power-limit-ubuntu.sh --remove   # 外す（sudo）。いまの上限は nvidia-smi では元へ戻さない
#
# いま GPU が見えない機械（バスから落ちて再起動待ちなど）でも入れられる: unit は enable し、次の起動で入る。
# GPU が見えていて値が範囲の外なら、何も置かずに失敗する。OS とドライバは再起動しない。
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SET_BIN=/usr/local/sbin/set-gpu-power-limit
UNIT_NAME=gpu-power-limit.service
UNIT_FILE=/etc/systemd/system/$UNIT_NAME
DEFAULT_FILE=/etc/default/gpu-power-limit
# いまの GPU を確かめる nvidia-smi の時間の区切り（バスから落ちた GPU で固まることがある）
CHECK_TIMEOUT_S=30

usage() {
  sed -n '6,8p' "$0" | sed 's/^# \{0,1\}//' >&2
  exit 2
}

mode=install
case "${1:-}" in
  "") ;;
  --print) mode=print ;;
  --remove) mode=remove ;;
  *) usage ;;
esac
[[ $# -le 1 ]] || usage

# --print は試験のため Linux でなくても・sudo なしでも動く
if [[ "$mode" != print ]]; then
  if [[ "$(uname -s)" != Linux ]]; then
    echo "このスクリプトはUbuntu専用です（--print だけはどこでも動く）" >&2
    exit 1
  fi
  if [[ $EUID -ne 0 ]]; then
    exec sudo /bin/bash "$(realpath "$0")" "$@"
  fi
fi

# ホストごとの設定（GPU_POWER_LIMIT_W）
# shellcheck source=lib/ubuntu-host.sh
source "$SCRIPT_DIR/lib/ubuntu-host.sh"

render_default() {
  printf '# install-gpu-power-limit-ubuntu.sh が hosts/ubuntu/%s.env から書く\nGPU_POWER_LIMIT_W=%s\n' \
    "$UBUNTU_HOST" "$GPU_POWER_LIMIT_W"
}

not_installing() {
  echo "GPU の電力の上限は入れません（hosts/ubuntu/$UBUNTU_HOST.env の GPU_POWER_LIMIT_W が空）。何も置いていません。"
}

check_value() {
  if [[ ! "$GPU_POWER_LIMIT_W" =~ ^[1-9][0-9]{0,3}$ ]]; then
    echo "GPU_POWER_LIMIT_W は正の整数（ワット。例 320）にしてください: ${GPU_POWER_LIMIT_W}（hosts/ubuntu/$UBUNTU_HOST.env）" >&2
    exit 1
  fi
}

do_print() {
  if [[ -f "$UBUNTU_HOST_FILE" ]]; then
    echo "ホスト: ${UBUNTU_HOST}（hosts/ubuntu/$UBUNTU_HOST.env）"
  else
    echo "ホスト: ${UBUNTU_HOST}（hosts/ubuntu/$UBUNTU_HOST.env はない。既定の値）"
  fi
  if [[ -z "$GPU_POWER_LIMIT_W" ]]; then
    not_installing
    return
  fi
  check_value
  echo "GPU_POWER_LIMIT_W=${GPU_POWER_LIMIT_W}（見えている全部の GPU に入れる）"
  echo
  echo "置くファイル:"
  echo "  $SET_BIN  ← scripts/set-gpu-power-limit.sh"
  echo "  $UNIT_FILE  ← systemd/$UNIT_NAME"
  echo "  $DEFAULT_FILE:"
  render_default | sed 's/^/    /'
  echo
  echo "流すコマンド:"
  echo "  scripts/set-gpu-power-limit.sh --check   # 置く前に、いまの GPU で値が範囲に入るか（範囲の外なら何も置かずに止まる。GPU が見えなければ先へ進む）"
  echo "  systemctl daemon-reload"
  echo "  systemctl enable $UNIT_NAME"
  echo "  systemctl restart $UNIT_NAME   # いま入れる。GPU が見えずに失敗しても enable は済んでいて、次の起動で入る"
  echo
  echo "起動のたびに $UNIT_NAME が流すコマンド（${SET_BIN}）:"
  NVIDIA_SMI=nvidia-smi GPU_POWER_LIMIT_W="$GPU_POWER_LIMIT_W" bash "$SCRIPT_DIR/set-gpu-power-limit.sh" --print | sed 's/^/  /'
}

do_install() {
  if [[ -z "$GPU_POWER_LIMIT_W" ]]; then
    not_installing
    if [[ -f "$UNIT_FILE" ]]; then
      echo "前に入れた $UNIT_NAME が残っています。外すなら $0 --remove"
    fi
    exit 0
  fi
  check_value

  # いまの GPU で範囲を確かめる（終了コードは set-gpu-power-limit.sh の冒頭）。範囲の外なら何も置かない
  local rc=0 gpu_visible=true
  local next_boot="範囲は確かめずに unit を入れます。次の起動で入ります（そのとき範囲の外なら失敗し、journal に残ります）"
  GPU_POWER_LIMIT_W="$GPU_POWER_LIMIT_W" timeout "$CHECK_TIMEOUT_S" bash "$SCRIPT_DIR/set-gpu-power-limit.sh" --check || rc=$?
  case "$rc" in
    0) ;;
    3)
      gpu_visible=false
      echo "いま GPU が見えません（上の理由）。$next_boot"
      ;;
    124)
      gpu_visible=false
      echo "いま nvidia-smi が ${CHECK_TIMEOUT_S} 秒で返りません（GPU が固まっている見込み）。$next_boot"
      ;;
    *)
      echo "電力の上限を入れられません（上の理由）。何も置いていません" >&2
      exit 1
      ;;
  esac

  install -m 0755 "$SCRIPT_DIR/set-gpu-power-limit.sh" "$SET_BIN"
  install -m 0644 "$REPO_DIR/systemd/$UNIT_NAME" "$UNIT_FILE"
  render_default > "$DEFAULT_FILE"
  chmod 0644 "$DEFAULT_FILE"
  systemctl daemon-reload
  systemctl enable "$UNIT_NAME"
  # 再実行のときもすぐ入れる。前に failed になっていれば、やり直しの回数の数えを戻す
  systemctl reset-failed "$UNIT_NAME" 2>/dev/null || true
  echo "$UNIT_NAME を起動します（GPU が固まっていると最長 60 秒待つ）"
  if systemctl restart "$UNIT_NAME"; then
    systemctl --no-pager --full status "$UNIT_NAME" || true
    echo "GPU の電力の上限 ${GPU_POWER_LIMIT_W}W と persistence mode を入れました。今後は起動のたびにも入れます。"
    return
  fi
  systemctl --no-pager --full status "$UNIT_NAME" || true
  if ! "$gpu_visible"; then
    echo "いまは入れられませんでした（GPU が見えない）。unit は enable してあり、次の起動で入ります。"
    echo "起動のあとに journalctl -u $UNIT_NAME -b と nvidia-smi -q -d POWER を見る"
    exit 0
  fi
  echo "GPU は見えていたのに、入れられませんでした。unit は enable してあります。journalctl -u $UNIT_NAME -b を見る" >&2
  exit 1
}

do_remove() {
  if [[ -f "$UNIT_FILE" ]]; then
    systemctl disable --now "$UNIT_NAME" || true
  fi
  rm -f -- "$UNIT_FILE" "$SET_BIN" "$DEFAULT_FILE"
  systemctl daemon-reload
  systemctl reset-failed "$UNIT_NAME" 2>/dev/null || true
  echo "$UNIT_NAME を外しました。次の起動からは電力の上限を入れません。"
  echo "いまの電力の上限と persistence mode はそのままです（nvidia-smi では戻していません）。"
  echo "既定へ戻すなら再起動するか、nvidia-smi -q -d POWER の Default Power Limit の値を sudo nvidia-smi -pl <W> で入れる（persistence mode を切るなら sudo nvidia-smi -pm 0）"
  echo "hosts/ubuntu/$UBUNTU_HOST.env の GPU_POWER_LIMIT_W も空にしておく（configure-ubuntu-hardware.sh の流し直しで戻らないように）"
}

case "$mode" in
  print) do_print ;;
  install) do_install ;;
  remove) do_remove ;;
esac
