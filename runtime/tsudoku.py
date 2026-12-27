"""NoBrand adapter for Splicore's native tsudoku/1 inbound.

Loaded in the runtime namespace. Identity generation and link encoding belong
to the pinned Core. A generated client link is returned once, never persisted.
"""


def ts_nodes(graph):
    return [n for n in graph["nodes"] if n["protocol"] == "tsudoku"]


def ts_transports(mode):
    require(mode in ("on", "off", "force"), "CONFIG_INVALID", "tsudoku --udp on|off|force")
    return {"on": ("tcp", "udp"), "off": ("tcp",), "force": ("udp",)}[mode]


def ts_label(value):
    require(isinstance(value, str) and value and value.strip() == value and value.isprintable()
            and not value.startswith("-") and "|" not in value and len(value.encode()) <= 48,
            "CONFIG_INVALID", "invalid tsudoku node or user name")
    return value


def ts_key(value, size):
    require(isinstance(value, str) and len(value) == (size * 8 + 5) // 6
            and re.fullmatch("[A-Za-z0-9_-]+", value), "CONFIG_INVALID", "invalid tsudoku key or credential")
    raw = base64.urlsafe_b64decode(value + "=" * (-len(value) % 4))
    require(len(raw) == size and base64.urlsafe_b64encode(raw).decode().rstrip("=") == value
            and any(raw[-32:]), "CONFIG_INVALID", "invalid tsudoku identity encoding")
    return raw


def ts_credential():
    path = os.environ.get("TS_CREDENTIAL_FILE")
    if not path:
        return ""
    # Accept only the raw public credential, never client identity JSON or a link.
    try:
        with os.fdopen(os.open(path, os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK), "rb") as stream:
            require(stat.S_ISREG(os.fstat(stream.fileno()).st_mode), "CONFIG_INVALID", "use a regular credential file")
            raw = stream.read(128)
            require(len(raw) < 128, "CONFIG_INVALID", "credential file must contain only a public credential")
            value = raw.decode("ascii").strip()
    except (OSError, UnicodeError) as exc:
        raise Failure("CONFIG_INVALID", "cannot read tsudoku public credential file") from exc
    ts_key(value, 40)
    return value


def ts_bandwidth():
    rates = (os.environ.get("TS_BANDWIDTH") or "0,0").split(",")
    require(len(rates) == 2 and all(re.fullmatch(r"[0-9]{1,7}(?:\.[0-9]{1,6})?", r) and float(r) <= 1e6
                                    for r in rates), "CONFIG_INVALID", "use --bandwidth DOWN,UP in Mbit/s (0 = unlimited)")
    return [float(r) for r in rates]


def ts_httpht(url, mode):
    if not url:
        return ""
    from urllib.parse import urlsplit
    try:
        parsed = urlsplit(url)
        valid = (mode != "force" and parsed.scheme in ("http", "https") and parsed.hostname
                 and endpoint_host(parsed.hostname) and parsed.port != 0 and parsed.username is None
                 and not parsed.netloc.endswith(":") and "?" not in url and "#" not in url
                 and not re.search(r"%(?![0-9a-fA-F]{2})", url) and not any(c.isspace() for c in url)
                 and len(url.encode()) <= 1024 and url.isprintable())
    except ValueError:
        valid = False
    require(valid, "CONFIG_INVALID", "HTTPHT needs a public http(s) URL without credentials and --udp on or off")
    return url


def ts_account(node, user):
    return "nb-" + node["id"] + "-" + user["account_name"]


