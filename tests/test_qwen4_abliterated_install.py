"""install-qwen38-ubuntu.sh の Qwen4-35B-A3B の abliterated 版（QWEN4_ABLITERATED_INSTALL。issue 13）を、
にせのコマンドの環境で確かめる。にせのコマンド（sha256sum を含む）と一時 HOME は tests/test_comfyui_instances.py の Sandbox を使う。

  python3 -m unittest -v tests/test_qwen4_abliterated_install.py

変更の前のリポジトリ（origin/develop を git worktree add で出した場所）を BASE_REPO に渡すと、変数が 0 の形は前と同じで、
chibihamuntu の既定では差が abliterated の分だけかも確かめる（SameAsBeforeTests）。

  BASE_REPO=/tmp/nixcfg-base python3 -m unittest -v tests/test_qwen4_abliterated_install.py

macOS の bash 3.2 でも流れる（TEST_BASH で別の bash を選べる）。
"""

import difflib
import hashlib
import os
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_comfyui_instances import BASE_REPO, REPO, Sandbox, base_script_has, restore_base_wanted_by  # noqa: E402
from test_qwen4_install import BASE_URL as QWEN4_BASE_URL, FILES as QWEN4_FILES, OLD_VERSION, SECTION, Qwen4Base  # noqa: E402

SCRIPT = "install-qwen38-ubuntu.sh"
AB_REVISION = "d6cec190754f0c03e18b8e20bb48768f55ab6914"
AB_BASE_URL = f"https://huggingface.co/SC117/Qwen4-35B-A3B-abliterated-UD-GGUF/resolve/{AB_REVISION}/"
AB_MAIN = ("UD-Q6_K_XL/Qwen4-35B-A3B-abliterated-UD-Q6_K_XL-00001-of-00002.gguf",
           "Qwen4-35B-A3B-abliterated-UD-Q6_K_XL-00001-of-00002.gguf",
           "408243acd4cf5ac1f1c9c41086cd64b32d96560347fd5c5685a4dc554497c53e")
ENGRAM_SHA = "537fac733dd303202d4d13e517fd27eb0726b4e6452a45ae6540fa5db067ba0e"
VISION_SHA = "db3ccef727493272bd338ca87a3e186caaf5fe442118de1c561f7e07ac15a70e"
AB_ENGRAM = ("UD-Q6_K_XL/Qwen4-35B-A3B-abliterated-UD-Q6_K_XL-00002-of-00002.gguf",
             "Qwen4-35B-A3B-abliterated-UD-Q6_K_XL-00002-of-00002.gguf", ENGRAM_SHA)
AB_VISION = ("mmproj-BF16.gguf", "mmproj-BF16.gguf", VISION_SHA)
ENGRAM = "Qwen4-35B-A3B-UD-Q6_K_XL-00002-of-00002.gguf"
VISION = "mmproj-BF16.gguf"
# 元の Qwen4 の節と同じ形（model だけ違う）
AB_SECTION = SECTION.replace("[Qwen4-35B-A3B-UD-Q6_K_XL]", "[Qwen4-35B-A3B-abliterated-UD-Q6_K_XL]").replace(
    "/Qwen4-35B-A3B-UD-Q6_K_XL-00001-of-00002.gguf", "/Qwen4-35B-A3B-abliterated-UD-Q6_K_XL-00001-of-00002.gguf")
MTP = "spec-type = draft-mtp\nspec-draft-n-max = {m}\n"


def aria2c_call(d, file, base_url):
    remote, out, sha = file
    return ["aria2c", "--continue=true", "--max-connection-per-server=16", "--split=16", "--min-split-size=16M",
            "--max-tries=0", "--retry-wait=5", f"--dir={d}", f"--out={out}.part",
            f"--checksum=sha-256={sha}", "--check-integrity=true", base_url + remote]


def sections(text):
    """preset を「節の名前 → 行の並び」にする"""
    out, name = {}, None
    for line in text.splitlines():
        if line.startswith("["):
            name = line
            out[name] = []
        elif name and line:
            out[name].append(line)
    return out


