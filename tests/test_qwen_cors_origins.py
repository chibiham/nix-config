"""install-qwen38-ubuntu.sh の --cors-origins（TAILSCALE_DNS_NAME）と --unit-only（issue 12）を、にせのコマンドの環境で確かめる。
にせのコマンドと一時 HOME は tests/test_comfyui_instances.py の Sandbox を使う。

  python3 -m unittest -v tests/test_qwen_cors_origins.py

変更の前のリポジトリを BASE_REPO に渡すと、chibihamuntu・dekahamuntu・設定ファイルのないホストで、
unit が --cors-origins の 1 行だけ違い（設定ファイルのないホストは同じ）、preset・流すコマンド・出力が前と同じかも確かめる。

  BASE_REPO=/tmp/nixcfg-base python3 -m unittest -v tests/test_qwen_cors_origins.py

macOS の bash 3.2 でも流れる（TEST_BASH で別の bash を選べる）。
"""

import hashlib
import json
import shutil
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_comfyui_instances import (  # noqa: E402
    BASE_REPO, REPO, Sandbox, added_and_removed_lines, base_script_has, cors_line, restore_base_wanted_by,
    wanted_by_change,
)
from test_qwen4_install import FAKE_LLAMA_SERVER, NEW_VERSION  # noqa: E402

SCRIPT = "install-qwen38-ubuntu.sh"

# --unit-only が書き直したり起こし直したりしてはいけないときに、呼ばれてはいけない systemctl のコマンド
WRITE_CMDS = ("daemon-reload", "try-restart", "restart", "stop", "start", "enable", "disable")


def make_sandbox(base, repo=REPO):
    sb = Sandbox(base, repo)
    # chibihamuntu は QWEN4_INSTALL=1 なので llama-server の版を見る（1.1.1 にしておく）
    (sb.bin / "llama-server").write_text(FAKE_LLAMA_SERVER)
    (sb.state / "llama-version").write_text(NEW_VERSION)
    (sb.state / "router").mkdir()
    return sb


def cors_lines(text):
    return [line for line in text.splitlines() if "--cors-origins" in line]


def preset_files(sb):
    d = sb.home / ".config/llama.cpp"
    return {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(d.iterdir()) if p.is_file()}


def models_body(*statuses):
    return json.dumps({"object": "list", "data": [
        {"id": f"model-{i}", "status": {"value": s}} for i, s in enumerate(statuses)
    ]})


