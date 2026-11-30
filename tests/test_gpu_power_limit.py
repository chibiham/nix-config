"""Hardware-free checks for the GPU power limit and clock lock (set-gpu-power-limit, its installer and unit).

Uses a fake nvidia-smi that records its arguments. Nothing here needs sudo or a GPU.
"""

import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest


REPO = Path(__file__).resolve().parents[1]
SCRIPT = REPO / "scripts/set-gpu-power-limit.sh"
INSTALL = REPO / "scripts/install-gpu-power-limit-ubuntu.sh"
UNIT = REPO / "systemd/gpu-power-limit.service"
BASH = os.environ.get("BASH_FOR_TESTS", "bash")

GPU_3090 = "0, NVIDIA GeForce RTX 3090, 100.00, 390.00, 370.00"
QUERY = ["--query-gpu=index,name,power.min_limit,power.max_limit,power.limit", "--format=csv,noheader,nounits"]
# RTX 3090 の対応するクロック（2026-11-30 に実機で読んだ形: 大きい順、15 MHz 刻み、2115〜210）
CLOCKS_3090 = "".join(f"{mhz}\n" for mhz in range(2115, 209, -15))


def supported_clocks(index):
    return ["-i", str(index), "--query-supported-clocks=gr", "--format=csv,noheader,nounits"]

FAKE_NVIDIA_SMI = """#!/usr/bin/env python3
import json, os, sys
with open(os.environ['CALLS'], 'a') as f:
    f.write(json.dumps(sys.argv[1:]) + '\\n')
args = sys.argv[1:]
if args and args[0].startswith('--query-gpu=index,name,power.min_limit'):
    sys.stdout.write(os.environ.get('LISTING', ''))
    sys.exit(int(os.environ.get('QUERY_EXIT', '0')))
if args[:1] == ['-pm']:
    sys.exit(int(os.environ.get('PM_EXIT', '0')))
if args[:1] == ['-pl']:
    sys.exit(int(os.environ.get('PL_EXIT', '0')))
if args[:1] == ['-lgc']:
    sys.exit(int(os.environ.get('LGC_EXIT', '0')))
if len(args) >= 3 and args[0] == '-i' and args[2] == '--query-supported-clocks=gr':
    # GPU ごとに変えられる（SUPPORTED_CLOCKS_<番号>・SUPPORTED_CLOCKS_EXIT_<番号>）
    i = args[1]
    sys.stdout.write(os.environ.get('SUPPORTED_CLOCKS_' + i, os.environ.get('SUPPORTED_CLOCKS', '')))
    sys.exit(int(os.environ.get('SUPPORTED_CLOCKS_EXIT_' + i, os.environ.get('SUPPORTED_CLOCKS_EXIT', '0'))))
sys.exit(0)
"""


def clean_env():
    # 呼び出し側の値（GPU_POWER_LIMIT_W など）が試験に混ざらないようにする
    return {k: v for k, v in os.environ.items() if k not in ("GPU_POWER_LIMIT_W", "GPU_CLOCK_LOCK_MHZ", "NVIDIA_SMI", "UBUNTU_HOST")}


