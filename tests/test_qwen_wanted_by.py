"""qwen38.service の WantedBy=（QWEN_WANTED_BY）と、--unit-only の印の合わせ直し（issue 14）を、にせのコマンドの環境で確かめる。
にせのコマンドと一時 HOME は tests/test_comfyui_instances.py の Sandbox を使う（にせの systemctl の reenable は、
unit の [Install] に合わせて <置き場>.wants/ の印を書き直す）。

  python3 -m unittest -v tests/test_qwen_wanted_by.py

変更の前と比べるテスト（unit が WantedBy= の 1 行だけ違う）は tests/test_comfyui_instances.py の SameAsBeforeTests（BASE_REPO）。
macOS の bash 3.2 でも流れる（TEST_BASH で別の bash を選べる）。
"""

import os
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_qwen_cors_origins import SCRIPT, WRITE_CMDS, make_sandbox, models_body  # noqa: E402

OLD_WANTED_BY = "WantedBy=comfyui.service"
NEW_WANTED_BY = "WantedBy=default.target"
REENABLE = ["systemctl", "--user", "reenable", "qwen38.service"]
DAEMON_RELOAD = ["systemctl", "--user", "daemon-reload"]


def install_section(text):
    """unit の [Install] の行（節の見出しの後ろ）。[Install] がなければ None"""
    lines = text.splitlines()
    if "[Install]" not in lines:
        return None
    return lines[lines.index("[Install]") + 1:]


class Base(unittest.TestCase):
    host = "chibihamuntu"

    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.sb = make_sandbox(Path(self.tmp.name) / "a")

    def tearDown(self):
        self.tmp.cleanup()

    def install(self, host=None, env=None):
        r = self.sb.run(SCRIPT, host=host or self.host, env=env)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        return r

    def unit_only(self, *args, env=None):
        return self.sb.run(SCRIPT, "--unit-only", *args, host=self.host, env=env)

    def unit_files(self):
        return {p.name: p.read_text() for p in self.sb.units.iterdir() if p.is_file() and not p.is_symlink()}

    def marks(self):
        """qwen38.service の enable の印（<置き場>/qwen38.service）"""
        return sorted(f"{p.parent.name}/{p.name}" for p in self.sb.units.glob("*.*/qwen38.service")
                      if p.parent.name.endswith((".wants", ".requires")))

    def set_marks(self, *dirs):
        for p in self.sb.units.glob("*.*/qwen38.service"):
            p.unlink()
        for d in dirs:
            (self.sb.units / d).mkdir(exist_ok=True)
            os.symlink(self.sb.units / "qwen38.service", self.sb.units / d / "qwen38.service")

    def clear_calls(self):
        calls = self.sb.state / "calls.jsonl"
        if calls.exists():
            calls.unlink()

    def write_cmds(self):
        return [c for c in self.sb.calls("systemctl") if any(cmd in c for cmd in WRITE_CMDS + ("reenable",))]


class InstallTests(Base):
    def test_wanted_by_default_target_on_every_host(self):
        for host in ("chibihamuntu", "dekahamuntu", "nohost-test"):
            with self.subTest(host=host):
                self.install(host=host)
                self.assertEqual(install_section(self.sb.unit("qwen38.service")), [NEW_WANTED_BY])

    def test_env_brings_back_comfyui_service(self):
        for host in ("chibihamuntu", "nohost-test"):
            with self.subTest(host=host):
                self.install(host=host, env={"QWEN_WANTED_BY": "comfyui.service"})
                self.assertEqual(install_section(self.sb.unit("qwen38.service")), [OLD_WANTED_BY])

    def test_dual_unit_has_no_install_section(self):
        # qwen38-dual.service は enable しない unit（[Install] がない）ので、印の合わせ直しの対象にしない
        self.install(host="dekahamuntu")
        self.assertIsNone(install_section(self.sb.unit("qwen38-dual.service")))

    def test_disable_then_enable_then_start(self):
        self.install()
        calls = self.sb.calls("systemctl")
        order = [["systemctl", "--user", "disable", "qwen38.service"],
                 ["systemctl", "--user", "enable", "qwen38.service"],
                 ["systemctl", "--user", "start", "qwen38.service"]]
        for c in order:
            self.assertIn(c, calls)
        self.assertEqual([calls.index(c) for c in order], sorted(calls.index(c) for c in order))