class AbliteratedBase(Qwen4Base):
    default_env = {}

    def model_dir(self, sb=None):
        return (sb or self.sb).home / "models/qwen4-35b-a3b"

    def place(self, name, sha=None, content=None, sb=None):
        """置き場にファイルを置く。sha を渡すと、にせの sha256sum がその値を返す中身にする"""
        d = self.model_dir(sb)
        d.mkdir(parents=True, exist_ok=True)
        (d / name).write_text(content if content is not None else f"sha256:{sha}")
        return d / name

    def sc117_aria2c(self, sb=None):
        return [c for c in (sb or self.sb).calls("aria2c") if any("/SC117/" in a for a in c)]

    def unsloth_aria2c(self, sb=None):
        return [c for c in (sb or self.sb).calls("aria2c") if any("/unsloth/Qwen4-35B-A3B-GGUF/" in a for a in c)]

    def sha256sum_paths(self, sb=None):
        return [Path(c[1]).name for c in (sb or self.sb).calls("sha256sum")]

    def assert_changed_nothing(self, r, sb=None):
        sb = sb or self.sb
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertEqual(sb.calls("systemctl"), [])
        self.assertEqual(sb.calls("aria2c"), [])
        self.assertFalse((sb.home / ".config").exists())
        self.assertFalse((self.model_dir(sb) / AB_ENGRAM[1]).exists())


