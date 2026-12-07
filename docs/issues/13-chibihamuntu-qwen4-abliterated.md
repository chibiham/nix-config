---
status: done
created: 2026-12-07
updated: 2026-12-07
assignee: agent
goal:
  - text: "install-qwen38-ubuntu.sh に abliterated を入れるかの変数(0 か 1。既定 0。名前は実装で決める。案 QWEN4_ABLITERATED_INSTALL)があり、chibihamuntu.env だけ 1、dekahamuntu.env は 0。chibihamuntu の値で流すと preset の Qwen4 の節の後ろに [Qwen4-35B-A3B-abliterated-UD-Q6_K_XL] の節が入り、その節は model と mmproj のパスのほかは Qwen4 の節と同じ鍵・同じ値(override-tensor、n-cpu-moe、sampling、MTP の 2 行があるか)。dekahamuntu と設定ファイルのないホストでは入らない(tests/ のテストで確かめる)"
    done: true
  - text: 取るのは SC117/Qwen4-35B-A3B-abliterated-UD-GGUF の revision d6cec190754f0c03e18b8e20bb48768f55ab6914 の本体 00001 だけで、aria2c に sha256 408243ac…c53e を付ける。00002 と mmproj は、issue 11 の置き場にあれば aria2c を呼ばず、sha256(537fac73…ba0e、db3ccef7…a70e)を確かめてから使い、00002 は abliterated の名前(…abliterated-UD-Q6_K_XL-00002-of-00002.gguf)のハードリンクで本体の隣に置く。無いときは sha256 つきで取る。流し直すと何も取り直さない(テストで確かめる)
    done: true
  - text: 変数が 0・1 以外のとき、すでにある共通のファイル(00002・mmproj)の sha256 が合わないとき、llama-server の build が 12969 より前のときは、サービスを止めない・何も取らない・リンクを作らないうちに失敗する(テストで確かめる)
    done: true
  - text: 変更の前(BASE_REPO=origin/develop)と比べて、変数が 0 の形(dekahamuntu、設定ファイルのないホスト、chibihamuntu に 0 を渡したとき)は unit・preset・流すコマンド・出力が同じ。chibihamuntu の既定では、差は abliterated の分(preset の節 1 つ、本体の取得、sha256 の確かめとリンク)だけで、qwen38.service は --cors-origins の行を含めて同じ。python3 -m unittest discover -s tests(bash 4 以降)と shellcheck -x が通る
    done: true
  - text: home/common.nix に abliterated の codex のプロファイル(Qwen3.8 の Uncensored 版と同じ形。例 codex -p qwen-local-qwen4-abliterated)があり、4 構成の nix eval と nix fmt の確かめが通る。Pi・Qwen Code の一覧には足さない(元の Qwen4 と同じ扱い)
    done: true
  - text: docs/ubuntu-server.md の Qwen4 の節に、abliterated の入れ方・選び方(Web UI・codex・API のモデル名)・外し方(変数を 0 にして流す。消してよいのは本体 00001 と abliterated の名前の 00002 で、元の 00002・mmproj は消さない)が書いてあり、hosts/ubuntu/README.md の表と CLAUDE.md の scripts の行にも変数がある
    done: true
  - text: chibihamuntu で流す前に、Router の /models・ComfyUI の /queue・lora-train-*.service・いまの ~/.config/llama.cpp/qwen38-models.ini を見て作業ログに書く。モデルが載っている・job がある・学習中のどれか、または、いまの preset がチェックアウトの書くもの(abliterated の節を除く)と違う(本人が n-cpu-moe などを変えている)なら、流さずに止まって本人に聞く
    done: true
  - text: "chibihamuntu に本体 00001(30,450,999,392 バイト、sha256 408243acd4cf5ac1f1c9c41086cd64b32d96560347fd5c5685a4dc554497c53e)が置かれ、abliterated の名前の 00002 は元の Qwen4 の 00002 と同じ inode(sha256 537fac73…ba0e)、preset の mmproj は sha256 db3ccef7…a70e のファイルを指す。モデルの置き場の使用量の増えは約 30.5GB(00002・mmproj を 2 重に持っていない)"
    done: true
  - text: 入れたあとの chibihamuntu で、preset の前からある節(Qwen3.8 の 6 つと Qwen4)は入れる前と 1 文字も変わらず、qwen38.service に --cors-origins https://chibihamuntu.tailded45d.ts.net:8443 が残り、tailnet の 8443 の /v1/models が 200 で Qwen4-35B-A3B-abliterated-UD-Q6_K_XL を含む
    done: true
  - text: Router で abliterated を読み込むと loaded になり、短い問いに答えが返る。読み込んだあとの VRAM(nvidia-smi の memory.used)・速さ(timings の prompt_per_second と predicted_per_second)・そのときの n-cpu-moe を作業ログに書く。そのあと元の Qwen4-35B-A3B-UD-Q6_K_XL も読み込めて答えが返り、journalctl -k に新しい Xid がない
    done: true
  - text: 確かめのあと Router のモデルは全部 unloaded で、comfyui.service と qwen38.service の状態(active か)が流す前と同じ。変更は全部 commit してあり(develop へは subako が入れる)、最後の報告に本人がすること(chibihamuntu の git pull、Mac の home-manager switch で codex のプロファイルが入ること)が書いてある
    done: true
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