class Base(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.sb = make_sandbox(Path(self.tmp.name) / "a")

    def tearDown(self):
        self.tmp.cleanup()

    def install(self, host="chibihamuntu", env=None, sb=None):
        r = (sb or self.sb).run(SCRIPT, host=host, env=env)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        return r

    def assert_unit_shape(self, text, origin):
        self.assertEqual(cors_lines(text), [f"  --cors-origins {origin} \\"])
        self.assertIn("\n  --agent\n", text)
        self.assertNotIn("*", text)
        # --cors-origins は ExecStart の中（--jinja の前の 1 行）
        self.assertIn(f"  --cors-origins {origin} \\\n  --jinja \\\n  --agent\n", text)


class FullInstallTests(Base):
    def test_chibihamuntu(self):
        r = self.install()
        self.assert_unit_shape(self.sb.unit("qwen38.service"), "https://chibihamuntu.tailded45d.ts.net:8443")
        self.assertEqual(sorted(p.name for p in self.sb.units.iterdir()), ["qwen38.service"])
        self.assertNotIn("⚠", r.stderr)

    def test_dekahamuntu_both_units(self):
        r = self.install(host="dekahamuntu")
        for name in ("qwen38.service", "qwen38-dual.service"):
            with self.subTest(unit=name):
                self.assert_unit_shape(self.sb.unit(name), "https://dekahamuntu.tailded45d.ts.net:8443")
        self.assertNotIn("⚠", r.stderr)

    def test_host_without_config_file(self):
        r = self.install(host="nohost-test")
        self.assertEqual(cors_lines(self.sb.unit("qwen38.service")), [])
        self.assertIn("\n  --agent\n", self.sb.unit("qwen38.service"))
        self.assertIn(["systemctl", "--user", "start", "qwen38.service"], self.sb.calls("systemctl"))
        self.assertNotIn("TAILSCALE_DNS_NAME", r.stdout + r.stderr)

    def test_empty_value_on_chibihamuntu_keeps_env_file_value(self):
        """リポジトリ全体の `:=` の決まりの確かめ: 呼び出し側が空を渡しても env ファイルの値は上書きされない。

        これは「値が空のとき」の確かめではない（呼び出し側の空は「渡していない」と同じになる）。
        値が空・行がないときは EnvFileWithoutValueTests、設定ファイルのないホストは test_host_without_config_file
        """
        self.install(env={"TAILSCALE_DNS_NAME": ""})
        self.assertEqual(cors_lines(self.sb.unit("qwen38.service")),
                         ["  --cors-origins https://chibihamuntu.tailded45d.ts.net:8443 \\"])

    def test_malformed_values_warn_and_leave_out_the_line(self):
        self.install()
        good = self.sb.unit("qwen38.service")
        expected = good.replace(cors_line("chibihamuntu") + "\n", "")
        self.assertNotEqual(expected, good)
        bad_names = ["*", "*.tailded45d.ts.net", "https://chibihamuntu.tailded45d.ts.net", "a b.ts.net",
                     "foo,bar.ts.net", "nodot", "-bad.ts.net", "bad-.ts.net", "a..ts.net", ".ts.net",
                     "chibihamuntu.tailded45d.ts.net.", "Chibihamuntu.tailded45d.ts.net",
                     "chibihamuntu.tailded45d.ts.net:8443", "chibihamuntu.tailded45d.ts.net/", " ",
                     "chibihamuntu.tailded45d.ts.net https://evil.example", "ch_bi.ts.net", "ちびはむ.ts.net"]
        cases = [({"TAILSCALE_DNS_NAME": v}, "TAILSCALE_DNS_NAME") for v in bad_names]
        cases += [({"QWEN_TAILSCALE_HTTPS_PORT": v}, "QWEN_TAILSCALE_HTTPS_PORT")
                  for v in ("abc", "0", "65536", "08443", "-1", "8443 ", "8443,9443", "99999")]
        for env, name in cases:
            with self.subTest(env=env):
                (self.sb.state / "calls.jsonl").unlink()
                r = self.sb.run(SCRIPT, host="chibihamuntu", env=env)
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
                self.assertIn(name, r.stderr)
                self.assertIn("--cors-origins を付けずに進めます", r.stderr)
                self.assertIn("403", r.stderr)
                self.assertEqual(self.sb.unit("qwen38.service"), expected)
                self.assertIn(["systemctl", "--user", "start", "qwen38.service"], self.sb.calls("systemctl"))

    def test_good_names(self):
        for name in ("a.b", "x-1.tailded45d.ts.net", "0.ts.net"):
            with self.subTest(name=name):
                r = self.install(env={"TAILSCALE_DNS_NAME": name})
                self.assertEqual(cors_lines(self.sb.unit("qwen38.service")), [f"  --cors-origins https://{name}:8443 \\"])
                self.assertNotIn("⚠", r.stderr)

    def test_port_follows_tailscale_https_port(self):
        self.install(env={"QWEN_TAILSCALE_HTTPS_PORT": "9443"})
        self.assertEqual(cors_lines(self.sb.unit("qwen38.service")), [cors_line("chibihamuntu", 9443)])
        self.install(env={"QWEN_TAILSCALE_HTTPS_PORT": "443"})
        self.assertEqual(cors_lines(self.sb.unit("qwen38.service")),
                         ["  --cors-origins https://chibihamuntu.tailded45d.ts.net \\"])
        self.install(host="dekahamuntu", env={"QWEN_TAILSCALE_HTTPS_PORT": "443"})
        self.assertEqual(cors_lines(self.sb.unit("qwen38-dual.service")),
                         ["  --cors-origins https://dekahamuntu.tailded45d.ts.net \\"])


class EnvFileWithoutValueTests(Base):
    """設定ファイルはあるが TAILSCALE_DNS_NAME が空・行がないとき（リポジトリの写しの chibihamuntu.env を書き換えて流す）"""

    LINE = ': "${TAILSCALE_DNS_NAME:=chibihamuntu.tailded45d.ts.net}"\n'

    def copy_repo(self, name, replacement):
        # Sandbox が読むのは <repo>/scripts と、lib/ubuntu-host.sh が読む <repo>/hosts/ubuntu だけ
        repo = Path(self.tmp.name) / name
        for d in ("scripts", "hosts"):
            shutil.copytree(REPO / d, repo / d, symlinks=True)
        env = repo / "hosts/ubuntu/chibihamuntu.env"
        text = env.read_text()
        self.assertEqual(text.count(self.LINE), 1)
        env.write_text(text.replace(self.LINE, replacement))
        return repo

    def test_empty_or_missing_value(self):
        self.install()
        real = self.sb.unit("qwen38.service")
        expected = real.replace(cors_line("chibihamuntu") + "\n", "")
        self.assertNotEqual(expected, real)
        base_unit = None
        # BASE_REPO が --cors-origins を足す前のときだけ、前の unit と比べる（足した後なら、前の unit にも行がある）
        if BASE_REPO and not base_script_has("cors_origin()"):
            base = make_sandbox(Path(self.tmp.name) / "base", Path(BASE_REPO))
            self.install(sb=base)
            base_unit = base.unit("qwen38.service")
        for label, replacement in (("empty", ': "${TAILSCALE_DNS_NAME:=}"\n'), ("missing", "")):
            with self.subTest(env_line=label):
                repo = self.copy_repo(label, replacement)
                sb = make_sandbox(Path(self.tmp.name) / f"sb-{label}", repo)
                r = sb.run(SCRIPT, host="chibihamuntu")
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
                unit = sb.unit("qwen38.service")
                self.assertEqual(cors_lines(unit), [])
                self.assertNotIn("TAILSCALE_DNS_NAME", r.stderr)
                self.assertNotIn("--cors-origins", r.stdout + r.stderr)
                self.assertIn(["systemctl", "--user", "start", "qwen38.service"], sb.calls("systemctl"))
                self.assertEqual(unit, expected)
                if base_unit is not None:
                    # WantedBy= の 1 行（issue 14）だけは前の値から変わっていてよい
                    self.assertEqual(restore_base_wanted_by(unit, "chibihamuntu"), base_unit)


class UnitOnlyTests(Base):
    host = "chibihamuntu"

    def setUp(self):
        super().setUp()
        self.install(host=self.host)
        self.expected = {p.name: p.read_text() for p in self.sb.units.iterdir()}
        self.presets = preset_files(self.sb)
        # Router は動いていて、どのモデルも降ろしてある。ComfyUI はつながらない（にせの curl は /queue がなければ 7）
        (self.sb.state / "router/models").write_text(models_body("unloaded", "unloaded"))
        self.strip_cors()
        (self.sb.state / "calls.jsonl").unlink()

    def strip_cors(self):
        # 前の unit（--cors-origins の行がない）
        for name in self.expected:
            f = self.sb.units / name
            f.write_text("".join(line for line in f.read_text().splitlines(True) if "--cors-origins" not in line))
        self.old = {p.name: p.read_text() for p in self.sb.units.iterdir()}

    def unit_only(self, *args, env=None):
        return self.sb.run(SCRIPT, "--unit-only", *args, host=self.host, env=env)

    def current_units(self):
        return {p.name: p.read_text() for p in self.sb.units.iterdir()}

    def assert_nothing_changed(self, r):
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertEqual(self.current_units(), self.old)
        for cmd in WRITE_CMDS:
            self.assertEqual(self.sb.systemctl_cmds(cmd), [], cmd)
        self.assertEqual(preset_files(self.sb), self.presets)

    def assert_no_install_side_effects(self):
        self.assertEqual(self.sb.calls("aria2c"), [])
        self.assertEqual(self.sb.calls("uvx"), [])
        self.assertEqual(self.sb.calls("tailscale"), [])
        self.assertEqual(self.sb.calls("llama-server"), [])
        self.assertEqual(self.sb.calls("nvidia-smi"), [])
        for cmd in ("stop", "start", "restart", "enable", "disable"):
            self.assertEqual(self.sb.systemctl_cmds(cmd), [], cmd)
        self.assertEqual(preset_files(self.sb), self.presets)

    def test_rewrites_old_unit_and_try_restarts(self):
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.current_units(), self.expected)
        self.assertIn("+" + cors_line(self.host), r.stdout)
        self.assertEqual(self.sb.systemctl_cmds("daemon-reload"), [["systemctl", "--user", "daemon-reload"]])
        self.assertEqual(self.sb.systemctl_cmds("try-restart"),
                         [["systemctl", "--user", "try-restart", *sorted(self.expected, key=lambda n: n != "qwen38.service")]])
        self.assert_no_install_side_effects()
        urls = [c[-1] for c in self.sb.calls("curl")]
        self.assertIn("http://127.0.0.1:8080/models", urls)
        self.assertIn("http://127.0.0.1:8188/queue", urls)
        self.assertIn("http://127.0.0.1:8080/health", urls)
        self.assertIn(["systemctl", "--user", "is-active", "--quiet", "lora-train-*.service"], self.sb.calls("systemctl"))
        self.assertIn("Router が応答しました", r.stdout)
        self.assertIn(f"--cors-origins https://{self.host}.tailded45d.ts.net:8443", r.stdout)

    def test_identical_does_nothing(self):
        for name, text in self.expected.items():
            (self.sb.units / name).write_text(text)
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("同じです。何もしません", r.stdout)
        self.assertEqual(self.sb.calls("systemctl"), [])
        self.assertEqual(self.sb.calls("curl"), [])
        self.assert_no_install_side_effects()

    def test_busy_router(self):
        for status in ("loaded", "loading", "sleeping", "failed"):
            with self.subTest(status=status):
                (self.sb.state / "router/models").write_text(models_body("unloaded", status))
                r = self.unit_only()
                self.assert_nothing_changed(r)
                self.assertIn(f"model-1({status})", r.stderr)
                self.assertIn("--force", r.stderr)

    def test_router_unreadable_is_busy(self):
        cases = [("models.rc", "22"), ("models.rc", "28"), ("models", "not json"), ("models", '{"data": "x"}'),
                 ("models", '{"data": [{"id": "m"}]}')]
        for name, body in cases:
            with self.subTest(file=name, body=body):
                (self.sb.state / "router/models").write_text(models_body("unloaded"))
                (self.sb.state / "router/models.rc").unlink(missing_ok=True)
                (self.sb.state / "router" / name).write_text(body)
                r = self.unit_only()
                self.assert_nothing_changed(r)
                self.assertIn("--force", r.stderr)

    def test_router_down_proceeds(self):
        (self.sb.state / "router/models.rc").write_text("7")
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("止まっているものとして進みます", r.stdout)
        self.assertEqual(self.current_units(), self.expected)

    def test_comfy_queue_busy(self):
        self.sb.set_queue(8188, running=1)
        r = self.unit_only()
        self.assert_nothing_changed(r)
        self.assertIn("キューが空ではありません", r.stderr)

    def test_comfy_queue_unreadable_is_busy(self):
        (self.sb.state / "queue/8188").write_text("{}")
        self.assert_nothing_changed(self.unit_only())

    def test_lora_training(self):
        (self.sb.state / "active/lora-train-chibiham.service").write_text("")
        r = self.unit_only()
        self.assert_nothing_changed(r)
        self.assertIn("LoRA 学習", r.stderr)

    def test_force_skips_checks(self):
        (self.sb.state / "router/models").write_text(models_body("loaded"))
        self.sb.set_queue(8188, running=1)
        (self.sb.state / "active/lora-train-chibiham.service").write_text("")
        r = self.unit_only("--force")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("--force", r.stderr)
        self.assertEqual(self.current_units(), self.expected)
        urls = [c[-1] for c in self.sb.calls("curl")]
        self.assertNotIn("http://127.0.0.1:8080/models", urls)
        self.assertNotIn("http://127.0.0.1:8188/queue", urls)
        self.assertEqual(len(self.sb.systemctl_cmds("try-restart")), 1)
        self.assert_no_install_side_effects()

    def test_stopped_router_is_not_started(self):
        (self.sb.state / "active/qwen38.service").unlink()
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.current_units(), self.expected)
        self.assertEqual(len(self.sb.systemctl_cmds("try-restart")), 1)
        self.assertNotIn("http://127.0.0.1:8080/health", [c[-1] for c in self.sb.calls("curl")])
        self.assertIn("起動し直していません", r.stdout)
        self.assertFalse((self.sb.state / "active/qwen38.service").exists())

    def test_router_not_answering_after_restart(self):
        (self.sb.state / "router/health.rc").write_text("7")
        r = self.unit_only(env={"QWEN_READY_TIMEOUT": "1"})
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("journalctl --user -u qwen38 -n 50", r.stderr)
        self.assertEqual(self.current_units(), self.expected)

    def test_not_installed(self):
        for missing in (self.sb.units / "qwen38.service", self.sb.home / ".config/llama.cpp/qwen38-models.ini"):
            with self.subTest(missing=missing.name):
                saved = missing.read_bytes()
                missing.unlink()
                r = self.unit_only()
                self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
                self.assertIn("--unit-only は導入済みの Router にだけ使えます", r.stderr)
                self.assertEqual(self.sb.calls("systemctl"), [])
                self.assertFalse(missing.exists())
                missing.write_bytes(saved)
        self.assertEqual(self.current_units(), self.old)

    def test_fresh_home_not_installed(self):
        fresh = make_sandbox(Path(self.tmp.name) / "fresh")
        r = fresh.run(SCRIPT, "--unit-only", host=self.host)
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertFalse(fresh.units.exists())
        self.assertEqual(fresh.calls(), [])

    def test_bad_arguments(self):
        for args in (("--bogus",), ("--force",), ("--unit-only", "--bogus"), ("--unit-only", "x")):
            with self.subTest(args=args):
                r = self.sb.run(SCRIPT, *args, host=self.host)
                self.assertNotEqual(r.returncode, 0)
                self.assertIn("--unit-only", r.stderr)
                self.assertEqual(self.current_units(), self.old)
                self.assertEqual(self.sb.calls(), [])

    def test_bad_config_shape_stops(self):
        for env in ({"QWEN_SLEEP_IDLE_SECONDS": "abc"}, {"COMFY_EXTRA_INSTANCES": "gpu1:8188:1"}):
            with self.subTest(env=env):
                r = self.unit_only(env=env)
                self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
                self.assertEqual(self.current_units(), self.old)
                for cmd in WRITE_CMDS:
                    self.assertEqual(self.sb.systemctl_cmds(cmd), [], cmd)

    def test_without_jq_reads_with_python(self):
        # jq のない PATH（にせのコマンドと、スクリプトが使うコマンドだけ）。Router の応答を python3 で読む
        tools = Path(self.tmp.name) / "tools"
        tools.mkdir()
        for name in ("bash", "env", "python3", "cat", "cmp", "diff", "tr", "sed", "head", "mkdir", "dirname", "basename"):
            found = shutil.which(name, path="/usr/bin:/bin")
            self.assertTrue(found, name)
            (tools / name).symlink_to(found)
        path = f"{self.sb.bin}:{tools}"
        self.assertIsNone(shutil.which("jq", path=path))
        cases = [(models_body("unloaded", "loaded"), 1, "model-1(loaded)"), ('{"data": "x"}', 1, "読めませんでした"),
                 ('{"data": [{"id": "m"}]}', 1, "m(不明)"), (models_body("unloaded", "unloaded"), 0, "載っているモデルはありません")]
        for body, rc, text in cases:
            with self.subTest(body=body):
                (self.sb.state / "router/models").write_text(body)
                r = self.unit_only(env={"PATH": path})
                self.assertEqual(r.returncode, rc, r.stdout + r.stderr)
                self.assertIn(text, r.stdout + r.stderr)
        self.assertEqual(self.current_units(), self.expected)