class UnitOnlyChibihamuntuTests(Base):
    """chibihamuntu の今の実機の形（WantedBy=comfyui.service の unit、印は comfyui.service.wants/）からの --unit-only"""

    def setUp(self):
        super().setUp()
        self.install()
        self.expected = self.sb.units.joinpath("qwen38.service").read_text()
        self.old_unit = self.expected.replace("\n" + NEW_WANTED_BY + "\n", "\n" + OLD_WANTED_BY + "\n")
        self.assertNotEqual(self.old_unit, self.expected)
        self.sb.units.joinpath("qwen38.service").write_text(self.old_unit)
        self.set_marks("comfyui.service.wants")
        (self.sb.state / "router/models").write_text(models_body("unloaded", "unloaded"))
        self.clear_calls()

    def make_busy(self):
        (self.sb.state / "router/models").write_text(models_body("unloaded", "loaded"))
        self.sb.set_queue(8188, running=1)
        (self.sb.state / "active/lora-train-chibiham.service").write_text("")

    def test_install_only_difference_reenables_without_restart(self):
        # Router にモデルが載っていても、学習中でも、ComfyUI のキューが空でなくても通る（何も止めない）
        self.make_busy()
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("-" + OLD_WANTED_BY + "\n", r.stdout)
        self.assertIn("+" + NEW_WANTED_BY + "\n", r.stdout)
        self.assertIn("qwen38.service は [Install] だけの違いなので起こし直しません", r.stdout)
        self.assertIn("comfyui.service.wants → default.target.wants", r.stdout)
        self.assertEqual(self.unit_files(), {"qwen38.service": self.expected})
        self.assertEqual(self.write_cmds(), [DAEMON_RELOAD, REENABLE])
        self.assertEqual(self.marks(), ["default.target.wants/qwen38.service"])
        # 確かめも応答待ちもしない
        self.assertEqual(self.sb.calls("curl"), [])
        self.assertNotIn(["systemctl", "--user", "is-active", "--quiet", "lora-train-*.service"], self.sb.calls("systemctl"))
        self.assertTrue((self.sb.state / "active/qwen38.service").exists())

    def test_same_unit_old_mark_only_reenables(self):
        # 前の回が reenable の前で止まったとき: 流し直せば印だけを直す
        self.sb.units.joinpath("qwen38.service").write_text(self.expected)
        self.make_busy()
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("書く中身と同じです", r.stdout)
        self.assertEqual(self.sb.calls("systemctl"), [REENABLE])
        self.assertEqual(self.marks(), ["default.target.wants/qwen38.service"])
        self.assertEqual(self.unit_files(), {"qwen38.service": self.expected})
        self.assertEqual(self.sb.calls("curl"), [])

    def test_after_applying_nothing_happens(self):
        self.assertEqual(self.unit_only().returncode, 0)
        self.clear_calls()
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("書く中身と同じです。何もしません", r.stdout)
        self.assertNotIn("enable", r.stdout)
        self.assertEqual(self.sb.calls("systemctl"), [])
        self.assertEqual(self.sb.calls("curl"), [])
        self.assertEqual(self.marks(), ["default.target.wants/qwen38.service"])

    def test_not_enabled_is_left_alone(self):
        self.set_marks()
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("enable されていない", r.stdout)
        self.assertEqual(self.write_cmds(), [DAEMON_RELOAD])
        self.assertEqual(self.marks(), [])
        self.assertEqual(self.unit_files(), {"qwen38.service": self.expected})
        # unit も同じなら systemctl は何も流さない
        self.clear_calls()
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.sb.calls("systemctl"), [])
        self.assertEqual(self.marks(), [])

    def test_extra_requires_mark_is_reenabled(self):
        self.sb.units.joinpath("qwen38.service").write_text(self.expected)
        self.set_marks("default.target.wants", "foo.target.requires")
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.sb.calls("systemctl"), [REENABLE])
        self.assertEqual(self.marks(), ["default.target.wants/qwen38.service"])

    def test_several_wanted_by(self):
        env = {"QWEN_WANTED_BY": "multi-user.target default.target"}
        self.sb.units.joinpath("qwen38.service").write_text(
            self.expected.replace(NEW_WANTED_BY, "WantedBy=multi-user.target default.target"))
        self.set_marks("default.target.wants")
        r = self.unit_only(env=env)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.sb.calls("systemctl"), [REENABLE])
        self.assertEqual(self.marks(), ["default.target.wants/qwen38.service", "multi-user.target.wants/qwen38.service"])
        self.clear_calls()
        self.assertEqual(self.unit_only(env=env).returncode, 0)
        self.assertEqual(self.sb.calls("systemctl"), [])

    def test_more_than_install_differs_checks_and_restarts(self):
        # --cors-origins の行もない古い unit（[Install] より前も違う）: 今までどおり確かめ、起こし直し、印も合わせ直す
        self.sb.units.joinpath("qwen38.service").write_text(
            "".join(line for line in self.old_unit.splitlines(True) if "--cors-origins" not in line))
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertNotIn("[Install] だけの違い", r.stdout)
        self.assertEqual(self.write_cmds(), [DAEMON_RELOAD, REENABLE,
                                             ["systemctl", "--user", "try-restart", "qwen38.service"]])
        urls = [c[-1] for c in self.sb.calls("curl")]
        self.assertIn("http://127.0.0.1:8080/models", urls)
        self.assertIn("http://127.0.0.1:8188/queue", urls)
        self.assertIn("http://127.0.0.1:8080/health", urls)
        self.assertIn("Router が応答しました", r.stdout)
        self.assertEqual(self.marks(), ["default.target.wants/qwen38.service"])
        self.assertEqual(self.unit_files(), {"qwen38.service": self.expected})

    def test_more_than_install_differs_and_busy_changes_nothing(self):
        stale = "".join(line for line in self.old_unit.splitlines(True) if "--cors-origins" not in line)
        self.sb.units.joinpath("qwen38.service").write_text(stale)
        (self.sb.state / "router/models").write_text(models_body("loaded"))
        r = self.unit_only()
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertEqual(self.write_cmds(), [])
        self.assertEqual(self.marks(), ["comfyui.service.wants/qwen38.service"])
        self.assertEqual(self.unit_files(), {"qwen38.service": stale})

    def test_reenable_failure_fails_and_rerun_fixes(self):
        (self.sb.state / "fail/reenable").write_text("")
        r = self.unit_only()
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertIn("reenable", r.stderr)
        self.assertEqual(self.marks(), ["comfyui.service.wants/qwen38.service"])
        # unit は書いてある。流し直すと印だけを合わせ直す
        self.assertEqual(self.unit_files(), {"qwen38.service": self.expected})
        (self.sb.state / "fail/reenable").unlink()
        self.clear_calls()
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.sb.calls("systemctl"), [REENABLE])
        self.assertEqual(self.marks(), ["default.target.wants/qwen38.service"])

    def test_force_also_reenables(self):
        self.make_busy()
        r = self.unit_only("--force")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.write_cmds(), [DAEMON_RELOAD, REENABLE])


