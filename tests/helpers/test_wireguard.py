#!/usr/bin/env python3
"""Offline adapter tests. No daemon, host listener or network service is used."""
import base64
import copy
import json
import os
import secrets
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch
import uuid

import yaml
import test_splicore_runtime as base

sc = base.sc


def pair(*_args):
    return tuple(base64.b64encode(secrets.token_bytes(32)).decode() for _ in range(2))


def status(node, revision):
    live = sc.wg_config(node)
    del live["private_key"]
    for peer in live["peers"]:
        peer["has_psk"] = bool(peer.pop("pre_shared_key"))
    active = node["enabled"] and any(p["enabled"] for p in live["peers"])
    live.update(revision=revision, start_requested=node["enabled"], state="ACTIVE" if active else "IDLE")
    return live


class WireGuardTests(unittest.TestCase):
    def setUp(self):
        fixture = base.RuntimeTests()
        fixture.setUp()
        self.addCleanup(fixture.tearDown)
        self.runtime = fixture.runtime
        self.use(patch.dict(os.environ, {"WG_SUBNET": "", "WG_MTU": "", "WG_DNS": "", "WG_POLICY": "",
                    "PORT": "3601", "WG_PEER": "phone", "ADVERTISE_HOST": "edge.example", "ADVERTISE_PORT": "",
                    "NOBRAND_SPLICORE_EXPORT_FORMAT": "", "NOBRAND_SPLICORE_DISPLAY_PORT_POLICY": "",
                    "NOBRAND_SPLICORE_MANAGER_SOURCE": ""}))
        self.use(patch.object(sc, "wg_pair", side_effect=pair))
        which = sc.shutil.which
        self.use(patch.object(sc.shutil, "which", side_effect=lambda name: None if name == "ip" else which(name)))
        verify = self.runtime.verify_installed_binary
        self.use(patch.object(self.runtime, "verify_installed_binary", side_effect=lambda g:
                 {"version": sc.RELEASE["version"]} if g.name == "gtest" else verify(g)))
        self.use(patch.object(self.runtime, "port_preflight"))
        self.use(patch.object(self.runtime, "firewall"))
        self.graph = sc.empty()
        self.node = sc.wg_install(self.graph, "office")
        self.peer = sc.wg_peers(self.node)[0]
        self.generation = self.runtime.generations / "gtest"
        self.generation.mkdir(mode=0o700, parents=True)
        self.runtime.point(self.runtime.current, self.generation)
        self.file = self.generation / "desired.json"
        sc.save(self.file, self.graph)
        (self.generation / "control.sock").touch()
        self.live = status(self.node, 2)

    def use(self, patcher):
        self.addCleanup(patcher.stop)
        return patcher.start()

    def manage(self, action, **env):
        with patch.dict(os.environ, env):
            return self.runtime.protocol("wireguard", action, "office")

    def fake_core(self, generation, action, tag, revision=None, peer=None, data=None):
        self.assertEqual(tag, self.node["id"])
        self.assertEqual(generation, self.generation)
        if action != "status":
            if action not in ("close", "start"):
                self.assertEqual(revision, self.live["revision"])
            if action.startswith("peer ") and action != "peer add":
                self.assertIn(peer, [p["id"] for p in self.live["peers"]])
            if data:
                self.assertNotIn("private_key", data)
            pending = sc.load(generation / "wg-pending.json")
            self.assertEqual((generation / "wg-pending.json").stat().st_mode & 0o777, 0o600)
            self.live = status(sc.wg_nodes(pending["after"])[0], self.live["revision"] + 1)
        return copy.deepcopy(self.live)

    def test_generation_change_and_private_backup_preserve_peers(self):
        # Start with a fresh fixture service and rebuild it with another
        # protocol. Neither a cutover nor backup/restore may re-key a peer.
        self.runtime.current.unlink()
        conf = self.manage("install")
        original = sc.wg_nodes(self.runtime.desired())
        updated = self.runtime.desired()
        updated["nodes"].extend(base.desired()["nodes"])
        self.runtime.deploy(updated)
        self.assertEqual(sc.wg_nodes(self.runtime.desired()), original)
        self.assertEqual(self.manage("export"), conf)
        backup = self.runtime.state.parent / "wireguard-backup.tar.gz"
        self.runtime.backup(backup)
        self.assertEqual(backup.stat().st_mode & 0o777, 0o600)
        self.manage("remove")
        self.assertFalse(sc.wg_nodes(self.runtime.desired()))
        self.runtime.restore(backup)
        self.assertEqual(sc.wg_nodes(self.runtime.desired()), original)
        self.assertEqual(self.manage("export"), conf)

    def test_install_plan_routes_and_exports(self):
        self.assertEqual(sc.render(self.graph), [])
        self.assertEqual(self.runtime.port_pairs(self.graph), {"UDP|3601"})
        self.assertEqual(self.runtime.service_firewall_pairs(self.graph), {"UDP|3601"})
        self.assertEqual(sc.wg_config(self.node)["peers"][0]["allowed_ips"], ["10.66.0.2/32"])
        ingress = sc.wg_ingress(self.node)["local_inbound"]
        self.assertEqual(uuid.UUID(ingress["id"]).version, 4)
        self.assertEqual(ingress["endpoint_tag"], self.node["id"])
        self.assertEqual(ingress["selected_outbound"], "direct")
        self.assertEqual(ingress["kind"], "endpoint")
        plan = sc.redacted_plan(self.graph)
        self.assertEqual(plan["blockers"], [])
        self.assertNotIn(self.peer["private_key"], json.dumps(plan))
        self.assertNotIn(self.peer["private_key"], json.dumps(sc.wg_config(self.node)))
        conf = self.manage("export")
        self.assertIn("Endpoint = edge.example:3601", conf)
        self.assertIn(self.peer["private_key"], conf)
        self.assertNotIn(self.node["document"]["server_secret"]["private_key"], conf)
        self.assertEqual(conf, self.manage("export", NOBRAND_SPLICORE_EXPORT_FORMAT="qr"))
        mihomo = yaml.safe_load(self.manage("export", NOBRAND_SPLICORE_EXPORT_FORMAT="mihomo"))[0]
        self.assertEqual(mihomo["pre-shared-key"], self.peer["pre_shared_key"])
        self.assertEqual(mihomo["ip"], self.peer["address"])
        sing = self.manage("export", NOBRAND_SPLICORE_EXPORT_FORMAT="sing-box")
        self.assertEqual(sing["peers"][0]["allowed_ips"], ["0.0.0.0/0"])
        self.assertIn("preshared-key = " + self.peer["pre_shared_key"],
                      self.manage("export", NOBRAND_SPLICORE_EXPORT_FORMAT="surge"))

    def test_independent_devices_and_redacted_status(self):
        calls = self.use(patch.object(sc, "wg_call", side_effect=self.fake_core))
        self.manage("peer-disable")
        self.assertEqual(self.runtime.service_firewall_pairs(self.runtime.desired()), set())
        conf = self.manage("peer-add", WG_PEER="laptop")
        self.assertIn("10.66.0.3/32", conf)
        self.assertNotIn(self.peer["private_key"], conf)
        self.assertTrue(any(c.kwargs.get("action") == "peer add" and
                            c.kwargs["data"]["policy"] == {"deny_local": True, "public_only": True}
                            for c in calls.call_args_list))
        self.manage("peer-enable")
        self.manage("peer-policy", WG_POLICY="lan")
        self.manage("peer-rename", WG_NEW_NAME="mobile")
        rotated = self.manage("peer-rotate", WG_PEER="mobile")
        self.assertNotIn(self.peer["private_key"], rotated)
        self.assertNotIn(self.peer["pre_shared_key"], rotated)
        self.assertEqual(conf, self.manage("export", WG_PEER="laptop"))
        report = json.dumps(self.manage("status"))
        for p in sc.wg_peers(self.runtime.desired()["nodes"][0]):
            for key in ("private_key", "pre_shared_key", "public_key"):
                self.assertNotIn(p[key], report)
        self.manage("peer-remove", WG_PEER="mobile")
        self.assertEqual(self.manage("peer-list")["nodes"][0]["peers"][0]["name"], "laptop")
        self.assertFalse((self.generation / "wg-pending.json").exists())
        self.assertEqual(self.file.stat().st_mode & 0o777, 0o600)
        with self.assertRaises(sc.Failure):
            self.runtime.deploy(self.graph, expected_generation=self.generation.name)

    def test_changes_and_independent_endpoint(self):
        self.use(patch.object(sc, "wg_call", side_effect=self.fake_core))
        self.manage("set-port", PORT="52000")
        self.assertIn("edge.example:52000", self.manage("export"))
        self.manage("set-endpoint", ADVERTISE_HOST="2001:db8::1", ADVERTISE_PORT="443")
        self.manage("set-mtu", WG_MTU="1350")
        self.manage("set-port", PORT="52001")
        self.assertIn("[2001:db8::1]:443", self.manage("export"))
        self.assertIn("MTU = 1350", self.manage("export"))
        self.manage("stop")
        self.assertFalse(self.live["start_requested"])
        self.manage("start")
        self.assertTrue(self.live["start_requested"])

    def test_pending_rotation_reconciles_only_confirmed_revision(self):
        self.use(patch.object(sc, "wg_call", side_effect=self.fake_core))
        new = copy.deepcopy(self.graph)
        peer = sc.wg_peers(new["nodes"][0])[0]
        peer["private_key"], peer["public_key"] = pair()
        journal = self.generation / "wg-pending.json"
        pending = {"before": self.graph, "after": new, "tag": self.node["id"], "revision": 2}
        sc.save(journal, pending)
        self.assertEqual(self.runtime.transactions()["wireguard"]["pending"], True)
        self.runtime.recover()
        self.assertEqual(self.runtime.desired(), self.graph)
        sc.save(journal, pending)
        self.live = status(self.node, 3)
        with self.assertRaises(sc.Failure):
            self.runtime.recover()
        self.assertTrue(journal.exists())
        self.live = status(new["nodes"][0], 3)
        self.runtime.recover()
        self.assertEqual(self.runtime.desired(), new)
        self.assertFalse(journal.exists())

    def test_pool_overlap_duplicate_and_guardrails(self):
        with self.assertRaises(sc.Failure):
            sc.wg_peer(self.node, "phone")
        with self.assertRaises(sc.Failure):
            sc.wg_pool(self.graph, "10.66.0.0/23")
        with self.assertRaises(sc.Failure):
            sc.wg_network("8.8.8.0/24")
        with patch.object(sc.shutil, "which", return_value="ip"), patch.object(
                sc, "command", return_value=SimpleNamespace(stdout=b'[{"dst":"10.66.1.0/24"}]', returncode=0)):
            self.assertEqual(sc.wg_pool(self.graph, ""), "10.66.2.0/24")
        other = sc.wg_install(self.graph, "second")
        with self.assertRaises(sc.Failure):
            sc.render(self.graph)
        other["document"]["settings"]["network"] = "10.66.1.0/30"
        with self.assertRaises(sc.Failure):
            sc.wg_peer(other, "no-room")
        with self.assertRaises(sc.Failure):
            self.runtime.verify_snapshot_compatibility(self.graph, {"version": "v0.6.9", "capabilities": {}})
        self.use(patch.object(sc, "wg_call", side_effect=self.fake_core))
        self.live["peers"][0]["enabled"] = False
        with self.assertRaises(sc.Failure):
            self.manage("peer-rotate")
        self.assertFalse((self.generation / "wg-pending.json").exists())

    def test_native_health_and_private_handoff(self):
        events = []

        def execute(args, *_args, **_kwargs):
            events.append(args[1:3])
            if "--file" in args:
                path = Path(args[args.index("--file") + 1])
                self.assertEqual(path.stat().st_mode & 0o777, 0o600)
                self.assertNotIn(self.peer["private_key"], path.read_text())
                self.assertNotIn(self.peer["pre_shared_key"], str(args))
            reply = {}
            if args[1:3] == ["inbound", "list"]:
                reply = {"items": None}
            elif args[1:3] == ["client", "status"]:
                reply = {"health": "healthy", "state": {"enabled": True, "local_inbounds": [
                         sc.wg_ingress(self.node)["local_inbound"]]}}
            elif args[1:3] == ["wireguard", "status"]:
                reply = dict(self.live, revision=str(self.live["revision"]))
            return SimpleNamespace(returncode=0, stdout=json.dumps(reply).encode())

        with patch.object(sc, "command", side_effect=execute):
            self.runtime.apply_guards(self.generation, self.generation / "splicore", self.graph)
            self.assertEqual(events, [["wireguard", "create"], ["client", "plan"], ["client", "apply"]])
            self.assertEqual(self.runtime.health(self.generation)["wireguard_count"], 1)
            self.assertFalse(list(self.generation.glob(".wg-*")))
            self.live["listen_port"] += 1
            with self.assertRaises(sc.Failure):
                self.runtime.health(self.generation)


if __name__ == "__main__":
    unittest.main()
