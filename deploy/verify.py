"""Check a game gateway without credentials, submitting account data or joining a queue."""

import argparse
import base64
import hashlib
import http.client
import os
import socket
import ssl


def probe(host, port, connect, path, method, expected, upgrade=False, invalid_grant=False):
    headers = {"Content-Type": "application/json"}
    if invalid_grant:
        # A malformed bearer must reach the device-login handler. If it was
        # stripped upstream, the empty password form would return 400.
        headers["Authorization"] = "Bearer invalid"
    if upgrade:
        key = base64.b64encode(os.urandom(16)).decode()
        headers.update({
            "Connection": "Upgrade", "Upgrade": "websocket",
            "Sec-WebSocket-Key": key, "Sec-WebSocket-Version": "13",
        })
    tls = ssl.create_default_context()
    with socket.create_connection((connect, port), timeout=6) as conn:
        with tls.wrap_socket(conn, server_hostname=host) as sock:
            client = http.client.HTTPSConnection(host, port)
            client.sock = sock
            client.request(method, path, b"{}" if method == "POST" else None, headers)
            response = client.getresponse()
            if response.status != expected:
                raise SystemExit(f"{method} {path} returned {response.status}, expected {expected}")
            if upgrade:
                accept = hashlib.sha1((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").encode()).digest()
                if response.getheader("Sec-WebSocket-Accept") != base64.b64encode(accept).decode():
                    raise SystemExit(f"Invalid WebSocket upgrade on {path}")
            response.close()
            client.close()
    print(f"PASS {method} {path} {expected}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("host", help="DNS name or IP on the certificate")
    parser.add_argument("--port", type=int, default=9445)
    parser.add_argument("--local", action="store_true", help="Connect on loopback with full certificate validation")
    parser.add_argument("--idempotent-logout", action="store_true",
                        help="Expect 204 for anonymous logout on the original 0.2.7 server image")
    args = parser.parse_args()
    target = (args.host, args.port, "127.0.0.1" if args.local else args.host)
    for op in ("login", "register", "recover"):
        probe(*target, f"/shards/v1/account/{op}", "POST", 400)
    probe(*target, "/shards/v1/account/logout", "POST", 204 if args.idempotent_logout else 401)
    probe(*target, "/shards/v1/account/login", "POST", 401, invalid_grant=True)
    for route in ("/shards/v1/play", "/shards/v1/ranked"):
        probe(*target, route, "GET", 101, upgrade=True)
        probe(*target, route, "GET", 404)
    for route in ("/", "/healthz", "/shards/v1/account/active"):
        probe(*target, route, "GET", 404)
    probe(*target, "/shards/v1/account/active", "POST", 404)


if __name__ == "__main__":
    main()
