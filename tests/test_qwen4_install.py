"""install-qwen38-ubuntu.sh の Qwen4-35B-A3B（QWEN4_INSTALL・QWEN4_N_CPU_MOE・QWEN4_MTP_DRAFT_N_MAX。issue 11）を、
にせのコマンドの環境で確かめる。にせのコマンドと一時 HOME は tests/test_comfyui_instances.py の Sandbox を使う。

  python3 -m unittest -v tests/test_qwen4_install.py

変更の前と比べるテストは tests/test_comfyui_instances.py の SameAsBeforeTests（BASE_REPO を渡したとき）にある。
abliterated 版（QWEN4_ABLITERATED_INSTALL。issue 13）は切って流す（chibihamuntu の env は 1）。abliterated 版は tests/test_qwen4_abliterated_install.py。
macOS の bash 3.2 でも流れる（TEST_BASH で別の bash を選べる）。
"""

from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_comfyui_instances import REPO, Sandbox  # noqa: E402


REVISION = "85a51187d937d87d799be9a10fa30732ee31432c"
BASE_URL = f"https://huggingface.co/unsloth/Qwen4-35B-A3B-GGUF/resolve/{REVISION}/"
FILES = [
    # (リポジトリの中のパス, 置く名前, sha256)
    ("UD-Q6_K_XL/Qwen4-35B-A3B-UD-Q6_K_XL-00001-of-00002.gguf", "Qwen4-35B-A3B-UD-Q6_K_XL-00001-of-00002.gguf",
     "078773c03d4bbedf5461189204de507bb064c3b6e4cfab6b5b3a24a6d53e7b8d"),
    ("UD-Q6_K_XL/Qwen4-35B-A3B-UD-Q6_K_XL-00002-of-00002.gguf", "Qwen4-35B-A3B-UD-Q6_K_XL-00002-of-00002.gguf",
     "537fac733dd303202d4d13e517fd27eb0726b4e6452a45ae6540fa5db067ba0e"),
    ("mmproj-BF16.gguf", "mmproj-BF16.gguf",
     "db3ccef727493272bd338ca87a3e186caaf5fe442118de1c561f7e07ac15a70e"),
]

SECTION = """
[Qwen4-35B-A3B-UD-Q6_K_XL]
model = /home/chibiham/models/qwen4-35b-a3b/Qwen4-35B-A3B-UD-Q6_K_XL-00001-of-00002.gguf
mmproj = /home/chibiham/models/qwen4-35b-a3b/mmproj-BF16.gguf
override-tensor = per_layer_token_embd=CPU
n-cpu-moe = {n}
temp = 1.0
top-p = 0.95
top-k = 20
min-p = 0.0
"""

# llama-server のまね: 呼ばれたことを書き、state/llama-version があればその中身を出す（state/llama-version-stdout があれば stdout、なければ stderr）
FAKE_LLAMA_SERVER = r'''#!/usr/bin/env python3
import json, os, sys
state = os.environ["FAKE_STATE"]
with open(os.path.join(state, "calls.jsonl"), "a") as f:
    f.write(json.dumps([os.path.basename(sys.argv[0])] + sys.argv[1:]) + "\n")
v = os.path.join(state, "llama-version")
if os.path.exists(v):
    out = sys.stdout if os.path.exists(v + "-stdout") else sys.stderr
    out.write(open(v).read())
'''

NEW_VERSION = "version: 1.1.1 (build 12977, commit 1579b02)\nbuilt with GNU 14.3.0 for Linux x86_64\n"
OLD_VERSION = "version: 0.6.0 (build 11429, commit d812350)\nbuilt with GNU 14.3.0 for Linux x86_64\n"


class Qwen4Base(unittest.TestCase):
    # 流すときに足す環境変数（呼び出しの env が勝つ）。ここでは abliterated 版を切り、Qwen4 だけの形（issue 11 のまま）を確かめる
    default_env = {"QWEN4_ABLITERATED_INSTALL": "0"}

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.sb = self.sandbox("a")

    def tearDown(self):
        self.tmp.cleanup()

    def sandbox(self, name, version=NEW_VERSION):
        sb = Sandbox(Path(self.tmp.name) / name, REPO)
        (sb.bin / "llama-server").write_text(FAKE_LLAMA_SERVER)
        if version is not None:
            (sb.state / "llama-version").write_text(version)
        return sb

    def run_qwen(self, sb=None, host="chibihamuntu", env=None):
        return (sb or self.sb).run("install-qwen38-ubuntu.sh", host=host, env={**self.default_env, **(env or {})})

    def preset(self, sb=None, name="qwen38-models.ini"):
        sb = sb or self.sb
        return (sb.home / ".config/llama.cpp" / name).read_text().replace(str(sb.home), "/home/chibiham")

    def qwen4_aria2c(self, sb=None):
        return [c for c in (sb or self.sb).calls("aria2c") if any("Qwen4-35B-A3B" in a for a in c)]


