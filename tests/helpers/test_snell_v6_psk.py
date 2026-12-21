"""Offline Snell v6 installation regressions. All fixed PSKs are synthetic."""
import hashlib
import importlib.util
import itertools
import json
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import yaml
import test_splicore_runtime as base

sc = base.sc
spec = importlib.util.spec_from_file_location("snell_v6_psk", base.ROOT / "runtime/snell_v6_psk.py")
psk = importlib.util.module_from_spec(spec)
spec.loader.exec_module(psk)


class SelectorTests(unittest.TestCase):
    def test_reference_packets(self):
        # SHA256 of SnellV6Engine.simulateFirstFlight for both probes, with
        # getRandomValues returning (73 * byte_index + 19) % 256 per flight.
        # Covers all three mix modes, chunk policies, and split records.
        vectors = [
            ("popcount", 78, "47353224e9f12da49d5c8911c3272debf53786063eb675c8aa679fd66e10f51d",
             "7d0c79d4f1816199c88af714ffc230bf848c127b06835555023290195051e47b"),
            ("popcount", 704, "39667ea9804512dced52062d45356d53dc8584e67717fe28187d3adf7877616b",
             "3a3be566281e936e427519da153902a9db41636515a111ce5ab2dff804400ab4"),
            ("popcount", 1254, "779ae9c8d66b9acfef37b644833ec6521204f9e1cff90b43cfb482cc1ca25bf1",
             "9be5dc7814f0e31f3116e4ab4da4a1bf4e5a37ab6fe8e4634eb3eef6436b1400"),
            ("ascii", 2409, "907b671f3079246c7b166fb60ce1cbd4729c705fcb91b4b3eb5aa69d8995df74",
             "d921e0e128464abb4ee6778c8bf961a15b9b002a9339602e9a9975d6e8317226"),
            ("ascii", 4072, "9b475898880d3560a8cc531b0e1acbf6e55468a107b54b5b5b7e30ed7a173fb6",
             "de266078f6500ee484a11df55544150730d757b46836a200f8184cf7988940e7"),
            ("ascii", 6711, "0af836198959631020e1ca1ad28b12770914be8195429753d3e88ef149b5ac46",
             "e411a20b5574de0a8c07ac3e602491b4c44a1c98c0b93c9d7e5595789f2c98cc"),
        ]
        for kind, index, small, large in vectors:
            profile = psk._SnellV6Profile(("SnellTestFixture%016d" % index).encode())
            self.assertTrue(profile.prefilter(kind))
            profile.prepare()
            for size, digest in ((21, small), (538, large)):
                with self.subTest(index=index, size=size):
                    stream = itertools.count()
                    def synthetic(n):
                        return bytes((next(stream) * 73 + 19) & 255 for _ in range(n))
                    with patch.object(psk.secrets, "token_bytes", side_effect=synthetic):
                        packet = profile.simulate(profile.records(size))
                    self.assertEqual(hashlib.sha256(packet).hexdigest(), digest)
                    self.assertTrue(psk._snell_strict(packet, kind))

    def test_rejection_sampling_and_rng_failure(self):
        with patch.object(psk.secrets, "token_bytes", return_value=bytes(range(248, 256)) + bytes(range(62))):
            self.assertEqual(psk._snell_candidate(48), psk._SNELL_ALPHABET[:48])
        with patch.object(psk.secrets, "token_bytes", side_effect=OSError):
            with self.assertRaises(OSError):
                psk.generate_snell_v6_psk()

    def test_all_rounds_required_and_budget_enforced(self):
        key = b"SnellTestFixture0000000000002409"
        with patch.object(psk, "_snell_candidate", return_value=key) as generate:
            with patch.object(psk, "_snell_strict", side_effect=[True] * 39 + [False]):
                self.assertIsNone(psk.generate_snell_v6_psk("ascii", 32, 1))
            with patch.object(psk, "_snell_strict", return_value=True) as check:
                self.assertEqual(psk.generate_snell_v6_psk("ascii", 32, 1), key.decode())
                self.assertEqual(check.call_count, 40)
            with patch.object(psk, "_snell_strict", return_value=False) as check:
                self.assertIsNone(psk.generate_snell_v6_psk("ascii", 32, 3))
                self.assertEqual(check.call_count, 3)
            self.assertEqual(generate.call_count, 5)

    def test_standalone_installer_has_no_source_dependency(self):
        script = (base.ROOT / "dist/install-nobrand.sh").read_text()
        embedded = script.split("<<'NOBRAND_SPLICORE_PY'\n", 1)[1].split("\nNOBRAND_SPLICORE_PY\n", 1)[0]
        scope = {"__name__": "isolated_installer"}
        exec(compile(embedded, "isolated_installer", "exec"), scope)
        for kind, length in (("ascii", 48), ("popcount", 32)):
            with patch.dict(os.environ, {"SNELL_PSK": "", "SNELL_PSK_PROFILE": kind, "SNELL_PSK_LENGTH": str(length)}):
                key = scope["snell_install_psk"]("6", False)
            self.assertTrue(len(key) == length and key.isascii() and key.isalnum())
            self.assertTrue(psk._SnellV6Profile(key.encode()).prefilter(kind))


