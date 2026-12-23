#!/usr/bin/env python3
"""Print the cipher suites of the DTLS hellos found in capture files, whatever the link type."""
import struct, sys

NAMES = {0xC02B: "ECDHE-ECDSA-AES128-GCM-SHA256", 0xC02F: "ECDHE-RSA-AES128-GCM-SHA256",
         0xC00A: "ECDHE-ECDSA-AES256-CBC-SHA", 0xC014: "ECDHE-RSA-AES256-CBC-SHA",
         0x00FF: "renegotiation-info"}
name = lambda c: NAMES.get(c, "0x%04X" % c)
seen = []
for path in sys.argv[1:]:
    try:
        data = open(path, "rb").read()
    except OSError:
        continue
    i = data.find(b"\x16\xfe")
    while i != -1:
        p = data[i:i + 2048]
        # handshake record, DTLS 1.0/1.2, epoch 0
        if len(p) > 25 and p[2] in (0xFD, 0xFF) and p[3:5] == b"\x00\x00":
            rlen = struct.unpack_from(">H", p, 11)[0]
            rec = p[13:13 + rlen]
            # an unfragmented handshake message at the start of the record
            if len(rec) == rlen and rlen > 12 and rec[6:9] == b"\x00\x00\x00" \
                    and rec[1:4] == rec[9:12] and int.from_bytes(rec[1:4], "big") <= rlen - 12:
                body = rec[12:]
                try:
                    if rec[0] == 1:
                        j = 34; j += 1 + body[j]; j += 1 + body[j]
                        n = struct.unpack_from(">H", body, j)[0]
                        suites = [struct.unpack_from(">H", body, j + 2 + k)[0] for k in range(0, n, 2)]
                        line = "ClientHello offers: " + ", ".join(map(name, suites))
                    elif rec[0] == 2:
                        j = 34; j += 1 + body[j]
                        line = "ServerHello selects: " + name(struct.unpack_from(">H", body, j)[0])
                    else:
                        line = None
                except (IndexError, struct.error):
                    line = None
                if line and line not in seen:
                    seen.append(line); print(line)
        i = data.find(b"\x16\xfe", i + 1)
if not seen:
    print("no DTLS hello in the capture")