class Fake:
    def __init__(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.base = Path(self.tmp.name)
        self.bin = self.base / "bin"
        self.bin.mkdir()
        self.smi = self.bin / "nvidia-smi"
        self.smi.write_text(FAKE_NVIDIA_SMI)
        self.smi.chmod(0o755)
        self.calls_file = self.base / "calls.jsonl"

    def calls(self):
        if not self.calls_file.exists():
            return []
        return [json.loads(line) for line in self.calls_file.read_text().splitlines()]

    def close(self):
        self.tmp.cleanup()


class SetGpuPowerLimitTests(unittest.TestCase):
    def setUp(self):
        self.fake = Fake()
        self.addCleanup(self.fake.close)

    def run_script(self, *args, watts="320", listing=GPU_3090 + "\n", unset=False, **env):
        full = {
            **clean_env(),
            "NVIDIA_SMI": str(self.fake.smi),
            "CALLS": str(self.fake.calls_file),
            "LISTING": listing,
            "SUPPORTED_CLOCKS": CLOCKS_3090,
            **env,
        }
        if not unset:
            full["GPU_POWER_LIMIT_W"] = watts
        return subprocess.run([BASH, str(SCRIPT), *args], env=full, capture_output=True, text=True)

    def test_sets_persistence_then_limit(self):
        r = self.run_script()
        self.assertEqual(r.returncode, 0, r.stderr)
        calls = self.fake.calls()
        self.assertEqual(calls[0], QUERY)
        self.assertEqual(calls[1], ["-pm", "1"])
        self.assertEqual(calls[2], ["-pl", "320"])
        # 結果を読み直す
        self.assertTrue(calls[3][0].startswith("--query-gpu="), calls)
        self.assertIn("power.limit", calls[3][0])
        # -i（GPU の指定）は付けない: 見えている全部の GPU に入れる
        for call in calls:
            self.assertNotIn("-i", call)

    def test_two_gpus_in_range(self):
        listing = "0, NVIDIA GeForce RTX 5060 Ti, 150.00, 180.00, 180.00\n1, NVIDIA GeForce RTX 5060 Ti, 150.00, 180.00, 180.00\n"
        r = self.run_script(watts="160", listing=listing)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn(["-pl", "160"], self.fake.calls())

    def test_empty_value_does_nothing(self):
        r = self.run_script(watts="")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.fake.calls(), [])

    def test_unset_value_does_nothing(self):
        r = self.run_script(unset=True)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.fake.calls(), [])

    def test_bad_values_fail_without_calling_nvidia_smi(self):
        for value in ("320W", "-1", "0", "320.5", " 320", "abc", "12345"):
            with self.subTest(value=value):
                if self.fake.calls_file.exists():
                    self.fake.calls_file.unlink()
                r = self.run_script(watts=value)
                self.assertEqual(r.returncode, 2, r.stdout + r.stderr)
                self.assertEqual(self.fake.calls(), [])
                self.assertIn("GPU_POWER_LIMIT_W", r.stderr)

    def test_query_failure_changes_nothing(self):
        r = self.run_script(listing="Unable to determine the device handle for GPU0000:01:00.0: Unknown Error\n", QUERY_EXIT="15")
        self.assertEqual(r.returncode, 3)
        self.assertEqual(self.fake.calls(), [QUERY])
        self.assertIn("GPU が見えません", r.stderr)
        self.assertEqual(len(r.stderr.strip().splitlines()), 1, r.stderr)

    def test_missing_nvidia_smi_changes_nothing(self):
        r = self.run_script(NVIDIA_SMI=str(self.fake.base / "no-such-nvidia-smi"))
        self.assertEqual(r.returncode, 3)
        self.assertEqual(self.fake.calls(), [])

    def test_zero_gpus_changes_nothing(self):
        r = self.run_script(listing="")
        self.assertEqual(r.returncode, 3)
        self.assertEqual(self.fake.calls(), [QUERY])

    def test_out_of_range_changes_nothing(self):
        for watts in ("99", "400"):
            with self.subTest(watts=watts):
                if self.fake.calls_file.exists():
                    self.fake.calls_file.unlink()
                r = self.run_script(watts=watts)
                self.assertEqual(r.returncode, 4)
                self.assertEqual(self.fake.calls(), [QUERY])
                self.assertIn("範囲の外", r.stderr)
                self.assertIn("100.00〜390.00W", r.stderr)
                self.assertEqual(len(r.stderr.strip().splitlines()), 1, r.stderr)

    def test_one_gpu_out_of_range_changes_none(self):
        listing = "0, GPU A, 100.00, 390.00, 370.00\n1, GPU B, 150.00, 180.00, 180.00\n"
        r = self.run_script(listing=listing)
        self.assertEqual(r.returncode, 4)
        self.assertEqual(self.fake.calls(), [QUERY])
        self.assertIn("GPU 1 GPU B", r.stderr)
        self.assertNotIn("GPU 0", r.stderr)

    def test_unreadable_range_is_left_to_nvidia_smi(self):
        r = self.run_script(listing="0, Some GPU, [N/A], [N/A], [N/A]\n")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn(["-pl", "320"], self.fake.calls())

    def test_name_with_comma(self):
        r = self.run_script(watts="400", listing="0, Odd, Name GPU, 100.00, 390.00, 370.00\n")
        self.assertEqual(r.returncode, 4)
        self.assertIn("GPU 0 Odd, Name GPU", r.stderr)

    def test_pm_failure_still_tries_pl_and_fails(self):
        r = self.run_script(PM_EXIT="1")
        self.assertEqual(r.returncode, 1)
        calls = self.fake.calls()
        self.assertIn(["-pm", "1"], calls)
        self.assertIn(["-pl", "320"], calls)
        self.assertIn("nvidia-smi -pm 1", r.stderr)

    def test_pl_failure_fails(self):
        r = self.run_script(PL_EXIT="1")
        self.assertEqual(r.returncode, 1)
        self.assertIn("nvidia-smi -pl 320", r.stderr)

    def test_print_never_calls_nvidia_smi(self):
        r = self.run_script("--print")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.fake.calls(), [])
        lines = r.stdout.splitlines()
        self.assertTrue(any(line.endswith(" -pm 1") for line in lines), r.stdout)
        self.assertTrue(any(line.endswith(" -pl 320") for line in lines), r.stdout)

    def test_check_reads_but_changes_nothing(self):
        r = self.run_script("--check")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.fake.calls(), [QUERY])
        r = self.run_script("--check", watts="400")
        self.assertEqual(r.returncode, 4)

    def test_unknown_argument(self):
        r = self.run_script("--bogus")
        self.assertEqual(r.returncode, 2)
        self.assertEqual(self.fake.calls(), [])


