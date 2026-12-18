"""comfyui.service に ~/.secrets/.env.secrets から挙げた名前のシークレットだけを渡す（COMFY_SECRET_ENV。chibiham-ai #138）を確かめる。

- ヘルパー（scripts/comfyui-secret-env.sh）を、にせの .env.secrets で直に流す
- install-comfyui-ubuntu.sh を tests/test_comfyui_instances.py の Sandbox（にせの systemctl・curl など、一時 HOME）で流す

実機（systemd・本物のシークレット）には触らない。

  python3 -m unittest -v tests/test_comfyui_secret_env.py

変更の前のリポジトリを BASE_REPO に渡すと、chibihamuntu の comfyui.service が前のものに 3 行足されただけかも確かめる。

  BASE_REPO=/tmp/nixcfg-base python3 -m unittest -v tests/test_comfyui_secret_env.py

macOS の bash 3.2 でも流れる（TEST_BASH で別の bash を選べる）。
"""

import os
from pathlib import Path
import shlex
import stat
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_comfyui_instances import (  # noqa: E402
    BASE_REPO, BASH, LIVE_MAIN_UNIT, REPO, Sandbox, added_and_removed_lines,
)

HELPER = REPO / "scripts/comfyui-secret-env.sh"

# にせの .env.secrets（update-secrets の op inject が書く形）。値は全部にせもの
FAKE_VALUES = {
    "CIVITAI_TOKEN": "civitai-DUMMY-0001",
    "RCLONE_CONFIG_R2_ACCESS_KEY_ID": "r2-access-DUMMY-0002",
    "RCLONE_CONFIG_R2_SECRET_ACCESS_KEY": "r2-secret-DUMMY-0003",
    "RCLONE_CONFIG_R2_ENDPOINT": "https://dummy.r2.example.com",
    "OPENROUTER_API_KEY": "sk-or-v1-DUMMY_abc-123",
}
FAKE_SECRETS = "".join(f'export {k}="{v}"\n' for k, v in FAKE_VALUES.items())

SECRET_LINES = [
    "ExecStartPre=-/home/chibiham/.local/libexec/comfyui-secret-env %t/comfyui-secret.env OPENROUTER_API_KEY",
    "EnvironmentFile=-%t/comfyui-secret.env",
    "ExecStopPost=-/bin/rm -f %t/comfyui-secret.env",
]

# COMFY_SECRET_ENV が空のときの chibihamuntu の comfyui.service（前と同じ）
CHIBIHAMUNTU_UNIT_EMPTY = """\
[Unit]
Description=ComfyUI
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
WorkingDirectory=/home/chibiham/ComfyUI
Environment=CC=/usr/bin/cc
Environment=CXX=/usr/bin/c++
ExecStart=/home/chibiham/ComfyUI/.venv/bin/python /home/chibiham/ComfyUI/main.py --listen 127.0.0.1 --port 8188 --enable-manager
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
"""

# chibihamuntu の env（COMFY_SECRET_ENV=OPENROUTER_API_KEY）で書く comfyui.service
CHIBIHAMUNTU_UNIT = CHIBIHAMUNTU_UNIT_EMPTY.replace(
    "ExecStart=", "\n".join(SECRET_LINES) + "\nExecStart=", 1)


class HelperTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.secrets = self.dir / "env.secrets"
        self.secrets.write_text(FAKE_SECRETS)
        self.run_dir = self.dir / "run"
        self.run_dir.mkdir()
        self.out = self.run_dir / "comfyui-secret.env"

    def tearDown(self):
        self.tmp.cleanup()

    def run_helper(self, *names, out=None, secrets=None):
        env = {"PATH": os.environ["PATH"], "HOME": str(self.dir), "LC_ALL": "C",
               "COMFY_SECRETS_FILE": str(secrets or self.secrets)}
        r = subprocess.run([BASH, str(HELPER), str(out or self.out), *names],
                           env=env, capture_output=True, text=True)
        # どの値も、標準出力・標準エラーに出ない
        for value in list(FAKE_VALUES.values()) + ["UNSAFE-DUMMY"]:
            self.assertNotIn(value, r.stdout + r.stderr)
        return r

    def assert_private(self):
        self.assertEqual(stat.S_IMODE(self.out.stat().st_mode), 0o600)
        # 一時ファイルを残さない
        self.assertEqual([p.name for p in self.run_dir.iterdir()], [self.out.name])

    def test_passes_only_listed_name(self):
        r = self.run_helper("OPENROUTER_API_KEY")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.out.read_text(), "OPENROUTER_API_KEY=sk-or-v1-DUMMY_abc-123\n")
        self.assert_private()
        self.assertIn("OPENROUTER_API_KEY", r.stderr)
        self.assertEqual(r.stdout, "")

    def test_several_names_in_order(self):
        r = self.run_helper("OPENROUTER_API_KEY", "CIVITAI_TOKEN")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.out.read_text(),
                         "OPENROUTER_API_KEY=sk-or-v1-DUMMY_abc-123\nCIVITAI_TOKEN=civitai-DUMMY-0001\n")

    def test_prefix_of_other_name_is_not_matched(self):
        # OPENROUTER_API_KEY_OLD の行は OPENROUTER_API_KEY として読まない
        self.secrets.write_text('export OPENROUTER_API_KEY_OLD="sk-or-v1-DUMMY_abc-123"\n')
        r = self.run_helper("OPENROUTER_API_KEY")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.out.read_text(), "")

    def test_missing_file_leaves_empty_file_and_succeeds(self):
        self.out.write_text("OPENROUTER_API_KEY=stale\n")
        self.out.chmod(0o644)
        r = self.run_helper("OPENROUTER_API_KEY", secrets=self.dir / "nothing")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.out.read_text(), "")
        self.assert_private()
        self.assertIn("update-secrets", r.stderr)

    def test_missing_key_leaves_empty_file_and_succeeds(self):
        self.secrets.write_text("".join(f'export {k}="{v}"\n' for k, v in FAKE_VALUES.items()
                                        if k != "OPENROUTER_API_KEY"))
        r = self.run_helper("OPENROUTER_API_KEY")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.out.read_text(), "")
        self.assert_private()
        self.assertIn("OPENROUTER_API_KEY は", r.stderr)

    def test_stale_value_does_not_survive_removal(self):
        self.assertEqual(self.run_helper("OPENROUTER_API_KEY").returncode, 0)
        self.assertIn("OPENROUTER_API_KEY=", self.out.read_text())
        self.secrets.write_text('export CIVITAI_TOKEN="civitai-DUMMY-0001"\n')
        r = self.run_helper("OPENROUTER_API_KEY")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.out.read_text(), "")

    def test_invalid_name_is_rejected_with_empty_file(self):
        for name in ("1BAD", "A-B", "A=B", "$X", "A B", "", "OPENROUTER_API_KEY;rm"):
            with self.subTest(name=name):
                self.out.write_text("OPENROUTER_API_KEY=stale\n")
                r = self.run_helper("OPENROUTER_API_KEY", name)
                self.assertEqual(r.returncode, 2, r.stderr)
                self.assertEqual(self.out.read_text(), "")
                self.assertIn("の形ではありません", r.stderr)

    def test_unsafe_value_is_rejected_without_printing_it(self):
        for value in ('UNSAFE-DUMMY$HOME', 'UNSAFE-DUMMY"x', "UNSAFE-DUMMY x", "UNSAFE-DUMMY\\n",
                      "UNSAFE-DUMMY%h", "UNSAFE-DUMMY#x", "UNSAFE-DUMMY'x", "UNSAFE-DUMMY;x"):
            with self.subTest(value=value):
                self.secrets.write_text(f'export OPENROUTER_API_KEY="{value}"\nexport CIVITAI_TOKEN="civitai-DUMMY-0001"\n')
                r = self.run_helper("OPENROUTER_API_KEY", "CIVITAI_TOKEN")
                self.assertEqual(r.returncode, 1, r.stderr)
                # 読めない名前は渡さず、ほかの名前は渡す
                self.assertEqual(self.out.read_text(), "CIVITAI_TOKEN=civitai-DUMMY-0001\n")
                self.assertIn("OPENROUTER_API_KEY の値に使えない文字", r.stderr)

    def test_unquoted_line_is_rejected(self):
        self.secrets.write_text("export OPENROUTER_API_KEY=UNSAFE-DUMMY\n")
        r = self.run_helper("OPENROUTER_API_KEY")
        self.assertEqual(r.returncode, 1, r.stderr)
        self.assertEqual(self.out.read_text(), "")

    def test_last_line_wins(self):
        self.secrets.write_text('export OPENROUTER_API_KEY="old-DUMMY"\nexport OPENROUTER_API_KEY="sk-or-v1-DUMMY_abc-123"\n')
        r = self.run_helper("OPENROUTER_API_KEY")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.out.read_text(), "OPENROUTER_API_KEY=sk-or-v1-DUMMY_abc-123\n")

    def test_bad_arguments(self):
        r = self.run_helper("OPENROUTER_API_KEY", out="relative.env")
        self.assertEqual(r.returncode, 2)
        r = subprocess.run([BASH, str(HELPER), str(self.out)], capture_output=True, text=True)
        self.assertEqual(r.returncode, 2)
        self.assertFalse(self.out.exists())


class InstallTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.sb = Sandbox(Path(self.tmp.name), REPO)
        self.helper = self.sb.home / ".local/libexec/comfyui-secret-env"

    def tearDown(self):
        self.tmp.cleanup()

    def test_chibihamuntu_unit_has_secret_lines_and_helper(self):
        r = self.sb.run("install-comfyui-ubuntu.sh", "--unit-only", host="chibihamuntu")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.sb.unit("comfyui.service"), CHIBIHAMUNTU_UNIT)
        self.assertEqual(self.helper.read_bytes(), HELPER.read_bytes())
        self.assertTrue(os.access(self.helper, os.X_OK))
        self.assertIn(["systemctl", "--user", "restart", "comfyui.service"], self.sb.calls("systemctl"))

    def test_empty_setting_keeps_unit_and_writes_no_helper(self):
        r = self.sb.run("install-comfyui-ubuntu.sh", "--unit-only", host="chibihamuntu", env={"COMFY_SECRET_ENV": " "})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.sb.unit("comfyui.service"), CHIBIHAMUNTU_UNIT_EMPTY)
        self.assertFalse((self.sb.home / ".local/libexec").exists())
        self.assertNotIn("comfyui-secret-env", r.stdout + r.stderr)

    def test_dekahamuntu_unchanged(self):
        r = self.sb.run("install-comfyui-ubuntu.sh", "--unit-only", host="dekahamuntu")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.sb.unit("comfyui.service"), LIVE_MAIN_UNIT)
        self.assertNotIn("secret", self.sb.unit("comfyui-gpu1.service"))
        self.assertFalse((self.sb.home / ".local/libexec").exists())

    def test_only_main_unit_gets_secrets(self):
        r = self.sb.run("install-comfyui-ubuntu.sh", "--unit-only", host="dekahamuntu",
                        env={"COMFY_SECRET_ENV": "OPENROUTER_API_KEY"})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        main = self.sb.unit("comfyui.service")
        for line in SECRET_LINES:
            self.assertIn("\n" + line + "\n", main)
        self.assertNotIn("secret", self.sb.unit("comfyui-gpu1.service"))

    def test_adding_setting_shows_diff_checks_queue_and_restarts(self):
        # 今の chibihamuntu（足す前の unit で動いている）に足す
        self.sb.run("install-comfyui-ubuntu.sh", "--unit-only", host="chibihamuntu", env={"COMFY_SECRET_ENV": " "})
        (self.sb.state / "calls.jsonl").unlink()
        self.sb.set_queue(8188)
        r = self.sb.run("install-comfyui-ubuntu.sh", "--unit-only", host="chibihamuntu")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        for line in SECRET_LINES:
            self.assertIn("+" + line.replace("/home/chibiham", str(self.sb.home)) + "\n", r.stdout)
        self.assertIn("http://127.0.0.1:8188/queue", [c[-1] for c in self.sb.calls("curl")])
        self.assertEqual(self.sb.systemctl_cmds("restart"), [["systemctl", "--user", "restart", "comfyui.service"]])
        self.assertEqual(self.sb.unit("comfyui.service"), CHIBIHAMUNTU_UNIT)

    def test_busy_queue_stops_without_writing_unit(self):
        self.sb.run("install-comfyui-ubuntu.sh", "--unit-only", host="chibihamuntu", env={"COMFY_SECRET_ENV": " "})
        self.sb.set_queue(8188, running=1)
        (self.sb.state / "calls.jsonl").unlink()
        r = self.sb.run("install-comfyui-ubuntu.sh", "--unit-only", host="chibihamuntu")
        self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
        self.assertEqual(self.sb.unit("comfyui.service"), CHIBIHAMUNTU_UNIT_EMPTY)
        self.assertEqual(self.sb.systemctl_cmds("restart"), [])

    def test_rerun_changes_nothing_and_rewrites_changed_helper(self):
        self.sb.run("install-comfyui-ubuntu.sh", "--unit-only", host="chibihamuntu")
        (self.sb.state / "calls.jsonl").unlink()
        r = self.sb.run("install-comfyui-ubuntu.sh", "--unit-only", host="chibihamuntu")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertNotIn("を書きました", r.stdout)
        self.assertIn("何もしません", r.stdout)
        # 置いたヘルパーが違えば、unit が同じでも書き直す（起こし直さない）
        self.helper.write_text("#!/bin/sh\n")
        r = self.sb.run("install-comfyui-ubuntu.sh", "--unit-only", host="chibihamuntu")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn("comfyui-secret-env を書きました", r.stdout)
        self.assertEqual(self.helper.read_bytes(), HELPER.read_bytes())
        self.assertEqual(self.sb.systemctl_cmds("restart"), [])

    def test_invalid_setting_stops_before_anything(self):
        for value in ("1BAD", "OPENROUTER-API-KEY", "A=B", "OPENROUTER_API_KEY %h"):
            with self.subTest(value=value):
                r = self.sb.run("install-comfyui-ubuntu.sh", "--unit-only", host="chibihamuntu",
                                env={"COMFY_SECRET_ENV": value})
                self.assertEqual(r.returncode, 1, r.stdout + r.stderr)
                self.assertIn("COMFY_SECRET_ENV", r.stderr)
                self.assertFalse(self.sb.units.exists())
                self.assertEqual(self.sb.calls("systemctl"), [])

    def test_duplicate_names_are_merged(self):
        r = self.sb.run("install-comfyui-ubuntu.sh", "--unit-only", host="chibihamuntu",
                        env={"COMFY_SECRET_ENV": " OPENROUTER_API_KEY  FOO OPENROUTER_API_KEY "})
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn(" %t/comfyui-secret.env OPENROUTER_API_KEY FOO\n", self.sb.unit("comfyui.service"))

    def test_full_install_writes_helper(self):
        (self.sb.home / "ComfyUI/.git").mkdir()
        (self.sb.home / "ComfyUI/requirements.txt").write_text("")
        r = self.sb.run("install-comfyui-ubuntu.sh", host="chibihamuntu")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(self.sb.unit("comfyui.service"), CHIBIHAMUNTU_UNIT)
        self.assertEqual(self.helper.read_bytes(), HELPER.read_bytes())

    def test_unit_exec_start_pre_runs_helper(self):
        # unit の ExecStartPre= の行を（%t を一時ディレクトリに読み替えて）そのまま流すと、挙げた名前だけが書かれる
        r = self.sb.run("install-comfyui-ubuntu.sh", "--unit-only", host="chibihamuntu")
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        text = (self.sb.units / "comfyui.service").read_text()
        pre = next(line for line in text.splitlines() if line.startswith("ExecStartPre=-"))
        run_dir = Path(self.tmp.name) / "run"
        run_dir.mkdir()
        argv = shlex.split(pre[len("ExecStartPre=-"):].replace("%t", str(run_dir)))
        secrets = Path(self.tmp.name) / "env.secrets"
        secrets.write_text(FAKE_SECRETS)
        p = subprocess.run([BASH, *argv], capture_output=True, text=True,
                           env={"PATH": os.environ["PATH"], "HOME": str(self.sb.home), "LC_ALL": "C",
                                "COMFY_SECRETS_FILE": str(secrets)})
        self.assertEqual(p.returncode, 0, p.stderr)
        self.assertEqual((run_dir / "comfyui-secret.env").read_text(), "OPENROUTER_API_KEY=sk-or-v1-DUMMY_abc-123\n")
        env_file = next(line for line in text.splitlines() if line.startswith("EnvironmentFile="))
        self.assertEqual(env_file, "EnvironmentFile=-%t/comfyui-secret.env")


@unittest.skipUnless(BASE_REPO, "BASE_REPO（変更の前のリポジトリ）が未設定")
class SameAsBeforeTests(unittest.TestCase):
    def test_chibihamuntu_differs_only_by_secret_lines(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        new, old = Sandbox(Path(tmp.name) / "new", REPO), Sandbox(Path(tmp.name) / "old", Path(BASE_REPO))
        for sb in (new, old):
            r = sb.run("install-comfyui-ubuntu.sh", "--unit-only", host="chibihamuntu")
            self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertEqual(added_and_removed_lines(old.unit("comfyui.service"), new.unit("comfyui.service")),
                         (SECRET_LINES, []))
        self.assertEqual(old.unit("comfyui.service"), CHIBIHAMUNTU_UNIT_EMPTY)
        # systemctl・curl の呼び出しは同じ
        def calls(sb):
            return [[sb.normalize(a) for a in c] for c in sb.calls()]
        self.assertEqual(calls(new), calls(old))


if __name__ == "__main__":
    unittest.main()