def ts_document(node, doc):
    """Convert private manager intent into a strict native creation document."""
    keys(doc, {"schema", "name", "listener", "display_endpoint", "server_secret", "settings", "users"}, "tsudoku")
    secret, settings, users = doc.pop("server_secret", None), doc.get("settings"), doc.get("users")
    keys(secret, {"private_key", "public_key"}, "tsudoku server identity")
    for key in ("private_key", "public_key"):
        ts_key(secret.get(key), 32)
    doc["private_key"] = secret["private_key"]
    keys(settings, {"udp", "httpht", "max_sessions", "max_streams", "enforce_bandwidth"}, "tsudoku settings")
    ts_transports(settings.get("udp"))
    client = node["client"]
    ts_label(client.get("name"))
    httpht = ts_httpht(client.get("httpht", ""), settings["udp"])
    require(settings.get("httpht") is bool(httpht) and settings.get("enforce_bandwidth") is True
            and type(settings.get("max_sessions")) is int and 1 <= settings["max_sessions"] <= 512
            and type(settings.get("max_streams")) is int and 1 <= settings["max_streams"] <= 1024
            and isinstance(users, list) and 1 <= len(users) <= 128, "CONFIG_INVALID", "invalid tsudoku settings or user count")
    names, uids = set(), set()
    for user in users:
        keys(user, {"account_name", "key", "enabled", "bandwidth"}, "tsudoku user")
        name = ts_label(user.get("account_name"))
        uid = ts_key(user.get("key"), 40)[:8]
        rates = user.get("bandwidth")
        require(name not in names and uid not in uids and type(user.get("enabled")) is bool
                and isinstance(rates, list) and len(rates) == 2
                and all(type(r) in (int, float) and (r == 0 or 1e-6 <= r <= 1e6) for r in rates),
                "CONFIG_INVALID", "duplicate or invalid tsudoku user or bandwidth")
        names.add(name)
        uids.add(uid)
        user["account_name"] = ts_account(node, user)
    return doc


def ts_save_document(path, document):
    # The public CLI caps creation input at 64 KiB, including JSON whitespace.
    raw = json.dumps(document, ensure_ascii=False, separators=(",", ":")).encode()
    require(len(raw) <= 65536, "CONFIG_INVALID", "tsudoku creation document exceeds 64 KiB")
    atomic(path, raw)


def ts_client(binary, node, name, supplied):
    if supplied:
        ts_key(supplied, 40)
        return supplied, ""
    doc = node["document"]
    endpoint = doc["display_endpoint"]
    host = endpoint["host"]
    server = ("[" + host + "]" if ":" in host else host) + ":" + str(endpoint["port"])
    args = [binary, "tsudoku", "client", "--server", server, "--server-key", doc["server_secret"]["public_key"],
            "--udp", doc["settings"]["udp"], "--name", node["client"]["name"] + "-" + name]
    if node["client"].get("httpht"):
        args += ["--httpht", node["client"]["httpht"]]
    data = json.loads(command(args, "TSUDOKU").stdout)
    ts_key(data.get("credential"), 40)
    uri = data.get("uri")
    require(isinstance(uri, str) and uri.startswith(("sudoku://", "tsudoku://")) and uri.isprintable(),
            "TSUDOKU", "core did not issue a usable tsudoku client link")
    return data["credential"], uri


def ts_initialize(binary, node, request):
    # The provisional fields exist only for preflight. Replace both identities
    # before writing any creation document or running a native validation.
    data = json.loads(command([binary, "tsudoku", "keygen"], "TSUDOKU").stdout)
    for k in ("private_key", "public_key"):
        ts_key(data.get(k), 32)
    doc = node["document"]
    doc["server_secret"] = {k: data[k] for k in ("private_key", "public_key")}
    user = doc["users"][0]
    user["key"], request["uri"] = ts_client(binary, node, user["account_name"], request["credential"])