class UnitOnlyDekahamuntuTests(UnitOnlyTests):
    host = "dekahamuntu"

    def test_both_units_and_both_queues(self):
        self.assertEqual(sorted(self.expected), ["qwen38-dual.service", "qwen38.service"])
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.sb.systemctl_cmds("try-restart"),
                         [["systemctl", "--user", "try-restart", "qwen38.service", "qwen38-dual.service"]])
        urls = [c[-1] for c in self.sb.calls("curl")]
        self.assertIn("http://127.0.0.1:8188/queue", urls)
        self.assertIn("http://127.0.0.1:8189/queue", urls)
        self.assertEqual(r.stdout.count("+" + cors_line(self.host)), 2)

    def test_gpu1_queue_busy(self):
        self.sb.set_queue(8189, pending=1)
        self.assert_nothing_changed(self.unit_only())

    def test_only_changed_unit_is_restarted(self):
        (self.sb.units / "qwen38.service").write_text(self.expected["qwen38.service"])
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.sb.systemctl_cmds("try-restart"),
                         [["systemctl", "--user", "try-restart", "qwen38-dual.service"]])
        self.assertEqual(self.current_units(), self.expected)

    def test_missing_dual_preset(self):
        (self.sb.home / ".config/llama.cpp/qwen38-dual-models.ini").unlink()
        r = self.unit_only()
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertEqual(self.current_units(), self.old)


