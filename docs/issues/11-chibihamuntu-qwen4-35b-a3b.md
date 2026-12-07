---
status: done
created: 2026-12-05
assignee: agent
updated: 2026-12-05
goal:
  - text: llama.cpp(home/linux.nix の llama-cpp-cuda。flake の unstable から来る)が Qwen4 に対応した版(mainline の PR 33626 が入った b12969 以降)になる。nixpkgs の unstable にまだ無ければ、llama.cpp だけを新しい版に上書きする形で入れる(ほかの包みは上げない)。Qwen3.8 の今のモデル(27B・Flash-Next)が新しい版でも読める
    done: true
  - text: install-qwen38-ubuntu.sh(か、それを広げた入れ方)が chibihamuntu に Qwen4-35B-A3B の unsloth の UD-Q6_K_XL(本体と n-gram の表の2つのファイル)と mmproj を固定したリビジョンから取得し、qwen38.service の Router の preset に足す。n-gram の表(engram、per_layer_token_embd)は RAM に置き、VRAM(RTX 3090 24GB)に収まらない分の専門家は n-cpu-moe で RAM に置く。値は見積もりでよく(本体 30.45GB、24GB に KV と作業用の場所を残す)、実機で調べる手順を docs に書く。MTP の投機的デコードは入れるかを実装で決める。dekahamuntu には足さない(ホストの設定で入切できる)
    done: true
  - text: 入れ方・選び方(Router の Web UI と codex の profile)・確かめ方(読み込めて答えが返る。VRAM と RAM の使用量、生成の速さを測る手順)が docs/ubuntu-server.md の Qwen の節に書いてあり、テストと shellcheck が通り、origin の develop に入っている。sudo・実機への反映・モデルの取得(約 52GB)は本人の手順として書き、エージェントは実機に入れない
    done: true
---
# chibihamuntu で Qwen4-35B-A3B(UD-Q6_K_XL)を動かす

## 内容

本人(2026-12-04〜05、原文):「Qwen4 36Bが出たんですが、RTX3090または5060のどちらで、どの量子化モデルを使うのがよさそうか検討してみて欲しい。速度より性能重視はしたいかも」
執事は dekahamuntu の 2 枚(32GB)で UD-Q6_K_XL を勧めたが、本人「Dekahamuntuはわりとart-studioで使うしchibihamuntuで動かしたいかな。。その場合でもramに逃がすことにかわりないよね？最近ちょっと調子いいし。」
執事が chibihamuntu で UD-Q6_K_XL(専門家の約 8GB と n-gram の表 21.8GB を RAM)と答え、「進めて！」

## いまの形(2026-12-05 に執事が調べた)

- 本人の言う「Qwen4 36B」は、2026-12-03 に出た `Qwen/Qwen4-35B-A3B` と見ている(36B という名のものは無い)。MoE(35B、1語ごとに約 3.8B)、画像も読める、1M context、Apache-2.0。20B の n-gram の埋め込み(engram)を RAM か SSD に置ける作り
- unsloth の GGUF(`unsloth/Qwen4-35B-A3B-GGUF`)の UD-Q6_K_XL は、本体 30.45GB と engram の表(Q8_0)21.76GB の 2 ファイル。mmproj は BF16 0.90GB。unsloth の KLD は UD-Q4_K_XL 0.0375、UD-Q6_K_XL 0.0247、UD-Q8_K_XL 0.0171
- KV は、40 層のうち伸びる KV を持つのは 10 層(QSA、KV ヘッド 2、head_dim 256)で、BF16 で約 20KiB/token の見積もり(32k で 1GB 弱。確かめていない)
- llama.cpp の対応は PR 33626(2026-12-03 merge、b12969 から)。engram を別のファイルで読むのは PR 31185。engram を RAM に置くのは `-ot per_layer_token_embd=CPU`(unsloth の手順。確かめていない)。MTP は `--spec-type draft-mtp`
- chibihamuntu の llama.cpp は dekahamuntu と同じく build 11429 前後と見られ(dekahamuntu は 0.6.0 build 11429)、このままでは読めない
- chibihamuntu は RTX 3090 24GB・RAM 64GB。3090 は負荷の立ち上がりで PCIe から落ちる症状がある(2026-11-28〜12-03、Xid 79。本人が付け替えて 3090 のせいと確かめた)。いまは 29 時間落ちずに動いている
- Qwen と LoRA の学習は unit の Conflicts= で排他(今のまま)

## 守ること