class InstallTests(unittest.TestCase):
    def setUp(self):
        self.env = patch.dict(os.environ, {"SNELL_PSK": "", "SNELL_PSK_PROFILE": "", "SNELL_PSK_LENGTH": "",
                                          "SNELL_VERSION": "6", "SNELL_QUIC_PROXY": "off"})
        self.env.start()
        self.addCleanup(self.env.stop)

    def test_automatic_v6_only_and_no_preview_search(self):
        with patch.object(sc, "generate_snell_v6_psk", create=True, return_value="x" * 48) as generate:
            for version in ("4", "5"):
                with patch.object(sc.secrets, "token_urlsafe", return_value="original") as legacy:
                    self.assertEqual(sc.snell_install_psk(version, False), "original")
                    legacy.assert_called_once_with(32)
            with patch.dict(os.environ, {"SNELL_PSK": "manual-test-only"}):
                for version in ("4", "5", "6"):
                    self.assertEqual(sc.snell_install_psk(version, False), "manual-test-only")
            sc.snell_install_psk("6", True)
            generate.assert_not_called()
            self.assertEqual(sc.snell_install_psk("6", False), "x" * 48)
            generate.assert_called_once_with("ascii", 48)
            with patch.dict(os.environ, {"SNELL_PSK_PROFILE": "popcount", "SNELL_PSK_LENGTH": "32"}):
                sc.snell_install_psk("6", False)
                generate.assert_called_with("popcount", 32)

    def test_search_failure_precedes_deployment(self):
        with tempfile.TemporaryDirectory() as directory, patch.dict(os.environ, {
                "NOBRAND_SYSTEM_ROOT": directory, "NOBRAND_CONFIG_DIR": directory + "/config",
                "NOBRAND_LIB_DIR": directory + "/lib", "PORT": "32137", "ADVERTISE_HOST": "entry.example"}):
            runtime = sc.Runtime(root=Path(directory) / "state")
            with patch.object(sc, "install_arch"), patch.object(runtime, "deploy") as deploy, \
                    patch.object(sc, "generate_snell_v6_psk", create=True, return_value=None):
                with self.assertRaises(sc.Failure) as error:
                    runtime.protocol("snell", "install", "new")
                self.assertEqual(error.exception.category, "PSK_GENERATION_FAILED")
                deploy.assert_not_called()
                self.assertFalse(runtime.state.exists())

    def test_omitting_version_keeps_v5_without_selection(self):
        os.environ.pop("SNELL_VERSION", None)
        with tempfile.TemporaryDirectory() as directory, patch.dict(os.environ, {
                "NOBRAND_SYSTEM_ROOT": directory, "NOBRAND_CONFIG_DIR": directory + "/config",
                "NOBRAND_LIB_DIR": directory + "/lib", "PORT": "32137", "ADVERTISE_HOST": "entry.example"}):
            runtime = sc.Runtime(root=Path(directory) / "state")
            with patch.object(sc, "snell_install_psk", wraps=sc.snell_install_psk) as choose, \
                    patch.object(sc, "generate_snell_v6_psk", create=True) as select:
                plan = runtime.protocol("snell", "install", "new", preview=True)
                self.assertFalse(plan["blockers"])
                choose.assert_called_once_with("5", True)
                select.assert_not_called()

    def test_v6_install_export_and_lifecycle(self):
        fixture = base.RuntimeTests()
        fixture.setUp()
        self.addCleanup(fixture.tearDown)
        runtime = fixture.runtime
        with patch.dict(os.environ, {"PORT": "32138", "ADVERTISE_HOST": "entry.example", "ADVERTISE_PORT": "",
                                    "NOBRAND_SPLICORE_EXPORT_FORMAT": "sing-box", "NOBRAND_SPLICORE_LISTEN": "127.0.0.1"}):
            result = runtime.protocol("snell", "install", "new")
            doc = runtime.desired()["nodes"][0]["document"]
            key = doc["psk"]
            self.assertEqual(doc["settings"], {"version": 6})
            self.assertTrue(len(key) == 48 and psk._SnellV6Profile(key.encode()).prefilter("ascii"))
            self.assertEqual(result["client_profiles"][0]["sing_box"]["psk"], key)
            proxy, = yaml.safe_load(result["client_profiles"][0]["mihomo"])
            self.assertEqual((proxy["server"], proxy["port"], proxy["version"]), ("entry.example", 32138, 6))
            self.assertEqual(proxy["psk"], key)
            with patch.object(sc, "snell_install_psk", side_effect=AssertionError("unexpected regeneration")):
                with self.assertRaises(sc.Failure):
                    runtime.protocol("snell", "install", "new")
                for action in ("stop", "start", "upgrade"):
                    runtime.protocol("snell", action, "new")
                self.assertEqual(runtime.protocol("snell", "export", "new")["psk"], key)
                self.assertNotIn(key, json.dumps(runtime.protocol("snell", "status", "new")))


if __name__ == "__main__":
    unittest.main(verbosity=2)