class ChibihamuntuTests(AbliteratedBase):
    def test_fresh_install_downloads_only_main_and_links_engram(self):
        r = self.run_qwen()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        d = self.model_dir()
        # SC117 から取るのは本体の 1 つ目だけ（revision を固定、sha256 つき）。Qwen4 の 3 つは前と同じに取り、そのあと
        self.assertEqual(self.sc117_aria2c(), [aria2c_call(d, AB_MAIN, AB_BASE_URL)])
        self.assertEqual(self.unsloth_aria2c(), [aria2c_call(d, f, QWEN4_BASE_URL) for f in QWEN4_FILES])
        aria = self.sb.calls("aria2c")
        self.assertEqual(aria[-1], aria2c_call(d, AB_MAIN, AB_BASE_URL))
        # 2 つ目は Qwen4 の 2 つ目のハードリンク。mmproj は 1 つだけ
        self.assertTrue((d / AB_MAIN[1]).is_file())
        self.assertTrue(os.path.samefile(d / AB_ENGRAM[1], d / ENGRAM))
        self.assertEqual(os.stat(d / ENGRAM).st_nlink, 2)
        self.assertEqual(sorted(p.name for p in d.iterdir()),
                         sorted([AB_MAIN[1], AB_ENGRAM[1], ENGRAM, VISION, QWEN4_FILES[0][1]]))
        # 初めはすでにあるファイルがないので、sha256sum は呼ばない（aria2c が確かめる）
        self.assertEqual(self.sb.calls("sha256sum"), [])
        self.assertIn("ハードリンクにしました", r.stdout)
        self.assertIn("Qwen4-35B-A3B abliterated UD-Q6_K_XL", r.stdout)
        self.assertIn("codex -p qwen-local-qwen4-abliterated", r.stdout)
        self.assertEqual(r.stderr.count("⚠"), 0, r.stderr)

    def test_preset_section_follows_qwen4_with_same_keys(self):
        r = self.run_qwen()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        off = self.sandbox("off")
        r = self.run_qwen(off, env={"QWEN4_ABLITERATED_INSTALL": "0"})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        # 前の preset（Qwen4 の節で終わる）の後ろに、abliterated の節が 1 つ付くだけ
        self.assertTrue(self.preset(off).endswith(SECTION.format(n=16)))
        self.assertEqual(self.preset(), self.preset(off) + AB_SECTION.format(n=16))
        s = sections(self.preset())
        q4, ab = s["[Qwen4-35B-A3B-UD-Q6_K_XL]"], s["[Qwen4-35B-A3B-abliterated-UD-Q6_K_XL]"]
        self.assertEqual(list(s)[-2:], ["[Qwen4-35B-A3B-UD-Q6_K_XL]", "[Qwen4-35B-A3B-abliterated-UD-Q6_K_XL]"])
        self.assertEqual(ab[0], "model = /home/chibiham/models/qwen4-35b-a3b/" + AB_MAIN[1])
        self.assertEqual(q4[1:], ab[1:])  # mmproj（同じファイル）からあとは同じ鍵・同じ値・同じ順
        self.assertNotIn("chat-template-file", "\n".join(ab))
        # unit は Qwen4 だけのときと同じ
        self.assertEqual(self.sb.unit("qwen38.service"), off.unit("qwen38.service"))

    def test_n_cpu_moe_and_mtp_are_shared(self):
        r = self.run_qwen(env={"QWEN4_N_CPU_MOE": "19", "QWEN4_MTP_DRAFT_N_MAX": "2"})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertTrue(self.preset().endswith(SECTION.format(n=19) + MTP.format(m=2) + AB_SECTION.format(n=19)
                                               + MTP.format(m=2)), self.preset())
        s = sections(self.preset())
        self.assertEqual(s["[Qwen4-35B-A3B-UD-Q6_K_XL]"][1:], s["[Qwen4-35B-A3B-abliterated-UD-Q6_K_XL]"][1:])

    def test_rerun_downloads_nothing_and_keeps_link(self):
        self.assertEqual(self.run_qwen().returncode, 0)
        d = self.model_dir()
        inode = os.stat(d / AB_ENGRAM[1]).st_ino
        (self.sb.state / "calls.jsonl").unlink()
        r = self.run_qwen()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.sb.calls("aria2c"), [])
        self.assertEqual(os.stat(d / AB_ENGRAM[1]).st_ino, inode)
        self.assertEqual(os.stat(d / ENGRAM).st_nlink, 2)
        # 共通のファイルを、何か止めるより前に確かめる（ハードリンクの 2 つ目は 1 回だけ読む）
        self.assertEqual(self.sha256sum_paths(), [ENGRAM, VISION])
        calls = self.sb.calls()
        first_systemctl = next(i for i, c in enumerate(calls) if c[0] == "systemctl")
        self.assertTrue(all(i < first_systemctl for i, c in enumerate(calls) if c[0] == "sha256sum"))
        self.assertIn("同じファイル（ハードリンク）です", r.stdout)
        self.assertIn(f"{AB_MAIN[1]} は取得済みです", r.stdout)
        self.assertEqual(r.stderr.count("⚠"), 0, r.stderr)

    def test_present_shared_files_are_verified_and_not_downloaded(self):
        # Qwen4 の 2 つ目と mmproj が置いてある（Qwen4 は切る）: aria2c は本体の 1 つ目だけ、2 つ目はリンク
        engram = self.place(ENGRAM, ENGRAM_SHA)
        self.place(VISION, VISION_SHA)
        r = self.run_qwen(env={"QWEN4_INSTALL": "0"})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.sc117_aria2c(), [aria2c_call(self.model_dir(), AB_MAIN, AB_BASE_URL)])
        self.assertEqual(self.unsloth_aria2c(), [])
        self.assertEqual(self.sha256sum_paths(), [ENGRAM, VISION])
        self.assertTrue(os.path.samefile(self.model_dir() / AB_ENGRAM[1], engram))
        # Qwen4 の節は入らず、abliterated の節だけ
        self.assertNotIn("[Qwen4-35B-A3B-UD-Q6_K_XL]", self.preset())
        self.assertTrue(self.preset().endswith(AB_SECTION.format(n=16)))

    def test_duplicate_engram_is_verified_and_warned(self):
        # abliterated の名前の 2 つ目が、Qwen4 の 2 つ目と別のファイルで置いてある（2 重）: 両方を確かめ、注意を出して使う
        engram = self.place(ENGRAM, ENGRAM_SHA)
        dup = self.place(AB_ENGRAM[1], ENGRAM_SHA)
        r = self.run_qwen()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.sha256sum_paths(), [ENGRAM, AB_ENGRAM[1]])
        self.assertFalse(os.path.samefile(dup, engram))
        self.assertIn("2 重に持っています", r.stderr)
        self.assertEqual(r.stderr.count("⚠"), 1, r.stderr)
        self.assertEqual(self.sc117_aria2c(), [aria2c_call(self.model_dir(), AB_MAIN, AB_BASE_URL)])

    def test_dual_preset_gets_both_sections(self):
        r = self.run_qwen(host="nohost-test", env={"QWEN4_INSTALL": "1", "QWEN4_ABLITERATED_INSTALL": "1",
                                                   "LLM_DUAL_CUDA_DEVICES": "0,1", "QWEN4_N_CPU_MOE": "12"})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        for name in ("qwen38-models.ini", "qwen38-dual-models.ini"):
            with self.subTest(preset=name):
                self.assertTrue(self.preset(name=name).endswith(SECTION.format(n=12) + AB_SECTION.format(n=12)))

    def test_unit_only_does_not_verify_or_download(self):
        self.assertEqual(self.run_qwen().returncode, 0)
        self.place(VISION, content="broken")  # 壊れていても --unit-only は読まない
        (self.sb.state / "calls.jsonl").unlink()
        r = self.sb.run(SCRIPT, "--unit-only", host="chibihamuntu")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("同じです。何もしません", r.stdout)
        self.assertEqual(self.sb.calls("sha256sum"), [])
        self.assertEqual(self.sb.calls("aria2c"), [])


