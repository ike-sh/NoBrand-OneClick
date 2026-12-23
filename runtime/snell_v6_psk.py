"""Install-time Snell v6 default-mode PSK selection.

Python port of Akira's Lucky PSK algorithm from snell-lucky-psk.html.
No network or native encoder is involved. As in that reference, independent
random bytes stand in for encrypted fields in the first-flight simulations.
"""
import hashlib
import secrets
import struct


_SNELL_SEED = bytes.fromhex("8d41a7135ce209bb702fd6943318c06e4a9125fdb80377ac")
_SNELL_ALPHABET = b"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
_SNELL_MASK = (1 << 64) - 1
_SNELL_GAMMA = 0x9E3779B97F4A7C15
_SNELL_DOMAIN = 0xD6E8FEB86659FD93
_SNELL_MAX_PAD = 730
_SNELL_ROTATIONS = bytes.fromhex(
    "00000000000000000000000000000000"
    "01020408102040800102040810204080"
    "03050911214181060a122242820c1824"
    "070b132343830d193161c10e1c3870e0"
    "0f172747871b3363c31d3971e13c78f0"
    "f8f4ecdcbc7cf2e6ce9e3ef1e3c78f1f"
    "fcfaf6eedebe7ef9f5edddbd7df3e7db"
    "fefdfbf7efdfbf7ffefdfbf7efdfbf7f"
)
_SNELL_ONES = bytes(bin(i).count("1") for i in range(256))


def _snell_mix64(x):
    x &= _SNELL_MASK
    x = (x ^ (x >> 30)) * 0xBF58476D1CE4E5B9 & _SNELL_MASK
    x = (x ^ (x >> 27)) * 0x94D049BB133111EB & _SNELL_MASK
    return x ^ (x >> 31)


def _snell_prf(ns, label, seq=0, domain=0):
    x = (ns ^ (label * _SNELL_GAMMA)
         ^ (seq * 0xE7037ED1A0B428DB + 0x8F3907F7B2B80C35)
         ^ (domain * 0x589965CC75374CC3 + 0x33A213EC50FFE2E9))
    y = _snell_mix64(x)
    return (y ^ (y >> 32)) & 0xFFFFFFFF


def _snell_pick(ns, label, low, high, domain=0, seq=0):
    return low + _snell_prf(ns, label, seq, domain) % (high - low + 1)