class ClockLockTests(unittest.TestCase):
    """GPU_CLOCK_LOCK_MHZ（nvidia-smi -lgc）。電力の上限とは独立に入切できる"""

    def setUp(self):
        self.fake = Fake()
        self.addCleanup(self.fake.close)

    def run_script(self, *args, watts="", clocks="210,1695", listing=GPU_3090 + "\n", **env):
        if self.fake.calls_file.exists():
            self.fake.calls_file.unlink()
        full = {
            **clean_env(),
            "NVIDIA_SMI": str(self.fake.smi),
            "CALLS": str(self.fake.calls_file),
            "LISTING": listing,
            "SUPPORTED_CLOCKS": CLOCKS_3090,
            "GPU_POWER_LIMIT_W": watts,
            "GPU_CLOCK_LOCK_MHZ": clocks,
            **env,
        }
        return subprocess.run([BASH, str(SCRIPT), *args], env=full, capture_output=True, text=True)

    def changes(self):
        return [c for c in self.fake.calls() if c[:1] in (["-pm"], ["-pl"], ["-lgc"])]

    def test_clock_only(self):
        r = self.run_script()
        self.assertEqual(r.returncode, 0, r.stderr)
        calls = self.fake.calls()
        self.assertEqual(calls[:4], [QUERY, supported_clocks(0), ["-pm", "1"], ["-lgc", "210,1695"]])
        self.assertEqual(len(calls), 5, calls)
        self.assertTrue(calls[4][0].startswith("--query-gpu="), calls)
        self.assertIn("clocks.max.graphics,clocks.gr", calls[4][0])
        self.assertNotIn("-pl", [c[0] for c in calls])
        self.assertIn("210〜1695 MHz", r.stdout)

    def test_power_and_clock_in_order(self):
        r = self.run_script(watts="320")
        self.assertEqual(r.returncode, 0, r.stderr)
        calls = self.fake.calls()
        self.assertEqual(calls[:5], [QUERY, supported_clocks(0), ["-pm", "1"], ["-pl", "320"], ["-lgc", "210,1695"]])
        self.assertIn("power.limit", calls[5][0])
        self.assertIn("clocks.gr", calls[5][0])
        # -lgc に -i は付けない: 見えている全部の GPU
        self.assertEqual(self.changes(), [["-pm", "1"], ["-pl", "320"], ["-lgc", "210,1695"]])

    def test_power_only_result_has_no_clock_fields(self):
        r = self.run_script(watts="320", clocks="")
        self.assertEqual(r.returncode, 0, r.stderr)
        calls = self.fake.calls()
        self.assertEqual(calls[:3], [QUERY, ["-pm", "1"], ["-pl", "320"]])
        self.assertEqual(calls[3], ["--query-gpu=index,name,persistence_mode,power.limit", "--format=csv,noheader"])
        self.assertEqual(r.stdout.strip().splitlines()[-1], "GPU の電力の上限を 320W にし、persistence mode を入れました")

    def test_both_empty_does_nothing(self):
        r = self.run_script(clocks="")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.fake.calls(), [])

    BAD_CLOCKS = ("1695", "210-1695", "210, 1695", "a,b", "0,1695", "1695,210", "210,1695,1", " 210,1695", "210,")

    def test_bad_clock_without_power_calls_nothing(self):
        for value in self.BAD_CLOCKS:
            with self.subTest(value=value):
                r = self.run_script(clocks=value)
                self.assertEqual(r.returncode, 2, r.stdout + r.stderr)
                self.assertEqual(self.fake.calls(), [])
                self.assertIn("GPU_CLOCK_LOCK_MHZ", r.stderr)
                self.assertEqual(len(r.stderr.strip().splitlines()), 1, r.stderr)

    def test_bad_clock_still_sets_power(self):
        for value in self.BAD_CLOCKS:
            with self.subTest(value=value):
                r = self.run_script(watts="320", clocks=value)
                self.assertEqual(r.returncode, 2, r.stdout + r.stderr)
                self.assertEqual(self.changes(), [["-pm", "1"], ["-pl", "320"]])
                # クロックの範囲は読まない
                self.assertNotIn("--query-supported-clocks=gr", sum(self.fake.calls(), []))
                self.assertIn("GPU_CLOCK_LOCK_MHZ", r.stderr)
                self.assertEqual(len(r.stderr.strip().splitlines()), 1, r.stderr)

    def test_bad_power_still_locks_clock(self):
        r = self.run_script(watts="320W")
        self.assertEqual(r.returncode, 2, r.stderr)
        self.assertEqual(self.changes(), [["-pm", "1"], ["-lgc", "210,1695"]])
        self.assertIn("GPU_POWER_LIMIT_W", r.stderr)

    def test_both_bad_calls_nothing(self):
        r = self.run_script(watts="320W", clocks="1695")
        self.assertEqual(r.returncode, 2)
        self.assertEqual(self.fake.calls(), [])
        self.assertIn("GPU_POWER_LIMIT_W", r.stderr)
        self.assertIn("GPU_CLOCK_LOCK_MHZ", r.stderr)

    def test_clock_out_of_range(self):
        for value in ("195,1695", "210,2130"):
            for watts in ("", "320"):
                with self.subTest(value=value, watts=watts):
                    r = self.run_script(watts=watts, clocks=value)
                    self.assertEqual(r.returncode, 4, r.stdout + r.stderr)
                    self.assertIn("範囲の外", r.stderr)
                    self.assertIn("210〜2115 MHz", r.stderr)
                    self.assertIn("GPU 0 NVIDIA GeForce RTX 3090", r.stderr)
                    self.assertEqual(len(r.stderr.strip().splitlines()), 1, r.stderr)
                    if watts:
                        self.assertEqual(self.changes(), [["-pm", "1"], ["-pl", "320"]])
                    else:
                        self.assertEqual(self.fake.calls(), [QUERY, supported_clocks(0)])

    def test_edges_of_range_are_accepted(self):
        r = self.run_script(clocks="210,2115")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn(["-lgc", "210,2115"], self.fake.calls())

    def test_power_out_of_range_still_locks_clock(self):
        r = self.run_script(watts="400")
        self.assertEqual(r.returncode, 4, r.stderr)
        self.assertEqual(self.changes(), [["-pm", "1"], ["-lgc", "210,1695"]])
        self.assertIn("100.00〜390.00W", r.stderr)

    def test_both_out_of_range_changes_nothing(self):
        r = self.run_script(watts="400", clocks="210,2130")
        self.assertEqual(r.returncode, 4)
        self.assertEqual(self.changes(), [])
        self.assertEqual(len(r.stderr.strip().splitlines()), 2, r.stderr)

    def test_bad_clock_and_power_out_of_range_is_4(self):
        r = self.run_script(watts="400", clocks="1695")
        self.assertEqual(r.returncode, 4)
        self.assertEqual(self.changes(), [])

    def test_one_gpu_out_of_range_locks_none(self):
        listing = "0, GPU A, 100.00, 390.00, 370.00\n1, GPU B, 150.00, 180.00, 180.00\n"
        clocks_b = "".join(f"{mhz}\n" for mhz in range(3090, 299, -15))
        r = self.run_script(listing=listing, SUPPORTED_CLOCKS_1=clocks_b)
        self.assertEqual(r.returncode, 4, r.stderr)
        self.assertIn(supported_clocks(0), self.fake.calls())
        self.assertIn(supported_clocks(1), self.fake.calls())
        self.assertEqual(self.changes(), [])
        self.assertIn("GPU 1 GPU B は 300〜3090 MHz", r.stderr)
        self.assertNotIn("GPU 0", r.stderr)

    def test_two_gpus_in_range(self):
        listing = "0, NVIDIA GeForce RTX 5060 Ti, 150.00, 180.00, 180.00\n1, NVIDIA GeForce RTX 5060 Ti, 150.00, 180.00, 180.00\n"
        r = self.run_script(listing=listing)
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.changes(), [["-pm", "1"], ["-lgc", "210,1695"]])

    def test_unreadable_supported_clocks_is_left_to_nvidia_smi(self):
        for env in ({"SUPPORTED_CLOCKS": "[N/A]\n"}, {"SUPPORTED_CLOCKS": "", "SUPPORTED_CLOCKS_EXIT": "3"},
                    {"SUPPORTED_CLOCKS": "Not Supported\n", "SUPPORTED_CLOCKS_EXIT": "2"}):
            with self.subTest(env=env):
                r = self.run_script(**env)
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertIn(["-lgc", "210,1695"], self.fake.calls())
                self.assertIn("読めません", r.stdout)

    def test_lgc_failure_fails(self):
        r = self.run_script(watts="320", LGC_EXIT="1")
        self.assertEqual(r.returncode, 1)
        self.assertIn("nvidia-smi -lgc 210,1695", r.stderr)
        self.assertIn(["-pl", "320"], self.fake.calls())

    def test_lgc_failure_with_bad_power_is_1(self):
        r = self.run_script(watts="400", LGC_EXIT="1")
        self.assertEqual(r.returncode, 1)

    def test_pm_failure_still_tries_lgc(self):
        r = self.run_script(PM_EXIT="1")
        self.assertEqual(r.returncode, 1)
        self.assertIn(["-lgc", "210,1695"], self.fake.calls())

    def test_gpu_not_visible_changes_nothing(self):
        r = self.run_script(listing="Unable to determine the device handle\n", QUERY_EXIT="15")
        self.assertEqual(r.returncode, 3)
        self.assertEqual(self.fake.calls(), [QUERY])
        self.assertIn("GPU が見えません", r.stderr)
        r = self.run_script(listing="")
        self.assertEqual(r.returncode, 3)
        self.assertEqual(self.fake.calls(), [QUERY])

    def test_check_changes_nothing(self):
        for watts in ("", "320"):
            with self.subTest(watts=watts):
                r = self.run_script("--check", watts=watts)
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertEqual(self.changes(), [])
                self.assertIn(supported_clocks(0), self.fake.calls())
        r = self.run_script("--check", clocks="210,2130")
        self.assertEqual(r.returncode, 4)
        self.assertEqual(self.changes(), [])
        r = self.run_script("--check", watts="320", clocks="210,2130")
        self.assertEqual(r.returncode, 4)
        r = self.run_script("--check", watts="400")
        self.assertEqual(r.returncode, 4)
        self.assertEqual(self.changes(), [])
        r = self.run_script("--check", watts="320", clocks="1695")
        self.assertEqual(r.returncode, 2)
        self.assertEqual(self.changes(), [])
        r = self.run_script("--check", watts="400", clocks="1695")
        self.assertEqual(r.returncode, 4)

    def test_print_never_calls_nvidia_smi(self):
        for watts in ("", "320"):
            with self.subTest(watts=watts):
                r = self.run_script("--print", watts=watts)
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertEqual(self.fake.calls(), [])
                lines = r.stdout.splitlines()
                self.assertTrue(any(line.endswith(" -pm 1") for line in lines), r.stdout)
                self.assertTrue(any(line.endswith(" -lgc 210,1695") for line in lines), r.stdout)
                self.assertEqual(any(line.endswith(" -pl 320") for line in lines), bool(watts), r.stdout)
                self.assertIn("--query-supported-clocks=gr", r.stdout)