class WithoutQwen4Tests(AbliteratedBase):
    """QWEN4_INSTALL=0 で abliterated 版だけを入れるホスト（設定ファイルのないホストに 1 を渡す）"""

    env = {"QWEN4_ABLITERATED_INSTALL": "1"}

    def test_downloads_shared_files_from_sc117(self):
        off = self.sandbox("off")
        self.assertEqual(self.run_qwen(off, host="nohost-test").returncode, 0)
        r = self.run_qwen(host="nohost-test", env=self.env)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        d = self.model_dir()
        self.assertEqual(self.sc117_aria2c(), [aria2c_call(d, f, AB_BASE_URL) for f in (AB_MAIN, AB_ENGRAM, AB_VISION)])
        self.assertEqual(self.unsloth_aria2c(), [])
        self.assertFalse((d / ENGRAM).exists())
        self.assertEqual(self.sb.calls("sha256sum"), [])
        # Flash-Next の節のあとに、空行 1 つを挟んで abliterated の節
        self.assertEqual(self.preset(), self.preset(off) + AB_SECTION.format(n=16))
        self.assertIn("codex -p qwen-local-qwen4-abliterated", r.stdout)
        self.assertNotIn("codex -p qwen-local-qwen4）", r.stdout)
        # 流し直すと何も取らず、置いた 2 つを確かめる
        (self.sb.state / "calls.jsonl").unlink()
        r = self.run_qwen(host="nohost-test", env=self.env)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.sb.calls("aria2c"), [])
        self.assertEqual(self.sha256sum_paths(), [AB_ENGRAM[1], VISION])

    def test_n_cpu_moe_is_checked(self):
        r = self.run_qwen(host="nohost-test", env={**self.env, "QWEN4_N_CPU_MOE": "abc"})
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("QWEN4_N_CPU_MOE", r.stderr)
        self.assertEqual(self.sb.calls("systemctl"), [])


