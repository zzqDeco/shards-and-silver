"""Validate the non-secret endpoint in a Shards & Silver client bundle."""
import argparse
import ipaddress
import os
import re
from urllib.parse import urlsplit

PATH = "/shards/v1/play"
FORBIDDEN_CHARS = set("<>&'\"$(){}\\")
LABEL = r"[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?"
HOST_RE = re.compile(rf"^(?:(?P<dns>{LABEL}(?:\.{LABEL})*\.?)|\[(?P<ipv6>[a-fA-F0-9:.]+)\])(?::(?P<port>[1-9][0-9]{{0,4}}))?\Z")


def valid_endpoint(value):
    # Unconfigured builds can exercise the door. Match the release client otherwise.
    if value == "":
        return True
    if not isinstance(value, str):
        return False
    if any(ord(ch) <= 0x20 or ord(ch) >= 0x7F or ch in FORBIDDEN_CHARS for ch in value):
        return False
    prefix = "wss://"
    if not (value.startswith(prefix) and value.endswith(PATH)):
        return False
    netloc = value[len(prefix):-len(PATH)]
    match = HOST_RE.fullmatch(netloc)
    if match is None:
        return False
    dns = match.group("dns")
    if dns is not None and len(dns.rstrip(".")) > 253:
        return False
    ipv6 = match.group("ipv6")
    if ipv6 is not None:
        try:
            addr = ipaddress.ip_address(ipv6)
        except ValueError:
            return False
        if not isinstance(addr, ipaddress.IPv6Address):
            return False
    port_text = match.group("port")
    if port_text is not None:
        port = int(port_text)
        if not (1 <= port <= 65535):
            return False
    else:
        port = None
    try:
        url = urlsplit(value)
    except ValueError:
        return False
    return (
        value == f"wss://{url.netloc}{PATH}"
        and url.scheme == "wss"
        and url.path == PATH
        and not url.query
        and not url.fragment
        and url.username is None
        and url.password is None
        and url.port == port
    )


def valid_previous_endpoint(current, previous):
    if previous == "":
        return True
    if not isinstance(current, str) or not isinstance(previous, str):
        return False
    if not current or not valid_endpoint(current) or not valid_endpoint(previous):
        return False
    suffix = f":9445{PATH}"
    if not current.endswith(suffix):
        return False
    host = current[len("wss://"):-len(suffix)]
    return previous in (f"wss://{host}{PATH}", f"wss://{host}:443{PATH}")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument(
        "--previous",
        nargs="?",
        const="",
        default=None,
        help="Also require and validate SHARDS_PREVIOUS_ONLINE_URL (or the given value).",
    )
    args = parser.parse_args(argv)
    url = os.environ.get("SHARDS_ONLINE_URL", "")
    if not url or not valid_endpoint(url):
        raise SystemExit("Expected wss://host[:port]/shards/v1/play without credentials or parameters.")
    previous = os.environ.get("SHARDS_PREVIOUS_ONLINE_URL", "") if args.previous in (None, "") else args.previous
    if args.previous is not None and not previous:
        raise SystemExit("Expected SHARDS_PREVIOUS_ONLINE_URL for a 443 -> 9445 same-host migration.")
    if previous and not valid_previous_endpoint(url, previous):
        raise SystemExit("Expected SHARDS_PREVIOUS_ONLINE_URL on the same host (port 443) migrating to :9445.")


if __name__ == "__main__":
    main()
