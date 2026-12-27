#!/usr/bin/env python3
"""Offline tsudoku adapter tests with a revision-aware, in-memory Core."""
import base64
import copy
import io
import json
import os
from pathlib import Path
import secrets
import unittest
from contextlib import redirect_stdout
from types import SimpleNamespace
from unittest.mock import patch

import test_splicore_runtime as base

sc = base.sc


def encoded(size):
    return base64.urlsafe_b64encode(secrets.token_bytes(size)).decode().rstrip("=")


def reply(value):
    return SimpleNamespace(stdout=json.dumps(value).encode(), returncode=0)


class TSudokuTests(unittest.TestCase):
    def setUp(self):
        fixture = base.RuntimeTests()
        fixture.setUp()
        self.addCleanup(fixture.tearDown)
        self.runtime = fixture.runtime
        self.use(patch.dict(os.environ, {"PORT": "3601", "ADVERTISE_HOST": "edge.example", "ADVERTISE_PORT": "",
                 "NOBRAND_SPLICORE_INGRESS_ID": "", "NOBRAND_SPLICORE_LISTEN": "0.0.0.0", "TS_USER": "phone",
                 "TS_UDP": "on", "TS_HTTPHT": "", "TS_BANDWIDTH": "20,5", "TS_CREDENTIAL_FILE": "",
                 "NOBRAND_SPLICORE_MANAGER_SOURCE": "", "NOBRAND_SPLICORE_DISPLAY_PORT_POLICY": ""}))
        self.use(patch.object(self.runtime, "port_preflight"))
        self.use(patch.object(self.runtime, "firewall"))
        self.original = sc.command
        self.events = []
        self.secrets = []
        self.use(patch.object(sc, "command", side_effect=self.command))
        self.generation = self.runtime.generations / "gtest"
        self.generation.mkdir(mode=0o700, parents=True)
        self.use(patch.object(self.runtime, "verify_installed_binary", side_effect=self.verify))
        self.revision = 9
        self.rows = []
        self.fail = False

    def verify(self, generation):
        if generation == self.generation:
            return {"version": sc.RELEASE["version"]}
        return sc.Runtime.verify_installed_binary(self.runtime, generation)

    def use(self, cm):
        self.addCleanup(cm.stop)
        return cm.start()

    def command(self, args, *other, **kwargs):
        kind = tuple(args[1:3])
        if kind[0] not in ("tsudoku", "inbound"):
            return self.original(args, *other, **kwargs)
        self.events.append(kind)
        for value in self.secrets:
            self.assertNotIn(value, str(args))
        if kind == ("tsudoku", "keygen"):
            return reply(dict(private_key=encoded(32), public_key=encoded(32)))
        if kind == ("tsudoku", "client"):
            self.assertIn("--server-key", args)
            key = encoded(32)
            self.secrets.append(key)
            return reply(dict(credential=encoded(40), private_key=key, uri="sudoku://fixture:" + key + "@edge.example:3601"))
        if kind == ("inbound", "list"):
            return reply({"snapshot_revision": str(self.revision), "items": [self.view()]})
        path = Path(args[args.index("--file") + 1])
        self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        body = sc.load(path)
        if kind in (("inbound", "validate"), ("inbound", "plan")):
            self.assertIn("private_key", body)
            self.assertNotIn("server_secret", body)
            return reply({})
        if kind == ("inbound", "apply"):
            self.document = body
            self.rows = [self.make_row(u, str(90 - i)) for i, u in enumerate(body["users"])]
            return reply({"inbound_id": "native", "bindings": self.rows})
        self.assertEqual(kind, ("inbound", "binding"))
        self.assertEqual(args[args.index("--id") + 1], "native")
        self.assertEqual(body["revision"], str(self.revision))
        if self.fail:
            raise sc.Failure("TSUDOKU", "synthetic rejection")
        self.revision += 1
        action = body.get("action")
        if action == "add":
            self.assertEqual(body["resource_revision"], "1")
            self.assertTrue(body["enabled"])
            self.assertEqual(body["credential"]["kind"], "psk")
            self.rows.append(self.make_row(body, str(90 - len(self.rows))))
        else:
            row = next(r for r in self.rows if r["binding_id"] == body["binding_id"])
            self.assertEqual(body["resource_revision"], row["revision"])
            row["revision"] = str(int(row["revision"]) + 1)
            if action == "delete":
                self.rows.remove(row)
            elif action == "rotate":
                self.assertEqual(body["credential"]["kind"], "psk")
            elif action == "bandwidth":
                row["bandwidth"] = body["bandwidth"]
            else:
                self.assertNotIn("action", body)
                row["enabled"] = body["enabled"]
        return reply({})

    @staticmethod
    def make_row(user, identity):
        return {"binding_id": identity, "revision": "1", "enabled": user["enabled"], "bandwidth": user["bandwidth"]}

    def view(self):
        # List order deliberately differs from apply order.
        return {"health": "healthy", "inbound": {"name": self.document["name"], "id": "native", "revision": "1",
                "listeners": [{"transport": t, "endpoint": self.document["listener"]}
                              for t in sc.ts_transports(self.document["settings"]["udp"])]},
                "bindings": sorted((dict(row, policy_enforced=row["enabled"] and any(row["bandwidth"]))
                                    for row in self.rows), key=lambda r: r["binding_id"])}

    def manage(self, action, **env):
        with patch.dict(os.environ, env):
            return self.runtime.protocol("tsudoku", action, "office")

    def prepare(self):
        graph = sc.empty()
        node, request = sc.ts_install(graph, "office")
        sc.ts_initialize(self.generation / "splicore", node, request)
        self.runtime.point(self.runtime.current, self.generation)
        sc.save(self.generation / "desired.json", graph)
        (self.generation / "documents").mkdir()
        (self.generation / "control.sock").touch()
        docs = sc.render(graph)
        sc.save(self.generation / "documents" / (node["id"] + ".json"), docs[0][2])
        self.runtime.apply_documents(self.generation, docs, None)
        return self.runtime.desired()

    def test_modes_conflict_firewall_and_preview(self):
        for mode, transports in (("on", ["tcp", "udp"]), ("off", ["tcp"]), ("force", ["udp"])):
            with patch.dict(os.environ, TS_UDP=mode):
                graph = sc.empty()
                node, request = sc.ts_install(graph, "office")
                plan = sc.redacted_plan(graph)
                self.assertFalse(plan["blockers"])
                self.assertEqual(plan["nodes"][0]["transports"], transports)
                self.assertNotIn("private_key", json.dumps(plan))
                expected = {t.upper() + "|3601" for t in transports}
                self.assertEqual(self.runtime.port_pairs(graph), expected)
                self.assertEqual(self.runtime.service_firewall_pairs(graph), expected)
                node["enabled"] = False
                self.assertFalse(self.runtime.service_firewall_pairs(graph))
                self.assertEqual(self.runtime.port_pairs(graph), expected)
                node["enabled"] = True
                graph["nodes"].extend(base.desired(3601)["nodes"])
                if mode != "force":
                    with self.assertRaises(sc.Failure):
                        sc.render(graph)
                else:
                    self.assertEqual(len(sc.render(graph)), 2)
        self.assertEqual(self.events, [])
        with self.assertRaises(sc.Failure):
            self.runtime.verify_snapshot_compatibility(graph, sc.RELEASE["rollback_releases"]["v0.7.1"])

    def test_private_once_and_no_client_secrets_in_backups(self):
        result = self.manage("install")
        self.assertIn(self.secrets[0], result["client_uri"])
        graph = self.runtime.desired()
        original = sc.ts_nodes(graph)
        for value in [json.dumps(self.manage("status")), json.dumps(sc.redacted_plan(graph))]:
            self.assertNotIn(self.secrets[0], value)
            self.assertNotIn(original[0]["document"]["server_secret"]["private_key"], value)
            self.assertNotIn(original[0]["document"]["users"][0]["key"], value)
        with redirect_stdout(io.StringIO()) as stdout:
            sc.main(["render", "--file", str(self.runtime.current / "desired.json")])
        self.assertNotIn("private_key", stdout.getvalue())
        self.assertNotIn("users", stdout.getvalue())
        for file in self.runtime.current.resolve().rglob("*.json"):
            self.assertNotIn(self.secrets[0], file.read_text())
        backup = self.runtime.state.parent / "backup.tar.gz"
        self.runtime.backup(backup)
        self.assertEqual(backup.stat().st_mode & 0o777, 0o600)
        self.manage("set-port", PORT="52000")
        self.assertEqual(self.manage("show")["nodes"][0]["display_endpoint"]["port"], 52000)
        self.manage("set-endpoint", ADVERTISE_HOST="entry.example", ADVERTISE_PORT="8443")
        self.manage("set-port", PORT="52001")
        self.assertEqual(self.manage("show")["nodes"][0]["display_endpoint"]["port"], 8443)
        self.manage("remove")
        self.runtime.restore(backup)
        self.assertEqual(sc.ts_nodes(self.runtime.desired()), original)
        self.assertEqual(self.events.count(("tsudoku", "keygen")), 1)

    def test_public_credential_only(self):
        file = self.runtime.state.parent / "public.txt"
        key = encoded(40)
        file.write_text(key + "\n")
        result = self.manage("install", TS_CREDENTIAL_FILE=str(file), TS_HTTPHT="https://edge.example/ts")
        self.assertNotIn("client_uri", result)
        self.assertNotIn(("tsudoku", "client"), self.events)
        node = self.runtime.desired()["nodes"][0]
        self.assertEqual(node["document"]["users"][0]["key"], key)
        self.assertTrue(node["document"]["settings"]["httpht"])
        for invalid in (encoded(32), "sudoku://private@example.org", '{"private_key":"x"}', "", key * 3):
            file.write_text(invalid)
            with patch.dict(os.environ, TS_CREDENTIAL_FILE=str(file)), self.assertRaises(sc.Failure):
                sc.ts_credential()

    def test_live_user_lifecycle_and_stale_graph(self):
        original = self.prepare()
        first = original["nodes"][0]["document"]["users"][0]
        result = self.manage("user-add", TS_USER="laptop", TS_BANDWIDTH="0,2.5")
        self.assertIn(self.secrets[-1], result["client_uri"])
        self.manage("user-disable", TS_USER="laptop")
        self.assertTrue(self.rows[0]["enabled"])
        self.assertFalse(self.rows[1]["enabled"])
        self.manage("user-enable", TS_USER="laptop")
        self.manage("user-bandwidth", TS_USER="laptop", TS_BANDWIDTH="8.5,0")
        self.assertEqual(self.rows[1]["bandwidth"], [8.5, 0])
        self.manage("user-rotate", TS_USER="laptop")
        self.assertEqual(self.runtime.desired()["nodes"][0]["document"]["users"][0], first)
        self.assertNotIn(self.secrets[-1], json.dumps(self.runtime.desired()))
        self.assertEqual(self.runtime.health(self.generation)["inbound_count"], 1)
        with self.assertRaises(sc.Failure):
            self.runtime.deploy(original, expected_generation="gtest")
        self.manage("user-remove", TS_USER="laptop")
        with self.assertRaises(sc.Failure):
            self.manage("user-remove")
        self.assertEqual(self.runtime.desired()["nodes"][0]["document"]["users"], [first])
        self.assertEqual(self.events.count(("inbound", "apply")), 1)

    def test_failed_update_and_interrupted_commit(self):
        original = self.prepare()
        self.fail = True
        with self.assertRaises(sc.Failure):
            self.manage("user-disable")
        self.assertEqual(self.runtime.desired(), original)
        self.fail = False
        recover = sc.ts_recover
        def interrupted(runtime, generation):
            if (generation / "tsudoku-pending.json").exists():
                raise sc.Failure("INTERRUPTED", "simulated")
            return recover(runtime, generation)
        with patch.object(sc, "ts_recover", side_effect=interrupted), self.assertRaises(sc.Failure):
            self.manage("user-rotate")
        self.assertTrue(self.runtime.transactions()["tsudoku"]["pending"])
        self.assertEqual(self.runtime.desired(), original)
        self.runtime.recover()
        self.assertNotEqual(self.runtime.desired()["nodes"][0]["document"]["users"], original["nodes"][0]["document"]["users"])
        self.assertFalse((self.generation / "tsudoku-pending.json").exists())

    def test_invalid_options_rejected_before_core(self):
        for env in (dict(TS_UDP="quic"), dict(TS_UDP="force", TS_HTTPHT="https://edge.example"),
                    dict(TS_HTTPHT="https://user:secret@edge.example/path"), dict(TS_BANDWIDTH="-1,20"),
                    dict(TS_BANDWIDTH="2"), dict(TS_BANDWIDTH="1,1000001"), dict(TS_BANDWIDTH="0.0000001,2")):
            with self.assertRaises(sc.Failure):
                self.manage("install", **env)
        self.assertEqual(self.events, [])


if __name__ == "__main__":
    unittest.main()