class StopBeforeChangingTests(AbliteratedBase):
    def test_bad_value_stops(self):
        for host, value, args in (("chibihamuntu", "2", ()), ("chibihamuntu", "yes", ()), ("dekahamuntu", "01", ()),
                                  ("nohost-test", "true", ()), ("chibihamuntu", "2", ("--unit-only",))):
            with self.subTest(host=host, value=value, args=args):
                sb = self.sandbox(f"bad-{host}-{value}-{len(args)}")
                self.place(ENGRAM, ENGRAM_SHA, sb=sb)
                r = sb.run(SCRIPT, *args, host=host, env={"QWEN4_ABLITERATED_INSTALL": value})
                self.assertIn(f"QWEN4_ABLITERATED_INSTALL は 0 か 1 で書いてください: {value}", r.stderr)
                self.assert_changed_nothing(r, sb)
                self.assertEqual(sb.calls("sha256sum"), [])

    def test_bad_shared_file_stops(self):
        cases = [
            # (置くもの: [(名前, 中身)], 合わないファイル, 期待)
            ([(ENGRAM, "sha256:" + "0" * 64), (VISION, "sha256:" + VISION_SHA)], ENGRAM, ENGRAM_SHA),
            ([(ENGRAM, "sha256:" + ENGRAM_SHA), (VISION, "not the mmproj")], VISION, VISION_SHA),
            ([(AB_ENGRAM[1], "x")], AB_ENGRAM[1], ENGRAM_SHA),
            ([(ENGRAM, "sha256:" + ENGRAM_SHA), (AB_ENGRAM[1], "x")], AB_ENGRAM[1], ENGRAM_SHA),
        ]
        for i, (files, bad, expected) in enumerate(cases):
            for env in ({}, {"QWEN4_INSTALL": "0"}):
                with self.subTest(case=i, env=env):
                    sb = self.sandbox(f"sha-{i}-{len(env)}")
                    for name, content in files:
                        self.place(name, content=content, sb=sb)
                    planted_ab = any(name == AB_ENGRAM[1] for name, _ in files)
                    r = self.run_qwen(sb, env=env)
                    self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
                    self.assertEqual(sb.calls("systemctl"), [])
                    self.assertEqual(sb.calls("aria2c"), [])
                    self.assertFalse((sb.home / ".config").exists())
                    path = self.model_dir(sb) / bad
                    content = dict(files)[bad]
                    actual = content[7:] if content.startswith("sha256:") else hashlib.sha256(content.encode()).hexdigest()
                    self.assertIn(f"{path} の sha256 が期待と違います", r.stderr)
                    self.assertIn(f"  期待: {expected}\n", r.stderr)
                    self.assertIn(f"  実際: {actual}\n", r.stderr)
                    self.assertIn(f"rm {path}", r.stderr)
                    if not planted_ab:
                        self.assertFalse((self.model_dir(sb) / AB_ENGRAM[1]).exists())

    def test_bad_engram_with_link_reads_once_and_names_both(self):
        engram = self.place(ENGRAM, content="broken")
        os.link(engram, self.model_dir() / AB_ENGRAM[1])
        r = self.run_qwen()
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertEqual(self.sha256sum_paths(), [ENGRAM])
        self.assertIn("同じファイル（ハードリンク）です。消すなら両方の名前を消します", r.stderr)
        self.assertEqual(self.sb.calls("systemctl"), [])

    def test_old_llama_server_stops(self):
        for host, env, hint in (
                ("chibihamuntu", {}, "（Qwen4 を入れずに流すなら QWEN4_INSTALL=0 QWEN4_ABLITERATED_INSTALL=0）\n"),
                ("nohost-test", {"QWEN4_ABLITERATED_INSTALL": "1"},
                 "（Qwen4 の abliterated 版を入れずに流すなら QWEN4_ABLITERATED_INSTALL=0）\n"),
                # abliterated 版を切れば、出力は前と同じ（最後の行も）
                ("chibihamuntu", {"QWEN4_ABLITERATED_INSTALL": "0"}, "（Qwen4 を入れずに流すなら QWEN4_INSTALL=0）\n")):
            with self.subTest(host=host, env=env):
                sb = self.sandbox(f"old-{host}-{len(env)}", OLD_VERSION)
                self.place(ENGRAM, ENGRAM_SHA, sb=sb)
                r = self.run_qwen(sb, host=host, env=env)
                self.assertIn("build 11429", r.stderr)
                self.assertTrue(r.stderr.endswith(hint), r.stderr)
                self.assert_changed_nothing(r, sb)
                self.assertEqual(sb.calls("sha256sum"), [])