@unittest.skipUnless(BASE_REPO, "BASE_REPO（変更の前のリポジトリ）が未設定")
class SameAsBeforeTests(unittest.TestCase):
    """変更の前と比べる: unit は --cors-origins の 1 行だけ足され、ほかは同じ"""

    def setUp(self):
        if base_script_has("cors_origin()"):
            self.skipTest("BASE_REPO は --cors-origins を足した後（issue 12 の前と比べるテスト。後との比べは test_qwen4_abliterated_install.py）")

    def run_both(self, host):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        out = []
        for name, repo in (("new", REPO), ("old", Path(BASE_REPO))):
            sb = make_sandbox(Path(tmp.name) / name, repo)
            # abliterated 版（issue 13）は切って比べる（前のスクリプトはこの変数を読まない）
            r = sb.run(SCRIPT, host=host, env={"QWEN4_ABLITERATED_INSTALL": "0"})
            units = {p.name: sb.unit(p.name) for p in sorted(sb.units.iterdir())}
            presets = {p.name: p.read_text().replace(str(sb.home), "<HOME>")
                       for p in sorted((sb.home / ".config/llama.cpp").iterdir())}
            calls = [[sb.normalize(a) for a in c] for c in sb.calls()]
            out.append((r.returncode, sb.normalize(r.stdout), sb.normalize(r.stderr), units, presets, calls))
        return out

    def check(self, host, added):
        new, old = self.run_both(host)
        self.assertEqual(new[0], 0, new[1] + new[2])
        self.assertEqual(sorted(new[3]), sorted(old[3]))
        # qwen38.service の WantedBy= の 1 行（issue 14）だけは前の値から変わっていてよい
        wb_added, wb_removed = wanted_by_change(host)
        for name in new[3]:
            with self.subTest(unit=name):
                if added is None:
                    self.assertEqual(restore_base_wanted_by(new[3][name], host), old[3][name])
                else:
                    expected = ([added] + wb_added, wb_removed) if name == "qwen38.service" else ([added], [])
                    self.assertEqual(added_and_removed_lines(old[3][name], new[3][name]), expected)
        # unit のほか（終了コード・出力・preset・流すコマンド）は 1 バイトも違わない
        self.assertEqual((new[0], new[1], new[2], new[4], new[5]), (old[0], old[1], old[2], old[4], old[5]))
        return new

    def test_chibihamuntu(self):
        new = self.check("chibihamuntu", cors_line("chibihamuntu"))
        self.assertEqual(sorted(new[3]), ["qwen38.service"])

    def test_dekahamuntu(self):
        new = self.check("dekahamuntu", cors_line("dekahamuntu"))
        self.assertEqual(sorted(new[3]), ["qwen38-dual.service", "qwen38.service"])

    def test_host_without_config_file(self):
        self.check("nohost-test", None)


if __name__ == "__main__":
    unittest.main()