def ts_install(graph, name):
    env = os.environ
    name = ts_label(name or "tsudoku-1")
    require(not any(name in (n["id"], n["client"]["name"]) for n in ts_nodes(graph)),
            "CONFIG_INVALID", "tsudoku node name already exists")
    mode = env.get("TS_UDP") or "on"
    ts_transports(mode)
    httpht = ts_httpht(env.get("TS_HTTPHT", ""), mode)
    host = env.get("ADVERTISE_HOST") or env.get("NOBRAND_SPLICORE_AUTO_HOST", "")
    port = ts_port(env.get("PORT"))
    endpoint = {"host": host, "port": ts_port(env.get("ADVERTISE_PORT") or str(port))}
    policy = env.get("NOBRAND_SPLICORE_DISPLAY_PORT_POLICY") or ("custom" if env.get("ADVERTISE_PORT") else "follow-actual")
    # No binary download, key generation or service change during dry-run.
    def placeholder(size):
        return base64.urlsafe_b64encode(bytes([1]) * size).decode().rstrip("=")
    supplied = ts_credential()
    user = {"account_name": ts_label(env.get("TS_USER") or "primary"), "enabled": True,
            "bandwidth": ts_bandwidth(), "key": supplied or placeholder(40)}
    doc = {"schema": 1, "listener": {"host": env.get("NOBRAND_SPLICORE_LISTEN") or "0.0.0.0", "port": port},
           "display_endpoint": endpoint, "server_secret": {"private_key": placeholder(32), "public_key": placeholder(32)},
           "settings": {"udp": mode, "httpht": bool(httpht), "enforce_bandwidth": True,
                        "max_sessions": 128, "max_streams": 128}, "users": [user]}
    node = {"id": "ts-" + uuid.uuid4().hex[:16], "protocol": "tsudoku", "enabled": True, "document": doc,
            "ingress": {"profile_id": env.get("NOBRAND_SPLICORE_INGRESS_ID", "")},
            "client": {"name": name, "display_port_policy": policy, "httpht": httpht}}
    graph["nodes"].append(node)
    return node, {"id": node["id"], "credential": supplied}


def ts_port(value):
    require(re.fullmatch("[0-9]{1,5}", value or "") and 1 <= int(value) <= 65535, "CONFIG_INVALID", "invalid tsudoku port")
    return int(value)


def ts_report(node, uri=""):
    info = listener_summary(node)
    doc = node["document"]
    info.update(server_public_key=doc["server_secret"]["public_key"], httpht=node["client"].get("httpht", ""),
                users=[{k: user[k] for k in ("account_name", "enabled", "bandwidth")} for user in doc["users"]])
    if uri:
        info.update(client_uri=uri, notice="请立即私下保存链接，包含客户端私钥，仅显示一次。 Save this private link now. It is shown once.")
    return info


def ts_binding(row):
    revision = row.get("revision")
    require(isinstance(revision, str) and re.fullmatch("[1-9][0-9]{0,18}", revision) and row.get("binding_id"),
            "TSUDOKU", "core returned invalid tsudoku binding metadata")
    return {"id": row["binding_id"], "revision": revision}


def ts_record_created(node, created):
    # The apply result preserves creation order. Later list calls sort by
    # random binding ID, so positions in those replies cannot identify users.
    users, rows = node["document"]["users"], created["bindings"]
    require(len(rows) == len(users) and created.get("inbound_id"), "TSUDOKU", "incomplete binding result")
    node["client"]["inbound_id"] = created["inbound_id"]
    node["client"]["bindings"] = {u["account_name"]: ts_binding(r) for u, r in zip(users, rows)}


def ts_matches(node, view):
    users, client = node["document"]["users"], node["client"]
    live = {r["binding_id"]: r for r in view.get("bindings") or []}
    bindings = client.get("bindings", {})
    if (view["inbound"]["id"] != client.get("inbound_id") or len(live) != len(users)
            or set(live) != {b["id"] for b in bindings.values()} or len(bindings) != len(users)):
        return False
    for user in users:
        ref = bindings.get(user["account_name"])
        if not ref:
            return False
        row = live[ref["id"]]
        if ts_binding(row) != ref or row["enabled"] != user["enabled"]:
            return False
        if user["enabled"] and ((row.get("bandwidth") or [0, 0]) != user["bandwidth"]
                                or (any(user["bandwidth"]) and not row.get("policy_enforced"))):
            return False
    return True