class HostsTests(AbliteratedBase):
    def test_env_values(self):
        line = ': "${{QWEN4_ABLITERATED_INSTALL:={v}}}"\n'
        self.assertIn(line.format(v=1), (REPO / "hosts/ubuntu/chibihamuntu.env").read_text())
        self.assertIn(line.format(v=0), (REPO / "hosts/ubuntu/dekahamuntu.env").read_text())
        self.assertIn(line.format(v=0), (REPO / "scripts/lib/ubuntu-host.sh").read_text())

    def test_not_on_dekahamuntu_and_host_without_file(self):
        for host in ("dekahamuntu", "nohost-test"):
            with self.subTest(host=host):
                sb = self.sandbox(host)
                r = self.run_qwen(sb, host=host)
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
                self.assertEqual(sb.calls("sha256sum"), [])
                self.assertEqual(self.sc117_aria2c(sb), [])
                self.assertNotIn("abliterated", self.preset(sb))
                self.assertNotIn("abliterated", r.stdout + r.stderr)
                dual = sb.home / ".config/llama.cpp/qwen38-dual-models.ini"
                if dual.exists():
                    self.assertNotIn("abliterated", dual.read_text())


def normalized_run(sb, host, env=None):
    r = sb.run(SCRIPT, host=host, env=env)
    units = {p.name: sb.unit(p.name) for p in sorted(sb.units.iterdir())}
    presets = {p.name: p.read_text().replace(str(sb.home), "<HOME>")
               for p in sorted((sb.home / ".config/llama.cpp").iterdir())}
    calls = [[sb.normalize(a) for a in c] for c in sb.calls()]
    return r.returncode, sb.normalize(r.stdout), sb.normalize(r.stderr), units, presets, calls