- Qwen3.8 の今のモデルと、dekahamuntu の Qwen の形(qwen38-dual など)を壊さない
- sudo・実機への反映・モデルの取得・再起動はしない(本人がする)。確かめはテスト・shellcheck・`nix flake check` か build の評価など、実機に触れないもので
- 秘密は使わない(公開の HF から取る)

## 進め方

(エージェントが書く)

## 作業ログ

- 2026-12-05 14:10 [agent] 調べた: llama.cpp の v1.1.1(b12977、2026-12-04)に PR 33626 の merge(74e7f44)が入っている(GitHub の compare で ahead 8・behind 0)。nixpkgs-unstable の先頭(2026-12-01)は 1.1.0(b12774)でまだ無く、master は 1.1.1。flake.lock の unstable(2026-10-20)は 0.6.0(b11429)。unsloth/Qwen4-35B-A3B-GGUF の revision は 85a51187…、UD-Q6_K_XL は 00001(30,450,999,392 B)と 00002(engram Q8_0、21,760,487,616 B)、mmproj-BF16 は 902,822,144 B。MTP の頭は本体の 1 つ目のファイルに入っている(Q6 は 0.92GB)。方針: llama-cpp だけを overrideAttrs で 1.1.1 に上書き(unstable が 1.1.1 以上になったら自動で外れる)
- 2026-12-05 14:14 [agent] サブエージェント 2 つに渡した(opus・medium): (1) flake.nix で llama-cpp だけを 1.1.1 に上書きし、Mac で build と、重みなしの読み込み(ヘッダだけのスパースファイル)で Qwen3.8 27B・Flash-Next・Qwen4 と Router の API を確かめる (2) install-qwen38-ubuntu.sh に Qwen4(QWEN4_INSTALL、chibihamuntu だけ 1)・テスト・codex の profile・docs。MTP は既定で切(QWEN4_MTP_DRAFT_N_MAX で入れられる)、n-cpu-moe の初めの値は 16(見積もり)
- 2026-12-05 14:41 [agent] llama.cpp 1.1.1 の上書き(nix/llama-cpp-1.1.1.nix、Linux だけ・unstable が 1.1.1 未満のあいだだけ)が届いた。Mac(aarch64-darwin)で同じ上書きを build(ctest 60/60)、ヘッダだけのスパースファイルで Qwen3.8-27B・Flash-Next・Qwen4(MTP つきも)が「model loaded」まで行き、Router の /models・load・unload も ai-mode の読み方のまま。Mac の drv は前と同じ。CUDA 版の build は確かめられていない(評価だけ)。見つかった誤り: インストーラの build 番号の読み方(実際の行は「version: 1.1.1 (build 12977, commit 1579b02)」)→ 直しをサブエージェントに戻した。テストが Mac の本物の tailscale serve を呼んでいた(前からの形)のも見つかり、にせの tailscale を足した
- 2026-12-05 15:04 [agent] 完了条件 0 を済みにした: commit 11e0082。flake.nix の unstableOverlay から nix/llama-cpp-1.1.1.nix(overrideAttrs。Linux だけ・unstable が 1.1.1 未満のあいだだけ)を呼ぶ。flake.lock は動かしていない。確かめ: nix eval で ubuntu-server・dekahamuntu の llama-cpp が 1.1.1(cmakeFlags に GGML_CUDA=TRUE・LLAMA_BUILD_NUMBER=12977、buildInputs に cuda_nvml_dev、src は v1.1.1)、mac-mini は 0.6.0 のままで Mac 2 構成の activationPackage の drv は上書きの前後で同じ、flyctl も同じ。v1.1.1 が PR 33626 の merge(74e7f44)を含むのは GitHub の compare(ahead 8・behind 0)。同じ上書きを aarch64-darwin で build(ctest 60/60)、src・npmDeps のハッシュは --rebuild で通過。「Qwen3.8 が読める」は、その Mac の llama-server 1.1.1 に、HF から取ったヘッダだけのスパースファイル(重みは 0)を CPU で読ませ、Qwen3.8-27B UD-Q4_K_M + mmproj(arch qwen35)と Flash-Next UD-Q3_K_XL 3 分割(n-cpu-moe 38・batch 2048、arch qwen4exp)が「model loaded」まで進むのを見た(Qwen4 UD-Q6_K_XL も)。unit の引数は全部 1.1.1 にあり、Router の /models・load・unload は ai-mode の読み方のまま。確かめていない: x86_64-linux の CUDA 版の build、本物の重みでの読み込みと生成(本人の手順の 3 で確かめる)
- 2026-12-05 15:04 [agent] 完了条件 1 を済みにした: commit 04570ab。install-qwen38-ubuntu.sh に QWEN4_INSTALL(既定 0。chibihamuntu.env だけ 1、dekahamuntu.env は 0 と明記)。1 なら unsloth/Qwen4-35B-A3B-GGUF の revision 85a51187… から UD-Q6_K_XL の 00001・00002 と mmproj-BF16 を aria2c の --checksum(sha256)つきで ~/models/qwen4-35b-a3b に取り、preset に [Qwen4-35B-A3B-UD-Q6_K_XL](override-tensor = per_layer_token_embd=CPU、n-cpu-moe = 16、sampling)を足す。n-cpu-moe 16 は GGUF のヘッダの実寸(専門家 1 層 630.0MiB、GPU 側 19.7〜20.2GiB + 計算用)からの見積もりで、実機で詰める手順を docs に書いた。MTP は既定で切と決めた(QWEN4_MTP_DRAFT_N_MAX で入れられる。理由は docs)。確かめ: tests/test_qwen4_install.py(18 件。取得の URL・checksum、preset の節、範囲の外の値・古い build は何も止めずに止まる、dekahamuntu・設定なしのホストは何も足さない)と、BASE_REPO=origin/develop との比べ(QWEN4_INSTALL=0 の chibihamuntu・dekahamuntu・設定なしは前と同じ、既定の chibihamuntu は Qwen4 の分だけ違う)。preset の鍵は Mac の 1.1.1 の Router で通るのを見た(MTP の 2 つも)
- 2026-12-05 15:04 [agent] 完了条件 2 を済みにした: docs/ubuntu-server.md の Qwen の節に「Qwen4-35B-A3B(chibihamuntu。issue 11)」を足した: 入れ方(本人が流す: git pull → switch → 版の確かめ → Qwen3.8 が読めるか → df → インストーラ)、選び方(Router の Web UI・codex -p qwen-local-qwen4・API)、確かめ方(読み込みと答え、VRAM・RAM・速さの計り方、書き留める表)、n-cpu-moe の詰め方、MTP の試し方、外し方、dekahamuntu。codex の profile は home/common.nix。確かめ: python3 -m unittest discover -s tests が 245 件 OK(BASE_REPO つきでも OK)、shellcheck -x が rc 0、4 構成の nix eval と nix flake check --no-build が通る、nix fmt --check も通る。実機には何も入れていない。変更は agent/11 に commit 済み(11e0082・04570ab)で、origin の develop へは TASK_DONE のあと subako が載せて push する(issue の worktree の決まり)
- 2026-12-05 15:05 [agent] 実装レビュー開始。対象は develop..agent/11 の 2 commit（76a9910・211e6ed）。コード・コミットは変更せず、完了条件と既存 Qwen3.8/dekahamuntu の互換性、取得・Router preset・llama.cpp 上書きを非破壊で確認する。
- 2026-12-05 15:07 [agent] 差分を完了条件と照合。Qwen4 の固定 revision・本体/engram の SHA256 は公開 HF メタデータと一致。新規 18 テストと BASE_REPO 比較を含む ComfyUI/Qwen テスト 32 件（AI_MODE_SCRIPT 未指定の 6 件 skip）が成功。shellcheck は scripts/ から実行して成功。nix eval で Ubuntu 2 機は CUDA つき 1.1.1/b12977・NVML 入力あり、Mac mini は 0.6.0 のまま。現時点で具体的な差し戻し不具合なし。
- 2026-12-05 15:07 [agent] レビュー検証完了。4 構成の activationPackage.drvPath 評価と nix flake check --no-build が成功。同じ上書きの既存 Mac 用 llama-server 1.1.1 を localhost で起こし、既存のヘッダーだけの sparse fixture で Qwen4・Qwen3.8-27B・Flash-Next の /models/load → loaded → /models/unload → unloaded を実際に確認（生成・CUDA・実重みは対象外）。実機反映・モデル取得・コード変更・コミットなし。差し戻す不具合 0 件、残してよい指摘 0 件、REVIEW_OK。
- 2026-12-05 15:08 [agent] 実装レビュー(gpt-6.1-sol)が終わった: 差し戻す不具合 0 件、残してよい指摘 0 件。
- 2026-12-05 15:08 [agent] develop に入れた(2 件、cc736b1)。origin/develop へ push した。worktree を片付けた
- 2026-12-05 15:08 [agent] 完了