def ts_live(generation, node):
    page = json.loads(command([generation / "splicore", "inbound", "list", "--config",
                               generation / "bootstrap.yaml"], "TSUDOKU").stdout)
    view = next((v for v in page["items"] if v["inbound"]["name"] == "nb-" + node["id"]), None)
    require(view and view.get("health") == "healthy" and view["inbound"]["id"] == node["client"].get("inbound_id"),
            "STATE_CHANGED", "tsudoku inbound missing or unhealthy")
    revision = page.get("snapshot_revision")
    require(isinstance(revision, str) and re.fullmatch("[1-9][0-9]{0,18}", revision),
            "TSUDOKU", "invalid tsudoku snapshot revision")
    return revision, view


def ts_find(graph, selector):
    found = [n for n in ts_nodes(graph) if selector in (n["id"], n["client"]["name"])]
    require(len(found) == 1, "CONFIG_INVALID", "select one tsudoku node by name or ID")
    return found[0]


def ts_recover(runtime, generation):
    if not generation or not (generation / "tsudoku-pending.json").exists():
        return
    path = generation / "tsudoku-pending.json"
    tx = load(path)
    runtime.verify_installed_binary(generation)
    current = load(generation / "desired.json")
    old, new = tx["before"], tx["after"]
    node = ts_find(new, tx["id"])
    previous = ts_find(old, tx["id"])
    revision, view = ts_live(generation, previous)
    if revision == tx["revision"] and ts_matches(previous, view):
        require(current == old, "STATE_CHANGED", "stale tsudoku journal")
    else:
        refs = node["client"]["bindings"]
        if tx["operation"] == "user-add":
            known = {b["id"] for b in refs.values()}
            added = [row for row in view["bindings"] if row["binding_id"] not in known]
            require(len(added) == 1 and added[0]["revision"] == "1", "STATE_CHANGED", "ambiguous new tsudoku binding")
            refs[tx["user"]] = ts_binding(added[0])
        require(int(revision) == int(tx["revision"]) + 1 and current in (old, new) and ts_matches(node, view),
                "STATE_CHANGED", "tsudoku commit diverged, retain the private journal")
        document = copy.deepcopy(node["document"])
        document["name"] = "nb-" + node["id"]
        ts_save_document(generation / "documents" / (node["id"] + ".json"), ts_document(node, document))
        save(generation / "desired.json", new)
    remove_file(path)
    sync_dir(generation)


def ts_edit(runtime, generation, graph, node, operation):
    require(node["enabled"], "CONFIG_INVALID", "start the tsudoku node before editing users")
    revision, view = ts_live(generation, node)
    require(ts_matches(node, view), "STATE_CHANGED", "tsudoku user revisions changed, reload first")
    before = copy.deepcopy(graph)
    name = ts_label(os.environ.get("TS_USER", ""))
    users = node["document"]["users"]
    refs = node["client"]["bindings"]
    user = next((u for u in users if u["account_name"] == name), None)
    body = {"revision": revision}
    uri = ""
    if operation == "user-add":
        require(not user and len(users) < 128, "CONFIG_INVALID", "duplicate tsudoku user or user limit reached")
        key, uri = ts_client(generation / "splicore", node, name, ts_credential())
        user = {"account_name": name, "enabled": True, "key": key, "bandwidth": ts_bandwidth()}
        users.append(user)
        body.update(action="add", account_name=ts_account(node, user), enabled=True, bandwidth=user["bandwidth"],
                    credential={"kind": "psk", "value": key}, resource_revision=view["inbound"]["revision"])
    else:
        require(user and name in refs, "CONFIG_INVALID", "tsudoku user not found")
        ref = refs[name]
        body.update(binding_id=ref["id"], resource_revision=ref["revision"])
        ref["revision"] = str(int(ref["revision"]) + 1)
        if operation == "user-remove":
            require(len(users) > 1, "CONFIG_INVALID", "disable the last user or remove the node")
            users.remove(user)
            del refs[name]
            body["action"] = "delete"
        elif operation in ("user-enable", "user-disable"):
            enabled = operation == "user-enable"
            if user["enabled"] == enabled:
                return ts_report(ts_find(before, node["id"]))
            body["enabled"] = user["enabled"] = enabled
        elif operation == "user-rotate":
            key, uri = ts_client(generation / "splicore", node, name, ts_credential())
            require(key != user["key"], "CONFIG_INVALID", "rotate requires a new public credential")
            user["key"] = key
            body.update(action="rotate", credential={"kind": "psk", "value": key})
        elif operation == "user-bandwidth":
            require(os.environ.get("TS_BANDWIDTH"), "CONFIG_INVALID", "specify --bandwidth DOWN,UP")
            rates = ts_bandwidth()
            if rates == user["bandwidth"]:
                return ts_report(ts_find(before, node["id"]))
            user["bandwidth"] = rates
            body.update(action="bandwidth", bandwidth=rates)
        else:
            raise Failure("CONFIG_INVALID", "unknown tsudoku user operation")
    render(graph)
    # Atomic private intent bridges the Core commit and the manager rename.
    # It never contains a client private key or the one-time URI.
    with tempfile.TemporaryDirectory(prefix=".tsudoku-", dir=generation) as temp:
        path = Path(temp) / "binding.json"
        save(path, body)
        save(generation / "tsudoku-pending.json", {"id": node["id"], "user": name, "revision": revision,
             "operation": operation, "before": before, "after": graph})
        try:
            command([generation / "splicore", "inbound", "binding", "--config", generation / "bootstrap.yaml",
                     "--id", view["inbound"]["id"], "--file", path], "TSUDOKU")
        finally:
            ts_recover(runtime, generation)
    updated = ts_find(runtime.desired(), node["id"])
    require(updated["document"] == node["document"], "TSUDOKU", "tsudoku change not committed")
    return ts_report(updated, uri)


