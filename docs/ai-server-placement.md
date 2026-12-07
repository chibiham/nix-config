# どのモデルをどちらのマシンで動かすか（叩き台）

状態: 叩き台（2026-11-11）。Flash-Next の実測を足した（2026-11-13）。chibihamuntu の XMP（3,200 MT/s）のあとの計り直しを足した（2026-11-14）。dekahamuntu の Flash-Next の置き方は本人が決めた（2026-11-13。「[決定](#決定)」）。dekahamuntu の MiniMax H3 Image（画像）の実測と、既定の版の決め（エージェント。本人が変えるかもしれない）を足した（2026-11-14）。ほかは決めるのは本人。決まったら「決定」の節に書き、各ホストの設定（`hosts/ubuntu/*.env`、`~/ai` のモデル台帳）に反映する。

本人の案（2026-11-11）: dense の LLM と LoRA 学習は chibihamuntu、画像生成と MoE の LLM は dekahamuntu。

数字の出どころ: **実測**（chibihamuntu の実機・スクリプトのコメントにある計測）、**ファイル**（モデルのファイルの大きさ。VRAM の下限の目安）、**仕様**（メーカーの公表値）、**推測**（確かめていない見積もり）。

## 両マシンの資源

| | chibihamuntu | dekahamuntu |
|---|---|---|
| GPU | RTX 3090 ×1（Ampere、sm_86） | RTX 5060 Ti ×2（Blackwell、sm_120） |
| VRAM | 24GB | 16GB ×2（合計 32GB。1 つのモデルを載せられるのは、束ねなければ 16GB まで） |
| VRAM の帯域（仕様） | 936 GB/s | 448 GB/s ×2（1 枚あたり 3090 の約半分） |
| 低い精度の演算 | FP16/BF16、INT8 | FP16/BF16、INT8、**FP8・FP4（NVFP4）をハードウェアで扱う** |
| GPU の消費電力（仕様） | 350W | 180W ×2 |
| GPU 間 | — | NVLink なし。PCIe 5.0 x8 ×2（実機は 2 枚とも幅 x8・最大 Gen5。負荷時の速さは未確認。[dekahamuntu-setup.md](dekahamuntu-setup.md) の「PCIe の帯域」） |
| CPU | Intel i7-13700KF（24 スレッド） | AMD Ryzen 7 9700X（16 スレッド） |
| RAM | DDR4 64GB（2026-11-14 に XMP を入れて 3,200 MT/s。それまでは 2,666 MT/s） | DDR5 64GB（5,600 MT/s。帯域は DDR4 より広い。推測で 1.5〜2 倍） |
| ディスク | 1.9TB（約 900GB 使用） | 1.9TB（約 580GB 使用。2026-11-13） |

部品・仕様の正は [machines.md](machines.md)。この表は要約。

読み方:

- **dense の LLM の生成**は VRAM の帯域で速さが決まる。1 枚あたりの帯域は 3090 が約 2 倍で、24GB に 27B の Q4 が収まる。dekahamuntu で 27B を動かすには 2 枚に分ける必要があり、PCIe 越しになる。dense は chibihamuntu が向く
- **MoE の LLM**（Qwen3.8-Flash-Next、125B-A6B）はエキスパートの多くを RAM に置いて動かす。RAM の帯域（DDR5）と、GPU に置ける量（束ねて 32GB）が効く。実測では dekahamuntu の方が速かった（1 枚でも。llama.cpp の版は違う。下の「[実測（2026-11-13）](#実測2026-11-13-qwen38-flash-next)」）
- **画像・動画の生成**は 1 枚に収まれば並列に回せる。dekahamuntu は 2 枚あり、FP8・NVFP4 の重み（ComfyUI に既にある）をハードウェアで扱える。16GB を超えるモデルは RAM に逃がすので遅くなる
- **学習**は VRAM の量が効く（1 枚 24GB の方が余裕がある）。chibihamuntu が向く

## chibihamuntu で今動いているもの（2026-11-10 に読んだ）

| もの | 形 | VRAM | RAM | 出どころ |
|---|---|---|---|---|
| ComfyUI | `comfyui.service`（常駐） | 読んだ時点で 6.3GB（GPU 使用率 100%。何を生成していたかは不明） | — | 実測（nvidia-smi） |
| Qwen Router | `qwen38.service`（常駐。モデル未ロードなら 0） | 下表 | 下表 | — |
| art-studio | `art-studio.service`（Node、ComfyUI の出力を取り込む） | 使わない | 小さい | unit を読んだ |
| LoRA 学習 | `lora-charactor.timer`（5 分ごと、anima と sdxl）、`lora-auto*.timer`、`lora-train` の一時 unit | 不明（推測で 12〜20GB） | 不明 | unit を読んだ。VRAM は未計測 |
| Applio | `applio.service`（明示起動） | 不明（推測で 4〜8GB） | — | — |

1 枚を排他で使っている（`ai-mode`、unit の `Conflicts=`）。学習中は ComfyUI・Qwen が止まる。

### LLM（`~/models`、235GB）

| モデル | ファイル | VRAM（chibihamuntu） | 出どころ |
|---|---|---|---|
| Qwen3.8-27B UD-Q4_K_M（dense） | 16GB + mmproj 1GB | 128K ctx・Q8 KV で 24GB に収まる（推測で 21〜23GB） | ファイル。VRAM は推測 |
| Qwen3.8-27B UD-Q4_K_XL / Uncensored Q4_K_M / Heretic-v2 UD-Q4_K_XL | 各 16〜17GB | 同上 | ファイル |
| Qwen3.8-Flash-Next UD-Q3_K_XL（MoE 125B-A6B） | 86GB（3 分割） | 約 22GB（48 層中 38 層のエキスパートを RAM）。prompt 約 480 tok/s、生成 約 21 tok/s。2026-11-13 の計り方では、温まったあとの長い問いで入力 約 409、生成 約 22.7 tok/s。XMP（3,200 MT/s）を入れたあと（2026-11-14）は、0.5.0 で入力 約 467・生成 約 25.1、0.6.0 で入力 約 426・生成 約 25.3 tok/s | 実測（スクリプトのコメント。2026-11-13・14 は下の「実測」） |
| Qwen3.8-Flash-Next-Uncensored i1-IQ3_M | 84GB | 22.6GB（35 層を RAM）。生成 約 22 tok/s | 実測（同） |
| Qwen4-35B-A3B UD-Q6_K_XL（MoE 35B-A3B。issue 11、2026-12-05 に足した） | 53.1GB（本体 30.45GB + n-gram の表 21.76GB + mmproj 0.90GB） | 19.7〜20.2GiB + 計算用・CUDA の初期化（40 層中 16 層の専門家と n-gram の表を RAM、128K ctx・Q8 KV 1700MiB、MTP 切。専門家 1 層 630MiB で、詰めると n-cpu-moe 14〜15 の見込み）。RAM は mmap で約 30.1GiB。速さは計っていない | **見積もり**（大きさは GGUF のヘッダーと Mac で重みなしで読み込ませたログから。[ubuntu-server.md の「Qwen4-35B-A3B」](ubuntu-server.md#qwen4-35b-a3bchibihamuntuissue-11)）。実測はまだ（実機に入れていない） |

Flash-Next（UD-Q3_K_XL）は RAM 64GB に収まる（2026-11-13 の実測）。温まったあとの llama-server の RSS は 45.7GB（うち mmap 43.0GB）で、問いのあいだのディスクの読みは止まる。ディスクを読むのは読み込みと最初の 2 回（合わせて 58.4GB）だけ。ComfyUI のノードから LLM を使うのは 27B だけ。

### ComfyUI のモデル（`~/ComfyUI/models`、約 400GB）

| 種類 | 主なもの | ファイル | 1 枚 16GB に載るか（推測） |
|---|---|---|---|
| SDXL のチェックポイント | rinFeatherfall、waiIllustrious など 13 個 | 各 6.9〜7.1GB | 載る |
| Anima（2.9B / 3.8B） | anima-base、anima38B_11、fnMix など 26 個 | 各 4.2〜8.8GB（+ テキストエンコーダー Qwen3 0.6B） | 載る |
| Qwen-Image 2.1 | int8 7.3GB + Qwen3-VL 8B int8 9.4GB | 合計 約 17GB | ComfyUI がテキストエンコーダーを入れ替えれば載る。同時には載らない |
| MOSS-Image 5B | int8 5.4GB + テキストエンコーダー | 約 10〜15GB | 載る見込み |
| Krea2 turbo | fp8 13.1GB | — | 載る。fp8 は Blackwell の方が向く |
| ACE-Step 1.5 XL（音楽） | 10GB + Qwen 4B 8.4GB | 約 18GB | 入れ替えれば載る |
| MiniMax H3（動画） | int8 21GB + Qwen3-VL 32B NVFP4 15.7GB | 約 37GB | **載らない**。RAM に逃がして遅くなる。3090 でも 24GB を超えている |
| LoRA | 59GB | — | — |

## 割り当ての案

### 案 A（本人の案に沿う。既定にしたもの）

| マシン | 動かすもの | 理由 |
|---|---|---|
| chibihamuntu | Qwen3.8-27B（dense、4 種）、Qwen4-35B-A3B（MoE。本人の決めで dekahamuntu でなくここに置く。issue 11、2026-12-05）、LoRA 学習（anima・sdxl の自動の学習、`lora-train`）、Applio、MiniMax H3（動画） | dense は帯域の広い 1 枚 24GB が速い。学習は VRAM に余裕がいる。MiniMax H3 は 16GB には全く載らない |
| dekahamuntu GPU 0 | ComfyUI（`comfyui.service`、8188。SDXL・Anima・Qwen-Image・MOSS・Krea2・ACE-Step、MiniMax H3 Image の本体）、art-studio | 画像生成を学習と分けられる（chibihamuntu の学習中も絵を作れる）。FP8・NVFP4 をハードウェアで扱える |
| dekahamuntu GPU 1 | Qwen3.8-Flash-Next（MoE、Router）。MiniMax H3 Image のテキストエンコーダーの計算（1 つ目の ComfyUI。重みは RAM。Qwen のモデルが載っているあいだはエンコードが OutOfMemoryError になる）。2 つ目の ComfyUI（`comfyui-gpu1.service`、8189。art-studio が空いているほうへ投げる。下の「[dekahamuntu: GPU ごとの ComfyUI](#dekahamuntu-gpu-ごとの-comfyuiissue-96)」。2026-11-27 日本時間に入れた） | ComfyUI と独立に常駐できる。H3 Image は 2 枚に分けると本体の入れ替えが起きない（下の「[実測（2026-11-14）: MiniMax H3 Image](#実測2026-11-14-minimax-h3-imagedekahamuntu)」）。ComfyUI は 1 つの常駐で 1 度に 1 つの job しか回さないので、2 つ目を立てると GPU 1 の空いている時間に画像を作れる（実測で 1 枚の秒数は変わらず、まとめて作る量は 2 倍） |
| dekahamuntu GPU 0+1 | Flash-Next を束ねて（`ai-mode llm-dual`） | 長い作業で速さが要るとき。2 つの ComfyUI は止まる |

効くこと:

- chibihamuntu の学習（5 分ごとの timer）が、画像生成と LLM を止めなくなる（いまは 1 枚を取り合っている）
- ComfyUI のノードから 27B を呼ぶ使い方（VRAM の受け渡し）は、同じマシンにないとできない。dekahamuntu の ComfyUI から LLM を使うなら、Flash-Next を GPU 1 で呼ぶか、chibihamuntu の 27B を HTTP で呼ぶ形に変える（`~/ai` のノードの変更。要検討）

確かめること（推測の部分）:

1. Flash-Next を GPU 1 枚（16GB）で動かすと chibihamuntu（24GB）より遅くなる見込みだったが、実測（2026-11-13）では 1 枚でも chibihamuntu より速く、束ねるとさらに速い（下の「実測」。llama.cpp の版は違う）
2. ComfyUI の主なワークフローが 16GB で回るか（Qwen-Image・ACE-Step はテキストエンコーダーの入れ替えで遅くなる）
3. dekahamuntu の n-cpu-moe: 詰めた（2026-11-13、`--tensor-split 39,10`）。UD-Q3_K_XL は 1 枚 45・束ね 33、Uncensored 版は 1 枚 42・束ね 31

### 案 B（LLM を chibihamuntu に寄せる）

- chibihamuntu: LLM すべて（27B・Flash-Next）、Applio
- dekahamuntu: ComfyUI（GPU 0）、LoRA 学習（GPU 1。SDXL と Anima の LoRA は 16GB に収まる見込み、推測）

Flash-Next が dekahamuntu で遅かったときの案。学習を dekahamuntu に移すには `~/ai/scripts/lora-train` と `lora-charactor` の `Conflicts=` を GPU ごとに分ける変更が要る。

### 案 C（dekahamuntu を画像だけの 2 本立てにする）

- dekahamuntu: ComfyUI を 2 つ（GPU ごとに 1 つ。ポートを分ける）で並列に生成
- chibihamuntu: LLM と学習（いまの形から ComfyUI を外す）

大量に画像を作る使い方（データセットづくりなど）向け。ComfyUI を 2 つ動かす形は、issue 96（chibiham-ai）で `install-comfyui-ubuntu.sh` に足した（`COMFY_EXTRA_INSTANCES`）。ただし LLM は chibihamuntu に移さず、GPU 1 に Qwen と 2 つ目の ComfyUI を同居させる形にした（下の「[dekahamuntu: GPU ごとの ComfyUI](#dekahamuntu-gpu-ごとの-comfyuiissue-96)」）。

## 実測（2026-11-13）: Qwen3.8-Flash-Next

chibihamuntu（3090 1 枚）、dekahamuntu の 1 枚、dekahamuntu の 2 枚束ねで、同じモデル・同じ問いの速さを計った。

### 計り方

- モデル: `unsloth/Qwen3.8-Flash-Next-GGUF` の UD-Q3_K_XL（revision 38bb39ee…、3 分割）と `mmproj-BF16.gguf`。dekahamuntu へは `install-qwen38-ubuntu.sh` の `download_model` と同じ取り方（aria2c、同じ revision・名前）でこの 2 つだけを取った（約 87GB を約 3 分 50 秒、約 490MiB/s）。Uncensored 版（i1-IQ3_M、約 89.5GB）はあとで取って詰めた（下の「[Uncensored 版の詰めと速さ](#uncensored-版の詰めと速さdekahamuntu)」）。この表の計測は `install-qwen38-ubuntu.sh` を流す前（流したのはこのあと。下の「[入れた unit での確かめ](#入れた-unit-での確かめdekahamuntu)」）
- llama-server を一時の user unit（systemd-run）で、`qwen38.service` と同じ引数で立てた: `--ctx-size 131072 --n-gpu-layers 99 --flash-attn on --cache-type-k q8_0 --cache-type-v q8_0 --parallel 1 --jinja --batch-size 2048 --ubatch-size 2048 --mmproj …`。Router（`--models-preset`）と `--agent` は使わず、モデル 1 つを直に指定した
- 束ねは `CUDA_VISIBLE_DEVICES=0,1 --split-mode layer --tensor-split <値>`、1 枚は `CUDA_VISIBLE_DEVICES=1`（どちらも `CUDA_DEVICE_ORDER=PCI_BUS_ID`）
- 問い: `/v1/chat/completions`、temperature 0、max_tokens 512、cache_prompt false。短い問い = 入力 83 トークン、長い問い = 入力 3,939 トークン（`docs/ubuntu-server.md` の先頭 9,000 字の解説を頼む）。どの回も 512 トークンを出し切った（finish=length）
- 順: 読み込み → 短い問い 1 回（読み込み直後）→ 長い問い 1 回 → 長い問い 3 回（温まったあと）→ 短い問い 3 回。各段の前後に、llama-server の RSS（/proc/PID/status）、major page fault、プロセスのディスクの読み（/proc/PID/io の read_bytes）、free -m、swap、VRAM を記録した
- llama.cpp の版は 2 台で違う: chibihamuntu 0.5.0（build 11146）、dekahamuntu 0.6.0（build 11429）。そろえていない（switch をしない決まり）。速さの差には版の差も混ざる
- dekahamuntu の読み込み時間は、取得した直後でファイルがページキャッシュに載った状態の値。冷えた状態（ページキャッシュを捨てる）は sudo が要るので計っていない。chibihamuntu の読み込みはディスクから 42.6GB を読んだ

### 結果

| | chibihamuntu（3090 24GB） | dekahamuntu 1 枚（GPU 1、ComfyUI はアイドルで同居） | dekahamuntu 2 枚束ね（ComfyUI は止める） |
|---|---|---|---|
| llama.cpp | 0.5.0 | 0.6.0 | 0.6.0 |
| n-cpu-moe（48 層中、エキスパートを RAM に置く層数） | 38（今の設定） | 45 | 33（tensor-split 39,10） |
| 長い問い・温まったあと 入力 tok/s（3 回） | 409.4 / 408.4 / 409.0 | 437.6 / 440.2 / 440.2 | 504.0 / 518.7 / 518.8 |
| 長い問い・温まったあと 生成 tok/s（3 回） | 22.77 / 22.67 / 22.60 | 25.66 / 25.62 / 25.61 | 28.97 / 28.97 / 28.91 |
| 短い問い・温まったあと 入力 tok/s（3 回。83 トークンしかないので目安） | 34.1 / 38.6 / 38.7 | 50.2 / 52.5 / 52.6 | 61.4 / 67.4 / 67.5 |
| 短い問い・温まったあと 生成 tok/s（3 回） | 23.51 / 23.90 / 23.39 | 25.36 / 26.11 / 26.15 | 28.60 / 29.58 / 29.46 |
| 読み込み直後の 1 回目（短い問い）入力 / 生成 | 2.82 / 13.78 | 11.1 / 20.87 | 12.4 / 23.77 |
| 最初の長い問い 入力 / 生成 | 117.7 / 21.64 | 221.8 / 24.94 | 256.0 / 27.58 |
| 読み込み（起動から /health が 200 まで） | 125.0 秒（ディスクから 42.6GB） | 3.1 秒（ページキャッシュに載った状態。ディスクから 0.2GB） | 3.4 秒（同じ。ほかの回は 4〜10 秒） |
| VRAM（計測のあと） | 23,602 / 24,576MiB（空き 974） | GPU 1: 14,822 / 16,311MiB（空き 1,489）。GPU 0 は ComfyUI の 138MiB だけ | GPU 0: 15,440、GPU 1: 14,834 / 各 16,311MiB（空き 871 / 1,477） |
| llama-server の RSS（うちファイル由来 = mmap） | 45.7GB（43.0GB） | 54.5GB（51.8GB） | 41.2GB（38.4GB） |
| free -m（計測のあと）used / buff/cache / available（total） | 4,987 / 60,128 / 59,119（64,106） | 6,029 / 56,232 / 55,376（61,405） | 5,619 / 56,776 / 55,785（61,405） |
| swap の使用 | 27MB（前から 19MB） | 172MB（前から 122MB） | 0 |
| 温まったあとの長い問い 3 回のあいだのディスクの読み / major fault | +1MB / +17 | +1MB / +49 | +93MB / +302 |
| 温まるまで（読み込み＋最初の 2 回）のディスクの読み | 58.4GB | 11.2GB（ページキャッシュに載った状態から） | 10.5GB（同じ） |
| 計測中の GPU の温度の最大 | 51℃ | 41℃（GPU 1） | 51℃ / 34℃ |

比（長い問い・温まったあとの中央の値）:

- 生成: 3090 の 22.67 に対して、1 枚 25.62（+13%）、束ね 28.97（+28%）
- 入力: 409.0 に対して、440.2（+8%）、518.7（+27%）
- 束ねは 1 枚より生成 +13%、入力 +18%

### 計り直し（2026-11-14、XMP 3200）: chibihamuntu

2026-11-13 の計測のあと、chibihamuntu では 2 つが変わった: 本人が BIOS で XMP を入れてメモリが 3,200 MT/s で動くようになった（前は 2,666 MT/s。[machines.md](machines.md)）。home-manager switch で llama.cpp が 0.6.0（build 11429。dekahamuntu と同じ版）になった。この 2 つを分けて計った。

- 計り方は上と同じ（同じ問いの JSON、同じ引数、n-cpu-moe 38、同じ順）。違うのは、一時の unit をポート 8091 に立てたことだけ。Router（`qwen38.service`、8080）は動かしたままで、モデルは載せなかった
- 0.5.0 は、前の世代に残っているバイナリ（`/nix/store/winx1dpm4w24mwh7av15ygdr4fsc3dpy-home-manager-generation/home-path/bin/llama-server`、0.5.0 build 11146）で計った。前回との差はメモリの速さだけになる
- 長い問いは前回と同じ JSON を使い、入力は前回と同じ 3,939 トークンだった。どの回も 512 トークンを出し切った（finish=length）。出力の文面は版ごとに毎回同じで、壊れていなかった
- 再起動（09:02 UTC）の直後に計ったので、0.5.0 の読み込みはページキャッシュが空の状態でディスクから読んだ。0.6.0 は 0.5.0 のすぐあとに計ったので、ファイルはページキャッシュに載っていた。0.6.0 の読み込み時間と、読み込み直後の値は比べられない
- 0.5.0 の 1 巡目の 09:11:58〜09:13:08 UTC に、chibihamuntu から dekahamuntu へ LoRA を rsync で送っていた（2.9GB、nice 15・ionice・40MB/s。本人の依頼による別の作業）。重なった 3 回（最初の長い問い 130.9 / 22.21、温まったあとの長い問いの 1 回目 461.7 / 22.03、2 回目 208.0 / 24.43）は使わない。温まったあとの長い問い 3 回と短い問い 3 回は、同じプロセスのまま計り直した（09:15〜09:18 UTC）。下の表の 0.5.0 の値は計り直しのもの。1 巡目のうち重ならなかった回（長い問いの 3 回目 466.7 / 25.37、短い問い 3 回 24.19 / 25.91 / 25.57）も、計り直しの値と合う
- 計測は 09:08〜09:22 UTC。各段でカーネルのログ（`journalctl -k -b` の mce・hardware error・segfault）を見て、どれも 0 件だった。llama-server も落ちなかった

| | 前回（0.5.0、2,666 MT/s。2026-11-13） | 0.5.0、3,200 MT/s | 0.6.0、3,200 MT/s |
|---|---|---|---|
| 長い問い・温まったあと 入力 tok/s（3 回） | 409.4 / 408.4 / 409.0 | 467.2 / 466.9 / 466.2 | 426.3 / 426.3 / 426.7 |
| 長い問い・温まったあと 生成 tok/s（3 回） | 22.77 / 22.67 / 22.60 | 25.31 / 25.08 / 24.73 | 25.30 / 24.99 / 25.25 |
| 短い問い・温まったあと 入力 tok/s（3 回。目安） | 34.1 / 38.6 / 38.7 | 45.3 / 45.0 / 45.2 | 44.6 / 45.0 / 44.9 |
| 短い問い・温まったあと 生成 tok/s（3 回） | 23.51 / 23.90 / 23.39 | 25.36 / 25.84 / 25.38 | 25.55 / 25.74 / 24.83 |
| 読み込み直後の 1 回目（短い問い）入力 / 生成 | 2.82 / 13.78 | 2.9 / 14.41 | 38.7 / 26.41（ページキャッシュに載った状態。比べられない） |
| 最初の長い問い 入力 / 生成 | 117.7 / 21.64 | 130.9 / 22.21（rsync と重なった。参考） | 389.9 / 25.00（同じく比べられない） |
| 読み込み（起動から /health が 200 まで） | 125.0 秒（ディスクから 42.6GB） | 122.9 秒（ディスクから 42.5GB） | 5.2 秒（ページキャッシュから。ディスクの読み 0.9GB） |
| VRAM（計測のあと） | 23,602 / 24,576MiB（空き 974） | 23,602MiB（空き 974） | 22,348MiB（空き 2,228） |
| llama-server の RSS（うちファイル由来 = mmap） | 45.7GB（43.0GB） | 46.7GB（44.1GB） | 46.7GB（44.1GB） |
| free -m（計測のあと）used / buff/cache / available | 4,987 / 60,128 / 59,119 | 4,693 / 60,151 / 59,413 | 4,605 / 60,038 / 59,501 |
| swap の使用 | 27MB | 0 | 0 |
| 温まったあとの長い問い 3 回のあいだのディスクの読み / major fault | +1MB / +17 | 0 / 0 | 0 / 0 |
| 温まるまで（読み込み＋最初の 2 回）のディスクの読み | 58.4GB | 58.3GB | 1.1GB（ページキャッシュに載った状態から） |
| 計測中の GPU の温度の最大 | 51℃ | 51℃ | 50℃ |

比（長い問い・温まったあとの中央の値）:

- XMP の効果（0.5.0 のまま 2,666 → 3,200）: 生成 22.67 → 25.08（+10.6%）、入力 409.0 → 466.9（+14.2%）。短い問いの生成は 23.51 → 25.38（+8.0%）
- 版の差（3,200 のまま 0.5.0 → 0.6.0）: 生成 25.08 → 25.25（+0.7%。ほぼ同じ）、入力 466.9 → 426.3（−8.7%）。0.6.0 は VRAM を約 1.25GB 少なく使う
- 両方を合わせて（前回 → 0.6.0、3,200）: 生成 +11.4%、入力 +4.2%
- dekahamuntu（0.6.0）と比べると: 生成は 1 枚（25.62）とほぼ同じ（−1.4%）で、束ね（28.97）より 13% 遅い。入力は 1 枚（440.2）より 3% 遅く、束ね（518.7）より 18% 遅い

見立てとの照らし合わせ:

- 「chibihamuntu はメモリの帯域で頭打ちで、3,200 にすると生成が最大 +20%（約 27 tok/s）」という見立て（3,200 / 2,666 = 1.20）に対して、生成は +10.6%（約 25.1 tok/s）だった。メモリの帯域は効いたが、上限の +20% の約半分にとどまった。生成の時間のうち、メモリの帯域で決まる部分は半分ほどで、残り（GPU 側の層、CPU の計算、同期など）は帯域では縮まない、と読める（内訳は計っていない）
- 0.6.0 の入力が 0.5.0 より遅い理由は調べていない

### chibihamuntu では RAM に収まっていたか、ディスクも使っていたか

- 収まっている。温まったあとは RSS 45.7GB（うち mmap のファイル 43.0GB）で、RAM 64GB の中。swap は 27MB。温まったあとの長い問い 3 回のあいだのディスクの読みは +1MB で、読みは止まる
- ディスクを読むのは読み込み（42.6GB）と最初の 2 回（さらに 15.8GB）だけ。ファイルは約 87GB あるが、約 22GB ぶんは VRAM へ行き、残りのうち実際に触るのが約 43GB
- ページキャッシュの載り具合（mincore で見た。計測のあと）: chibihamuntu は 2 つ目の分割（46.6GiB）が 18.8GiB（40%。ファイルの前半はほぼ載っていない）、3 つ目（37.2GiB）は 100%。dekahamuntu（束ねのあと）は 2 つ目 18.0GiB（38%。同じく前半が載っていない）、3 つ目 34.5GiB（92%）
- 2 つ目の前半の約 28GiB は n-gram 埋め込み（mmap のまま、1 トークンあたり数行しか読まない）にあたる見込み（テンソルの並びは確かめていない）

### 1 枚で ComfyUI と同居できるか（RAM の圧をまねた試し）

- ComfyUI がアイドル（RAM 約 1.4GB）なら収まる（上の表）。ただし RAM の残りは約 5GB（used 6.0GB ＋ mmap 51.8GB / 61.4GB）
- ComfyUI がモデルを RAM に持った状態は、本番のキューに生成を投げない決まりなので作っていない。代わりに、別のプロセスで RAM を確保してまねた（1 枚、n-cpu-moe 45 のまま）:
  - 16GB を確保: 直後の長い問いは 入力 70.4 / 生成 18.53、2 回目 204.8 / 25.21、3 回目 435.5 / 25.72。この 3 回でディスクを 36.5GB 読み直した。カーネルが確保したプロセスの側を swap（8GB を使い切り）に追い出して、元の速さに戻った（アイドルなメモリなので追い出せた。使っている最中の ComfyUI のモデルならこうは戻らない）
  - 24GB を確保（swap が埋まり、RAM に残ったのは約 19.5GB）: 長い問い 3 回が 入力 69.8 / 72.2 / 84.5、生成 16.69 / 18.96 / 17.44。3 回でディスクを 99.2GB 読んだ（1 回あたり約 33GB）。major fault +338,000。短い問いは 16.3 / 18.86 → 38.6 / 25.46
- つまり、同じ機械でほかに 16〜20GB の RAM を使われると、モデルのページキャッシュが追い出され、問いのたびに SSD を数十 GB 読み直して、生成が 17〜19 tok/s、入力が 70〜85 tok/s に落ちる
- この試しのあと、dekahamuntu の swap に約 950MB が残った（ほかのプロセスのページ。害はないが、試しの前は 0）
- この値は「ComfyUI が RAM を 16〜24GB 使う場合」のものとして残す。実際に ComfyUI で画像を作りながら計った値は「[ComfyUI で画像を作りながらの同居](#comfyui-で画像を作りながらの同居dekahamuntu2026-11-14)」（Anima・Qwen-Image 2.1 では ComfyUI の RAM は 1〜3GB で、この読み直しは起きなかった）

### n-cpu-moe と層の分け方の詰め（dekahamuntu、llama.cpp 0.6.0）

VRAM は読み込み直後の MiB（GPU 0 / GPU 1）。

| 形 | n-cpu-moe @ tensor-split | 結果 |
|---|---|---|
| 束ね | 33 @ 1,1（今までの `LLM_DUAL_TENSOR_SPLIT`） | 読み込めない。層を半分ずつ分けると、エキスパートを GPU に置く後ろの 15 層が全部 GPU 1 に寄り、19.1GB を確保しようとして落ちる（`--n-cpu-moe N` は前から N 層のエキスパートを RAM に置くので、重い層は後ろに固まる） |
| 束ね | 33 @ 40,9 | GPU 0 に mmproj（865MiB）が入らず落ちる |
| 束ね | 38 @ 43,6 | 14,732 / 9,920（長い問いの 1 回目 159.9 / 26.21） |
| 束ね | 38 @ 41,8 | 12,434 / 12,216 |
| 束ね | 34 @ 39,10 | 14,222 / 14,678。温まったあと 入力 494.8〜510.6、生成 28.66〜28.68。計測のあと 14,378 / 14,834（空き 1,933 / 1,477） |
| 束ね | **33 @ 39,10**（採用） | 15,284 / 14,678。計測のあと 15,440 / 14,834（空き 871 / 1,477）。上の表の値 |
| 1 枚 | 43（今までの推測値） | mmproj が入らず落ちる |
| 1 枚 | 46 | 13,604 |
| 1 枚 | **45**（採用） | 14,666。計測のあと 14,822（空き 1,489） |
| 1 枚 | 44 | 計算で 15,728（空き約 0.4GB）。流していない |
| Uncensored 版・束ね | 30 @ 39,10 | GPU 0 に mmproj（862MiB）が入らず落ちる |
| Uncensored 版・束ね | **31 @ 39,10**（採用） | 15,298 / 13,014。計測のあと 15,454 / 13,170（空き 857 / 3,141） |
| Uncensored 版・1 枚 | 41 | 15,508（空き 803。計測のあとは約 650 の見込みで、きつい） |
| Uncensored 版・1 枚 | **42**（採用） | 14,370。計測のあと 14,526（空き 1,785） |

- エキスパート 1 層ぶんは約 1,062MiB、層を 1 つ GPU の間で動かすと約 1,148MiB。束ねの 33 と 34 の速さの差は約 1%
- Uncensored 版のエキスパート 1 層ぶんは約 1,138MiB
- 採用した値は `hosts/ubuntu/dekahamuntu.env`（`QWEN_FLASH_N_CPU_MOE=45`、`QWEN_FLASH_UNCENSORED_N_CPU_MOE=42`、`QWEN_DUAL_FLASH_N_CPU_MOE=33`、`QWEN_DUAL_FLASH_UNCENSORED_N_CPU_MOE=31`、`LLM_DUAL_TENSOR_SPLIT=39,10`）。tensor-split は unit の引数で、Router の全部のモデルに同じ値が効く。UD-Q3_K_XL に合わせた 39,10 では、Uncensored 版の束ねで GPU 1 に約 3.1GB 余る（使い切るにはモデルごとの tensor-split が要る。スクリプトは変えていない）

### Uncensored 版の詰めと速さ（dekahamuntu）

- モデル: mradermacher の Qwen3.8-Flash-Next-Uncensored i1-IQ3_M（約 89.5GB）と `Qwen3.8-Flash-Next-Uncensored.mmproj-f16.gguf`。`install-qwen38-ubuntu.sh` の `download_model` と同じ取り方で取った（約 473MiB/s）。ファイルの大きさは chibihamuntu と同じ（sha256 は照らしていない）
- 計り方は上と同じ（llama.cpp 0.6.0、qwen38.service と同じ引数、同じ問い）。1 枚は GPU 1 で、ComfyUI は動かしたまま。束ねのあいだは ComfyUI を止めた（15:04:52〜15:07:37 UTC。キューが空で、art-studio に running のループがないのを確かめてから。戻して `/system_stats` 200）

| | 1 枚（GPU 1）、n-cpu-moe 42 | 束ね、n-cpu-moe 31 @ 39,10 |
|---|---|---|
| 長い問い・温まったあと 入力 tok/s | 452.1 / 477.3 / 476.9 | 554.5 / 560.7 |
| 長い問い・温まったあと 生成 tok/s | 29.37 / 29.44 / 29.42 | 33.82 / 33.95 |
| 最初の長い問い 入力 / 生成 | 88.8 / 26.67 | 160.1 / 32.29 |
| 短い問い 入力 / 生成 | 40.9 / 27.03 → 53.4 / 29.91 | 62.8 / 33.05 → 66.4 / 34.37 |
| VRAM（計測のあと） | GPU 1: 14,526MiB（空き 1,785） | 15,454 / 13,170MiB（空き 857 / 3,141） |
| llama-server の RSS（うち mmap） | 48.7GB（46.3GB） | 37.6GB（35.1GB） |

- UD-Q3_K_XL（1 枚 25.6、束ね 29.0）より生成が速い。RAM も少ない

### 入れた unit での確かめ（dekahamuntu）

`install-qwen38-ubuntu.sh` を流したあと（2026-11-13）、Router（`qwen38.service`、GPU 1、`--models-max 1`）経由で計った。ComfyUI はアイドルで、モデルを載せていなかった（ComfyUI の cgroup のメモリは約 85〜140MB）。

| | UD-Q3_K_XL | Uncensored 版 |
|---|---|---|
| 最初の短い問い 入力 / 生成 | 7.8 / 19.54 | 3.4 / 15.57 |
| 長い問い 入力 / 生成（1 回目 → 2 回目 → 3 回目） | 170.4 / 24.59 → 426.6 / 25.67 → 444.4 / 25.69 | 186.7 / 28.08 → 476.0 / 29.35 → 476.0 / 29.28 |
| VRAM | GPU 1: 14,822MiB。GPU 0 は ComfyUI の 138MiB だけ | GPU 1: 14,526MiB |
| llama-server の RSS（うち mmap） | 52.0GB（50.4GB） | 47.5GB（45.5GB） |
| free -m used / buff/cache / available | 4,348 / 56,781 / 57,057 | 4,477 / 57,602 / 56,928 |

- モデル未ロードのとき、GPU 1 の VRAM は 4MiB。Uncensored 版への切り替えで UD-Q3_K_XL は自動でアンロードされた
- swap は 1,474MB（前の試しの名残を含む）
- `ai-mode llm-dual`（15:14 UTC）で qwen38 と ComfyUI が止まり、qwen38-dual が起動した。長い問いは UD-Q3_K_XL 125.7 / 27.26 → 502.9 / 29.13、Uncensored 版 102.0 / 31.06 → 550.5 / 33.87。VRAM は Uncensored 版で 15,454 / 13,170MiB。`ai-mode split` で戻した（15:17:37 UTC に ComfyUI の `/system_stats` 200。qwen38 は active、qwen38-dual は inactive。モデルは 2 つとも unloaded）
- そのあいだ ComfyUI は `/system_stats` 200 のまま、fan2go は active、`case-fan-gpu-temp.status` は ok

### ComfyUI で画像を作りながらの同居（dekahamuntu、2026-11-14）

本人の依頼（2026-11-14、原文）:

> comfyで適当に画像生成を1枚ずつループして生成してけさいそくしてみて

（「けさいそく」は「計測」と読んだ。）GPU 0 = ComfyUI、GPU 1 = Flash-Next の Router を常駐させた形で、本番の ComfyUI に 1 枚ずつ続けて生成を投げながら、Flash-Next の速さを計った。前は ComfyUI がアイドルの状態と、RAM の確保でまねた試ししか計れていなかった。計ったのは 2026-11-13 15:42〜16:18 UTC（日本時間 11-14 の 0:42〜1:18）。

計り方:

- 画像: Mac の画像生成の skill（anima-imagegen・qwen-image）が作るワークフローを dry-run で取り出し、dekahamuntu の中から ComfyUI の `/prompt` に 1 枚ずつ続けて投げた（1 枚終わったら次。seed は毎回変える）。出力は PreviewImage なので、ComfyUI の output（inbox）にも art-studio にも残らない
  - Anima: `anima/anima-base-v1.0`、832×1216、30 steps、er_sde / simple、cfg 4、テキストエンコーダー qwen_3_06b
  - Qwen-Image 2.1: `qwen_image_2.1_int8_convrot`、1024×1024、25 steps、euler / simple、cfg 1、テキストエンコーダー qwen3vl_8b_int8。指示文を毎回変えて、テキストエンコーダーが毎回動く形にした（同じ指示文のままだと 1 枚 16.6 秒、変えると 17.2 秒）
- LLM: 常駐の `qwen38.service`（Router、GPU 1）。問い・引数・順は上と同じ（読み込み直後の短い問い 1 回 → 長い問い 1 回 → 長い問い 3 回 → 短い問い 3 回。temperature 0、max_tokens 512、cache_prompt false）
- 始める前に、ComfyUI のキューが空で art-studio に running のループがないのを確かめた。画像のループは、ほかの生成がキューに入るか art-studio のループが始まったら止まる作りにした（起きなかった）
- 温度・ファン・RAM は 10 秒おきに 218 回記録した

画像の 1 枚あたりの秒数:

| | 画像だけ（LLM は未ロード） | 同居 UD-Q3_K_XL | 同居 Uncensored 版 |
|---|---|---|---|
| Anima（832×1216、30 steps） | 25.1〜25.2（1 枚目は 29.4） | 25.3〜25.6 | 25.4〜25.6 |
| Qwen-Image 2.1（1024×1024、25 steps、指示文を毎回変える） | 17.2（1 枚目は 17.7） | 17.2〜17.6（1 回だけ 18.1） | 17.3〜17.6 |

LLM の速さ（長い問い・温まったあとの 3 回。tok/s。単独は「[入れた unit での確かめ](#入れた-unit-での確かめdekahamuntu)」の 2 回目・3 回目で、ComfyUI はアイドル）:

| | 単独 | Anima のループと同居 | Qwen-Image のループと同居 |
|---|---|---|---|
| UD-Q3_K_XL（n-cpu-moe 45）入力 | 426.6 / 444.4 | 390.1 / 371.7 / 433.5 | 390.5 / 434.8 / 438.9 |
| UD-Q3_K_XL 生成 | 25.67 / 25.69 | 20.79 / 20.62 / 22.26 | 20.68 / 21.47 / 21.14 |
| Uncensored 版（n-cpu-moe 42）入力 | 476.0 / 476.0 | 473.4 / 473.3 / 472.9 | 468.7 / 476.7 / 473.5 |
| Uncensored 版 生成 | 29.35 / 29.28 | 23.81 / 22.30 / 22.15 | 25.79 / 23.78 / 25.16 |
| 短い問い・温まったあと 生成（UD-Q3_K_XL） | — | 20.53 / 21.90 / 20.89 | 20.30 / 20.81 / 22.00 |
| 短い問い・温まったあと 生成（Uncensored 版） | — | 22.34 / 22.31 / 22.66 | 22.85 / 23.82 / 24.59 |
| 読み込み直後の 1 回目（短い問い）入力 / 生成（UD-Q3_K_XL） | 7.8 / 19.54 | 8.0 / 17.24 | 7.7 / 17.14 |
| 読み込み直後の 1 回目（短い問い）入力 / 生成（Uncensored 版） | 3.4 / 15.57 | 3.4 / 14.45 | 3.4 / 14.28 |

- 単独との比: 生成は UD-Q3_K_XL で約 −13〜−20%、Uncensored 版で約 −12〜−24%。入力はほぼ同じ（UD-Q3_K_XL の Anima との同居で一時 −12〜−16%）。画像の 1 枚あたりの秒数は +1〜2%
- Uncensored 版の読み込み直後は、直前まで UD-Q3_K_XL が載っていて、ファイルがページキャッシュに少なかった

RAM・swap・ディスク（同居のとき）:

- llama-server の RSS: UD-Q3_K_XL 52.4〜53.3GB（うち mmap 50.5〜51.4GB）、Uncensored 版 47.4〜48.0GB（うち mmap 45.4〜45.6GB）
- ComfyUI のプロセスの RSS: Anima のループだけのとき 2,860MB、LLM を読み込んだあと約 930〜1,180MB（一部が swap に出た）。Qwen-Image のループでは 1,255〜1,320MB、LLM を読み込んだあと約 980〜1,020MB。ComfyUI はモデルを VRAM に載せていて（Anima 6.2GB、Qwen-Image 15.4〜15.6GB）、プロセスの RAM は小さい
- free -m: used 4.3〜5.6GB、buff/cache 約 56.5〜58.3GB、available 約 55.8〜57.1GB（total 61.4GB）
- swap の使用: 始める前 235MB。UD-Q3_K_XL + Anima で 2,208MB、Uncensored 版 + Anima で 1,857MB、UD-Q3_K_XL + Qwen-Image で最大 3,221MB、Uncensored 版 + Qwen-Image で 2,013MB。終わったあとに 2,005MB が残った
- 温まったあとの長い問い 3 回のあいだのディスクの読み / major fault: UD-Q3_K_XL + Anima +866MB / +3,773、Uncensored 版 + Anima 0MB / 0、UD-Q3_K_XL + Qwen-Image +616MB / +11,640、Uncensored 版 + Qwen-Image +7MB / +117。UD-Q3_K_XL は問いのあいだも少し読み直す（1 回の問いあたり約 0.2〜0.3GB）。「[RAM の圧をまねた試し](#1-枚で-comfyui-と同居できるかram-の圧をまねた試し)」（24GB を確保: 1 回あたり約 33GB の読み直し、生成 17〜19 tok/s）のような読み直しは起きなかった

温度とファン（218 回の記録の最大）:

- GPU 0（画像）72℃・180W、GPU 1（LLM）44℃・82W、CPU の Tctl 82℃（画像のループと LLM の生成が重なったとき。画像だけのときは 64〜68℃）
- ケースファンの pwm は最大 168〜169（約 66%）、回転数は fan1 1,019・fan3 1,028・fan4 1,201・fan6 1,051 RPM。CPU クーラーのファン（fan2）は最大 2,061 RPM
- `case-fan-gpu-temp.status` はずっと ok、fan2go は active のまま。止める条件（83℃ 超・failsafe・fan2go の停止）は一度も起きなかった。終わったあと pwm は 77（30%）に戻った
- 2 枚の GPU が同時に働いた初めての場面。GPU は 83℃ に届かなかったので、「83℃ 以上で全開」は今回も確かめられていない

元に戻した確かめ（16:18〜16:20 UTC）:

- 画像のループと記録の unit を止め、LLM をアンロードした（2 つとも unloaded）。`qwen38` は active・enabled（Router 常駐）、`qwen38-dual` は inactive、ComfyUI は active・enabled で `/system_stats` 200、キューは空、art-studio は active（ループは done 175・failed 3・stopped 46 で、始める前と同じ）、fan2go は active
- ComfyUI が VRAM に持ったままだった Qwen-Image のモデル（GPU 0 に 14,172MiB）は、ComfyUI の `/free` で降ろした（316MiB）。試しの画像（ComfyUI の temp の 77 枚）は消した。ComfyUI の output・inbox・art-studio の DB には何も足していない
- swap に 2,005MB が残った（始める前は 235MB）。ComfyUI の起動オプション・unit・env は変えていない。chibihamuntu は触っていない

### そのほか

- 計測のあいだ fan2go は active のまま（再起動なし）、`case-fan-gpu-temp.status` は ok、pwm は最大 108。GPU は最大 51℃
- dekahamuntu の GPU 0 の `utilization.gpu` が、何も載っていないとき（2MiB、約 33W、ComfyUI を止めた状態）でも 100% と読める。原因は調べていない
- chibihamuntu: `lora-charactor pause`（10:39 UTC）→ 計測 → `resume`（10:51 UTC）。止めたのは次の学習を始めることだけで、途中の学習は切っていない（後処理が自分で終わった）。再開のあと次の学習が走っているのを確かめた
- dekahamuntu: ComfyUI を止めたのは 10:48〜10:59 UTC（束ねの計測のあいだ。キューが空で、art-studio に running のループがないのを確かめてから）。起動し直して `/system_stats` が 200

### 見立て（実測からの判断）

- Flash-Next を dekahamuntu に置く案（案 A）は、速さの面で裏づけられた。1 枚でも 3090 より速い（ただし llama.cpp の版が違う）
- 束ねが最も速く、RAM も約 13GB 少なく済むが、ComfyUI を止める（排他）。1 枚は ComfyUI と同居できるが、ComfyUI が RAM を 16GB 以上使うと SSD を読み直して遅くなる（SSD への負荷はここで出る）
- ComfyUI で画像を作りながらの同居（2026-11-14 の計測）: この 2 種類の画像（Anima、Qwen-Image 2.1）では実用になる。画像の速さはほぼ変わらず（+1〜2%）、LLM の生成は 1〜2 割落ちるが 20 tok/s 以上を保ち、SSD の大きな読み直しも起きなかった
- 生成が落ちる理由の見込み: ComfyUI のプロセスの RAM は小さい（モデルは VRAM にある）ので、RAM の取り合いではなく、CPU とメモリの帯域の取り合い（LLM のエキスパートは CPU で計算する。Tctl が 82℃ まで上がった）。確かめてはいない
- 本人の言うとおり、VRAM 16GB に収まる画像のモデルなら ComfyUI は RAM をあまり使わない。前の心配（RAM が溢れて読み直す）が当たるのは、ComfyUI が VRAM に収まらないモデルを RAM に置くとき（16GB を超えるモデル、複数のモデルの入れ替え、動画など）で、これは計っていない
- UD-Q3_K_XL は同居のとき少し読み直す（RAM の残りが少ない）。Uncensored 版は読み直さない。同居で常用するなら Uncensored 版のほうが余裕がある
- CPU の Tctl が 82℃ まで上がる（CPU クーラーは BIOS まかせ、ケースファンは CPU の曲線で 75℃ 45%・85℃ 65%）。上限（95℃）までは余裕があるが、長く回すなら見ておく
- 選べた形と、本人が選んだもの（2026-11-13。下の「決定」）:
  - **(b) qwen38.service（1 枚、GPU 1）を常駐させ、重く使うときだけ束ねる**（選ばれた）。Router はモデルを載せるまで VRAM を使わない。画像と LLM を同時に使えるが、ComfyUI が RAM を多く使う生成と重なると、SSD を読み直して遅くなる
  - (a) ふだんは ComfyUI だけ、LLM を使うときに `ai-mode llm-dual` で束ねる。切り替えのあいだ画像は作れない
  - (c) chibihamuntu に残す。生成は 1 枚の dekahamuntu より約 1 割遅く、chibihamuntu の学習と 1 枚を取り合う形が続く
- 余裕を取るなら、束ねは n-cpu-moe 34（空き 1.9GB / 1.5GB、速さの差は約 1%）。画像の入力（mmproj）で GPU 0 の VRAM が足りるかは確かめていない

## 実測（2026-11-14）: MiniMax H3 Image（dekahamuntu）

issue 5。MiniMax H3 Image（Comfy-Org、ComfyUI 0.45.0 以上が要る）を dekahamuntu でどう使うかの比べ。案は 3 つ: **A** = GPU 0 だけでテキストエンコーダーと本体を入れ替える、**B** = 2 枚で、テキストエンコーダー（Qwen3-VL 32B）を GPU 1・本体（DiT）を GPU 0 に分ける、**C** = chibihamuntu の 3090。本人は B を選んだ（下の「決定」）。構成・入れたもの・戻し方・Qwen との同居は [dekahamuntu-setup.md の 2-9](dekahamuntu-setup.md#2-9-comfyui-の更新v0452と-minimax-h3-image)。

絵と表は spec（`docs/specs/5/h3-image/index.html`。git に入らない使い捨て）にある。

### 計り方（本番）

- 計ったのは 2026-11-14 22:33:17〜22:50:31 UTC（日本時間 11-15 の 7:33〜7:50）。本番の ComfyUI（v0.45.2、2 枚見える）。本人の art-studio のループは始める前（22:14 UTC）に済んでいた
- A = `Select CLIP Device` なし（テキストエンコーダーも GPU 0）。B = `Select CLIP Device` `gpu:1`。同じ ComfyUI で、ノードの有無だけを変えた
- 同じ絵・同じ設定: 2048²（と 2880²・4096²）、6 steps、cfg 1、euler / simple、種 20261115（種だけ変える回は 20261116）。テキストエンコーダーは `qwen3vl_32b_minimax_h3_nvfp4_awq`（NVFP4、15.7GB）、VAE は `minimax_h3_image_vae_fp16`。プロンプトは静物・湖・机の 3 つ（どれも絵の中に文字を入れる）
- 「1 枚目」= ComfyUI のモデルを `/free` で降ろした直後（読み込み込み。ファイルはページキャッシュに載っていることが多い）。「替え」= 直前とプロンプトを変えた回。「種だけ」= プロンプトを変えず種だけ変えた回（テキストエンコーダーを使わない）
- 秒は ComfyUI の実行時間（history の execution_start〜success）。VRAM・RAM は 1 秒おきの nvidia-smi と /proc。各 1 回ずつ（繰り返していない）。計測の道具は `/tmp/issue5/comfybench.py`（使い捨て。リポジトリに入れていない）
- GGUF は 23:01〜23:13 UTC（日本時間 8:01〜8:13）に、写し（`~/issue5-stage/ComfyUI`。第三者の拡張 ComfyUI-GGUF（city96、`6ea2651e`）の `Unet Loader (GGUF)` を入れた）を 2 枚見せる形で起動して計った。本番の ComfyUI のモデルは降ろしておいた。本番の `custom_nodes` には ComfyUI-GGUF を入れていない
- GGUF の大きい絵（2880²・4096²）は 2026-11-14 23:51 UTC〜11-15 00:13 UTC（日本時間 11-15 の 8:51〜9:13）に、同じ写しを `CUDA_VISIBLE_DEVICES=1,0` で起動して計った。写しの既定のデバイス `cuda:0` = 物理の GPU 1 に本体と VAE、`Select CLIP Device` `gpu:1` = 物理の GPU 0 にテキストエンコーダー。本番の ComfyUI が使う GPU 0 を重い本体でふさがないためで（2 枚は同じ RTX 5060 Ti 16GB）、物理の番号は本番の B と逆になる。始める前に本番のモデルを `/free` で降ろし、16 回の前後で毎回キューとループを見て、32 回とも空だった（本人の生成とは重なっていない）。版ごと・構成ごとにモデルを降ろしてから、2880² の 1 枚目 → 2880² の替え → 4096² の替え 2 回の順。温度の最大 65℃、電力の最大 182W、fan2go は全部の回で active
- 計測のあいだの温度の最大は 74℃（GPU 0、4096²）、電力の最大 183W、fan2go は全部の回で active（failsafe なし）
- 各版のファイル・revision・sha256 は [dekahamuntu-setup.md の 2-9](dekahamuntu-setup.md#2-9-comfyui-の更新v0452と-minimax-h3-image) の「入れたもの」

### 結果（本番）

2048²（秒）:

| 本体の版 | 構成 | 1 枚目 | 替え（2 枚目 / 3 枚目） | 種だけ | GPU 0 の VRAM（替えの回の最小 / 最大、MiB） | GPU 1（最大 / 終わったあと、MiB） | ComfyUI の RSS の最大（MiB） | MemAvailable の最小（MiB） |
|---|---|---|---|---|---|---|---|---|
| 公式 int8（21.0GB） | A | 24.7 | 20.5 / 20.4 | 9.7 | 3,238〜3,654 / 15,590 | 148 / 148 | 13,024 | 48,042 |
| 公式 int8 | B | 35.3 | 16.3 / 11.0 | 9.7 | 15,470〜15,502 / 15,566 | 1,594 / 346 | 24,552 | 49,683 |
| 公式 w4a8（12.5GB） | A | 16.7 | 12.0 / 11.9 | 9.8 | 8,578〜8,770 / 15,618 | 304 / 304 | 8,171 | 53,735 |
| 公式 w4a8 | B | 12.9 | 11.2 / 11.1 | 9.8 | 13,186 / 13,778 | 1,584 / 336 | 23,307 | 52,384 |
| GGUF Q5_K_M（14.1GB、第三者。写し 2 枚） | A | 51.8 | 43.1 / 39.2 | 34.4 | 4,279〜4,919 / 15,319 | 437 / 437 | 19,654 | 39,414 |
| GGUF Q5_K_M（写し 2 枚） | B | 37.7 | 35.7 / 35.6 | 34.4 | 14,295 / 15,479 | 1,883 / 635 | 23,144 | 39,402 |
| GGUF Q4_K_M（11.6GB、第三者。写し 2 枚） | A | 40.5 | 35.8 / 35.8 | 31.5 | 3,895〜4,279 / 15,143 | 635 / 603 | 35,637 | 37,306 |
| GGUF Q4_K_M（写し 2 枚） | B | 34.7 | 32.8 / 32.7 | 31.5 | 12,535 / 13,607 | 1,883 / 635 | 34,392 | 48,278 |

- GGUF の行の GPU の値には、止めていない本番の ComfyUI の分（GPU 0 に 322MiB、GPU 1 に 304MiB ほど）が含まれる
- B の int8 の「1 枚目 35.3」には、GPU 1 用にテキストエンコーダーをもう一度用意する分が入る（1 枚目は用意に約 17 秒かかる回があった。2 回目からは約 1 秒）。B の int8 の最初の替え 16.3 秒は 1 回だけの値で、3 枚目からは 11.0 秒
- B では本体が GPU 0 に載ったままで、プロンプトを変えても降りない（替えの回の GPU 0 の最小が 15,470〜15,502MiB。A では 3.2〜3.7GB まで下がる）
- B でもテキストエンコーダーは GPU 1 の VRAM に常駐しない。重み（約 15GB）は RAM に置かれ（ComfyUI の RSS は A の 8〜13GB に対して B は 23〜28GB）、GPU 1 を使うのはエンコードのあいだだけ（最大 1.5〜1.6GB、終わると 336〜348MiB）

大きい絵（秒）:

| 本体の版 | 構成 | 2880²（1 枚目 / 替え） | 4096²（替え 2 回） |
|---|---|---|---|
| 公式 int8 | A | 28.7 / 23.5 | 60.2 / 60.2 |
| 公式 int8 | B | 26.3 / 22.7 | 59.3 / 59.4 |
| 公式 w4a8 | A | 23.0 / 22.4 | 51.1 / 51.2 |
| 公式 w4a8 | B | 23.3 / 21.7 | 50.5 / 50.5 |
| GGUF Q5_K_M（写し 2 枚、向きは逆） | A | 75.8 / 69.8 | **載らない**（6.5〜8.4 秒で OutOfMemoryError） |
| GGUF Q5_K_M（写し 2 枚、向きは逆） | B | 67.4 / 65.5 | **載らない**（5.2 秒で OutOfMemoryError） |
| GGUF Q4_K_M（写し 2 枚、向きは逆） | A | 67.4 / 65.9 | 147.2 / 146.9 |
| GGUF Q4_K_M（写し 2 枚、向きは逆） | B | 66.9 / 62.4 | 144.0 / 144.0 |

- 公式の 2 つは、4096² まで A・B とも落ちずに出た（GPU 0 の最大 15.3〜15.6GB）。大きい絵では A と B の差は 1 秒ほどになる（サンプリングの時間が大半）
- GGUF の行は、写しを `CUDA_VISIBLE_DEVICES=1,0` で起動して計った（上の「計り方」。本体は物理の GPU 1、テキストエンコーダーは物理の GPU 0）。VRAM・RAM は下の表

GGUF の大きい絵の VRAM・RAM（写し 2 枚、向きは逆。MiB）:

| 本体の版 | 構成 | 本体の GPU の VRAM の最大 | テキストエンコーダーの GPU（最大 / 終わったあと） | ComfyUI の RSS の最大 | MemAvailable の最小 |
|---|---|---|---|---|---|
| GGUF Q5_K_M | A | 15,549 | —（使わない。455） | 19,836 | 38,445 |
| GGUF Q5_K_M | B | 15,837 | 1,901 / 653 | 36,188 | 35,780 |
| GGUF Q4_K_M | A | 15,517 | —（621） | 36,752 | 35,305 |
| GGUF Q4_K_M | B | 15,717 | 1,869 / 653 | 33,349 | 46,978 |

- Q5_K_M の 4096² は A・B とも、2 回ずつ試して 4 回とも `KSampler` で `torch.OutOfMemoryError: Allocation on device 0 would exceed allowed memory. (out of memory)`（device 0 は写しの `cuda:0` = 物理の GPU 1 = 本体の GPU）。1 回目の誤りのあと ComfyUI がモデルを全部降ろした状態（645MiB）から投げ直しても同じだった。見立て: ComfyUI-GGUF は本体を dynamic VRAM でなく従来の読み込み（全部を VRAM に載せる）で扱うので、14.1GB の Q5_K_M では 4096² のサンプリングの分が 16GB に残らない（確かめたのは「4 回とも載らなかった」まで）。公式の int8（21GB）と w4a8 は dynamic VRAM なので 4096² まで出る
- Q4_K_M（11.6GB）は 4096² まで出たが、1 枚 144〜147 秒（公式 int8 59〜60 秒、w4a8 50〜51 秒の 2.4〜2.9 倍）。2880² の替えは Q5 65.5〜69.8 秒・Q4 62.4〜65.9 秒（公式 int8 22.7〜23.5 秒、w4a8 21.7〜22.4 秒の約 3 倍）
- GGUF の A と B の差: 2880² の替えで Q5 は 69.8 → 65.5 秒、Q4 は 65.9 → 62.4 秒。4096² の Q4 は 147 → 144 秒。大きい絵ではサンプリングが大半で、差は 3〜4 秒
- A の替えでは本体の GPU の使用量が途中で下がる（Q5 2880² の替えで最小 7,365MiB、Q4 4096² で 4,933〜9,093MiB）。B では下がらない（Q5 2880² の替えで 14,277MiB のまま、Q4 で 12,517MiB のまま）

絵:

- A と B（同じ版・同じプロンプト・同じ種）: int8 は画素が同じ（差の最大 0）、w4a8 は差の最大 1〜2/255（見た目は同じ）。写しの A と本番の A も同じか、差の最大 2/255
- 4 つの版とも破綻なく、指定した文字（「MORNING TEA」「LAKE TRAIL 2 km」「ISSUE 5」）も正しく出た（写しで確かめた）。同じ種でも版ごとに構図は少し変わる（量子化の違い）。版のあいだの優劣は付けていない
- GGUF の大きい絵は 12 枚出た（2880² は Q5・Q4 の A・B の 4 つとも、4096² は Q4 の A・B）。spec に足してある

### 写し（GPU 1 だけ）での先の値

本番の前に、写し（`~/issue5-stage/ComfyUI`、v0.45.2）を **GPU 1 だけ**で動かして計った（1 枚で入れ替えるので A の形）。2026-11-14 17:45〜17:57 UTC（日本時間 11-15 の 2:45〜2:57）で、GPU 0 では本人の art-studio のループが回っていた。2048²・6 steps・同じ種（秒、1 回ずつ）:

| 本体の版 | 1 枚目（読み込み込み） | 替え（2 枚目 / 3 枚目） | 種だけ | 2880² | 4096² |
|---|---|---|---|---|---|
| 公式 int8 | 20.9 | 14.6 / 13.5 | 10.4 | 30.4 / 24.0 | 61.1 / 60.3 |
| 公式 w4a8 | 16.8 | 12.5 / 12.5 | 10.4 | 25.3 / 23.0 | 51.1 / 51.1 |
| GGUF Q5_K_M | 45.7 | 40.6 / 39.6 | 35.3 | 計っていない | 計っていない |
| GGUF Q4_K_M | 43.7 | 37.5 / 36.4 | 32.2 | 計っていない | 計っていない |

（この表の GGUF の 2880²・4096² は、1 枚の写しでは計っていない。あとで写しを 2 枚見せる形で計った値は上の「結果（本番）」の大きい絵の表。）

- VRAM の最大は GPU 1 で約 15.6GB（どの版も）。温度の最大 73℃、電力 181W、fan2go は active のまま
- 0.45 系は「dynamic VRAM」で読み込む（ログ: `Model MiniMaxH3Image prepared for dynamic VRAM loading. 19999MB Staged`）。16GB に載らない int8（21GB）も、追加の設定なしで動いた
- GGUF は ComfyUI-GGUF の読み込み（`loaded completely` の従来の経路）で遅い
- 写しの int8 の替えは 13.5〜14.6 秒だったが、本番の A では 20.4〜20.5 秒だった（w4a8 は写しも本番も 12.0 前後で同じ）。本番の A の int8 では、テキストエンコーダーを使うたびに本体が GPU 0 から 3.2〜3.7GB まで降ろされ、約 12GB を読み直している（替えの上乗せは、写しの int8 と w4a8 で 2〜4 秒、本番の A の int8 で約 11 秒）。違いの理由は分かっていない（1 回ずつの計測）

### 見立て

- B で効くのは、本体の大きい int8 だけ。int8 の替えは A 20.4〜20.5 秒 → B 11.0 秒で、w4a8（A 12.0、B 11.1）と並ぶ。w4a8 の A では、替えの回も GPU 0 に 8.6〜8.8GB が残り、B との差は 1 秒ほど
- 大きい絵（2880²・4096²）では A と B の差は 1 秒ほどで、サンプリングの時間が大半。4096² は w4a8 が int8 より約 9 秒速い（50.5 対 59.3 秒、B）
- B の代わりに引き受けること: 1 枚目が遅い（int8 で 35 秒）、ComfyUI が RAM を 23〜28GB 使う（テキストエンコーダーの重みが RAM に載る）、Qwen のモデルが GPU 1 に載っているあいだはエンコードが OutOfMemoryError（device 1）になる（[dekahamuntu-setup.md の 2-9](dekahamuntu-setup.md#2-9-comfyui-の更新v0452と-minimax-h3-image) の「llama との同居」）
- GGUF の 2 つは、公式の 2 つの約 3 倍かかる（2048² の替えで 32.7〜43.1 秒、2880² の替えで 62.4〜69.8 秒、Q4_K_M の 4096² で 144〜147 秒）。Q5_K_M は 4096² が載らない（OutOfMemoryError）。ファイルも w4a8（12.5GB）より小さいのは Q4_K_M（11.6GB）だけ。速さでも大きさでも選ぶ理由がない

## 決定

### dekahamuntu の Flash-Next（2026-11-13）

本人の決め（2026-11-13、原文）:

> いや、画像生成のモデル類はほとんど16gbで収まると思うからとりあえずflash nextとcomfy常駐にしよう。nixで設定して

形（上の「見立て」の (b)）:

- dekahamuntu: GPU 0 = ComfyUI、GPU 1 = Flash-Next の Router（`qwen38.service`）を常駐。`ai-mode split` が既定
- 束ね（`qwen38-dual.service`）は `ai-mode llm-dual` で切り替える。既定にしない
- GPU 2 枚での画像の並列生成（案 C）は今回やらない
- dekahamuntu に常駐を足した（`install-qwen38-ubuntu.sh` を流した。「[入れた unit での確かめ](#入れた-unit-での確かめdekahamuntu)」）。chibihamuntu の Flash-Next はそのまま（chibihamuntu から外すか、27B だけにするかは本人がまだ決めていない）
- Tailscale Serve の 8443（tailnet への Qwen の公開）は、本人が sudo で流した（2026-11-14。`sudo tailscale serve --bg --https=8443 http://127.0.0.1:8080`）。tailnet から答えが返るのを確かめた（[dekahamuntu-setup.md の 2-5](dekahamuntu-setup.md)）

### dekahamuntu の MiniMax H3 Image（2026-11-15 日本時間）

本人の決め（2026-11-15 日本時間、原文）:

> Bで構成しよう。comfy更新もやろう。flash nextはあんまり使わなそうなので大丈夫なんだけど、llamaから呼び出しなければメモリ取り合わない？llama停止しなくても大丈夫なのかな。

形:

- B: テキストエンコーダーの計算を GPU 1、本体を GPU 0。ComfyUI に 2 枚を見せ（`COMFY_CUDA_DEVICES=0,1`）、テキストエンコーダーは本体のノード `Select CLIP Device`（`gpu:1`）で GPU 1 に回す。既定のデバイスは GPU 0 のままで、今までのワークフローは変わらない（本番で確かめた）
- ComfyUI を更新するのは dekahamuntu だけ（v0.45.2、`COMFY_REF`。2026-11-14 22:27 UTC に上げた）。chibihamuntu は `e3bee7ff` のままで、2 台の版が分かれた
- Qwen の Router は止めない。使い終わったモデルは 600 秒で自動で降りる（`QWEN_SLEEP_IDLE_SECONDS`）。Qwen が載っているときに H3 Image を使うなら、`ai-mode image-dual`（降りたのを `/models` で確かめてから戻る。switch の前は `/models/unload` の curl のあと、`/models` の status が `unloaded` になるのを見る）で降ろすか、A の形（w4a8）を使う。載ったまま B を投げると、黙って遅くなるのではなく OutOfMemoryError（device 1）で止まる（1 枚目は通ることがある）。H3 Image のあとに Qwen を使うときは、何もしなくても読み込める

既定にする本体の版（エージェントの決め、2026-11-14。本人が spec の絵を見て変えるかもしれない）:

- **既定は公式 int8 を B の形で**。理由: (1) B なら int8 でもプロンプトを変えた 1 枚が 11.0 秒で、w4a8（11.1 秒）と変わらない (2) 公式のテンプレートが使う版で、重みが 8bit（w4a8 は 4bit） (3) 第三者の重みも拡張も要らない。弱み: 1 枚目が 35 秒、ComfyUI が RAM を 24〜28GB 使う、4096² は w4a8 より約 9 秒遅い（59 対 50 秒）
- **w4a8 も置いておく**（12.5GB）。A の形でも 12.0 秒で出るので、Qwen を載せたまま使うとき・GPU 1 を空けておきたいとき・4096² を速く出したいときに使う。絵は int8 と比べて破綻はなく文字も正しいが、同じ種でも構図が変わる（優劣は付けていない）
- **GGUF（Q5_K_M・Q4_K_M）は使わない**。2048² で同じ絵に 32〜43 秒（公式の版の約 3 倍）、大きい絵でも約 3 倍遅く（2880² 62〜70 秒、Q4_K_M の 4096² 144〜147 秒）、Q5_K_M は 4096² が載らない（OutOfMemoryError）。第三者の重みで、読むのに第三者の拡張（ComfyUI-GGUF）が要る。本番には拡張を入れていない。ファイル 2 つ（約 25.7GB）は `~/ComfyUI/models/diffusion_models/` に残してあり、消してよい候補（本人が決める）
- `H3_IMAGE_MODELS` は `int8 w4a8` にした（`hosts/ubuntu/dekahamuntu.env`）。引数なしの `install-minimax-h3-image-ubuntu.sh` は GGUF も ComfyUI-GGUF も置かない

### dekahamuntu: GPU ごとの ComfyUI（issue 96）

本人の決め（2026-11-27、chibiham-ai の issue 96 の完了条件。設計は chibiham-ai の ADR 0016）: 今の常駐を GPU 0（8188）、2 つ目を GPU 1（別のポート）にし、モデル・custom_nodes・ワークフローは共有、出力は同じ置き場。art-studio が空いているほうへ投げる。

形（2026-11-27 日本時間に実機へ入れた。手順と結果は [dekahamuntu-setup.md の 2-10](dekahamuntu-setup.md#2-10-gpu-ごとの-comfyui2-つ目comfyui-gpu1service)）:

- 1 つ目 `comfyui.service`: 今のまま（GPU 0,1 を見せ、既定のデバイスは GPU 0。8188。ComfyUI-Manager あり）。H3 Image の 2GPU の形はこちらで回す
- 2 つ目 `comfyui-gpu1.service`: GPU 1 だけ、8189（tailnet に出さない）、置き場は同じで temp だけ別（`~/ComfyUI/temp-gpu1/temp`）、ComfyUI-Manager なし。`hosts/ubuntu/dekahamuntu.env` の `COMFY_EXTRA_INSTANCES=gpu1:8189:1`
- art-studio は `COMFYUI_URL=http://127.0.0.1:8188,http://127.0.0.1:8189`（1 つ目が主。`ART_STUDIO_COMFYUI_URL`）
- Qwen（`qwen38.service`、GPU 1）は止めない。Qwen のモデルが GPU 1 に載っているあいだは 2 つ目の job が OutOfMemoryError になりうるので、art-studio は 2 つ目を休ませて 1 つ目だけで回す。すぐ 2 つとも使うなら `ai-mode image-dual`。束ねる Qwen（`qwen38-dual.service`）とは排他（`Conflicts=`）
- RAM は 2 つの常駐で取り合う（それぞれがモデルを RAM に持つ。同じモデルでも GPU ごとに 1 度ずつ読む）。Qwen（Flash-Next は RAM に約 52GB）とも取り合う（下の「同居の心配」）

#### 実測（2026-11-27、dekahamuntu）

計り方: 確かめ用の art-studio（chibiham-ai の agent/96）から本物の 2 つの常駐へループ（LoRA なし・1 組 1 枚）を投げ、1 秒ごとに `/queue`・`nvidia-smi`・MemAvailable・ComfyUI の RSS を読んだ。Qwen のモデルは降りていた。表は 2 つの ComfyUI を起こし直したあとの値。RAM は free の total で 61,405MB。出どころは chibiham-ai の `apps/art-studio/README.md` の「実機で測った値」。

| レシピ | 常駐 | 枚数 | 秒 | 枚/分 | 1 枚の秒数 | VRAM の最大（GPU 0 / GPU 1、MiB） | ComfyUI の RSS の最大（1 つ目 / 2 つ目、MB） | MemAvailable の最小（MB） |
|---|---|---|---|---|---|---|---|---|
| Anima:fnMoment | 1 つ（:8188） | 5 | 128.7 | 2.3 | 25.5〜25.7 | 6,970 / 5,793 | 3,047 / 2,809 | 53,790 |
| Anima:fnMoment | 2 つ | 10 | 129.8 | 4.6 | 25.7〜25.9 | 12,860 / 12,995 | 3,615 / 3,402 | 52,810 |
| SDXL:rinFlanime | 1 つ（:8188） | 5 | 100.1 | 3.0 | 19.6（1 枚目 21.4） | 15,036 / 5,793 | 3,935 / 2,809 | 53,345 |
| SDXL:rinFlanime | 2 つ | 10 | 99.8 | 6.0 | 19.7〜19.9 | 12,060 / 12,739 | 3,884 / 3,672 | 52,883 |

- 2 つ同時でも 1 枚の秒数は変わらず、まとめて作る量は 2 倍。swap の空きは変わらなかった（7,912MB のまま）。Anima・SDXL の 2 つ同時では RAM は足りている
- Anima と SDXL のループを同時に（各 6 組。起こし直す前）: 12 枚 155.8 秒、MemAvailable の最小 51,294MB、VRAM の最大 15,742 / 13,769MiB、RSS の最大 3,925 / 4,430MB
- upscale（2 倍・denoise 0.35）: Anima 2 枚を 1 つの常駐で順に流すと 238.8 秒（GPU 0）・222.7 秒（GPU 1）。2 つの常駐に Anima 1 枚（1 つ目、119.5 秒）と SDXL 1 枚（2 つ目、60.9 秒）を同時に流すと、119.5 秒で両方済んだ。Anima 2 枚を 2 つに分けた回は計っていない
- H3 Image の 2GPU のレシピ（2 組）を Anima のループと同時に: H3 の組は 2 つ目が空いてから 1 つ目で走り（37.9 秒・17.8 秒）、そのあいだ 2 つ目には投げられなかった。1 つ目の ComfyUI の RSS は最大 27,525MB、MemAvailable の最小 43,694MB、swap の空き 4,811 → 4,693MB
- 2 つ目を途中で止める（`systemctl --user stop comfyui-gpu1.service`）: art-studio のループは 1 つ目だけで 8/8 組を済ませた。起こし直すと 2 つに戻った
- 11 日間動かし続けていた 1 つ目の常駐は、起こし直す前は同じレシピが遅かった（Anima 31.2 秒、SDXL 27.0 秒。同じとき 2 つ目は 25.6 秒・19.5 秒）。起こし直すと同じ秒数になった（GPU の差ではない）
- 計っていないもの: Qwen のモデルを GPU 1 に載せたままの 2 つ同時（RAM を約 52GB 使うので流していない。載っているあいだ 2 つ目が OutOfMemoryError になりうるのは前のまま）、学習との同居

### 同居の心配（RAM。設定は変えていない）

- 本人の理由は「画像生成のモデル類はほとんど 16GB で収まる」で、VRAM の話。GPU は分かれているので VRAM は取り合わない
- RAM は別。Flash-Next を読み込むと llama-server が 47.5〜52.0GB を使い（RSS。入れた unit での値）、RAM 61.4GB から used と mmap を引いた残りは、UD-Q3_K_XL で約 6.7GB（61.4 − 4.3 − 50.4）、Uncensored 版で約 11.4GB（61.4 − 4.5 − 45.5）
- ComfyUI で画像を作りながらの速さは 2026-11-14 に計った（「[ComfyUI で画像を作りながらの同居](#comfyui-で画像を作りながらの同居dekahamuntu2026-11-14)」）。Anima・Qwen-Image 2.1 では ComfyUI はモデルを VRAM に載せ、プロセスの RAM は 1〜3GB だった。RAM は溢れず、生成は 1〜2 割落ちて 20〜26 tok/s、画像は +1〜2%
- ComfyUI が VRAM に収まらないモデルを RAM に置く場合（16GB を超えるモデル、複数のモデルの入れ替え、動画など）は計れていない。そのときの落ち方は、前の「[RAM の圧をまねた試し](#1-枚で-comfyui-と同居できるかram-の圧をまねた試し)」の値しかない（ほかに 16〜20GB を使われると、生成 17〜19 tok/s、入力 70〜85 tok/s に落ちた）
- 対策の案（どれもまだしていない。今の 2 種類の画像では要らなかった）:
  - ComfyUI の RAM のキャッシュを絞る起動オプション（`COMFY_EXTRA_ARGS` は本人の決めで空のまま）
  - RAM の増設（ボードの最大は 256GB、空きスロット 2）
  - LLM を重く使うときは `ai-mode llm-dual` に切り替える（RSS が約 13GB 少ない）
  - Uncensored 版を使う（RSS が約 4.5GB 少ない）
- 2 つ目の ComfyUI（issue 96）: ComfyUI の RAM は常駐ごとに持つ。2026-11-27 に計った Anima・SDXL の 2 つ同時では、RSS は 1 つあたり 3.4〜3.9GB、MemAvailable の最小は 52.8GB で、RAM は足りた（この組み合わせでは心配は当たらなかった）。H3 Image（2GPU）と Anima の同時では MemAvailable の最小 43.7GB。Qwen のモデルを載せたままの 2 つ同時は計っていない（Flash-Next が RAM を約 52GB 使うので、上の残りがさらに減る見込み）。値は上の「[dekahamuntu: GPU ごとの ComfyUI](#dekahamuntu-gpu-ごとの-comfyuiissue-96)」

## 次にやること

1. dekahamuntu の Flash-Next の残り: ComfyUI が VRAM に収まらないモデルを RAM に置くとき（16GB を超えるモデル、複数のモデルの入れ替え、動画など）の同居の速さ（Anima・Qwen-Image 2.1 での同居は 2026-11-14 に計った）、同居で生成が落ちる理由（CPU・メモリの帯域の取り合いという見込みの確かめ）、Uncensored 版の束ねで GPU 1 を使い切る（モデルごとの tensor-split。スクリプトの変更が要る）、画像の入力（mmproj）を使ったときの VRAM、llama.cpp の版をそろえた比較、冷えた状態（ページキャッシュを捨てたあと）の読み込み時間
2. chibihamuntu の Flash-Next をどうするか（外す、27B だけにする、そのまま）を本人が決める
3. chibihamuntu の学習と Applio の VRAM を計る（`nvidia-smi --query-gpu=memory.used --format=csv -l 5` を学習中に流す）
4. 決まったら、モデルを置き直す（`~/ai/scripts/models` の台帳と restore。数百 GB の転送になる）
5. Mac の codex・pi の設定（`home/common.nix`）は chibihamuntu の 8443 番を指している。dekahamuntu の LLM を使うなら、そのプロファイルを足す
   - omp には dekahamuntu の Router を `qwen-dekahamuntu` として足した（2026-11-14。反映は Mac の home-manager switch のあと）
6. dekahamuntu の MiniMax H3 Image（issue 5）の残り:
   - 本人: dekahamuntu の home-manager switch（`ai-mode image-dual` と `split` の `/free`）、取り込みのあとで実機の `~/.config/nix-config` を pull、spec の絵を見て既定の版を変えるか、GGUF の 2 ファイル・写し（`~/issue5-stage/`）・`/tmp/issue5/` を消すか
   - chibiham-ai#74: 台帳（`models.lock.toml`）・拡張の一覧・art-studio のレシピ、`~/ai/comfyui/workflows/MiniMax-H3-Image/` の未追跡のワークフローの扱い
   - 案（未検証）: Flash-Next の n-cpu-moe を 1 つ上げて GPU 1 に約 1GB の余裕を作れば、Qwen を載せたまま B が通る見込み
7. dekahamuntu の GPU ごとの ComfyUI（chibiham-ai の issue 96）: 本番へ入れ、2 つの常駐の RAM・VRAM・秒数を計った（2026-11-27。「[dekahamuntu: GPU ごとの ComfyUI](#dekahamuntu-gpu-ごとの-comfyuiissue-96)」）。残り:
   - chibiham-ai の issue 96 が develop に入ったら、仮の形（art-studio の `zz-issue96-stage.conf` と chibiham-save-meta の symlink）を戻す（[dekahamuntu-setup.md の 2-10 の「仮の形と戻し方」](dekahamuntu-setup.md#仮の形と戻し方2026-11-27-から)）
   - Qwen のモデルを GPU 1 に載せたままの 2 つ同時、学習との同居は計っていない
   - 実機で流していない ai-mode: `split`・`llm-dual`・`stop`・`applio`（2 つ目の扱いはにせのコマンドの環境の試験だけ）
