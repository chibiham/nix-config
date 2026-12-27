# chibihamuntu固有のHome Manager設定（flake.nix の "chibiham@ubuntu-server"）
# Intel Core i7-13700KF / RTX 3090 24GB ×1 / DDR4 64GB / Ubuntu 24.04
#
# ほかは home/linux.nix の既定（chibihamuntu の値）のまま。スクリプト側のホストの設定は hosts/ubuntu/chibihamuntu.env。
{
  chibiham.ubuntu = {
    # chibihamuntu だけの参照（credential フィールド）。OPENROUTER_API_KEY は ComfyUI の第三者のノードが OpenRouter を呼ぶのに使う
    # （chibiham-ai #138。comfyui.service には hosts/ubuntu/chibihamuntu.env の COMFY_SECRET_ENV で、この名前だけを渡す）。
    # update-secrets の前に chibihamuntu Vault にアイテムを作っておく。欠けていると op inject が全体で失敗する
    # （update-secrets は一時ファイルに書いてから置き換えるので、前の .env.secrets はそのまま残る）
    opExtraSecrets = [ "OPENROUTER_API_KEY" ];
  };
}