def ts_manage(runtime, operation, selector, artifacts, proxy, preview):
    require(not preview or operation == "install", "CONFIG_INVALID", "tsudoku dry run requires install")
    if operation in ("status", "show", "doctor", "user-list") or operation.startswith("user-"):
        with runtime.locked():
            runtime.recover()
            current = runtime.target(runtime.current)
            graph = runtime.desired()
            if operation in ("status", "show", "doctor", "user-list"):
                nodes = [ts_find(graph, selector)] if selector else ts_nodes(graph)
                report = {"nodes": [ts_report(n) for n in nodes]}
                if current and operation == "doctor":
                    runtime.verify_installed_binary(current)
                    report.update(runtime.health(current))
                return report
            require(current and runtime.verify_installed_binary(current)["version"] == RELEASE["version"],
                    "STATE_VERSION_UNSUPPORTED", "install a tsudoku node or run nobrand runtime upgrade first")
            return ts_edit(runtime, current, graph, ts_find(graph, selector), operation)
    current = runtime.target(runtime.current)
    graph = runtime.desired()
    original = copy.deepcopy(ts_nodes(graph))
    request = None
    if operation == "install":
        node, request = ts_install(graph, selector)
    else:
        node = ts_find(graph, selector)
        doc = node["document"]
        if operation == "set-port":
            set_listener_port(graph["nodes"], "tsudoku", node["id"], os.environ.get("PORT", ""))
        elif operation == "set-listen":
            doc["listener"]["host"] = os.environ.get("NOBRAND_SPLICORE_LISTEN", "")
        elif operation == "set-endpoint":
            custom = os.environ.get("ADVERTISE_PORT")
            doc["display_endpoint"] = {"host": os.environ.get("ADVERTISE_HOST", ""),
                                       "port": ts_port(custom or str(doc["listener"]["port"]))}
            node["client"]["display_port_policy"] = "custom" if custom else "follow-actual"
        elif operation in ("start", "stop"):
            node["enabled"] = operation == "start"
        elif operation == "remove":
            graph["nodes"].remove(node)
        else:
            raise Failure("CONFIG_INVALID", "unknown tsudoku operation")
    if preview:
        return redacted_plan(graph)
    result = runtime.deploy(graph, artifacts, proxy, expected_generation=current.name if current else "",
                            expected_ts=original, ts_request=request,
                            recheck_listener_ids=[node["id"]] if operation == "set-listen" else ())
    if operation == "remove":
        return result
    return ts_report(ts_find(runtime.desired(), node["id"]), request.get("uri", "") if request else "")