## 作業ログ

- 2026-12-07 15:12 [me] 完了条件の案を有効にした(ゴールのタスクにした)
- 2026-12-07 15:12 [agent] 着手。install-qwen38-ubuntu.sh・tests/test_qwen4_install.py・hosts/ubuntu/*.env を読み、実装をサブエージェント(opus)に任せる
- 2026-12-07 15:14 [agent] chibihamuntu の流す前の状態(1 回目、15:15 ごろ、読むだけ): Router の /models は Qwen4-35B-A3B-UD-Q6_K_XL が loaded(VRAM 21514/24576 MiB)、ほか 6 つは unloaded。ComfyUI は comfyui.service が inactive(8188 につながらない)。lora-train-* は無し。qwen38.service は active。preset は Qwen3.8 の 6 つ + Qwen4(n-cpu-moe = 16、MTP なし)でチェックアウトの書くものと同じ。~/models/qwen4-35b-a3b は 00001・00002・mmproj の 3 つ(53,114,309,152 バイト)、空き 778GB、llama-server は 1.1.1(build 12977)。モデルが載っているので、実装が済んだときにもう一度見て、まだ載っていれば流さずに本人に聞く
- 2026-12-07 16:07 [agent] 完了条件 0 を済みにした: 変数は QWEN4_ABLITERATED_INSTALL(scripts/lib/ubuntu-host.sh の既定 0、chibihamuntu.env 1、dekahamuntu.env 0)。tests/test_qwen4_abliterated_install.py の HostsTests(env の値、dekahamuntu・設定ファイルのないホストでは節も SC117 の取得もない)と ChibihamuntuTests.test_preset_section_follows_qwen4_with_same_keys・test_n_cpu_moe_and_mtp_are_shared(Qwen4 の節のすぐ後ろに入り、model の行のほかは同じ鍵・同じ値・同じ順。MTP ありの 2 行も)で確かめた。python3 -m unittest -v tests/test_qwen4_abliterated_install.py は 20 件 ok(nix の bash 5.3.9)。節は qwen4_preset_section の 1 つの関数で 2 つとも書く
- 2026-12-07 16:08 [agent] 完了条件 1 を済みにした: test_fresh_install_downloads_only_main_and_links_engram(SC117 の aria2c は resolve/d6cec190…/UD-Q6_K_XL/…-00001-of-00002.gguf の 1 つだけで --checksum=sha-256=408243ac…c53e つき。00002 は Qwen4 の 00002 と同じ inode・リンク数 2)、test_present_shared_files_are_verified_and_not_downloaded(00002・mmproj が置いてあれば aria2c を呼ばず sha256sum で確かめてリンク)、WithoutQwen4Tests.test_downloads_shared_files_from_sc117(無いときは 537fac73…・db3ccef7… の sha256 つきで取る)、test_rerun_downloads_nothing_and_keeps_link(流し直しは aria2c なし・inode そのまま)が ok。HF の API(models/SC117/…/tree/d6cec190…)で 3 つのパス・大きさ・sha256 が issue の値と同じことも見た(mmproj はリポジトリの直下)
- 2026-12-07 16:08 [agent] 完了条件 2 を済みにした: StopBeforeChangingTests の test_bad_value_stops(2・yes・01・true、--unit-only でも)、test_bad_shared_file_stops(00002・mmproj・abliterated の名前の 00002 の sha256 違い。期待と実際の値を出す)、test_old_llama_server_stops(build 11429)が ok。どれも終了コード 1 で、systemctl と aria2c を 1 度も呼ばず、~/.config を作らず、abliterated の名前の 00002 を作らないことを見ている
- 2026-12-07 16:08 [agent] 完了条件 3 を済みにした: git worktree add --detach /tmp/nixcfg-base13 origin/develop(431b30a)を BASE_REPO に渡し、LC_ALL=C TEST_BASH・BASH_FOR_TESTS=nix の bash 5.3.9 で python3 -m unittest discover -s tests: 312 件 OK(skipped=47)。BASE_REPO なしも 312 件 OK(skipped=60)。SameAsBeforeTests の test_zero_forms_are_same(dekahamuntu、設定ファイルのないホスト、chibihamuntu に 0、QWEN4_INSTALL も 0。1 回目と流し直し)は終了コード・出力・unit・preset・流すコマンドが同じ。test_chibihamuntu_default_differs_only_by_abliterated は unit(--cors-origins を含む)と stderr が同じで、差は preset の節 1 つ・SC117 の本体の aria2c 1 つ・abliterated の行だけ(流し直しは sha256sum 2 回)。shellcheck 0.11.0 の -x -P scripts(install-qwen38-ubuntu.sh・lib/ubuntu-host.sh・lib/comfyui.sh・2 つの env)は rc=0。注: この Mac で LANG=ja_JP.UTF-8 のまま nix の bash で流すと、今回触っていない test_case_fan_control の 79 件が origin/develop でも同じに落ちる(heredoc の「$FAN2GO_VERSION。」を変数名の続きと読む)。LC_ALL=C なら通る
- 2026-12-07 16:08 [agent] 完了条件 4 を済みにした: home/common.nix に .codex/qwen-local-qwen4-abliterated.config.toml(qwen-local-qwen4 と同じ形で model だけ Qwen4-35B-A3B-abliterated-UD-Q6_K_XL)。nix eval --raw の 4 構成(mac-mini・macbook・ubuntu-server・dekahamuntu)は drvPath が出た。nix eval で mac-mini の home.file のその text が model = "Qwen4-35B-A3B-abliterated-UD-Q6_K_XL" で始まることを見た。nix fmt -- --check は home/common.nix・flake.nix ほか差なし(home/darwin.nix だけ not formatted と出るが、origin/develop でも同じで今回触っていない)。common.nix の abliterated は codex の節の 3 か所だけで、Pi の models.json の text に abliterated は 0 件
- 2026-12-07 16:08 [agent] 完了条件 5 を済みにした: git diff で読んだ: docs/ubuntu-server.md の Qwen4 の節に小節「abliterated 版(chibihamuntu。issue 13)」(入れ方 = 変数・取るもの・ハードリンク・sha256 の確かめ・流すコマンド、選び方 = Web UI のモデル名・codex -p qwen-local-qwen4-abliterated・API の "model"、外し方 = QWEN4_ABLITERATED_INSTALL を 0 にして流す・消してよいのは abliterated の名前の 00001 と 00002 だけ・元の 00002 と mmproj は消さない)。hosts/ubuntu/README.md の表に QWEN4_ABLITERATED_INSTALL の行、CLAUDE.md の scripts の install-qwen38-ubuntu.sh の行と「Linux AI推論」の行に変数がある
- 2026-12-07 16:08 [agent] 実装を agent/13 に commit した(署名つき。条件 0〜5 に印)。chibihamuntu の流す前の状態(2 回目、16:07、読むだけ): Router の /models は Qwen4-35B-A3B-UD-Q6_K_XL が loaded のまま(VRAM 21514 MiB、llama-server の子が 21496 MiB。15:14 と同じ)、ほか 6 つは unloaded。ComfyUI は comfyui.service が inactive で 8188 につながらない(job を見るまでもなく動いていない)。lora-train-* は 0 件。qwen38.service は active。preset は 15:14 に見たまま(Qwen3.8 の 6 つ + Qwen4、n-cpu-moe = 16、MTP なし = チェックアウトの書くものと同じ)。本人の ssh が 1 つ開いている。モデルが載っているので、条件 6 のとおり流さずに止まって本人に聞く(スクリプトは qwen38.service を止めるので、載っている Qwen4 が降りる)
- 2026-12-07 16:08 [agent] 返事待ち: chibihamuntu の Router に Qwen4-35B-A3B-UD-Q6_K_XL が読み込まれたままです。スクリプトを流すと qwen38.service が止まってこのモデルが降りますが、いま流してよいですか(調べの途中なら、終わったら知らせてください)
- 2026-12-07 17:35 [agent] 完了条件 6 を済みにした: 流す直前(17:35 = 08:35 UTC)に ssh で見た: Router の /models は Qwen4-35B-A3B-UD-Q6_K_XL が loaded、ほか 6 つは unloaded。ComfyUI は comfyui.service が inactive(disabled)で 8188 につながらない(job なし)。lora-train-* は 0 件。qwen38.service は active・enabled。いまの qwen38-models.ini(1735 バイト)は、この Mac でテストの Sandbox に chibihamuntu の値で書かせた preset から abliterated の節を除いたものと 1 バイトも違わず(n-cpu-moe = 16、MTP なし)、qwen38.service も書くものと同じ。置き場は 53,114,309,152 バイト、journalctl -k の Xid は 0 件。モデルが載っていたので流さずに本人に聞き、本人の「chibihamuntu、スクリプト実行していいです」を受けてから流す。流す前の preset と unit は ~/tmp/issue13-before/ に控えた。スクリプトは git archive HEAD(125163e)の scripts・hosts を ~/tmp/nix-config-issue13/ に写して流す(~/.config/nix-config は触らない)
- 2026-12-07 17:47 [agent] 完了条件 7 を済みにした: install-qwen38-ubuntu.sh を chibihamuntu で流した(17:35〜17:42、rc=0。aria2c は平均 100MiB/s、取得のあと Verification finished successfully)。ssh で stat と sha256sum: 本体 Qwen4-35B-A3B-abliterated-UD-Q6_K_XL-00001-of-00002.gguf は 30,450,999,392 バイト、sha256 408243acd4cf5ac1f1c9c41086cd64b32d96560347fd5c5685a4dc554497c53e。abliterated の名前の 00002 は inode 30017483・リンク数 2 で元の Qwen4 の 00002 と同じ inode(sha256 537fac733d…ba0e)。preset の mmproj = ~/models/qwen4-35b-a3b/mmproj-BF16.gguf は sha256 db3ccef727…a70e(inode 30017484、1 つだけ)。スクリプトも止める前に 00002 と mmproj の sha256 を確かめて「合っています」と出した。du -sb の置き場は 53,114,309,152 → 83,565,308,544 バイト(増えは 30,450,999,392 = 本体ちょうど)。df の使用は +30.46GB
- 2026-12-07 17:47 [agent] 完了条件 8 を済みにした: 流す前に控えた ~/tmp/issue13-before/qwen38-models.ini と入れたあとの preset を diff: 差は末尾の 43a44,53(空行 + [Qwen4-35B-A3B-abliterated-UD-Q6_K_XL] の節 9 行)だけで、頭の 1735 バイト(Qwen3.8 の 6 つと Qwen4 の節)は cmp で同じ。qwen38.service は控えと cmp で同じで、20 行目と systemctl --user show の ExecStart に --cors-origins https://chibihamuntu.tailded45d.ts.net:8443 がある。Mac から curl https://chibihamuntu.tailded45d.ts.net:8443/v1/models は 200(Origin を付けても 200)で、8 つの id に Qwen4-35B-A3B-abliterated-UD-Q6_K_XL を含む
- 2026-12-07 17:51 [agent] 完了条件 9 を済みにした: chibihamuntu で 17:47〜17:51(n-cpu-moe = 16、MTP なし、ComfyUI は止まっている): POST /models/load で Qwen4-35B-A3B-abliterated-UD-Q6_K_XL が 100 秒で loaded。nvidia-smi の memory.used は読み込む前 12 MiB → 読み込んだあと 21,456 MiB → 短い問いのあと 21,474 MiB(24,576 MiB 中)。「日本の県庁所在地を5つ挙げて」に答えが返り(finish = stop、448 トークン)、timings は prompt_per_second 79.2(31 トークン)・predicted_per_second 48.9。子プロセスの引数に --n-cpu-moe 16・--override-tensor per_layer_token_embd=CPU・mmproj-BF16.gguf、RSS は 30.3GB(RssFile 29.5GB)。続けて元の Qwen4-35B-A3B-UD-Q6_K_XL を load: 94 秒で loaded(abliterated は降りて unloaded)、VRAM 21,456 → 21,474 MiB、答えが返り(405 トークン)、prompt 36.0・predicted 52.4 tok/s。journalctl -k の NVRM: Xid は流す前も後も 0 件、qwen38 の journal に out of memory・failed なし。どちらの答えにも、ほかの文字(簡体字・ハングルなど)が 1〜2 か所まじっていた
- 2026-12-07 17:52 [agent] 完了条件 10 を済みにした: 確かめのあと Qwen4 を POST /models/unload で降ろし、17:52(08:52 UTC)に ssh で見た: Router の /models は 8 つとも unloaded、VRAM 12 MiB、comfyui.service は inactive・qwen38.service は active(流す前と同じ。enabled も comfyui = disabled・qwen38 = enabled のまま)、lora-train-* は 0 件、Xid 0 件。chibihamuntu の ~/.config/nix-config は触っていない(develop...origin/develop のまま)。一時に写したスクリプト(~/tmp/nix-config-issue13)は消し、流す前の preset・unit の控え(~/tmp/issue13-before/)と流したログ(~/tmp/issue13-install.log)は残した。agent/13 の commit は 125163e(実装・テスト・文書)と cc616db(実機で計った値を docs/ubuntu-server.md に、chibihamuntu.env のコメントを「実機に入れた」に)の 2 つで、どちらも署名つき、git status はきれい(docs/issues/ は含めていない)。最後の報告に本人がすること(chibihamuntu の git pull、Mac の home-manager switch)を書いた
- 2026-12-07 17:53 [agent] 実装レビュー開始。指定の develop..agent/13 は 1bc79d5・547a642 の2コミット、12ファイル。コードは変更せず、共有ファイルの取得・sha256・ハードリンク、Router preset、既存ホストとCORS維持を中心に確認する。
- 2026-12-07 17:53 [agent] 差分の重要経路を確認。SC117のrevision・本体sha256は指定どおり。既存の00002・mmprojは停止前に検証し、同一inodeは1回だけ検証、取得済みの共有ファイルは再取得しない。presetは元Qwen4と同じ関数・同じ設定で追加、unit生成とCORSは変更なし。現時点で具体的な差し戻し不具合は見つかっていない。
- 2026-12-07 17:55 [agent] 追加Codexプロファイルのnix eval(--offline・lock更新なし)成功。全312テストをdevelopの一時展開と比較して実行したが、こちらの起動がmacOS標準Bashになり、未変更のcase-fanスクリプトがmapfile未対応で失敗。Bash 5を明示して検証を完了する。Qwen系の失敗はこの実行では出ていない。
- 2026-12-07 17:58 [agent] Bash 5.3.9をTEST_BASH・BASH_FOR_TESTSに明示しLC_ALL=C、BASE_REPO=git archive developで全312テストが成功(skipped=47)。新規モデルの取得・ハードリンク・再実行、共有ファイル不一致時の停止、ホスト別preset、元Qwen4・CORSとの比較を含む。追加CodexプロファイルのNix評価も成功。コード変更・コミットなし、実機のモデルload/unloadやサービス停止は行っていない。
- 2026-12-07 17:58 [agent] レビュー結論: 差し戻す不具合0件、残してよい指摘0件、REVIEW_OK。追加で実機のHTTPS /modelsをGET(読むだけ)し、元Qwen4とabliteratedの両方を確認。abliteratedはloadedでn-cpu-moe=16・共有mmproj・override-tensor・CORSが指定どおり。推論の再実行や状態変更はせず、短い問いへの応答・VRAM/速度は既存の実装作業ログを根拠とした。
- 2026-12-07 17:58 [agent] 実装レビュー(gpt-6.1-sol)が終わった: 差し戻す不具合 0 件、残してよい指摘 0 件。
- 2026-12-07 17:58 [agent] develop に入れた(2 件、5013625)。origin/develop へ push した。worktree を片付けた
- 2026-12-07 17:58 [agent] 完了

## エージェントの結果(2026-12-07 17:58)

実装レビュー(gpt-6.1-sol)

差し戻す不具合 0 件、残してよい指摘 0 件。

## 差し戻す不具合
なし。

## 残してよい指摘
なし。

確認:
- `develop..agent/13` の2コミットをレビュー。共有ファイルのsha256検証・再利用、ホスト別preset、元Qwen4とCORSの維持を確認。
- Bash 5.3.9・`LC_ALL=C`・`BASE_REPO=develop`で全312テスト成功（47件スキップ）。追加CodexプロファイルのNix評価も成功。
- 実機の `/models` を読むだけで確認。元Qwen4とabliteratedが登録され、abliteratedは`loaded`。推論・VRAM・速度は既存の作業ログを根拠とし、再実行していない。

コード変更・コミットなし。作業ログ記録済み。

REVIEW_OK

## エージェントの結果(2026-12-07 17:58)

chibihamuntu の Router に `Qwen4-35B-A3B-abliterated-UD-Q6_K_XL` が入り、読み込んで答えが返るところまで確かめました。完了条件は 11 個とも印を付けてあります。

## 入れたもの

- **変数**: `QWEN4_ABLITERATED_INSTALL`(既定 0、`chibihamuntu.env` だけ 1、`dekahamuntu.env` は 0)。
- **ファイル**: 新しく取ったのは本体 00001(30,450,999,392 バイト)だけです。00002 は元の Qwen4 の 00002 のハードリンク(同じ inode、リンク数 2)、mmproj は同じファイルを指します。置き場の増えは本体ちょうどの 30.45GB でした。
- **sha256**: 3 つとも issue の値と合っています(実機で `sha256sum` を流して確かめました)。
- **preset**: 前からある 7 つの節は 1 バイトも変わらず、末尾に abliterated の節が 1 つ付いただけです。`n-cpu-moe` と MTP は Qwen4 と共有で、別の値にはできません。
- **unit**: `qwen38.service` は流す前と同じで、`--cors-origins https://chibihamuntu.tailded45d.ts.net:8443` も残っています。tailnet の 8443 の `/v1/models` は 200 で新しいモデルを含みます。
- **codex**: `codex -p qwen-local-qwen4-abliterated` を足しました。Pi・Qwen Code・omp の一覧には足していません。

## 実機で計った値

`n-cpu-moe = 16`、MTP なし、ComfyUI は止まっている状態で、短い問いを 1 回ずつ流した値です。

| | abliterated | 元の Qwen4 |
|---|---|---|
| 読み込みの時間 | 100 秒 | 94 秒 |
| VRAM(読み込んだあと → 答えのあと) | 21,456 → 21,474 MiB | 21,456 → 21,474 MiB |
| 入力の速さ(31 トークン) | 79.2 tok/s | 36.0 tok/s |
| 生成の速さ | 48.9 tok/s | 52.4 tok/s |

- Xid は流す前も後も 0 件です。
- 長い問い(数万トークン)のあとの VRAM の一番高いところは計っていません。
- どちらのモデルの答えにも、簡体字やハングルなどが 1〜2 か所まじっていました。元の Qwen4 でも出るので abliteration のせいではなさそうですが、原因は調べていません。

## 実機のいまの状態

- Router のモデルは 8 つとも unloaded です。流す前に載っていた Qwen4 は降ろしたままなので、使うときは読み込み直してください。
- `comfyui.service` は inactive、`qwen38.service` は active で、流す前と同じです。
- `~/.config/nix-config` は触っていません。スクリプトは一時ディレクトリに写して流し、その写しは消しました。
- `~/tmp/issue13-before/`(流す前の preset と unit の控え)と `~/tmp/issue13-install.log` は残してあります。要らなければ消してください。

## 本人がすること

1. **chibihamuntu で `git pull`**: develop に入ったあと、`cd ~/.config/nix-config && git pull`。スクリプトを流し直す必要はありません。
2. **Mac で `home-manager switch`**: `codex -p qwen-local-qwen4-abliterated` のプロファイルが入ります。

## 気づいたこと(今回は直していません)

- **sha256 の確かめの時間**: スクリプトは流すたびに、止める前に 00002(21.76GB)と mmproj の sha256 を確かめます。ページキャッシュに載っていないと 1 分前後かかる見積もりです(22GB だけを計った値ではありません)。
- **テストのロケール**: この Mac で `LANG=ja_JP.UTF-8` のまま nix の ba…