class ChibihamuntuTests(Qwen4Base):
    def test_downloads_pinned_files_with_checksum(self):
        r = self.run_qwen()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        d = self.sb.home / "models/qwen4-35b-a3b"
        expected = [
            ["aria2c", "--continue=true", "--max-connection-per-server=16", "--split=16", "--min-split-size=16M",
             "--max-tries=0", "--retry-wait=5", f"--dir={d}", f"--out={out}.part",
             f"--checksum=sha-256={sha}", "--check-integrity=true", BASE_URL + remote]
            for remote, out, sha in FILES
        ]
        self.assertEqual(self.qwen4_aria2c(), expected)
        for _remote, out, _sha in FILES:
            self.assertTrue((d / out).is_file())
            self.assertFalse((d / f"{out}.part").exists())
        # ほかのモデルの取り方は変わらない（sha256 の引数を付けない）
        others = [c for c in self.sb.calls("aria2c") if c not in expected]
        self.assertTrue(others)
        for c in others:
            self.assertFalse(any(a.startswith("--check") for a in c), c)
        self.assertIn("Qwen4-35B-A3B UD-Q6_K_XL", r.stdout)
        self.assertEqual(r.stderr.count("⚠"), 0, r.stderr)

    def test_preset_has_section_and_rest_is_unchanged(self):
        r = self.run_qwen()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        off = self.sandbox("off")
        r = self.run_qwen(off, env={"QWEN4_INSTALL": "0"})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.preset(), self.preset(off) + SECTION.format(n=16))
        self.assertEqual(self.sb.unit("qwen38.service"), off.unit("qwen38.service"))
        self.assertEqual(sorted(p.name for p in self.sb.units.iterdir()), ["qwen38.service"])
        self.assertFalse((self.sb.home / ".config/llama.cpp/qwen38-dual-models.ini").exists())
        # 切った形では llama-server の版を見ず、Qwen4 を取らない
        self.assertEqual(off.calls("llama-server"), [])
        self.assertEqual(self.qwen4_aria2c(off), [])
        self.assertEqual(self.sb.calls("llama-server"), [["llama-server", "--version"]])

    def test_n_cpu_moe_override(self):
        r = self.run_qwen(env={"QWEN4_N_CPU_MOE": "19"})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertTrue(self.preset().endswith(SECTION.format(n=19)), self.preset())
        r = self.run_qwen(env={"QWEN4_N_CPU_MOE": "0"})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertTrue(self.preset().endswith(SECTION.format(n=0)))

    def test_mtp_adds_two_lines(self):
        r = self.run_qwen(env={"QWEN4_MTP_DRAFT_N_MAX": "1"})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertTrue(self.preset().endswith(SECTION.format(n=16) + "spec-type = draft-mtp\nspec-draft-n-max = 1\n"),
                        self.preset())

    def test_bad_values_stop_before_stop_and_download(self):
        for env in ({"QWEN4_N_CPU_MOE": "41"}, {"QWEN4_N_CPU_MOE": "abc"}, {"QWEN4_N_CPU_MOE": "-1"},
                    {"QWEN4_N_CPU_MOE": "016"}, {"QWEN4_MTP_DRAFT_N_MAX": "0"}, {"QWEN4_MTP_DRAFT_N_MAX": "7"},
                    {"QWEN4_MTP_DRAFT_N_MAX": "x"}, {"QWEN4_INSTALL": "2"}):
            with self.subTest(env=env):
                sb = self.sandbox("bad-" + "-".join(f"{k}{v}" for k, v in env.items()))
                r = self.run_qwen(sb, env=env)
                self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
                self.assertIn(next(iter(env)), r.stderr)
                self.assertEqual(sb.calls("systemctl"), [])
                self.assertEqual(sb.calls("aria2c"), [])
                self.assertFalse((sb.home / ".config").exists())

    def test_bad_install_value_stops_on_other_hosts_too(self):
        r = self.run_qwen(host="dekahamuntu", env={"QWEN4_INSTALL": "yes"})
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("QWEN4_INSTALL", r.stderr)
        self.assertEqual(self.sb.calls("systemctl"), [])

    def test_rerun_skips_present_files(self):
        self.assertEqual(self.run_qwen().returncode, 0)
        (self.sb.state / "calls.jsonl").unlink()
        r = self.run_qwen()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.sb.calls("aria2c"), [])
        self.assertIn("Qwen4-35B-A3B-UD-Q6_K_XL-00002-of-00002.gguf は取得済みです", r.stdout)

    def test_model_dir_override(self):
        d = self.sb.home / "big/qwen4"
        r = self.run_qwen(env={"QWEN4_MODEL_DIR": str(d)})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertTrue(all(f"--dir={d}" in c for c in self.qwen4_aria2c()))
        self.assertIn("model = /home/chibiham/big/qwen4/Qwen4-35B-A3B-UD-Q6_K_XL-00001-of-00002.gguf\n", self.preset())

    def test_dual_preset_gets_same_section(self):
        r = self.run_qwen(host="nohost-test", env={"QWEN4_INSTALL": "1", "LLM_DUAL_CUDA_DEVICES": "0,1",
                                                   "QWEN4_N_CPU_MOE": "12"})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertTrue(self.preset().endswith(SECTION.format(n=12)))
        self.assertTrue(self.preset(name="qwen38-dual-models.ini").endswith(SECTION.format(n=12)))