## エージェントの結果(2026-12-05 15:08)

実装レビュー(gpt-6.1-sol)

差し戻す不具合 0 件、残してよい指摘 0 件。

## 差し戻す不具合
なし。

## 残してよい指摘
なし。

確認: `develop..agent/11` の 2 commit。Qwen4 テスト 18 件成功、既存互換性テスト 32 件中 26 件成功・6 件 skip。shellcheck、4 構成の activationPackage 評価、`nix flake check --no-build` 成功。

Mac の llama-server 1.1.1 と既存のヘッダーのみの sparse fixture で、Qwen4・Qwen3.8-27B・Flash-Next のロード／アンロードを確認。CUDA ビルド・実重みでの生成・実機のメモリ使用量は未検証。コード変更・コミット・実機反映なし。作業ログ記録済み。

REVIEW_OK

## エージェントの結果(2026-12-05 15:08)

3 つの完了条件を満たし、`agent/11` に 2 つ commit しました(`11e0082`、`04570ab`)。実機には何も入れていません。x86_64-linux の CUDA 版の llama.cpp 1.1.1 はまだどこでも build しておらず、初めて build されるのは chibihamuntu での `home-manager switch` のときです。

## 入れたもの

- **llama.cpp 1.1.1(build 12977)**: `nix/llama-cpp-1.1.1.nix` で llama-cpp だけを上書きし、`flake.lock` は動かしていません。
  - 効くのは Ubuntu 機だけで、dekahamuntu も次の switch で 1.1.1 になります。Mac は 0.6.0 のままで、drv も前と同じです。
  - nixpkgs の unstable が 1.1.1 以上になれば使われなくなるので、そのときファイルと呼び出しを消します。
