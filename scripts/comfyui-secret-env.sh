#!/usr/bin/env bash
# comfyui.service（8188 の 1 つ目の常駐）の ExecStartPre が、起動のたびに流す。
# install-comfyui-ubuntu.sh が ~/.local/libexec/comfyui-secret-env として置く（hosts/ubuntu/<ホスト名>.env の COMFY_SECRET_ENV が空でないときだけ）。
#
#   comfyui-secret-env <書き出すファイル> <名前> [<名前> ...]
#
# ~/.secrets/.env.secrets（update-secrets が書く。「export 名前="値"」の行）から、挙げた名前の行だけを読み、
# 「名前=値」の形で <書き出すファイル>（unit では %t/comfyui-secret.env。tmpfs）に書く。unit はそれを EnvironmentFile= で読む。
# ほかのシークレット（CIVITAI_TOKEN・RCLONE_CONFIG_R2_* など）は ComfyUI に渡さない。
#
# - 最初に <書き出すファイル> を空のファイル（0600）に置き換える。前の起動の値は残らない（.env.secrets から消した名前は、次の起動で消える）
# - .env.secrets がない・名前の行がないときは、注意を出して渡さずに 0 で終わる（ComfyUI は起動する。1Password にまだアイテムがないとき）
# - 名前の形が違う（^[A-Za-z_][A-Za-z0-9_]*$ でない）・値に使えない文字がある・行の形が読めないときは、その名前を出して 1 か 2 で終わる。
#   unit は「-」付きで流すので、失敗しても ComfyUI は起動する（そのとき渡すのは、読めたものだけ）
# - 値は標準出力・標準エラーに出さない（journal に残さない）。set -x は使わない
# - 値は systemd の EnvironmentFile が手を加えない文字（英数字と _ . : / + = @ -）だけを受け付ける（API キーはこの中に収まる）。
#   引用符・\・$・%・空白・# などを含む値は、EnvironmentFile が読み替えてしまうので渡さない
#
# 読むファイルは COMFY_SECRETS_FILE で変えられる（試験で、にせのファイルを読ませるため）。
# 終了コード: 0 書いた（渡さなかった名前があっても、それが「ない」だけなら 0）  1 値か行の形が読めない名前があった・書けなかった  2 引数が違う
set -euo pipefail
umask 077

SECRETS_FILE="${COMFY_SECRETS_FILE:-$HOME/.secrets/.env.secrets}"
NAME_RE='^[A-Za-z_][A-Za-z0-9_]*$'
# 「"値"」。値は英数字と _ . : / + = @ - だけ（- は括弧の最後に置く）
VALUE_RE='^"([A-Za-z0-9_.:/+=@-]*)"$'

msg() { printf 'comfyui-secret-env: %s\n' "$1" >&2; }

if (($# < 2)); then
  msg "usage: comfyui-secret-env <書き出すファイル> <名前> [<名前> ...]"
  exit 2
fi
out="$1"
shift
case "$out" in
  /*) ;;
  *)
    msg "書き出すファイルは絶対パスで渡します: ${out}"
    exit 2
    ;;
esac
out_dir="$(dirname "$out")"

# 途中で終わったら、書きかけの一時ファイルを消す
tmp=""
trap '[[ -z "$tmp" ]] || rm -f "$tmp"' EXIT

# まず空にする（mktemp は 0600 で作る。置き換えるので、前のファイルの権限・中身は残らない）
tmp="$(mktemp "$out_dir/.comfyui-secret-env.XXXXXX")" || {
  rm -f "$out"
  msg "${out_dir} に書けません。何も渡しません"
  exit 1
}
mv -f "$tmp" "$out"
tmp=""

for name in "$@"; do
  if [[ ! "$name" =~ $NAME_RE ]]; then
    msg "名前「${name}」は ^[A-Za-z_][A-Za-z0-9_]*\$ の形ではありません。何も渡しません"
    exit 2
  fi
done

if [[ ! -r "$SECRETS_FILE" ]]; then
  msg "${SECRETS_FILE} がない（読めない）ので、何も渡しません（update-secrets を流すと作られます）"
  exit 0
fi

tmp="$(mktemp "$out_dir/.comfyui-secret-env.XXXXXX")"
status=0
passed=""
for name in "$@"; do
  # 同じ名前の行が 2 度あれば、シェルで読んだときと同じく後のほうを使う
  state=missing
  value=""
  while IFS= read -r line || [[ -n "$line" ]]; do
    case "$line" in
      "export $name="*) ;;
      *) continue ;;
    esac
    rest="${line#"export $name="}"
    if [[ "$rest" =~ $VALUE_RE ]]; then
      value="${BASH_REMATCH[1]}"
      state=ok
    else
      value=""
      state=bad
    fi
  done <"$SECRETS_FILE"
  case "$state" in
    ok)
      printf '%s=%s\n' "$name" "$value" >>"$tmp"
      passed+=" $name"
      ;;
    missing)
      msg "${name} は ${SECRETS_FILE} にないので渡しません（1Password にアイテムを作り、update-secrets を流すと入ります）"
      ;;
    bad)
      msg "${name} の値に使えない文字がある（英数字と _ . : / + = @ - だけ）か、行の形（export ${name}=\"…\"）が読めないので渡しません"
      status=1
      ;;
  esac
done
value=""
mv -f "$tmp" "$out"
tmp=""
if [[ -n "$passed" ]]; then
  msg "ComfyUI に渡す変数:${passed}（値は出しません）"
fi
exit "$status"
