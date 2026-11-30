#!/usr/bin/env python3
"""Run shell commands on a ZTE ONT over telnet, commands from a file.

usage: shf.py HOST USER PASS CMDFILE [OUT]

After login, the script sends Ctrl+C to leave the menu and enter the root shell.
"""
import socket
import sys
import time


def clean(sock, data):
    out = bytearray()
    i = 0
    while i < len(data):
        if data[i] == 0xFF and i + 1 < len(data):
            cmd = data[i + 1]
            if cmd in (0xFB, 0xFC, 0xFD, 0xFE) and i + 2 < len(data):
                opt = data[i + 2]
                sock.sendall(bytes([0xFF, 0xFC if cmd != 0xFC else 0xFE, opt]))
                i += 3
                continue
            i += 2
            continue
        out.append(data[i])
        i += 1
    return bytes(out).decode("latin1", "replace")


def main():
    host, user, pw, cmdfile = sys.argv[1:5]
    outpath = sys.argv[5] if len(sys.argv) > 5 else None
    lines = [l.rstrip("\r\n") for l in open(cmdfile, encoding="utf-8") if l.strip()]
    s = socket.create_connection((host, 23), timeout=10)
    s.settimeout(2.0)

    def rd(t=8.0, until=None):
        end = time.time() + t
        txt = ""
        while time.time() < end:
            try:
                c = s.recv(8192)
            except socket.timeout:
                if until:
                    continue
                break
            if not c:
                break
            txt += clean(s, c)
            if until and until in txt:
                break
        return txt

    banner = rd(5)
    s.sendall((user + "\r\n").encode())
    rd(4, until="Password:")
    s.sendall((pw + "\r\n").encode())
    rd(4, until="[1~4]:")
    s.sendall(b"\x03")
    prompt = rd(4, until="# ")
    out = [banner, prompt]
    if "# " not in prompt:
        out.append("\n[!] no root prompt, giving up\n")
        s.close()
    else:
        for line in lines:
            out.append(f"\n$ {line}\n")
            s.sendall((line + "\r\n").encode())
            out.append(rd(8, until="# "))
        s.close()
    text = "".join(out)
    if outpath:
        open(outpath, "w", encoding="utf-8").write(text)
    else:
        print(text, end="")
    return 0


if __name__ == "__main__":
    sys.exit(main())
