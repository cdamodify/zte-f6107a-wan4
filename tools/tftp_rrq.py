#!/usr/bin/env python3
"""Minimal TFTP RRQ server for pushing files to the ONT.

usage: tftp_rrq.py ROOT_DIR [PORT]
"""
import os
import socket
import struct
import sys

ROOT = sys.argv[1]
PORT = int(sys.argv[2]) if len(sys.argv) > 2 else 69

s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("0.0.0.0", PORT))
print(f"TFTP RRQ server on UDP {PORT} -> {ROOT}", flush=True)

while True:
    s.settimeout(None)
    data, addr = s.recvfrom(2048)
    if len(data) < 4 or data[:2] != b"\x00\x01":
        continue
    rest = data[2:]
    fname, rest = rest.split(b"\x00", 1)
    mode, rest = rest.split(b"\x00", 1)
    name = os.path.basename(fname.decode("latin1"))
    path = os.path.join(ROOT, name)
    if not os.path.isfile(path):
        s.sendto(struct.pack(">HH", 5, 0) + b"not found\x00", addr)
        continue
    blob = open(path, "rb").read()
    block = 1
    offset = 0
    while True:
        chunk = blob[offset:offset + 512]
        pkt = struct.pack(">HH", 3, block) + chunk
        s.sendto(pkt, addr)
        if len(chunk) < 512:
            break
        while True:
            try:
                s.settimeout(5)
                ack, addr2 = s.recvfrom(1024)
                if len(ack) >= 4 and struct.unpack(">HH", ack[:4]) == (4, block):
                    break
            except socket.timeout:
                continue
        offset += 512
        block += 1
    print("sent", name, len(blob), "to", addr, flush=True)