- **インストーラ**: `install-qwen38-ubuntu.sh` に `QWEN4_INSTALL` を足しました。chibihamuntu の env だけ 1 で、dekahamuntu と設定ファイルのないホストは 0 です。
  - 1 のホストは、固定した revision から本体・n-gram の表・mmproj(約 53GB)を sha256 つきで取り、Router の preset に節を足します。
  - n-gram の表は `override-tensor = per_layer_token_embd=CPU` で RAM(mmap)に置きます。
  - 何も止める前に llama-server の build が 12969 以降かを見て、古ければ止まります。
  - unit は変えておらず、0 のホストの動きは前と同じです。
- **`n-cpu-moe` は 16**: 見積もりの値です。専門家は 1 層 630MiB で、GPU 側は 19.7〜20.2GiB に計算用と CUDA の初期化の分が乗ります。3090 が落ちた経緯があるので控えめにしてあり、実機で詰めると 14〜15 になる見込みです。
- **MTP は既定で切**: 質は変わりませんが VRAM を約 1.2GiB 以上使い、専門家の約 4 割が RAM にある形で速くなるかは計るまで分かりません。`QWEN4_MTP_DRAFT_N_MAX` で入れられます。
- **codex の profile**: `codex -p qwen-local-qwen4` を足しました。
- **docs**: `docs/ubuntu-server.md` の「Qwen4-35B-A3B」に、入れ方・選び方・確かめ方・`n-cpu-moe` の詰め方・MTP の試し方・外し方を書きました。

## 確かめたこと

- **テスト・検査**: テストは 245 件が通り、origin/develop との比べも通りました。shellcheck、4 構成の `nix eval`、`nix flake check --no-build` も通っています。
- **Mac での build**: 同じ上書きの Metal 版を build し、ctest は 60/60 でした。
- **読み込み**: その llama-server に、HF から取ったヘッダだけのファイル(重みは 0、CPU のみ、生成なし)を読ませました。Qwen3.8-27B、Flash-Next、Qwen4(MTP つきも)がどれも「model loaded」まで進みました。
- **Router**: unit の引数は全部 1.1.1 にあり、`/models`・load・unload は `ai-mode` の読み方のまま動きます。preset の鍵も通りました。

本物の重みでの読み込みと生成、VRAM の使用量、速さ、2 枚に分ける形は確かめていません。

## 本人の手順(chibihamuntu)

1. `git pull` して `home-manager switch` を流す。CUDA 版をソースから build するので時間がかかります。
2. `llama-server --version` が `version: 1.1.1 (build 12977, …)` になったのを見る。
3. Qwen3.8 の 27B と Flash-Next が読めて答えるのを確かめる。だめなら前の世代に戻します。
4…
