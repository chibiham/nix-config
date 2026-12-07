---
status: done
created: 2026-12-07
updated: 2026-12-07
assignee: agent
goal:
  - text: "install-qwen38-ubuntu.sh が書く unit に、そのホストの 8443 の origin だけが --cors-origins として入る: chibihamuntu は qwen38.service に https://chibihamuntu.tailded45d.ts.net:8443、dekahamuntu は qwen38.service と qwen38-dual.service の両方に https://dekahamuntu.tailded45d.ts.net:8443。--agent は残り、* やほかの origin は入らない(tests/ のテストで確かめる)"
    done: true
  - text: origin が決まらないホスト(設定ファイルのないホスト、値が空・読めないとき)では、--cors-origins を付けず unit は前と同じになり、スクリプトは失敗せず Router を起こす(テストで確かめる)
    done: true
  - text: 変更の前(BASE_REPO=origin/develop)と比べて、unit の差は --cors-origins の 1 行だけ(chibihamuntu の qwen38.service、dekahamuntu の qwen38.service と qwen38-dual.service)で、preset と、止める・起こす・取得するコマンドは前と同じ。python3 -m unittest discover -s tests と shellcheck が通る
    done: true
  - text: llama.cpp 0.6.0 の llama-server が --cors-origins を受けて起動することを Mac の 0.6.0 で確かめてある(dekahamuntu で switch の前に unit を入れ替えても Router が起動する)。受けないと分かったら、switch のあとに流す順を手順に書き、古い版のホストでは Router が起動しなくならない形にする
    done: true
  - text: chibihamuntu で unit を入れ替える前に、Router の /models(読み込まれているモデル)・ComfyUI の /queue・lora-train の unit を見て、モデルが読み込まれている・job がある・学習中のどれかなら、入れ替えずに止まって本人に聞く
    done: true
  - text: "chibihamuntu の unit の入れ替えで、ComfyUI を止めず、モデルを取りに行かず、preset を書き換えない: 入れ替えの前後で ~/.config/llama.cpp/qwen38-models.ini の sha256 が同じで、comfyui.service の状態(active か)が同じ"
    done: true
  - text: chibihamuntu で、恒久対応の unit に入れ替えて応急の drop-in(qwen38.service.d/cors-origins.conf)を消したあと、systemctl --user cat qwen38.service に drop-in がなく ExecStart に --cors-origins があり、tailnet から https://chibihamuntu.tailded45d.ts.net:8443/props と /v1/models が 200(Origin なしと同じ origin)、Origin https://evil.example は 403
    done: true
  - text: docs/ubuntu-server.md の qwen38 の節に、1.1.1 からの CORS の扱い(--agent のとき既定が localhost になること、--cors-origins に渡す値とその決め方、* に戻さない理由)が書いてあり、「dekahamuntu」の節の「unit と preset は変わらない」が今の形に直っている。env に変数を足したなら hosts/ubuntu/README.md の表にもある
    done: true
  - text: "変更が origin の develop に入っていて、最後の報告に本人がすること(dekahamuntu: git pull → switch → 流すスクリプトと、そのとき止まるもの → 8443 の /props が 200・evil.example が 403 の確かめ方)が書いてある"
    done: true
---
# llama.cpp 1.1.1 で tailnet の 8443 から Router が 403 になるのを直す(--agent のときの CORS)

## 内容

本人(2026-12-07)「https://chibihamuntu.tailded45d.ts.net:8443 にアクセスするとapi key求められてしまうんだけど」

## 分かったこと(執事、2026-12-07)
- chibihamuntu は issue 11 で llama.cpp 1.1.1(build 12977)になった。1.1.1 は `--agent`(または tools・MCP)を付けると、`--cors-origins` の既定を `*` から localhost に絞る(help: "for security reasons, this will limit --cors-origins to localhost by default"。起動のログ: "server tools, MCP servers or MCP proxy are enabled, using localhost as default CORS origin (change via --cors-origins)")
- Tailscale Serve(8443 → 127.0.0.1:8080)経由のリクエストは Host が `chibihamuntu.tailded45d.ts.net:8443` なので、Origin が無いもの(codex の `POST /v1/responses`、`/v1/models`)も含めて 403 になる。Web UI は `/props` などが 403 になるので API キーを求める画面を出す
- 一時の llama-server(ポート 18080)で確かめた: `--cors-origins https://chibihamuntu.tailded45d.ts.net:8443` を足すと、Origin なし・同じ origin は 200、ほかの origin(`https://evil.example`)は 403 のまま
- 応急で chibihamuntu に drop-in を置いた: `~/.config/systemd/user/qwen38.service.d/cors-origins.conf`(`Environment=LLAMA_ARG_CORS_ORIGINS=https://chibihamuntu.tailded45d.ts.net:8443`)。daemon-reload と restart のあと、tailnet から `/props` が 200
- dekahamuntu はまだ 0.6.0 で、次の switch で同じことになる(`--agent` あり、8443 も Serve している)