class InstallerPrintTests(unittest.TestCase):
    def setUp(self):
        self.fake = Fake()
        self.addCleanup(self.fake.close)

    def run_print(self, host, **env):
        full = {
            **clean_env(),
            "UBUNTU_HOST": host,
            # nvidia-smi を PATH の先頭に置き、呼ばれたら記録に残るようにする
            "PATH": f"{self.fake.bin}{os.pathsep}{os.environ.get('PATH', '')}",
            "CALLS": str(self.fake.calls_file),
            **env,
        }
        return subprocess.run([BASH, str(INSTALL), "--print"], env=full, capture_output=True, text=True)

    def test_chibihamuntu_prints_320(self):
        r = self.run_print("chibihamuntu")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.fake.calls(), [])
        self.assertIn("GPU_POWER_LIMIT_W=320", r.stdout)
        self.assertIn("/etc/default/gpu-power-limit", r.stdout)
        self.assertIn("/etc/systemd/system/gpu-power-limit.service", r.stdout)
        self.assertIn("/usr/local/sbin/set-gpu-power-limit", r.stdout)
        self.assertIn("systemctl enable gpu-power-limit.service", r.stdout)
        self.assertIn("nvidia-smi -pl 320", r.stdout)
        self.assertIn("nvidia-smi -pm 1", r.stdout)

    def test_dekahamuntu_installs_nothing(self):
        r = self.run_print("dekahamuntu")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.fake.calls(), [])
        self.assertIn("入れません", r.stdout)
        self.assertNotIn("systemctl", r.stdout)
        self.assertNotIn("-pl", r.stdout)

    def test_host_without_env_file_installs_nothing(self):
        r = self.run_print("no-such-host-for-tests")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("入れません", r.stdout)

    def test_chibihamuntu_prints_clock_lock(self):
        r = self.run_print("chibihamuntu")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("GPU_CLOCK_LOCK_MHZ=210,1695", r.stdout)
        self.assertIn("nvidia-smi -lgc 210,1695", r.stdout)
        self.assertIn("GPU_POWER_LIMIT_W=320", r.stdout)
        self.assertIn("nvidia-smi -pl 320", r.stdout)

    def test_dekahamuntu_and_unknown_host_lock_nothing(self):
        for host in ("dekahamuntu", "no-such-host-for-tests"):
            with self.subTest(host=host):
                r = self.run_print(host)
                self.assertEqual(r.returncode, 0, r.stderr)
                self.assertIn("入れません", r.stdout)
                self.assertNotIn("-lgc", r.stdout)
                self.assertNotIn("systemctl", r.stdout)

    def test_clock_only_on_dekahamuntu(self):
        r = self.run_print("dekahamuntu", GPU_CLOCK_LOCK_MHZ="210,1695")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertEqual(self.fake.calls(), [])
        self.assertIn("GPU_CLOCK_LOCK_MHZ=210,1695", r.stdout)
        self.assertIn("nvidia-smi -lgc 210,1695", r.stdout)
        self.assertIn("nvidia-smi -pm 1", r.stdout)
        self.assertIn("systemctl enable gpu-power-limit.service", r.stdout)
        self.assertNotIn("nvidia-smi -pl", r.stdout)
        self.assertNotIn("GPU_POWER_LIMIT_W=3", r.stdout)

    def test_bad_clock_value_fails(self):
        for value in ("1695", "1695,210", "210, 1695"):
            for host in ("chibihamuntu", "dekahamuntu"):
                with self.subTest(value=value, host=host):
                    r = self.run_print(host, GPU_CLOCK_LOCK_MHZ=value)
                    self.assertNotEqual(r.returncode, 0)
                    self.assertIn("GPU_CLOCK_LOCK_MHZ", r.stderr)
                    self.assertNotIn("systemctl", r.stdout)

    def test_caller_value_overrides_and_is_checked(self):
        r = self.run_print("dekahamuntu", GPU_POWER_LIMIT_W="160")
        self.assertEqual(r.returncode, 0, r.stderr)
        self.assertIn("nvidia-smi -pl 160", r.stdout)
        r = self.run_print("chibihamuntu", GPU_POWER_LIMIT_W="320W")
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("GPU_POWER_LIMIT_W", r.stderr)
        self.assertNotIn("systemctl", r.stdout)