class UnitOnlyDekahamuntuTests(Base):
    """dekahamuntu の今の実機の形（WantedBy=default.target、印は default.target.wants/、qwen38-dual.service は enable しない）"""

    host = "dekahamuntu"

    def setUp(self):
        super().setUp()
        self.install()
        self.expected = self.unit_files()
        self.assertEqual(sorted(self.expected), ["qwen38-dual.service", "qwen38.service"])
        self.set_marks("default.target.wants")
        (self.sb.state / "router/models").write_text(models_body("unloaded"))
        self.clear_calls()

    def test_all_match_does_nothing(self):
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(r.stdout.count("書く中身と同じです。何もしません"), 2)
        self.assertNotIn("enable", r.stdout)
        self.assertEqual(self.sb.calls("systemctl"), [])
        self.assertEqual(self.sb.calls("curl"), [])

    def test_qwen_install_only_and_dual_changed(self):
        # qwen38.service は [Install] だけ、qwen38-dual.service は [Install] より前が違う: 起こし直すのは dual だけ
        qwen = self.sb.units / "qwen38.service"
        qwen.write_text(self.expected["qwen38.service"].replace(NEW_WANTED_BY, OLD_WANTED_BY))
        self.set_marks("comfyui.service.wants")
        dual = self.sb.units / "qwen38-dual.service"
        dual.write_text(dual.read_text().replace("RestartSec=5", "RestartSec=6"))
        (self.sb.state / "active/qwen38-dual.service").write_text("")
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("qwen38.service は [Install] だけの違いなので起こし直しません", r.stdout)
        self.assertNotIn("qwen38-dual.service は [Install] だけの違い", r.stdout)
        self.assertEqual(self.write_cmds(), [DAEMON_RELOAD, REENABLE,
                                             ["systemctl", "--user", "try-restart", "qwen38-dual.service"]])
        self.assertIn("http://127.0.0.1:8080/models", [c[-1] for c in self.sb.calls("curl")])
        self.assertEqual(self.unit_files(), self.expected)
        self.assertEqual(self.marks(), ["default.target.wants/qwen38.service"])

    def test_qwen_install_only_and_dual_same(self):
        # 片方（qwen38.service）だけが [Install] だけの違い、dual は同じ: 書いて daemon-reload するだけ（印は合っている）
        qwen = self.sb.units / "qwen38.service"
        qwen.write_text(self.expected["qwen38.service"].replace(NEW_WANTED_BY, OLD_WANTED_BY))
        (self.sb.state / "router/models").write_text(models_body("loaded"))
        r = self.unit_only()
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.write_cmds(), [DAEMON_RELOAD])
        self.assertEqual(self.sb.calls("curl"), [])
        self.assertIn("起こし直していません", r.stdout)
        self.assertEqual(self.unit_files(), self.expected)
        self.assertEqual(self.marks(), ["default.target.wants/qwen38.service"])

    def test_busy_with_dual_changed_changes_nothing(self):
        qwen = self.sb.units / "qwen38.service"
        old_qwen = self.expected["qwen38.service"].replace(NEW_WANTED_BY, OLD_WANTED_BY)
        qwen.write_text(old_qwen)
        self.set_marks("comfyui.service.wants")
        dual = self.sb.units / "qwen38-dual.service"
        old_dual = dual.read_text().replace("RestartSec=5", "RestartSec=6")
        dual.write_text(old_dual)
        (self.sb.state / "router/models").write_text(models_body("loaded"))
        r = self.unit_only()
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertEqual(self.write_cmds(), [])
        self.assertEqual(self.unit_files(), {"qwen38.service": old_qwen, "qwen38-dual.service": old_dual})
        self.assertEqual(self.marks(), ["comfyui.service.wants/qwen38.service"])


if __name__ == "__main__":
    unittest.main()