@unittest.skipUnless(BASE_REPO, "BASE_REPO（変更の前のリポジトリ）が未設定")
class SameAsBeforeTests(AbliteratedBase):
    """変更の前（Qwen4 と --cors-origins を足した後、abliterated 版を足す前）と比べる"""

    def setUp(self):
        super().setUp()
        if not (base_script_has("QWEN4_INSTALL") and base_script_has("cors_origin()")):
            self.skipTest("BASE_REPO は Qwen4（issue 11）か --cors-origins（issue 12）を足す前")
        if base_script_has("QWEN4_ABLITERATED_INSTALL"):
            self.skipTest("BASE_REPO は abliterated 版を足した後")
        self.old = self.sandbox("old")
        self.old.repo = Path(BASE_REPO)

    def run_both(self, host, env=None, twice=False):
        out = []
        for sb in (self.sb, self.old):
            if twice:
                r = sb.run(SCRIPT, host=host, env=env)
                self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
                (sb.state / "calls.jsonl").unlink()
            out.append(normalized_run(sb, host, env))
        # qwen38.service の WantedBy= の 1 行（issue 14）だけは前の値から変わっていてよい（変更の後の unit をその行だけ前の値に戻して比べる）
        new = out[0]
        out[0] = new[:3] + ({n: restore_base_wanted_by(u, host) for n, u in new[3].items()},) + new[4:]
        return out

    def test_zero_forms_are_same(self):
        for host, env in (("dekahamuntu", None), ("nohost-test", None), ("chibihamuntu", {"QWEN4_ABLITERATED_INSTALL": "0"}),
                          ("chibihamuntu", {"QWEN4_ABLITERATED_INSTALL": "0", "QWEN4_INSTALL": "0"})):
            for twice in (False, True):
                with self.subTest(host=host, env=env, twice=twice):
                    self.sb, self.old = self.sandbox(f"n-{host}-{len(env or {})}-{twice}"), \
                        self.sandbox(f"o-{host}-{len(env or {})}-{twice}")
                    self.old.repo = Path(BASE_REPO)
                    new, old = self.run_both(host, env, twice)
                    self.assertEqual(new[0], 0, new[1] + new[2])
                    self.assertEqual(new, old)

    def test_old_llama_with_zero_is_same(self):
        self.sb, self.old = self.sandbox("n-old", OLD_VERSION), self.sandbox("o-old", OLD_VERSION)
        self.old.repo = Path(BASE_REPO)
        r_new = self.run_qwen(self.sb, env={"QWEN4_ABLITERATED_INSTALL": "0"})
        r_old = self.run_qwen(self.old, env={"QWEN4_ABLITERATED_INSTALL": "0"})
        self.assertEqual(r_new.returncode, 1)
        self.assertEqual((r_new.returncode, self.sb.normalize(r_new.stdout), self.sb.normalize(r_new.stderr)),
                         (r_old.returncode, self.old.normalize(r_old.stdout), self.old.normalize(r_old.stderr)))

    def test_chibihamuntu_default_differs_only_by_abliterated(self):
        new, old = self.run_both("chibihamuntu")
        self.assertEqual(new[0], 0, new[1] + new[2])
        # unit（--cors-origins の行を含めて）と標準エラーは同じ
        self.assertEqual(sorted(new[3]), ["qwen38.service"])
        self.assertEqual(new[3], old[3])
        self.assertEqual(new[2], old[2])
        # preset（qwen38-models.ini）は前のものの後ろに abliterated の節が 1 つ付くだけ。chat template は同じ
        self.assertEqual(list(new[4]), list(old[4]))
        self.assertIn("qwen38-models.ini", new[4])
        for name in new[4]:
            extra = AB_SECTION.format(n=16).replace("/home/chibiham", "<HOME>") if name.endswith(".ini") else ""
            self.assertEqual(new[4][name], old[4][name] + extra, name)
        # 流すコマンドは、本体の 1 つ目の取得が足されるだけ（初めはすでにある共通のファイルがないので sha256sum は呼ばない）
        extra = [c for c in new[5] if c not in old[5]]
        self.assertEqual([c for c in new[5] if c not in extra], old[5])
        self.assertEqual(extra, [aria2c_call("<HOME>/models/qwen4-35b-a3b", AB_MAIN, AB_BASE_URL)])
        self.assert_stdout_adds_only_abliterated(old[1], new[1])

    def test_chibihamuntu_rerun_differs_only_by_check(self):
        new, old = self.run_both("chibihamuntu", twice=True)
        self.assertEqual(new[0], 0, new[1] + new[2])
        self.assertEqual((new[2], new[3]), (old[2], old[3]))
        extra = [c for c in new[5] if c not in old[5]]
        self.assertEqual([c for c in new[5] if c not in extra], old[5])
        self.assertEqual(extra, [["sha256sum", f"<HOME>/models/qwen4-35b-a3b/{ENGRAM}"],
                                 ["sha256sum", f"<HOME>/models/qwen4-35b-a3b/{VISION}"]])
        self.assert_stdout_adds_only_abliterated(old[1], new[1])

    def assert_stdout_adds_only_abliterated(self, old, new):
        added, removed = [], []
        for line in difflib.ndiff(old.splitlines(), new.splitlines()):
            if line.startswith("+ "):
                added.append(line[2:])
            elif line.startswith("- "):
                removed.append(line[2:])
        self.assertEqual(removed, [])
        self.assertTrue(added)
        for line in added:
            # abliterated の段・行と、その段の中の mmproj（Qwen4 と同じもの）と sha256 の確かめの行、段の前の空行
            self.assertTrue(line == "" or "abliterated" in line or f"{VISION} は取得済みです" in line
                            or "の sha256 は合っています" in line, line)
