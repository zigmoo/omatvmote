#!/usr/bin/env python3
"""Single-purpose, short-lived polkit gate for opening OmaTVMote's LAN AirPlay HLS port in UFW.

Launched via `pkexec` after explicit user click. Only accepts a validated private RFC1918 /24
subnet and TCP port (1024..65535), prints `AUTHORIZED` on stdout, waits up to 60 seconds for a
single `APPLY` line on stdin, executes `ufw allow` via argv (no shell), and exits immediately.
"""

from __future__ import annotations

import ipaddress
import select
import subprocess
import sys


def validate_private_subnet(raw: str) -> str:
    net = ipaddress.IPv4Network(raw.strip(), strict=True)
    if net.prefixlen != 24 or not net.is_private:
        raise ValueError(f"Only private RFC1918 /24 LAN subnets are allowed: {raw!r}")
    return str(net)


def validate_port(raw: str) -> int:
    port = int(raw.strip())
    if port < 1024 or port > 65535:
        raise ValueError(f"Port must be between 1024 and 65535: {port}")
    return port


def main(argv: list[str]) -> int:
    if len(argv) != 3:
        sys.stderr.write("Usage: omatvmote_ufw_gate.py <private-ipv4/24> <port>\n")
        return 2
    try:
        subnet = validate_private_subnet(argv[1])
        port = validate_port(argv[2])
    except Exception as exc:
        sys.stderr.write(f"Invalid arguments: {exc}\n")
        return 2

    sys.stdout.write("AUTHORIZED\n")
    sys.stdout.flush()

    ready, _, _ = select.select([sys.stdin], [], [], 60.0)
    if not ready:
        sys.stdout.write("EXPIRED\n")
        sys.stdout.flush()
        return 0

    line = sys.stdin.readline().strip().upper()
    if line != "APPLY":
        sys.stdout.write("CANCELLED\n")
        sys.stdout.flush()
        return 0

    cmd = [
        "/usr/bin/ufw",
        "allow",
        "from",
        subnet,
        "to",
        "any",
        "port",
        str(port),
        "proto",
        "tcp",
    ]
    res = subprocess.run(cmd, capture_output=True, text=True, check=False)
    if res.returncode != 0:
        err = (res.stderr or res.stdout or f"ufw exited with {res.returncode}").strip()
        sys.stderr.write(err + "\n")
        sys.stderr.flush()
        return res.returncode

    sys.stdout.write("APPLIED\n")
    sys.stdout.flush()
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv))