class LlamaVersionTests(Qwen4Base):
    def test_old_llama_server_stops_before_anything(self):
        sb = self.sandbox("old", OLD_VERSION)
        r = self.run_qwen(sb)
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("build 11429", r.stderr)
        self.assertIn("home-manager -- switch", r.stderr)
        self.assertEqual(sb.calls("systemctl"), [])
        self.assertEqual(sb.calls("aria2c"), [])

    def test_old_on_stdout_also_stops(self):
        sb = self.sandbox("old-stdout", OLD_VERSION)
        (sb.state / "llama-version-stdout").write_text("")
        r = self.run_qwen(sb)
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertEqual(sb.calls("systemctl"), [])

    def test_unit_binary_is_checked_first(self):
        # unit が起こす ~/.nix-profile/bin/llama-server が古ければ、PATH のものが新しくても止まる
        sb = self.sandbox("profile")
        profile = sb.home / ".nix-profile/bin"
        profile.mkdir(parents=True)
        (profile / "llama-server").write_text("#!/bin/sh\necho 'version: 0.6.0 (build 11429, commit d812350)' >&2\n")
        (profile / "llama-server").chmod(0o755)
        r = self.run_qwen(sb)
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("build 11429", r.stderr)
        self.assertEqual(sb.calls("llama-server"), [])

    def test_exact_minimum_passes(self):
        sb = self.sandbox("min", "version: 1.1.0 (build 12969, commit abcdef0)\n")
        r = self.run_qwen(sb)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)

    def test_unparsable_warns_and_continues(self):
        # build の数のない形（例: 前に思っていた「version: 12977 (1579b02)」）は読めないものとして扱う
        for i, text in enumerate(("llama-server: unknown option\n", "version: 12977 (1579b02)\n")):
            with self.subTest(text=text):
                sb = self.sandbox(f"unknown{i}", text)
                r = self.run_qwen(sb)
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
                self.assertIn("llama-server の build を読めませんでした", r.stderr)
                self.assertEqual(len(self.qwen4_aria2c(sb)), 3)

    def test_just_below_minimum_stops(self):
        sb = self.sandbox("below", "version: 1.1.0 (build 12968, commit abcdef0)\n")
        r = self.run_qwen(sb)
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("build 12968", r.stderr)
        self.assertEqual(sb.calls("systemctl"), [])

    def test_version_command_failing_warns_and_continues(self):
        sb = self.sandbox("fails", None)
        (sb.bin / "llama-server").write_text("#!/bin/sh\nexit 3\n")
        r = self.run_qwen(sb)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("llama-server の build を読めませんでした", r.stderr)


class OtherHostsTests(Qwen4Base):
    def test_no_qwen4_on_dekahamuntu_and_host_without_file(self):
        for host in ("dekahamuntu", "nohost-test"):
            with self.subTest(host=host):
                sb = self.sandbox(host, OLD_VERSION)  # 古い llama-server でも止まらない（版を見ない）
                r = self.run_qwen(sb, host=host)
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
                self.assertEqual(sb.calls("llama-server"), [])
                self.assertEqual(self.qwen4_aria2c(sb), [])
                self.assertNotIn("Qwen4", self.preset(sb))
                self.assertNotIn("Qwen4", r.stdout + r.stderr)
                self.assertFalse((sb.home / "models/qwen4-35b-a3b").exists())
                dual = sb.home / ".config/llama.cpp/qwen38-dual-models.ini"
                if dual.exists():
                    self.assertNotIn("Qwen4", dual.read_text())

    def test_bad_n_cpu_moe_is_ignored_when_off(self):
        # 使わない値では止めない
        r = self.run_qwen(host="dekahamuntu", env={"QWEN4_N_CPU_MOE": "abc", "QWEN4_MTP_DRAFT_N_MAX": "9"})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)


if __name__ == "__main__":
    unittest.main()