## やること
- `scripts/install-qwen38-ubuntu.sh` が書く `qwen38.service` に、そのホストの tailnet の origin(`https://<ホスト名>.<tailnet>.ts.net:8443`)を `--cors-origins` で渡す。値はホストの env(`hosts/ubuntu/<ホスト名>.env`)で決めるか、`tailscale status --json` の `Self.DNSName` から作る(どちらにするかは実装で決めてよい。読めないときに Router が起動しなくならないこと)。`--agent` はそのまま(本人が入れたもの)
- ほかの origin は通さない(`*` に戻さない。`--agent` はシェル実行・ファイル編集を含むので)
- `docs/ubuntu-server.md` の qwen38 の節に、1.1.1 からの CORS の扱いと `--cors-origins` を書く
- 応急の drop-in(上)は、恒久対応のあとに消す手順を本人がすることに書く(実機でエージェントが消してもよい)

## 完了条件
- スクリプトが書く unit(chibihamuntu と dekahamuntu の両方の値で)に、そのホストの 8443 の origin だけが `--cors-origins` として入る(テストか、スクリプトの dry-run・生成物の diff で確かめる)
- chibihamuntu で、恒久対応の unit に入れ替えて drop-in を消したあとも、tailnet から `https://chibihamuntu.tailded45d.ts.net:8443/props` と `/v1/models` が 200、Origin `https://evil.example` は 403
- 本人がすることが issue に書いてある(dekahamuntu の switch のあとに流すもの)

## 作業ログ

