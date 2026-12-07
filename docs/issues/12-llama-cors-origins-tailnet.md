---
status: todo
created: 2026-12-07
updated: 2026-12-07
assignee: agent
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