class UnitFileTests(unittest.TestCase):
    def setUp(self):
        self.unit = []
        section = None
        for line in UNIT.read_text().splitlines():
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            if line.startswith("["):
                section = line.strip("[]")
                continue
            key, _, value = line.partition("=")
            self.unit.append((section, key, value))

    def values(self, section, key):
        return [v for s, k, v in self.unit if s == section and k == key]

    def test_runs_after_nvidia_driver(self):
        self.assertIn("modprobe@nvidia.service", self.values("Unit", "Wants"))
        after = " ".join(self.values("Unit", "After")).split()
        for name in ("modprobe@nvidia.service", "systemd-modules-load.service", "nvidia-persistenced.service"):
            self.assertIn(name, after)

    def test_retries_and_never_blocks_boot(self):
        self.assertEqual(self.values("Service", "Type"), ["oneshot"])
        self.assertEqual(self.values("Service", "RemainAfterExit"), ["yes"])
        self.assertEqual(self.values("Service", "Restart"), ["on-failure"])
        self.assertEqual(self.values("Service", "RestartSec"), ["10"])
        self.assertEqual(self.values("Unit", "StartLimitIntervalSec"), ["300"])
        self.assertEqual(self.values("Unit", "StartLimitBurst"), ["5"])
        self.assertEqual(len(self.values("Service", "TimeoutStartSec")), 1)
        self.assertEqual(self.values("Install", "WantedBy"), ["multi-user.target"])
        for key in ("Requires", "RequiredBy", "Requisite", "BindsTo"):
            self.assertEqual(self.values("Unit", key) + self.values("Install", key), [], key)

    def test_reads_host_value(self):
        self.assertEqual(self.values("Service", "EnvironmentFile"), ["-/etc/default/gpu-power-limit"])
        self.assertEqual(self.values("Service", "ExecStart"), ["/usr/local/sbin/set-gpu-power-limit"])


if __name__ == "__main__":
    unittest.main()
