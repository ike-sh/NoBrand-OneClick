#!/usr/bin/env python3
"""Isolated state-machine tests; the service driver never calls a host supervisor."""
import copy
import importlib.util
import json
import os
from pathlib import Path
import socket
import tempfile
import hashlib
import io
import struct
import tarfile
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("splicore_runtime", ROOT / "runtime/splicore.py")
sc = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sc)

FAKE_BINARY = '''#!/usr/bin/env python3
import json,sys,pathlib
args=sys.argv[1:]
if args[:1]==["vlessenc"]:
    # Synthetic generator output only; never used by production or native probes.
    print(json.dumps({"decryption":"mlkem768x25519plus.random.600s.synthetic-server-material",
                      "encryption":"mlkem768x25519plus.random.1rtt.synthetic-client-material"}))
elif args[:2]==["key","init"]:
    pathlib.Path(args[args.index("--file")+1]).write_bytes(b"synthetic-master-key")
elif args[:2]==["inbound","validate"]:
    doc=json.loads(pathlib.Path(args[args.index("--file")+1]).read_text())
    if doc.get("settings",{}).get("mtu")==999: sys.exit(1)
elif args[:2]==["version","--json"]:
    print(json.dumps(IDENTITY))
elif args[:2]==["inbound","list"]:
    graph=json.loads(pathlib.Path(__file__).with_name("desired.json").read_text())
    def listeners(n):
        d=n["document"]
        if n["protocol"]=="ss2022":
            return [{"endpoint":d["listener"],"transport":t} for t in (["tcp","udp"] if d["settings"]["udp"] else ["tcp"])]
        return [{"endpoint":d["listener"]}]
    print(json.dumps({"items":[{"inbound":{"id":n["id"],"name":"nb-"+n["id"],"listeners":listeners(n)},"health":"healthy"} for n in graph["nodes"] if n.get("enabled",True)]}))
'''

DRIVER = '''#!/usr/bin/env python3
import json,os,pathlib,stat,sys
action,name,generation=sys.argv[1:]
root=pathlib.Path(os.environ["SC_FIXTURE_ROOT"])
state=root/"services.json"
d=json.loads(state.read_text()) if state.exists() else {}
item=d.setdefault(name,{"active":False,"enabled":False})
with (root/"service-events").open("a") as out: out.write(action+" "+name+"\\n")
if action in ("active","enabled"): sys.exit(0 if item[action] else 1)
if action=="start":
    if (root/"fail-start").exists():
        (root/"fail-start").unlink(); sys.exit(1)
    item["active"]=True
elif action=="stop":
    item["active"]=False
    control=pathlib.Path(generation)/"control.sock"
    if control.exists() and stat.S_ISSOCK(control.lstat().st_mode): control.unlink()
elif action=="enable": item["enabled"]=True
elif action=="disable": item["enabled"]=False
elif action=="verify":
    if (root/"fail-health").exists():
        (root/"fail-health").unlink(); sys.exit(1)
state.write_text(json.dumps(d))
'''


def desired(port=31231, ident="primary"):
    return dict(sc.empty(), nodes=[{"id": ident, "protocol": "snell", "enabled": True,
                                   "document": {"schema": 1, "psk": "synthetic-fixed-psk",
                                                "listener": {"host": "127.0.0.1", "port": port},
                                                "display_endpoint": {"host": "entry.example", "port": port},
                                                "settings": {"version": 4}}}])


class RuntimeTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(prefix="sc-")
        self.root = Path(self.temp.name)
        if os.environ.get("NOBRAND_ROOT_FIXTURE") == "runtime-restore":
            self.root = Path(os.environ["NOBRAND_ROOT_FIXTURE_DIR"])
        self.environment = patch.dict(os.environ, {
            "NOBRAND_SYSTEM_ROOT": str(self.root), "NOBRAND_STATE_DIR": str(self.root / "state"), "NOBRAND_CONFIG_DIR": str(self.root / "config"),
            "NOBRAND_LIB_DIR": str(self.root / "lib"), "NOBRAND_LIFECYCLE_DIR": str(self.root / "journal"),
            "NOBRAND_LIFECYCLE_LOCK_FILE": str(self.root / "guard"),
            "NOBRAND_SPLICORE_FIXTURE": "1", "SC_FIXTURE_ROOT": str(self.root)})
        self.environment.start()
        self.driver = self.root / "service-driver"
        self.driver.write_text(DRIVER)
        self.driver.chmod(0o700)
        self.runtime = sc.Runtime(adapter="fixture", fixture=self.driver)
        self.artifact_calls = 0
        self.identity = {"product": "Splicore", "version": sc.RELEASE["version"], "commit": sc.RELEASE["commit"],
                         "platform": "linux/" + sc.arch(), "dirty": False}
        self.artifact_patch = patch.object(sc, "artifact", side_effect=self.fake_artifact)
        self.artifact_patch.start()

    def tearDown(self):
        self.artifact_patch.stop()
        self.environment.stop()
        self.temp.cleanup()

    def fake_artifact(self, destination, *_args, **_kwargs):
        self.artifact_calls += 1
        sc.atomic(destination, FAKE_BINARY.replace("IDENTITY", repr(self.identity)), 0o700)
        return {"version": sc.RELEASE["version"], "architecture": sc.arch(),
                "binary_sha256": sc.sha(destination), "archive_sha256": "fixture-only"}

    def events(self):
        path = self.root / "service-events"
        return path.read_text() if path.exists() else ""

    def deploy(self, graph=None, **kwargs):
        return self.runtime.deploy(graph or desired(), **kwargs)

    def test_fresh_install_repeat_and_single_owner(self):
        self.assertEqual(self.deploy()["result"], "committed")
        current = self.runtime.target(self.runtime.current)
        self.assertEqual(self.deploy()["result"], "same-version-no-op")
        self.assertEqual(self.artifact_calls, 1)
        self.assertEqual(self.events().count("start nobrand-splicore\n"), 1)
        self.assertIn("synthetic-fixed-psk", (current / "desired.json").read_text())
        self.assertEqual((current / "runtime/master.key").stat().st_mode & 0o777, 0o600)
        self.assertEqual(sc.load(self.runtime.transaction)["phase"], "COMMITTED")

    def test_config_failure_never_stops_previous(self):
        self.deploy()
        old, events = self.runtime.current.readlink(), self.events()
        graph = desired()
        graph["nodes"][0]["options"] = {"quic_proxy_enabled": True}
        with self.assertRaisesRegex(sc.Failure, "no native equivalent"):
            self.deploy(graph)
        self.assertEqual(self.runtime.current.readlink(), old)
        self.assertEqual(self.events(), events)



    def test_generation_retention_is_bounded_and_keeps_rollback(self):
        for port in range(31231, 31236):
            self.deploy(desired(port))
        self.assertLessEqual(len(list(self.runtime.generations.iterdir())), 3)
        self.assertTrue(self.runtime.current.resolve().is_dir())
        self.assertTrue(self.runtime.previous.resolve().is_dir())
        self.runtime.rollback()
        self.assertEqual(self.runtime.desired()["nodes"][0]["document"]["listener"]["port"], 31234)


    def test_mieru_supported_reconfigure_preserves_identity(self):
        env = {"PORT": "31231", "ADVERTISE_HOST": "entry.example", "TRAFFIC_PATTERN": "off", "PROTOCOL": "BOTH", "USERNAME": "alice", "PASSWORD": "original-secret"}
        with patch.dict(os.environ, env):
            self.runtime.protocol("mieru", "install", "alice")
        users = [n["document"]["users"] for n in self.runtime.desired()["nodes"]]
        with patch.dict(os.environ, {"MTU_CLI": "1", "MTU": "1380", "HANDSHAKE_CLI": "1", "HANDSHAKE_MODE": "standard"}):
            self.runtime.protocol("mieru", "reconfigure", "alice")
        after = self.runtime.desired()["nodes"]
        self.assertEqual([n["document"]["users"] for n in after], users)
        self.assertTrue(all(n["document"]["settings"]["mtu"] == 1380 for n in after))
        self.assertTrue(all("HANDSHAKE_STANDARD" in sc.client_profiles(n)["uri"] for n in after))

    def test_doctor_health_does_not_write_generation(self):
        from types import SimpleNamespace
        self.deploy()
        current = self.runtime.current.resolve()
        before = {str(p): (p.stat().st_mtime_ns, p.read_bytes()) for p in current.rglob("*") if p.is_file()}
        inbound = {"id": "native-id", "name": "nb-primary", "listeners": [{"endpoint": {"host": "127.0.0.1", "port": 31231}}]}
        with patch.object(sc, "command", return_value=SimpleNamespace(stdout=json.dumps({"items": [{"inbound": inbound, "health": "healthy"}]}).encode())):
            self.runtime.health(current)
        after = {str(p): (p.stat().st_mtime_ns, p.read_bytes()) for p in current.rglob("*") if p.is_file()}
        self.assertEqual(after, before)

    def test_candidate_start_failure_restores_generation_and_active_set(self):
        self.deploy()
        old = self.runtime.current.resolve()
        (self.root / "fail-start").touch()
        with self.assertRaises(sc.Failure):
            self.deploy(desired(31232))
        self.assertEqual(self.runtime.current.resolve(), old)
        self.assertEqual(sc.load(self.runtime.transaction)["phase"], "ROLLED_BACK")
        self.assertTrue(sc.load(self.root / "services.json")["nobrand-splicore"]["active"])



    def test_second_generation_preserves_key_and_can_roll_back(self):
        self.deploy()
        previous = self.runtime.current.resolve()
        key = (previous / "runtime/master.key").read_bytes()
        self.deploy(desired(31232))
        self.assertEqual(self.artifact_calls, 1, "config update reuses verified artifact")
        self.assertEqual((self.runtime.current / "runtime/master.key").read_bytes(), key)
        self.runtime.rollback()
        self.assertEqual(self.runtime.current.resolve(), previous)

    def test_persistent_recovery_after_pointer_swap(self):
        self.deploy()
        old = self.runtime.current.resolve()
        self.deploy(desired(31232))
        tx = sc.load(self.runtime.transaction)
        tx["phase"] = "STARTING"
        sc.save(self.runtime.transaction, tx)
        recreated = sc.Runtime(adapter="fixture", fixture=self.driver)
        with recreated.locked():
            self.assertEqual(recreated.recover()["recovery"], "ROLLED_BACK")
        self.assertEqual(recreated.current.resolve(), old)

    def test_backup_includes_matching_database_key_and_is_private(self):
        self.deploy()
        sc.atomic(self.runtime.current / "runtime/state.db", b"synthetic-stopped-database")
        backup = self.root / "backup.tar.gz"
        self.runtime.backup(backup)
        self.assertEqual(backup.stat().st_mode & 0o777, 0o600)
        import tarfile
        with tarfile.open(backup) as archive:
            self.assertIn("runtime/state.db", archive.getnames())
            self.assertIn("runtime/master.key", archive.getnames())
        self.assertTrue(sc.load(self.root / "services.json")["nobrand-splicore"]["active"])

    def test_unified_backup_and_pointer_adoption(self):
        self.deploy()
        current = self.runtime.current.resolve()
        sc.atomic(self.runtime.state / "retained-state.txt", "other NoBrand business state")
        sc.atomic(self.runtime.config / "retained-config.txt", "other NoBrand config")
        backup = self.root / "product.tar.gz"
        self.runtime.backup(backup, unified=True)
        import tarfile
        with tarfile.open(backup) as archive:
            self.assertTrue(all(not m.issym() and not m.islnk() for m in archive.getmembers()))
            self.assertIn("state/retained-state.txt", archive.getnames())
            self.assertIn("config/retained-config.txt", archive.getnames())
            pointer = json.loads(archive.extractfile("state/splicore/current").read())
        self.runtime.current.unlink()
        sc.save(self.runtime.current, pointer)
        self.runtime.adopt_snapshot()
        self.assertEqual(self.runtime.current.resolve(), current)
        self.deploy(desired(31232))
        previous = self.runtime.previous.resolve()
        old_launcher = previous / 'launch.py'
        old_launcher.write_text('# obsolete archived launcher; not executable input')
        self.runtime.adopt_snapshot()
        self.assertEqual(old_launcher.read_text(), sc.LAUNCHER)
        self.assertEqual((previous / 'bootstrap.yaml').read_text(), self.runtime.bootstrap_text(previous))

    def test_standalone_backup_restore_preserves_credentials_and_key(self):
        self.deploy()
        expected = self.runtime.desired()
        key = (self.runtime.current / "runtime/master.key").read_bytes()
        backup = self.root / "runtime.tar.gz"
        self.runtime.backup(backup)
        self.deploy(desired(31232))
        self.runtime.restore(backup)
        restored = self.runtime.desired()
        self.assertEqual(restored["nodes"], expected["nodes"])
        self.assertEqual((self.runtime.current / "runtime/master.key").read_bytes(), key)

    def test_concurrent_request_does_not_overwrite_newer_generation(self):
        self.deploy()
        old = self.runtime.current.resolve().name
        self.deploy(desired(31232))
        current = self.runtime.current.resolve()
        with self.assertRaisesRegex(sc.Failure, "changed since request"):
            self.runtime.deploy(desired(31233), expected_generation=old)
        self.assertEqual(self.runtime.current.resolve(), current)

    def test_config_validation_failure_precedes_any_service_mutation(self):
        graph = desired()
        graph["nodes"][0] = {"id": "m", "protocol": "mieru", "document": {
            "schema": 1, "listener": {"host": "127.0.0.1", "port": 31231},
            "display_endpoint": {"host": "entry.example", "port": 31231},
            "settings": {"transport": "tcp", "mtu": 999, "multiplex": "off"},
            "users": [{"username": "original-user", "password": "original-password"}]}}
        with self.assertRaises(sc.Failure):
            self.deploy(graph)
        self.assertNotIn("stop ", self.events())

    def test_external_port_ownership_is_checked_before_download(self):
        sc.save(self.runtime.state / "vless-sudoku/state.json", {"listen_port": 31231})
        with self.assertRaisesRegex(sc.Failure, "Legacy NoBrand"):
            self.deploy()
        self.assertEqual(self.artifact_calls, 0)

    def test_clients_keep_protocol_parameters_and_credentials(self):
        node = desired()["nodes"][0]
        node["document"]["settings"]["version"] = 5
        profiles = sc.client_profiles(node)
        self.assertIn("version = 5", profiles["surge"])
        self.assertIn("version: 4", profiles["mihomo"])
        self.assertEqual(profiles["server_version"], 5)
        self.assertEqual(profiles["sing_box"]["version"], 4)
        self.assertEqual(profiles["sing_box"]["psk"], "synthetic-fixed-psk")

    def test_uninstall_and_purge_are_repeatable_and_preserve_other_state(self):
        self.deploy()
        other = self.runtime.state / "other-feature"
        other.write_text("retain")
        self.runtime.uninstall()
        self.runtime.uninstall()
        self.runtime.uninstall(purge=True)
        self.runtime.uninstall(purge=True)
        self.assertEqual(other.read_text(), "retain")

    def test_unsafe_root_pointer_and_foreign_service_reject(self):
        self.runtime.home.mkdir(parents=True)
        self.runtime.current.symlink_to(self.root)
        with self.assertRaises(sc.Failure):
            self.runtime.desired()
        self.runtime.current.unlink()
        self.runtime.unit_path().write_text("foreign service")
        with self.assertRaises(sc.Failure):
            self.deploy()

    def test_duplicate_ports_are_transport_and_address_aware(self):
        graph = desired()
        second = copy.deepcopy(graph["nodes"][0])
        second["id"] = "other"
        graph["nodes"].append(second)
        with self.assertRaisesRegex(sc.Failure, "overlapping"):
            sc.render(graph)
        second["document"]["listener"]["host"] = "127.0.0.2"
        self.assertEqual(len(sc.render(graph)), 2)
        second["document"]["listener"]["host"] = "0.0.0.0"
        with self.assertRaises(sc.Failure):
            sc.render(graph)

    def test_capability_and_unknown_option_fail_before_artifact(self):
        for options in ({"quota_mb": 1}, {"obfs": "salamander"}, {"traffic_pattern": "conservative"},
                        {"bandwidth_mbps": 1}, {"unknown": "ignored"}):
            graph = desired()
            graph["nodes"][0]["options"] = options
            with self.assertRaises(sc.Failure):
                self.deploy(graph)
        self.assertEqual(self.artifact_calls, 0)

    def test_unsupported_architecture_and_pin_identity(self):
        for value in ("x86_64", "amd64"):
            self.assertEqual(sc.arch(value), "amd64")
        for value in ("aarch64", "arm64", "armv7l"):
            with self.subTest(architecture=value), self.assertRaises(sc.Failure) as error:
                sc.arch(value)
            self.assertEqual(error.exception.category, "ARCH_UNSUPPORTED")
        self.assertNotIn("latest", sc.RELEASE["version"])

    def test_production_archive_gate_and_corruption(self):
        payload = bytearray(20)
        payload[:6] = b"\x7fELF\x02\x01"
        struct.pack_into("<H", payload, 18, 62)
        path = self.root / "fake-amd64.tar.gz"
        prefix = path.name[:-7] + "/"
        def package(extra=None, corrupt=False, duplicate=False, wrong_identity=False):
            binary_hash = hashlib.sha256(payload).hexdigest()
            build = {"version": sc.RELEASE["version"], "commit": sc.RELEASE["commit"],
                     "target": "linux-arm64" if wrong_identity else "linux-amd64", "binary_sha256": binary_hash}
            files = {"splicore": bytes(payload), "BUILD_INFO.json": json.dumps(build).encode(), "RUNNING.md": b"docs"}
            files["SHA256SUMS"] = "".join(hashlib.sha256(v).hexdigest() + "  " + k + "\n" for k,v in files.items()).encode()
            if corrupt: files["RUNNING.md"] = b"corrupted"
            with tarfile.open(path, "w:gz") as archive:
                for name, data in files.items():
                    info=tarfile.TarInfo(prefix + name); info.size=len(data)
                    archive.addfile(info, io.BytesIO(data))
                    if duplicate: archive.addfile(info, io.BytesIO(data))
                if extra: archive.addfile(extra, io.BytesIO())
            entry = {"name": path.name, "sha256": sc.sha(path), "binary_sha256": binary_hash}
            return entry, entry["sha256"] + "  " + entry["name"] + "\n"
        entry, sums = package()
        self.assertEqual(sc.inspect_archive(path, entry, sums), prefix + "splicore")
        for invalid in ("/bad", "../bad", prefix + "licenses/../../bad", prefix + "unexpected.sh"):
            entry, sums = package(tarfile.TarInfo(invalid))
            with self.assertRaises(sc.Failure): sc.inspect_archive(path, entry, sums)
        for kind in (tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.FIFOTYPE):
            info=tarfile.TarInfo(prefix + "licenses/third-party/link"); info.type=kind
            entry, sums=package(info)
            with self.assertRaises(sc.Failure): sc.inspect_archive(path, entry, sums)
        for flags in ({"duplicate": True}, {"corrupt": True}, {"wrong_identity": True}):
            entry,sums=package(**flags)
            with self.assertRaises(sc.Failure): sc.inspect_archive(path, entry, sums)
        entry, sums=package()
        for manifest in ("", sums+sums, "not-a-hash  " + path.name):
            with self.assertRaises(sc.Failure): sc.inspect_archive(path, entry, manifest)
        path.write_bytes(b"interrupted archive")
        with self.assertRaisesRegex(sc.Failure, "checksum"): sc.inspect_archive(path, entry, sums)

    def test_https_download_and_proxy_share_the_same_gate(self):
        from types import SimpleNamespace
        url = "https://github.com/" + sc.RELEASE["repository"] + "/releases/download/" + sc.RELEASE["version"] + "/SHA256SUMS"
        calls = []
        def invoke(arguments, *_args, **_kwargs):
            calls.append(arguments)
            return SimpleNamespace(returncode=0)
        with patch.object(sc, "command", side_effect=invoke):
            sc.download(url, self.root / "direct")
            sc.download(url, self.root / "proxy", "https://proxy.example")
        self.assertEqual(calls[0][-1], url)
        self.assertEqual(calls[1][-1], "https://proxy.example/" + url)
        self.assertTrue(all("--proto-redir" in call and "=https" in call and "--fail" in call for call in calls))
        self.assertTrue(all("-k" not in call for call in calls))

    def test_service_templates_have_one_supervisor(self):
        for adapter in ("systemd", "openrc"):
            runtime = sc.Runtime(adapter=adapter)
            text = runtime.service_text()
            self.assertEqual(text.count("/launch.py"), 1)
            self.assertNotIn("while true", text)
            self.assertIn("Restart=on-failure" if adapter == "systemd" else 'supervisor="supervise-daemon"', text)

    def test_historical_snapshot_feature_boundaries_include_disabled_nodes(self):
        legacy = sc.snapshot_release('v0.6.5')
        for version in (4, 5):
            graph = desired()
            graph['nodes'][0]['document']['settings']['version'] = version
            self.runtime.verify_snapshot_compatibility(graph, legacy)
        graph['nodes'][0].update(enabled=False)
        graph['nodes'][0]['document']['settings']['version'] = 6
        previous = sc.snapshot_release('v0.6.7')
        self.assertTrue(previous['commit_witness'])
        self.runtime.verify_snapshot_compatibility(graph, previous)
        with self.assertRaisesRegex(sc.Failure, 'Snell version'):
            self.runtime.verify_snapshot_compatibility(graph, legacy)
        graph['nodes'][0]['protocol'] = 'ss2022'
        self.runtime.verify_snapshot_compatibility(graph, previous)
        with self.assertRaisesRegex(sc.Failure, 'SS2022'):
            self.runtime.verify_snapshot_compatibility(graph, legacy)
        graph['nodes'][0]['protocol'] = 'socks5'
        self.runtime.verify_snapshot_compatibility(graph, legacy)
        with self.assertRaisesRegex(sc.Failure, 'SOCKS5'):
            self.runtime.verify_snapshot_compatibility(graph, sc.snapshot_release('v0.6.4'))

    def test_witness_ack_never_overrides_pending_corrupt_or_missing_current(self):
        from types import SimpleNamespace
        source = self.root / 'state.db'
        source.write_bytes(b'private fixture')
        dest = self.root / 'snapshot.db'
        for legacy, status in ((True, 'witness_corrupt'), (True, 'verified'), (False, 'witness_missing')):
            reply = {'status': status, 'pending_witness': False, 'pending_transactions': 0}
            with patch.object(sc, 'command', return_value=SimpleNamespace(stdout=json.dumps(reply))) as cli:
                with self.assertRaises(sc.Failure) as ctx:
                    sc.snapshot_state('binary', source, dest, legacy, True)
                self.assertEqual(ctx.exception.category, 'STORAGE_INTEGRITY')
                self.assertEqual(cli.call_count, 1)
                self.assertEqual(cli.call_args.args[0][1:3], ['state', 'integrity'])
        reply = {'status': 'verified', 'pending_witness': False, 'pending_transactions': 1}
        with patch.object(sc, 'command', return_value=SimpleNamespace(stdout=json.dumps(reply))):
            self.assertEqual(sc.inspect_state('binary', source), reply)
        reply['status'] = 'witness_missing'
        with patch.object(sc, 'command', return_value=SimpleNamespace(stdout=json.dumps(reply))), self.assertRaises(sc.Failure):
            sc.inspect_state('binary', source, legacy=True)
        pending = self.root / 'state.db.witness.pending'
        pending.write_bytes(b'keep')
        with patch.object(sc, 'command') as cli, self.assertRaises(sc.Failure):
            sc.snapshot_state('binary', source, dest, True, True)
        cli.assert_not_called()
        self.assertEqual(pending.read_bytes(), b'keep')
        self.assertFalse(dest.exists())

    def test_v067_snell_v6_upgrade_and_rollback_keep_psk(self):
        previous = sc.snapshot_release("v0.6.7")
        with patch.object(sc, "RELEASE", previous), patch.dict(
                self.identity, version=previous["version"], commit=previous["commit"]):
            graph = desired()
            graph["nodes"][0]["document"]["settings"]["version"] = 6
            self.deploy(graph)
            old = self.runtime.current.resolve()
        self.assertEqual(self.deploy(self.runtime.desired())["result"], "committed")
        current = self.runtime.desired()
        self.assertEqual(current["splicore_version"], sc.RELEASE["version"])
        self.assertEqual(current["nodes"], graph["nodes"])
        self.runtime.rollback()
        self.assertEqual(self.runtime.current.resolve(), old)
        self.assertEqual(self.runtime.desired(), graph)

    def test_reviewed_pin_upgrade_and_old_generation_rollback(self):
        self.deploy()
        old = self.runtime.current.resolve()
        previous_release = copy.deepcopy(sc.RELEASE)
        # Synthetic future pin exercises the framework, not rc.4 qualification.
        upgraded = copy.deepcopy(sc.RELEASE)
        upgraded["version"] = "v0.3.0-rc.5-fixture"
        upgraded["rollback_releases"] = {previous_release["version"]: previous_release}
        self.identity["version"] = upgraded["version"]
        with patch.object(sc, "RELEASE", upgraded):
            self.assertEqual(self.deploy()["result"], "committed")
            self.assertEqual(self.artifact_calls, 2)
            self.runtime.rollback()
            self.assertEqual(self.runtime.current.resolve(), old)

    def test_mieru_listener_pair_moves_together_and_retains_display(self):
        def vacant_pair():
            for _ in range(32):
                with socket.socket() as tcp, socket.socket(type=socket.SOCK_DGRAM) as udp:
                    tcp.bind(("127.0.0.1", 0))
                    port = tcp.getsockname()[1]
                    try:
                        udp.bind(("127.0.0.1", port + 1))
                    except OSError:
                        continue
                    return port
            self.fail("No loopback pair available")

        original, requested = vacant_pair(), vacant_pair()
        while requested == original:
            requested = vacant_pair()
        with patch.dict(os.environ, {
            "PORT": str(original), "PROTOCOL": "BOTH", "TRAFFIC_PATTERN": "off", "USERNAME": "fixture-user",
            "ADVERTISE_HOST": "mapped.example", "ADVERTISE_PORT": "443", "NOBRAND_SPLICORE_LISTEN": "127.0.0.1",
            "PASSWORD": "synthetic-mieru-fixture",
        }):
            self.runtime.protocol("mieru", "install", "original")
        graph, generation = self.runtime.desired(), self.runtime.current.resolve()
        self.assertEqual(self.runtime.port_pairs(graph), {f"TCP|{original}", f"UDP|{original + 1}"})
        with patch.dict(os.environ, {"PORT": "65535"}):
            with self.assertRaisesRegex(sc.Failure, "UDP base port"):
                self.runtime.protocol("mieru", "set-port", "original")
        with patch.dict(os.environ, {"PORT": str(requested)}):
            with socket.socket(type=socket.SOCK_DGRAM) as udp:
                udp.bind(("127.0.0.1", requested + 1))
                with self.assertRaisesRegex(sc.Failure, "address/port is unavailable"):
                    self.runtime.protocol("mieru", "set-port", "original")
            firewall = self.runtime.state / "firewall-owned.bindings"
            firewall.write_text(f"iptables|udp|{requested + 1}\n")
            with self.assertRaisesRegex(sc.Failure, "firewall owner"):
                self.runtime.protocol("mieru", "set-port", "original")
            firewall.unlink()
            (self.root / "fail-health").touch()
            with self.assertRaises(sc.Failure):
                self.runtime.protocol("mieru", "set-port", "original")
            self.assertEqual(self.runtime.current.resolve(), generation)
            self.assertEqual(self.runtime.desired(), graph)
            self.assertEqual(sc.load(self.runtime.transaction)["phase"], "ROLLED_BACK")
            alias = next(n["id"] for n in graph["nodes"] if sc.listener_transport(n) == "udp")
            result = self.runtime.protocol("mieru", "set-port", alias)
        self.assertEqual([(n["transport"], n["listener"]["port"], n["display_endpoint"]["port"])
                          for n in result["listeners"]], [("tcp", requested, 443), ("udp", requested + 1, 444)])
        for current, previous in zip(self.runtime.desired()["nodes"], graph["nodes"]):
            self.assertEqual(current["document"]["users"], previous["document"]["users"])

    def test_mieru_menu_id_updates_only_the_selected_pair(self):
        def member(ident, pair, name, port):
            return {"id": ident, "protocol": "mieru", "client": {"pair": pair, "name": name},
                    "document": {"listener": {"port": port}, "display_endpoint": {"host": "old.example", "port": port},
                                 "users": [{"username": name}]}}

        nodes = [member("other", "other", "target", 31000),
                 member("target-udp", "target", "双端口", 38901),
                 member("target", "target", "双端口", 38900)]
        with patch.object(self.runtime, "target", return_value=self.root), \
                patch.object(sc, "load", return_value=dict(sc.empty(), nodes=nodes)), \
                patch.object(self.runtime, "deploy", return_value={}), \
                patch.dict(os.environ, {"ADVERTISE_HOST": "new.example", "ADVERTISE_PORT": "443"}):
            self.runtime.protocol("mieru", "set-endpoint", "target")
        self.assertEqual([n["document"]["display_endpoint"] for n in nodes],
                         [{"host": "old.example", "port": 31000}, {"host": "new.example", "port": 444},
                          {"host": "new.example", "port": 443}])

    def test_mieru_follow_actual_and_legacy_independent_port(self):
        for policy, expected in ((None, 32001), ("follow-actual", 32002)):
            client = {"name": "fixture"}
            if policy:
                client["display_port_policy"] = policy
            node = {"id": "fixture", "protocol": "mieru", "client": client,
                    "document": {"settings": {"transport": "udp"}, "listener": {"port": 32001},
                                 "display_endpoint": {"host": "mapped.example", "port": 32001}}}
            sc.set_listener_port([node], "mieru", "fixture", "32002")
            self.assertEqual(node["document"]["display_endpoint"]["port"], expected)

    def test_socks5_does_not_remove_multiple_nodes_with_an_ambiguous_name(self):
        release = copy.deepcopy(sc.RELEASE)
        release["capabilities"]["socks5"]["managed"] = True
        graph = dict(sc.empty(), nodes=[
            {"id": f"fixture-{port}", "client": {"name": "shared"}, "protocol": "socks5",
             "document": {"schema": 1, "listener": {"host": "127.0.0.1", "port": port},
                          "display_endpoint": {"host": "edge.example", "port": port},
                          "settings": dict(sc.SOCKS5_SETTINGS),
                          "users": [{"username": "fixture-user", "password": "synthetic-socks5-test-password"}]}}
            for port in (32301, 32302)
        ])
        with patch.object(sc, "RELEASE", release), patch.object(self.runtime, "port_preflight"):
            self.runtime.deploy(graph)
            with self.assertRaisesRegex(sc.Failure, "select exactly one SOCKS5 node"):
                self.runtime.protocol("socks5", "remove", "shared")
            self.assertEqual(self.runtime.desired(), graph)

    def test_product_archive_rejects_links_before_extraction(self):
        path = self.root / "unsafe-product.tar.gz"
        for kind in (tarfile.SYMTYPE, tarfile.LNKTYPE, tarfile.FIFOTYPE):
            with tarfile.open(path, "w:gz") as archive:
                item = tarfile.TarInfo("state/escape")
                item.type, item.linkname = kind, "/tmp/foreign-target"
                archive.addfile(item)
            with self.assertRaises(sc.Failure):
                sc.inspect_backup_archive(path)

    def test_launcher_rejects_live_foreign_and_locked_entries(self):
        import fcntl
        import socket
        import subprocess
        generation = self.root / "launcher"
        generation.mkdir()
        sc.atomic(generation / "launch.py", sc.LAUNCHER)
        sc.atomic(generation / "splicore", "#!/bin/sh\nexit 0\n", 0o700)
        control = generation / "control.sock"
        def launch():
            return subprocess.run([os.sys.executable, str(generation / "launch.py")], stdout=subprocess.PIPE, stderr=subprocess.PIPE).returncode
        control.write_text("foreign entry")
        self.assertNotEqual(launch(), 0)
        self.assertEqual(control.read_text(), "foreign entry")
        control.unlink()
        with socket.socket(socket.AF_UNIX) as live:
            live.bind(str(control))
            live.listen()
            self.assertNotEqual(launch(), 0)
            self.assertTrue(control.exists())
        # Closing the listener leaves a real stale Unix socket.
        self.assertEqual(launch(), 0)
        self.assertFalse(control.exists())
        with (generation / "daemon.lock").open("a") as guard:
            fcntl.flock(guard, fcntl.LOCK_EX)
            self.assertNotEqual(launch(), 0)

    def test_product_restore_snapshots_stopped_primary_and_restores_generation(self):
        import subprocess
        # Delegate this one fixture, with its original assertions, to the same
        # controlled executor used by Bash fixtures. Missing root is mandatory
        # environment failure, never a skip. The child creates its own fixture.
        if os.environ.get("NOBRAND_ROOT_FIXTURE") != "runtime-restore":
            from root_fixture import run_fixture
            self.assertEqual(run_fixture("runtime-restore", quiet_success=True), 0,
                             "mandatory restore fixture failed; inspect privilege evidence")
            return
        self.assertEqual(os.geteuid(), 0)
        self.environment.stop()
        self.environment = patch.dict(os.environ, {
            "NOBRAND_SYSTEM_ROOT": str(self.root),
            "NOBRAND_STATE_DIR": str(self.root / "nobrand-oneclick"),
            "NOBRAND_CONFIG_DIR": str(self.root / "nobrand-oneclick-config"),
            "NOBRAND_LIB_DIR": str(self.root / "nobrand-oneclick-lib"),
            "NOBRAND_LIFECYCLE_DIR": str(self.root / "nobrand-oneclick-lifecycle"),
            "NOBRAND_LIFECYCLE_LOCK_FILE": str(self.root / "run/nobrand-oneclick/lifecycle.lock"),
            "NOBRAND_SPLICORE_FIXTURE": "1", "SC_FIXTURE_ROOT": str(self.root),
            "SC_FIXTURE_DRIVER": str(self.driver), "NOBRAND_TEST_MODE": "1"})
        self.environment.start()
        self.runtime = sc.Runtime(adapter="fixture", fixture=self.driver)
        self.deploy()
        backup = self.root / "product.tar.gz"
        self.runtime.backup(backup, unified=True)
        self.deploy(desired(31232))
        import socket
        control = socket.socket(socket.AF_UNIX)
        control.bind(str(self.runtime.current / "control.sock"))
        # Exercise the real Bash product transaction plus actual embedded
        # adapter/adoption; mock only external system/utility service effects.
        script = r'''
set -euo pipefail
MITA_SOURCE_ONLY=1
installer=$1; backup=$2; set --
source "$installer"
trap - ERR
nb_splicore_call() { nb_splicore_python "$@" --adapter fixture --fixture-driver "$SC_FIXTURE_DRIVER"; }
ssh_tunnel_backup_state_ready() { return 0; }
ssh_tunnel_restore_preflight() { return 0; }
ssh_tunnel_snapshot_external_state() { return 0; }
forward_snapshot_restore_side_effects() { return 0; }
ssh_tunnel_cancel_pending_watchdog() { return 0; }
ssh_tunnel_cleanup_disarmed_watchdogs() { return 0; }
ssh_tunnel_restore_external_snapshot() { return 0; }
forward_restore_side_effect_snapshot() { return 0; }
forward_remove_restore_attempt_resources() { return 0; }
ssh_tunnel_prepare_restored_policy_state() { return 0; }
ssh_tunnel_restore_system_state() { return 0; }
forward_realm_restore_runtime() { return 0; }
nb_init_state_layout() { return 0; }
nobrand_start_enabled_services() { nb_splicore_call start; }
nobrand_backup_restore "$backup"
'''
        result = subprocess.run(["bash", "-c", script, "sc-product-restore", str(ROOT / "install-nobrand.sh"), str(backup)],
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
        control.close()
        self.assertEqual(result.returncode, 0, result.stderr.decode()[-5000:])
        self.assertEqual(self.runtime.desired()["nodes"][0]["document"]["listener"]["port"], 31231)
        self.deploy(desired(31232))
        failure = script.replace("nobrand_start_enabled_services() { nb_splicore_call start; }", '''nobrand_start_enabled_services() {
  nb_splicore_call start || return 1
  if [ ! -f "$SC_FIXTURE_ROOT/restore-failed-once" ]; then
    touch "$SC_FIXTURE_ROOT/restore-failed-once"; return 1
  fi
}''')
        result = subprocess.run(["bash", "-c", failure, "sc-product-rollback", str(ROOT / "install-nobrand.sh"), str(backup)],
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=60)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(self.runtime.desired()["nodes"][0]["document"]["listener"]["port"], 31232)
        self.assertTrue(sc.load(self.root / "services.json")["nobrand-splicore"]["active"])


if __name__ == "__main__":
    unittest.main(verbosity=2)
