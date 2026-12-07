---
status: todo
created: 2026-12-07
updated: 2026-12-07
assignee: agent
---
# chibihamuntu の Router に Qwen4-35B-A3B abliterated(SC117 の UD-Q6_K_XL)を足す

## 内容

本人(2026-12-07)「SC117/Qwen4-35B-A3B-abliterated-UD-GGUF でいこう。進めて欲しい」(「qwen4 35bのq6-k-xlのuncensoredのモデルってどこかで公開されているかな」への答えから選んだもの)

## 選んだもの(執事が HF の API で確かめた、2026-12-07)
- リポジトリ: `SC117/Qwen4-35B-A3B-abliterated-UD-GGUF`、revision `d6cec190754f0c03e18b8e20bb48768f55ab6914` に固定。apache-2.0。base は `unsloth/Qwen4-35B-A3B-GGUF`。unsloth の GGUF の 912 テンソルのうち 78(L8–L33)だけを差し替えた abliteration(ヘッダーと型は同じ)
- `UD-Q6_K_XL/Qwen4-35B-A3B-abliterated-UD-Q6_K_XL-00001-of-00002.gguf` 30,450,999,392 バイト sha256 `408243acd4cf5ac1f1c9c41086cd64b32d96560347fd5c5685a4dc554497c53e`
- `UD-Q6_K_XL/Qwen4-35B-A3B-abliterated-UD-Q6_K_XL-00002-of-00002.gguf` 21,760,487,616 バイト sha256 `537fac733dd303202d4d13e517fd27eb0726b4e6452a45ae6540fa5db067ba0e` — **unsloth の `Qwen4-35B-A3B-UD-Q6_K_XL-00002-of-00002.gguf`(n-gram の表)と同じ sha256**
- `mmproj-BF16.gguf` 902,822,144 バイト sha256 `db3ccef7…a70e` — **unsloth の mmproj-BF16 と同じ sha256**
- なので新しく取るのは本体の 00001(30.45GB)だけでよい見込み。00002 と mmproj は、issue 11 で置いた `~/models/qwen4-35b-a3b/` のものを sha256 を確かめてハードリンク(同じファイルシステム)で使う。llama.cpp は分割の 2 つ目を 1 つ目の名前から探すので、00002 は abliterated の名前で置く。chibihamuntu の空きは 778GB

## やること
- `scripts/install-qwen38-ubuntu.sh` に、issue 11 の Qwen4 と並べて 2 つ目の Qwen4(abliterated)を足す。入れるかはホストの env で決める(chibihamuntu だけ 1、ほかは 0。issue 11 の `QWEN4_INSTALL` と同じ形。名前は実装で決める)
- preset の節は Qwen4 の節と同じ値(`n-cpu-moe` は `QWEN4_N_CPU_MOE` を共有するか分けるかは実装で決める。`override-tensor = per_layer_token_embd=CPU`、sampling、MTP の扱いも同じ)。モデル名は Router の一覧で分かるもの(例 `Qwen4-35B-A3B-abliterated-UD-Q6_K_XL`)
- 共通のファイル(00002・mmproj)は取り直さない。無ければ取る。sha256 は必ず確かめる
- codex のプロファイルを足すかは、Qwen3.8 の Uncensored 版の扱いに合わせる
- `docs/ubuntu-server.md` の Qwen4 の節に足す(入れ方・選び方・外し方)

## 守ること
- 実機(chibihamuntu)でスクリプトを流すのは、何が止まるか(ComfyUI・Router・LoRA の学習)を確かめてから。LoRA の学習(lora-train-*)が動いていたら止めずに待つか聞く。本人の Qwen4 の確かめ(issue 11 の n-cpu-moe の調べ)を壊さない
- issue 12 の `--cors-origins` を消さない

## 完了条件
- スクリプトのテストか dry-run で、chibihamuntu の値のとき preset に abliterated の節が入り、ほかのホストでは入らない
- chibihamuntu に abliterated の本体が置かれ、00002・mmproj は取り直さずに使っている(sha256 が上の値と合う)
- Router の `/models` に abliterated のモデルが出て、読み込んで短い問いに答えが返る(VRAM と速さを作業ログに書く)。読み込みのあと Qwen4 の元のモデルも今まで通り読める
