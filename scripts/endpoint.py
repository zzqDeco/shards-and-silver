"""Validate the non-secret endpoint in a Shards & Silver client bundle."""
import os
import re
from urllib.parse import urlsplit


def valid_endpoint(value):
    # Unconfigured builds can exercise the door. Match the release client otherwise.
    if value == "":
        return True
    if not isinstance(value, str):
        return False
    label = r"[a-zA-Z0-9](?:[a-zA-Z0-9-]{0,61}[a-zA-Z0-9])?"
    authority = rf"(?:{label}(?:\.{label})*\.?|\[[a-fA-F0-9:.]+\])(?::[0-9]+)?"
    try:
        url = urlsplit(value)
        return (value == f"wss://{url.netloc}/shards/v1/play" and url.port != 0 and
                re.fullmatch(authority, url.netloc) is not None)
    except ValueError:
        return False


if __name__ == "__main__":
    url = os.environ.get("SHARDS_ONLINE_URL")
    if not url or not valid_endpoint(url):
        raise SystemExit("Expected wss://host[:port]/shards/v1/play without credentials or parameters.")