- 2026-12-07 10:07 [me] 完了条件の案を有効にした(ゴールのタスクにした)
- 2026-12-07 10:09 [agent] 着手。方針: origin はホストの env(TAILSCALE_DNS_NAME。既定は空)から https://<名前>:<8443> を作る(tailscale の状態に頼らず、テストと --check と同じく checkout から決まる)。chibihamuntu の入れ替え用に install-qwen38-ubuntu.sh --unit-only(止めない・取らない・preset を書かない)を足す
- 2026-12-07 10:11 [agent] 完了条件 3 を済みにした: Mac の ~/.nix-profile/bin/llama-server(version: 0.6.0 (build 11429, commit d812350))を Router の形で起こした: --models-preset <空の ini> --models-max 1 --host 127.0.0.1 --port 4560 --jinja --cors-origins https://dekahamuntu.tailded45d.ts.net:8443 --agent → 落ちずに listening、/health が返る。--help にも --cors-origins がある(env は LLAMA_ARG_CORS_ORIGINS)。Host を 127.0.0.1 と dekahamuntu.tailded45d.ts.net:8443、Origin をなし・同じ origin・https://evil.example の組で /props と /v1/models を叩くと全部 200(0.6.0 はサーバーで断らず、Access-Control-Allow-Origin に渡した origin を返すだけ)。なので dekahamuntu は switch の前に unit を入れ替えても Router は起動し、tailnet からも通る。evil.example が 403 になるのは 1.1.1 にしてから(switch のあと)
- 2026-12-07 10:47 [agent] 完了条件 4 を済みにした: 入れ替えの直前(2026-12-07 01:47:17 UTC)に ssh で見た: curl http://127.0.0.1:8080/models → 7 つとも status.value が unloaded。curl http://127.0.0.1:8188/queue → つながらない(comfyui.service は inactive なので job はない)。systemctl --user list-units --all 'lora-train-*.service' → 0 件(is-active は rc 4)。nvidia-smi は 12MiB・0%・プロセスなし。どれにも当たらないので入れ替えへ進んだ。スクリプトの --unit-only も、書く前に同じ 3 つを見て「Router に載っているモデルはありません/ComfyUI につながらないので止まっているものとして進みます/LoRA 学習は動いていません」と出した
- 2026-12-07 10:47 [agent] 完了条件 5 を済みにした: chibihamuntu で install-qwen38-ubuntu.sh --unit-only(作業ツリーの scripts/ と hosts/ を /tmp/nix-config-issue12 に rsync して流した。sha256 は作業ツリーと同じ)。前後で sha256sum ~/.config/llama.cpp/qwen38-models.ini は 2215713d62946ad6…12e4812b のまま、mtime も 2026-12-07 00:14:21 UTC のまま。systemctl --user is-active comfyui.service は前も後も inactive(起こしても止めてもいない)。スクリプトの出力は unit の diff(+ --cors-origins の 1 行)・daemon-reload・qwen38.service の try-restart だけで、aria2c・uvx・preset の書き出し・stop は走っていない(--unit-only の経路。テスト UnitOnlyTests.test_rewrites_old_unit_and_try_restarts でも確かめている)
- 2026-12-07 10:47 [agent] 完了条件 6 を済みにした: 2026-12-07 01:47 UTC。応急の drop-in(qwen38.service.d/cors-origins.conf)をどけて(ディレクトリも消した)から --unit-only で unit を書き直し、Router は 2 秒で応答。systemctl --user cat qwen38.service は unit のファイル 1 つだけで ExecStart に「--cors-origins https://chibihamuntu.tailded45d.ts.net:8443」、systemctl --user show -p DropInPaths は空、Environment は LD_LIBRARY_PATH だけ(LLAMA_ARG_CORS_ORIGINS なし)、動いている llama-server の引数にも --cors-origins がある。Mac から tailnet 越しに curl: /props と /v1/models は Origin なし 200・Origin https://chibihamuntu.tailded45d.ts.net:8443 で 200・Origin https://evil.example で 403(/v1/models は 7 モデルを返す)
- 2026-12-07 10:55 [agent] 完了条件 0 を済みにした: tests/test_qwen_cors_origins.py の FullInstallTests(にせのコマンドの環境で install-qwen38-ubuntu.sh を流す): test_chibihamuntu は qwen38.service に「--cors-origins https://chibihamuntu.tailded45d.ts.net:8443」がちょうど 1 行・--agent が残る・* がない・unit は qwen38.service だけ。test_dekahamuntu_both_units は qwen38.service と qwen38-dual.service の両方に https://dekahamuntu.tailded45d.ts.net:8443 が 1 行ずつ。python3 -m unittest tests/test_qwen_cors_origins.py → Ran 47 tests, OK(skipped=3、macOS の bash 3.2)。実機の chibihamuntu でも同じ 1 行が入った(条件 6)
- 2026-12-07 10:55 [agent] 完了条件 1 を済みにした: 同じテストファイルで確かめた。設定ファイルのないホスト(nohost-test): FullInstallTests.test_host_without_config_file(--cors-origins なし・終了コード 0・systemctl --user start qwen38.service が流れる・注意も出ない)と SameAsBeforeTests.test_host_without_config_file(unit が origin/develop と同じ)。値が空・行がない: EnvFileWithoutValueTests.test_empty_or_missing_value(リポジトリの写しで chibihamuntu.env の値を空にする/行を消す → --cors-origins なし・Router を起こす・unit は origin/develop の chibihamuntu の unit と同じ)。読めない値: test_malformed_values_warn_and_leave_out_the_line(*、https://x.ts.net、空白・カンマ入り、. のない名前、- で始まる、末尾の .、大文字、だめなポート → 終了コード 0・標準エラーに注意・--cors-origins なし・Router を起こす・値が空のときと同じ unit)。なお env の書き方が := なので、呼び出し側で TAILSCALE_DNS_NAME="" を渡しても env ファイルの値が使われる(ほかの変数と同じ決まり)
- 2026-12-07 10:55 [agent] 完了条件 2 を済みにした: origin/develop(781a345)の worktree を BASE_REPO に渡して比べた。tests/test_qwen_cors_origins.py の SameAsBeforeTests: chibihamuntu の qwen38.service、dekahamuntu の qwen38.service・qwen38-dual.service は、足された行が --cors-origins の 1 行だけ・消えた行なし。nohost-test の unit は同じ。3 ホストとも preset(~/.config/llama.cpp の全部)・流したコマンドの記録(stop・start・enable・aria2c・uvx・tailscale)・終了コード・出力は同じ。全体: PATH の先頭に bash 5.3 を置いて BASE_REPO=… python3 -m unittest discover -s tests → Ran 292 tests, OK(skipped=44)、BASE_REPO なしでも OK(skipped=56)。shellcheck -x(nix shell nixpkgs#shellcheck、0.11.0)を install-qwen38-ubuntu.sh・lib/ubuntu-host.sh・lib/comfyui.sh・両ホストの env に流して rc=0・指摘なし。注意: macOS の bash 3.2 のままだと tests/test_case_fan_control.py の 93 件が落ちる(mapfile を使うので bash 4 以降が要る、とそのテストの頭に書いてある。origin/develop でも同じで、今回の変更とは関係ない)
- 2026-12-07 10:55 [agent] 完了条件 7 を済みにした: docs/ubuntu-server.md の「Qwen3.8」の節に「Tailscale Serve 越しの 403 と --cors-origins」を足した(--agent のとき既定が localhost になること、0.6.0 は断らず 1.1.1 から 403 で断ること、渡す値 https://<TAILSCALE_DNS_NAME>:8443 と調べ方(tailscale status --json の Self.DNSName)、tailscale に聞かず env に書く理由、空・形が違うときの動き、* に戻さない理由、--unit-only の使い方、確かめ方、drop-in の片付けが済んだこと)。「dekahamuntu」の節は「preset は変わらない。unit には --cors-origins の 1 行が足される」と、git pull → switch → --unit-only の手順に直した。hosts/ubuntu/README.md の表に TAILSCALE_DNS_NAME の行がある(25 行目)。CLAUDE.md の scripts の一覧も直した。git diff で読んで確かめた
- 2026-12-07 10:55 [agent] 完了条件 8 を済みにした: 変更は agent/12 に commit 15caa02(署名つき。git status は空、origin/develop 781a345 からの差は 9 ファイル)。issue の worktree なので、develop への取り込みと origin への push は TASK_DONE のあとに subako がする(自分では push していない。origin の develop に入ったことは、この時点ではまだ確かめていない)。最後の報告に、本人がすること(dekahamuntu: git pull → switch → install-qwen38-ubuntu.sh --unit-only と、そのとき止まるもの → 8443 の /props が 200・evil.example が 403 の確かめ方。chibihamuntu は git pull だけ)を書いた
- 2026-12-07 10:56 [agent] 実装レビュー開始。指定の develop..agent/12 は a7156b0 の1コミット・9ファイル。コードは変更せず、CORSの許可範囲と --unit-only の既存運用への影響、完了条件の証拠を確認する。
- 2026-12-07 10:56 [agent] 読取専用で実機確認: chibihamuntu の qwen38.service は --cors-origins https://chibihamuntu.tailded45d.ts.net:8443 と --agent を持ち active、DropInPaths は空、Environment に応急の LLAMA_ARG_CORS_ORIGINS なし。tailnet の /props・/v1/models は Origin なし/同一originで各200、evil.exampleで各403。両ホストのunit生成・--unit-onlyの回帰テストを実行中。
- 2026-12-07 10:57 [agent] レビュー完了: develop..agent/12(a7156b0)に差し戻す不具合0件・残してよい指摘0件、REVIEW_OK。python3 -B -m unittest -v tests/test_qwen_cors_origins.py tests/test_comfyui_instances.py は79件中60件成功・19件skip(BASE_REPO/AI_MODE_SCRIPT未設定)。両ホストのorigin限定unit生成と --unit-only の停止条件を確認。chibihamuntu実機のdrop-inなし・200/403も読取専用で確認済み。dekahamuntuのswitch後の操作はdocs/ubuntu-server.md:1152-1164に記載。コード変更・コミット・サービス操作なし。
- 2026-12-07 10:57 [agent] 実装レビュー(gpt-6.1-sol)が終わった: 差し戻す不具合 0 件、残してよい指摘 0 件
- 2026-12-07 10:57 [agent] develop に入れた(1 件、284bbb3)。origin/develop へ push した。worktree を片付けた
- 2026-12-07 10:57 [agent] 完了

## エージェントの結果(2026-12-07 10:57)

実装レビュー(gpt-6.1-sol)

差し戻す不具合 0 件、残してよい指摘 0 件

## 差し戻す不具合
なし。

## 残してよい指摘
なし。

## 確認したこと
- 対象: `develop..agent/12`（`a7156b0`）。
- 両ホストの生成 unit に、それぞれの 8443 の origin だけが指定され、`--agent` が維持されることをテストで確認。
- 関連テスト79件: 60件成功、19件スキップ（`BASE_REPO`・`AI_MODE_SCRIPT` 未設定）。
- chibihamuntu 実機: 恒久 unit が稼働し、drop-in なし。tailnet の `/props`・`/v1/models` は Origin なし・同一 origin で200、`https://evil.example` で403。
- dekahamuntu の switch 後の手順は `docs/ubuntu-server.md:1152-1164` に記載。

コード変更・コミット・サービス操作なし。作業ログ記録済み。

REVIEW_OK

## エージェントの結果(2026-12-07 10:57)

chibihamuntu の 8443 は恒久対応に入れ替え済みで、tailnet から `/props` と `/v1/models` が 200、`Origin: https://evil.example` は 403 です。応急の drop-in は消しました。変更は `agent/12` に commit(15caa02)済みで、origin の develop へはこのあと subako が入れます(まだ入っていません)。

## 変えたこと

- **origin の決め方**: ホストの env に `TAILSCALE_DNS_NAME` を足し(既定は空)、`install-qwen38-ubuntu.sh` が `--cors-origins https://<名前>:8443` を 1 行だけ unit に足します。`tailscale status` には聞きません。unit がチェックアウトだけで決まり、テストできるためです。
- **入る値**: chibihamuntu は `qwen38.service` に `https://chibihamuntu.tailded45d.ts.net:8443`、dekahamuntu は `qwen38.service` と `qwen38-dual.service` に `https://dekahamuntu.tailded45d.ts.net:8443`。`--agent` はそのまま、`*` は入りません。
- **決まらないとき**: 値が空・設定ファイルがないホストでは付けず、unit は前と同じです。形が違う値は注意を出して付けずに進み、Router は起動します。
- **`--unit-only [--force]` を足した**: 止めず・取らず・preset を書かずに unit だけ書き直します。書く前に Router のモデル・ComfyUI のキュー・LoRA 学習を見て、どれかに当たれば何も変えずに止まります。起こし直すのは動いている unit だけです。
- **文書**: `docs/ubuntu-server.md` に CORS の節を足し、「dekahamuntu」の節を今の形に直しました。`hosts/ubuntu/README.md` の表と `CLAUDE.md` も直しています。

## 確かめたこと

- **テスト**: `python3 -m unittest discover -s tests` は、origin/develop と比べる形でも比べない形でも全部通りました(292 件)。shellcheck は指摘なしです。
- **変更の前との差**: unit の差は `--cors-origins` の 1 行だけで、preset・流すコマンド・出力は同じです。
- **chibihamuntu の入れ替え**(2026-12-07 01:47 UTC): 直前にモデルが 7 つとも `unloaded`、ComfyUI は停止中、lora-train なしを確かめてから流しました。preset の sha256 と `comfyui.service` の状態(inactive)は前後で同じです。
- **llama.cpp 0.6.0**: Mac の 0.6.0 は `--cors-origins` を受けて起動します。ただし 0.6.0 はサーバーで断らないので、`evil.example` が 403 になるのは 1.1.1 にしてからです。いまの dekahamuntu は `evil.example` にも 200 を返します。

テストについて一点。macOS の bash 3.2 のままだと `tests/test_case_fan_control.py` の 93 件が落ちます。bash 4 以降が要るテストで、origin/develop でも同じです。上の結果は PATH の先頭に bash 5.3 を置いて流したものです。

## 本人がすること

**dekahamuntu**(subako が develop を push したあと):

1. `cd ~/.config/nix-config && git pull`
2. `nix run ~/.config/nix-config#home-manager -- switch --flake ~/.config/nix-config#$USER@dekahamuntu`(llama.cpp が 1.1.1 になる)
3. `~/.config/nix-config/scripts/install-qwen38-ub…