class _SnellV6Profile:
    """Derive only fields used by the 21, 538 and 1200 byte installation probes."""

    def __init__(self, key):
        words = hashlib.blake2b(_SNELL_SEED + key, digest_size=32).digest()
        a, b, c, d = struct.unpack("<4Q", words)
        self.root = (a ^ (b + _SNELL_GAMMA) ^ ((c << 17) | (c >> 47))
                     ^ ((d >> 11) | (d << 53))) & _SNELL_MASK
        self.profile = self._namespace(5, 0xB46C2E7D9A1538F1)
        self.generator = _snell_prf(self.profile, 6) & 3

    def _namespace(self, label, seed):
        return _snell_mix64(self.root ^ (label * _SNELL_DOMAIN) ^ (seed + 0xA0761D6478BD642F))

    def _rotation(self, seq):
        percent = _snell_pick(self.prefix, 1, self.bit_min, self.bit_max, seq=seq)
        return (percent * 8 + 50) // 100

    def prefilter(self, kind):
        if self.generator != (1 if kind == "ascii" else 0):
            return False
        ns = self.profile
        self.prefix = self._namespace(0, 0x5D9217C083E64AB9)
        if kind == "ascii":
            self.g1 = _snell_pick(ns, 6, 24, 128, 1)
            self.g2 = _snell_pick(ns, 6, 16, 96, 2)
            self.total = self.g1 + self.g2 + _snell_pick(ns, 6, 16, 96, 3)
            full, tail = divmod(256, self.total)
            if full * self.g1 + min(tail, self.g1) < 200:
                return False
        else:
            self.bit_min = _snell_pick(ns, 12, 24, 41)
            self.bit_max = _snell_pick(ns, 13, 58, 76)
            salt, first = self._rotation(0xFFFFFFFF), self._rotation(0)
            if not (max(salt, first) <= 2 or min(salt, first) >= 6):
                return False
        self.pad_min = _snell_pick(ns, 7, 24, 160)
        self.pad_max = min(self.pad_min + _snell_pick(ns, 8, 160, 960), _SNELL_MAX_PAD)
        if self.pad_max < 350:
            return False
        self.mix = self._namespace(16, 0xC9F4260B7D1E835A)
        self._prepare_salt()
        # The reference compares all-zero and all-one salts. A slot is
        # overwritten by one XOR-masked salt byte, so exclude it directly.
        return kind != "ascii" or (all(slot >= 6 for slot, _ in self.salt_slots)
                                   and all(32 <= b <= 126 for b in self.salt_block[:6]))

    def prepare(self):
        self.write = self._namespace(28, 0x917B3C48E6A205D4)
        chunk = self._namespace(21, 0x62D0B5E19C4A783F)
        initial = _snell_pick(chunk, 22, 512, 1460)
        self.first_cap = min(initial, _snell_pick(chunk, 22, 256, 768, 0xF17C))
        if _snell_prf(chunk, 21) % 3 == 2:
            jitter = min(_snell_pick(chunk, 25, 16, 192), 182)
            self.first_cap = min(self.first_cap, initial + _snell_pick(chunk, 39, -jitter, jitter, initial))
        # Bucket policy exceeds the first cap. The second chunk holds at
        # least 512 + 1024 - 182 bytes, enough for every probe remainder.
        self.prefix_min = _snell_pick(self.prefix, 14, 8, 80)
        self.prefix_max = min(self.prefix_min + _snell_pick(self.prefix, 15, 16, 160), 128)
        self.mix_mode = _snell_prf(self.mix, 16) % 3
        self.mix_rounds = _snell_pick(self.mix, 17, 1, 3)
        self.mix_stride = _snell_pick(self.mix, 18, 2, 13)
        self.mix_base = _snell_pick(self.mix, 19, 0, 15)
        self.mix_block = _snell_pick(self.mix, 20, 8, 64)

    def _prepare_salt(self):
        ns = self._namespace(3, 0x3E8A91B52740F6CD)
        lo = _snell_pick(self.prefix, 14, 16, 96, 0x7053)
        hi = min(lo + _snell_pick(self.prefix, 15, 16, 160, 0x7053), 128)
        length = 16 + _snell_pick(self.prefix, 33, lo, hi, 0x7053)
        perm = list(range(length))
        rounds = _snell_pick(self.mix, 17, 1, 4, 0x51A7)
        stride = _snell_pick(self.mix, 18, 17, 251, 0x51A7)
        for r in range(rounds):
            for i in range(length):
                j = i + _snell_prf(ns ^ 0xDAA66D2C7DDF743F, 0, 0x51A7 + r, i) % (length - i)
                perm[i], perm[j] = perm[j], perm[i]
        self.salt_block = self._padding(0xFFFFFFFF, length)
        self.salt_slots = [(perm[i], (i * stride ^ _snell_prf(ns, 2, 0x51A7, i)) & 255)
                           for i in range(16)]

    def _padding(self, seq, size):
        seed = (self.prefix ^ (seq * _SNELL_DOMAIN + 0xB57DE1F3F82CB33F)
                ^ (size * 0x165667B19E3779F9 + 0x0D4CD3E7B14A36D7))
        data = bytearray()
        for _ in range(0, size, 8):
            seed += _SNELL_GAMMA
            data.extend(_snell_mix64(seed).to_bytes(8, "little"))
        del data[size:]
        if self.generator == 1:
            for i, val in enumerate(data):
                bucket = val % self.total
                if bucket < self.g1:
                    data[i] = 32 + ((val + i) & 255) % 95
                elif bucket < self.g1 + self.g2:
                    data[i] = 128 + ((val ^ i) & 63)
                else:
                    data[i] = 192 + ((val + i * 7) & 63)
        else:
            row = 16 * self._rotation(seq)
            for i, val in enumerate(data):
                raw = (val + i) & 255
                tv = _SNELL_ROTATIONS[row + ((raw ^ val) & 15)]
                rot = (raw ^ (val >> 4)) & 7
                data[i] = ((tv << rot) | (tv >> (8 - rot))) & 255
        return data

    def _write_target(self, seq, frame):
        if frame >= 1460:
            return frame
        ns = self.write
        target = _snell_pick(ns, 31, 360, 1460, seq)
        if _snell_prf(ns, 28) % 3 == 2:
            jitter = _snell_pick(ns, 32, 8, 96)
            target += _snell_pick(ns, 36, -jitter, jitter, seq=seq)
        spread = min(_SNELL_MAX_PAD, frame * _snell_pick(ns, 28, 8, 48, 0x504C) // 100)
        if _snell_prf(ns, 35, seq, spread) & 1:
            if target > spread // 2:
                target -= spread // 2
        else:
            target += spread
        while target < frame:
            bucket = _snell_prf(ns, 37, seq, target) % 8
            next_len = _snell_pick(ns, 30, 320, 1460, bucket)
            target = next_len if next_len > target else target + self.pad_max
        return target

    def _record(self, seq, size):
        # Both possible records are covered by padCount >= 2 and writeFirst >= 4.
        salt_len = 0 if seq else len(self.salt_block)
        prefix_len = _snell_pick(self.prefix, 33, self.prefix_min, self.prefix_max, seq=seq)
        pad_len = _snell_pick(self.prefix, 34, self.pad_min, self.pad_max, size, seq)
        frame = salt_len + prefix_len + 23 + pad_len + size + 16
        pad_len += min(self._write_target(seq, frame) - frame, _SNELL_MAX_PAD)
        if not seq:
            threshold = max(((size + 55) * 25 + 74) // 75, 192)
            pad_len = max(pad_len, threshold - (salt_len - 16) - prefix_len)
        return self._padding(seq, prefix_len), self._padding(seq, pad_len), size + 16

    def _mix_payload(self, seq, pad, cipher):
        n = min(len(pad), len(cipher))
        for r in range(self.mix_rounds):
            if self.mix_mode == 1:
                block = self.mix_block
                for start in range((r & 1) * block, n - block + 1, 2 * block):
                    sl = slice(start, start + block)
                    pad[sl], cipher[sl] = cipher[sl], pad[sl]
            else:
                stride = self.mix_stride + r
                offset = self.mix_base
                if self.mix_mode == 2:
                    offset += _snell_prf(self.mix, 3, seq, r)
                sl = slice(offset % stride, n, stride)
                pad[sl], cipher[sl] = cipher[sl], pad[sl]

    def records(self, size):
        first = min(size, self.first_cap)
        records = [self._record(0, first)]
        if size > first:
            records.append(self._record(1, size - first))
        return records

    def simulate(self, records):
        packet = self.salt_block.copy()
        for (slot, mask), value in zip(self.salt_slots, secrets.token_bytes(16)):
            packet[slot] = mask ^ value
        for seq, (prefix, padding, cipher_len) in enumerate(records):
            packet.extend(prefix)
            packet.extend(secrets.token_bytes(23))
            pad = padding.copy()
            cipher = bytearray(secrets.token_bytes(cipher_len))
            self._mix_payload(seq, pad, cipher)
            packet.extend(pad)
            packet.extend(cipher)
            if len(packet) >= 1440:
                break
        return packet[:1440]


def _snell_strict(packet, kind, payload_size):
    if kind == "popcount":
        ones = sum(packet.translate(_SNELL_ONES))
        return ones * 100 <= 295 * len(packet) or ones * 100 >= 505 * len(packet)
    if len(packet) < 6 or not all(32 <= b <= 126 for b in packet[:6]):
        return False
    min_percent, min_run = (58, 22) if payload_size == 1200 else (65, 24)
    printable = run = longest = 0
    for value in packet:
        if 32 <= value <= 126:
            printable += 1
            run += 1
            longest = max(longest, run)
        else:
            run = 0
    return printable * 100 >= min_percent * len(packet) and longest >= min_run


def _snell_candidate(length):
    # Rejection sampling avoids modulo bias for the 62-character alphabet.
    key = bytearray()
    while len(key) < length:
        for value in secrets.token_bytes(64):
            if value < 248:
                key.append(_SNELL_ALPHABET[value % 62])
                if len(key) == length:
                    break
    return bytes(key)


def generate_snell_v6_psk(kind="ascii", length=48, max_attempts=500000):
    if kind not in ("ascii", "popcount") or length not in (32, 48):
        raise ValueError("invalid Snell v6 PSK options")
    sizes = (21, 538, 1200) if kind == "ascii" else (21, 538)
    for _ in range(max_attempts):
        key = _snell_candidate(length)
        profile = _SnellV6Profile(key)
        if not profile.prefilter(kind):
            continue
        profile.prepare()
        probes = [(size, profile.records(size)) for size in sizes]
        if all(_snell_strict(profile.simulate(records), kind, size)
               for _ in range(20) for size, records in probes):
            return key.decode("ascii")
    return None
