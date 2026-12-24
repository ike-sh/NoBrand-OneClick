"""Managed WireGuard adapters, loaded in the NoBrand runtime namespace.

Only private desired state holds client credentials. Splicore receives its
server key and each peer's public material and PSK through 0600 files.
"""


def wg_nodes(graph):
    return [n for n in graph["nodes"] if n["protocol"] == "wireguard"]


def wg_peers(node):
    return node["document"]["settings"]["peers"]


def wg_label(value):
    require(isinstance(value, str) and value.strip() == value and 0 < len(value.encode()) <= 64
            and value.isprintable() and not any(c in value for c in "|[]=,") and not value.startswith("-"),
            "CONFIG_INVALID", "invalid WireGuard node or peer name")
    return value


def wg_pair(preview=False):
    if preview:
        # No persistent or usable credentials are needed for a redacted plan.
        return tuple(base64.b64encode(secrets.token_bytes(32)).decode() for _ in range(2))
    # Use the manager's OpenSSL X25519 provider, with standard padded Base64.
    return tuple(base64.b64encode(base64.urlsafe_b64decode(k + "=")).decode() for k in reality_keypair())


def wg_network(value):
    try:
        network = ipaddress.IPv4Network(value)
    except ValueError as exc:
        raise Failure("CONFIG_INVALID", "use a private IPv4 network, e.g. 10.66.0.0/24") from exc
    require(16 <= network.prefixlen <= 30 and any(network.subnet_of(ipaddress.ip_network(block))
            for block in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")),
            "CONFIG_INVALID", "WireGuard needs a private IPv4 /16 to /30 network")
    return network


def wg_pool(graph, requested):
    occupied = [wg_network(n["document"]["settings"]["network"]) for n in wg_nodes(graph)]
    if shutil.which("ip"):
        result = command(["ip", "-j", "-4", "route", "show", "table", "all"], ok=False)
        if result.returncode == 0:
            for route in json.loads(result.stdout):
                destination = route.get("dst")
                if destination and destination not in ("default", "0.0.0.0/0"):
                    occupied.append(ipaddress.IPv4Network(destination, strict=False))
    candidates = [requested] if requested else ("10.66.%d.0/24" % i for i in range(256))
    for raw in candidates:
        network = wg_network(raw)
        if not any(other.overlaps(network) for other in occupied):
            return str(network)
    raise Failure("CONFIG_INVALID", "WireGuard subnet overlaps an existing route or node, specify --subnet")


def wg_peer(node, name, policy="public", preview=False):
    peers = wg_peers(node)
    require(len(peers) < 128 and not any(name in (p["name"], p["id"]) for p in peers),
            "CONFIG_INVALID", "duplicate peer or peer limit reached")
    wg_label(name)
    network = wg_network(node["document"]["settings"]["network"])
    occupied = {p["address"] for p in peers}  # Disabled peers retain their addresses.
    ip = next((str(v) for v in network.hosts() if v != network[1] and str(v) not in occupied), None)
    require(ip, "CONFIG_INVALID", "no free WireGuard peer address")
    private, public = wg_pair(preview)
    return {"id": "p" + uuid.uuid4().hex[:16], "name": name, "enabled": True, "address": ip,
            "private_key": private, "public_key": public, "pre_shared_key": base64.b64encode(secrets.token_bytes(32)).decode(),
            "policy": policy}


def wg_policy(peer):
    return {"deny_local": True, "public_only": peer["policy"] == "public"}


def wg_public(peer):
    return {**{k: peer[k] for k in ("id", "name", "enabled", "public_key", "pre_shared_key")},
            "allowed_ips": [peer["address"] + "/32"], "policy": wg_policy(peer)}


def wg_config(node):
    doc = node["document"]
    settings = doc["settings"]
    network = wg_network(settings["network"])
    return {"managed": True, "backend": "userspace", "tag": node["id"],
            "addresses": [str(network[1]) + "/" + str(network.prefixlen)],
            "private_key": doc["server_secret"]["private_key"], "listen_port": doc["listener"]["port"],
            "mtu": settings["mtu"], "peers": [wg_public(peer) for peer in wg_peers(node)]}


def wg_check(node):
    doc = node["document"]
    settings = doc["settings"]
    keys(settings, {"network", "mtu", "peers", "dns"}, "WireGuard settings")
    keys(doc["server_secret"], {"private_key", "public_key"}, "WireGuard server")
    wg_label(node["client"]["name"])
    require(doc["listener"]["host"] == "0.0.0.0" and type(settings["mtu"]) is int
            and 1280 <= settings["mtu"] <= 9000 and isinstance(settings["peers"], list)
            and len(settings["peers"]) <= 128 and isinstance(endpoint_ip(settings["dns"]), ipaddress.IPv4Address),
            "CONFIG_INVALID", "invalid WireGuard listener, MTU, DNS or peer list")
    network = wg_network(settings["network"])
    names, addresses, public = set(), {network[0], network[1], network[-1]}, set()
    for entry in [doc["server_secret"]] + settings["peers"]:
        for key in ("private_key", "public_key", "pre_shared_key") if entry is not doc["server_secret"] else ("private_key", "public_key"):
            value = entry.get(key)
            require(isinstance(value, str) and re.fullmatch(r"[a-zA-Z0-9+/]{43}=", value)
                    and base64.b64decode(value) != bytes(32), "CONFIG_INVALID", "invalid WireGuard key")
        require(entry["public_key"] not in public, "CONFIG_INVALID", "duplicate WireGuard public key")
        public.add(entry["public_key"])
    for peer in settings["peers"]:
        keys(peer, {"id", "name", "enabled", "address", "private_key", "public_key", "pre_shared_key", "policy"}, "WireGuard peer")
        ip = endpoint_ip(peer["address"])
        label = wg_label(peer["name"])
        pid = identifier(peer["id"])
        require(isinstance(ip, ipaddress.IPv4Address) and ip in network and ip not in addresses
                and type(peer["enabled"]) is bool and peer["policy"] in ("public", "lan")
                and label not in names and pid not in names and label != pid,
                "CONFIG_INVALID", "invalid or duplicate WireGuard peer")
        names.update((label, pid))
        addresses.add(ip)


def wg_client(node, peer, fmt):
    doc = node["document"]
    settings = doc["settings"]
    host, port = (doc["display_endpoint"][k] for k in ("host", "port"))
    endpoint = ("[" + host + "]" if ":" in host else host) + ":" + str(port)
    public, private, psk = doc["server_secret"]["public_key"], peer["private_key"], peer["pre_shared_key"]
    address, dns, mtu = peer["address"], settings["dns"], settings["mtu"]
    label = node["client"]["name"] + "-" + peer["name"]
    conf = (f"[Interface]\nPrivateKey = {private}\nAddress = {address}/32\nDNS = {dns}\nMTU = {mtu}\n\n"
            f"[Peer]\nPublicKey = {public}\nPresharedKey = {psk}\nEndpoint = {endpoint}\n"
            "AllowedIPs = 0.0.0.0/0\nPersistentKeepalive = 25\n")
    if fmt in ("conf", "qr"):
        return conf
    if fmt == "mihomo":
        fields = {"name": label, "type": "wireguard", "server": host, "port": port,
                  "ip": address, "private-key": private, "public-key": public, "pre-shared-key": psk,
                  "allowed-ips": ["0.0.0.0/0"], "persistent-keepalive": 25, "mtu": mtu,
                  "udp": True, "remote-dns-resolve": True, "dns": [dns]}
        return "- " + "\n  ".join(k + ": " + json.dumps(v, ensure_ascii=False) for k, v in fields.items())
    if fmt == "sing-box":
        return {"type": "wireguard", "tag": label, "address": [address + "/32"], "private_key": private,
                "mtu": mtu, "peers": [{"address": host, "port": port, "public_key": public,
                "pre_shared_key": psk, "allowed_ips": ["0.0.0.0/0"], "persistent_keepalive_interval": 25}]}
    if fmt == "surge":
        ref = "wg-" + peer["id"]
        return (f"[Proxy]\n{label} = wireguard, section-name={ref}\n\n[WireGuard {ref}]\n"
                f"private-key = {private}\nself-ip = {address}\ndns-server = {dns}\nmtu = {mtu}\n"
                f"peer = (public-key = {public}, preshared-key = {psk}, allowed-ips = 0.0.0.0/0, "
                f"endpoint = {endpoint}, keepalive = 25)")
    raise Failure("CONFIG_INVALID", "unknown WireGuard export format")


def wg_call(generation, action, tag=None, data=None, *, revision=None, peer=None, binary=None):
    args = [binary or generation / "splicore", "wireguard", *action.split(), "--config", generation / "bootstrap.yaml"]
    if tag:
        args += ["--tag", tag]
    if revision is not None:
        args += ["--revision", str(revision)]
    if peer:
        args += ["--id", peer]
    if data is None:
        result = json.loads(command(args, "WIREGUARD").stdout)
        if action == "status":
            # Splicore identity.Revision uses a decimal JSON string. Compare
            # revisions numerically across 9 -> 10 and persist only integers.
            raw = result.get("revision")
            require(isinstance(raw, str) and re.fullmatch("[1-9][0-9]{0,18}", raw) and int(raw) < 2**63,
                    "WIREGUARD", "invalid managed endpoint revision")
            result["revision"] = int(raw)
        return result
    with tempfile.TemporaryDirectory(prefix=".wg-", dir=generation) as tmp:
        path = Path(tmp) / "input.json"
        save(path, data)
        return json.loads(command([*args, "--file", path], "WIREGUARD").stdout)


def wg_ingress(node):
    return {"resource": "local-inbound", "action": "create", "local_inbound": {
        "id": str(uuid.UUID(bytes=hashlib.sha256(("wg-" + node["id"]).encode()).digest()[:16], version=4)),
        "name": "NoBrand WireGuard " + node["id"], "kind": "endpoint",
        "endpoint_tag": node["id"], "selected_outbound": "direct"}}


def wg_matches(node, status):
    config = wg_config(node)
    peers = {p["id"]: p for p in status.get("peers") or []}
    if not (status.get("managed") and status.get("tag") == node["id"]
            and status.get("revision", 0) > 0 and bool(status.get("start_requested")) == node["enabled"]
            and all(status.get(k) == config[k] for k in ("addresses", "listen_port", "mtu"))
            and len(peers) == len(config["peers"])):
        return False
    for peer in config["peers"]:
        live = peers.get(peer["id"], {})
        if not live.get("has_psk") or any(live.get(k) != peer[k] for k in ("name", "public_key", "enabled", "allowed_ips")):
            return False
        policy = live.get("policy") or {}
        if policy.get("allow") or policy.get("deny") or any(bool(policy.get(k)) != v for k, v in peer["policy"].items()):
            return False
    return True


def wg_report(node, status=None):
    info = listener_summary(node)
    live = {p["id"]: p for p in (status or {}).get("peers") or []}
    settings = node["document"]["settings"]
    info.update(network=settings["network"], mtu=settings["mtu"], dns=settings["dns"],
                state=(status or {}).get("state", "UNKNOWN"), peers=[])
    for peer in wg_peers(node):
        row = {key: peer[key] for key in ("id", "name", "address", "enabled", "policy")}
        row.update({k: v for k, v in live.get(peer["id"], {}).items() if k in ("rx_bytes", "tx_bytes", "last_handshake")})
        info["peers"].append(row)
    return info


def wg_find(items, selector, category):
    matches = [p for p in items if selector in (p["id"], p.get("name", p.get("client", {}).get("name")))]
    require(len(matches) == 1, "CONFIG_INVALID", "select one WireGuard " + category + " by name or ID")
    return matches[0]


def wg_int(value, low, high, option):
    require(re.fullmatch("[0-9]{1,5}", value or "") and low <= int(value) <= high,
            "CONFIG_INVALID", option + " outside allowed range")
    return int(value)


def wg_install(graph, name, preview=False):
    env = os.environ
    name = wg_label(name or "wg-1")
    require(not any(name in (n["id"], n["client"]["name"]) for n in wg_nodes(graph)),
            "CONFIG_INVALID", "WireGuard node already exists")
    network = wg_pool(graph, env.get("WG_SUBNET"))
    port = wg_int(env.get("PORT"), 1, 65535, "port")
    host = env.get("ADVERTISE_HOST") or env.get("NOBRAND_SPLICORE_AUTO_HOST", "")
    private, public = wg_pair(preview)
    settings = {"network": network, "peers": [], "mtu": wg_int(env.get("WG_MTU") or "1420", 1280, 9000, "MTU"),
                "dns": env.get("WG_DNS") or "1.1.1.1"}
    doc = {"schema": 1, "settings": settings, "listener": {"host": "0.0.0.0", "port": port},
           "display_endpoint": {"host": host, "port": wg_int(env.get("ADVERTISE_PORT") or str(port), 1, 65535, "display port")},
           "server_secret": {"private_key": private, "public_key": public}}
    node = {"id": "wg-" + uuid.uuid4().hex[:16], "protocol": "wireguard", "enabled": True, "document": doc,
            "client": {"name": name, "display_port_policy": env.get("NOBRAND_SPLICORE_DISPLAY_PORT_POLICY")
                       or ("custom" if env.get("ADVERTISE_PORT") else "follow-actual")},
            "ingress": {"profile_id": env.get("NOBRAND_SPLICORE_INGRESS_ID", "")}}
    settings["peers"].append(wg_peer(node, env.get("WG_PEER") or "peer-1", env.get("WG_POLICY") or "public", preview))
    graph["nodes"].append(node)
    return node


def wg_recover(runtime, generation):
    # A kill between the core commit and desired.json rename must never cause
    # the next generation to resurrect a removed device or a retired secret.
    if not generation or not (generation / "wg-pending.json").exists():
        return
    path = generation / "wg-pending.json"
    pending = load(path)
    runtime.verify_installed_binary(generation)
    before, after = pending["before"], pending["after"]
    graph = load(generation / "desired.json")
    require(graph in (before, after), "STATE_CHANGED", "WireGuard pending change has a different owner")
    tag = pending["tag"]
    status = wg_call(generation, "status", tag)
    old_node, new_node = (wg_find(wg_nodes(g), tag, "node") for g in (before, after))
    if wg_matches(new_node, status) and status["revision"] == pending["revision"] + 1:
        runtime.firewall("open", runtime.firewall_pairs(after) - runtime.firewall_pairs(before))
        save(generation / "desired.json", after)
        runtime.firewall("close", runtime.firewall_pairs(before) - runtime.firewall_pairs(after))
    elif wg_matches(old_node, status) and status["revision"] == pending["revision"]:
        require(graph == before, "STATE_CHANGED", "WireGuard core reverted after desired state commit")
        runtime.firewall("close", runtime.firewall_pairs(after) - runtime.firewall_pairs(before))
    else:
        raise Failure("STATE_CHANGED", "WireGuard commit differs from both snapshots, retain the private journal")
    remove_file(path)
    sync_dir(generation)


def wg_change(runtime, generation, before, graph, node, operation, status, args):
    render(graph)
    runtime.check_external_ports(graph, before)
    runtime.port_preflight(graph, generation)
    if graph == before:
        return
    if operation == "set-endpoint":
        save(generation / "desired.json", graph)
        return
    path = generation / "wg-pending.json"
    save(path, {"before": before, "after": graph, "tag": node["id"], "revision": status["revision"]})
    try:
        runtime.firewall("open", runtime.firewall_pairs(graph) - runtime.firewall_pairs(before))
        wg_call(generation, tag=node["id"], **args)
    finally:
        wg_recover(runtime, generation)
    require(load(generation / "desired.json") == graph, "WIREGUARD", "WireGuard change did not commit")


def wg_manage(runtime, operation, selector, artifacts, proxy, preview):
    env = os.environ
    who = env.get("WG_PEER", "")
    fmt = env.get("NOBRAND_SPLICORE_EXPORT_FORMAT") or "conf"
    require(fmt in ("conf", "qr", "mihomo", "sing-box", "surge"), "CONFIG_INVALID", "unknown WireGuard export format")
    require(not preview or operation == "install", "CONFIG_INVALID", "WireGuard dry run requires install")
    if operation in ("install", "remove"):
        current = runtime.target(runtime.current)
        graph = runtime.desired()
        initial = copy.deepcopy(wg_nodes(graph))
        if operation == "install":
            node = wg_install(graph, selector, preview)
        else:
            node = wg_find(wg_nodes(graph), selector, "node")
            graph["nodes"].remove(node)
        if preview:
            return redacted_plan(graph)
        # Rebuild the complete client graph when adding/removing an ingress.
        # Old endpoint references stay inside the private rollback generation.
        result = runtime.deploy(graph, artifacts, proxy, expected_generation=current.name if current else "",
                                expected_wg=initial)
        if operation == "install":
            return wg_client(node, wg_peers(node)[0], fmt)
        return result
    runtime.safe()
    with runtime.locked():
        runtime.recover()
        current = runtime.target(runtime.current)
        graph = runtime.desired()
        nodes = wg_nodes(graph)
        if not nodes and operation in ("status", "doctor") and not selector:
            return {"nodes": []}
        if current:
            require(runtime.verify_installed_binary(current)["version"] == RELEASE["version"],
                    "STATE_VERSION_UNSUPPORTED", "run nobrand runtime upgrade first")
        if operation in ("status", "doctor", "peer-list"):
            if selector:
                nodes = [wg_find(nodes, selector, "node")]
            result = {"nodes": []}
            for node in nodes:
                status = wg_call(current, "status", node["id"]) if (current / "control.sock").exists() else None
                result["nodes"].append(wg_report(node, status))
            if operation == "doctor":
                result.update(runtime.health(current))
            return result
        before = copy.deepcopy(graph)
        node = wg_find(nodes, selector, "node")
        doc, tag = node["document"], node["id"]
        peers = wg_peers(node)
        if operation == "export":
            peer = wg_find(peers, who, "peer")
            return wg_client(node, peer, fmt)
        status = wg_call(current, "status", tag)
        require(wg_matches(node, status), "STATE_CHANGED", "WireGuard endpoint differs from saved configuration")
        revision = status["revision"]
        args = {"action": "update", "revision": revision}
        if operation == "set-port":
            port = wg_int(env.get("PORT"), 1, 65535, "port")
            doc["listener"]["port"] = port
            if node["client"]["display_port_policy"] == "follow-actual":
                doc["display_endpoint"]["port"] = port
            args["data"] = {"listen_port": port}
        elif operation == "set-mtu":
            mtu = wg_int(env.get("WG_MTU"), 1280, 9000, "MTU")
            doc["settings"]["mtu"] = mtu
            args["data"] = {"mtu": mtu}
        elif operation == "set-endpoint":
            doc["display_endpoint"] = {"host": env.get("ADVERTISE_HOST", ""),
                                       "port": wg_int(env.get("ADVERTISE_PORT") or str(doc["listener"]["port"]), 1, 65535, "display port")}
            node["client"]["display_port_policy"] = "custom" if env.get("ADVERTISE_PORT") else "follow-actual"
        elif operation in ("start", "stop"):
            node["enabled"] = operation == "start"
            args = {"action": "start" if node["enabled"] else "close"}
        elif operation == "peer-add":
            peer = wg_peer(node, who, env.get("WG_POLICY") or "public")
            peers.append(peer)
            args.update(action="peer add", data=wg_public(peer))
        elif operation in ("peer-remove", "peer-enable", "peer-disable", "peer-rotate", "peer-rename", "peer-policy"):
            peer = wg_find(peers, who, "peer")
            args.update(action="peer " + operation.split("-")[1], peer=peer["id"])
            if operation == "peer-remove":
                peers.remove(peer)
            elif operation in ("peer-enable", "peer-disable"):
                peer["enabled"] = operation == "peer-enable"
            elif operation == "peer-rotate":
                peer["private_key"], peer["public_key"] = wg_pair()
                peer["pre_shared_key"] = base64.b64encode(secrets.token_bytes(32)).decode()
                args["data"] = {k: peer[k] for k in ("public_key", "pre_shared_key")}
            elif operation == "peer-rename":
                peer["name"] = wg_label(env.get("WG_NEW_NAME", ""))
                args.update(action="peer update", data={"name": peer["name"]})
            else:
                peer["policy"] = env.get("WG_POLICY")
                args.update(action="peer update", data={"policy": wg_policy(peer)})
        else:
            raise Failure("CONFIG_INVALID", "unknown WireGuard operation")
        wg_change(runtime, current, before, graph, node, operation, status, args)
        if operation in ("peer-add", "peer-rotate"):
            return wg_client(node, peer, fmt)
        return wg_report(node, wg_call(current, "status", tag))
