"""Pair Camera Desk with a local Protect console. No cloud or vault account is required."""

import argparse
import base64
from getpass import getpass
import hashlib
import http.client
import ipaddress
import json
from pathlib import Path
import re
import socket
import ssl
import subprocess
import sys


def local_certificate(host, port):
    with socket.create_connection((host, port), timeout=6) as tcp:
        with ssl._create_unverified_context().wrap_socket(tcp, server_hostname=host) as tls:
            return tls.getpeercert(binary_form=True)


def console_info(host, certificate, key):
    connection = http.client.HTTPSConnection(host, timeout=10, context=ssl._create_unverified_context())
    try:
        connection.connect()
        if connection.sock.getpeercert(binary_form=True) != certificate:
            raise ValueError("The console certificate changed during setup.")
        connection.request("GET", "/proxy/protect/integration/v1/meta/info", headers={"X-API-Key": key})
        response = connection.getresponse()
        if response.status != 200:
            raise ValueError(f"Protect rejected the API key (HTTP {response.status}).")
        return json.load(response)["applicationVersion"]
    finally:
        connection.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("console", help="Private IPv4 address of the console running Protect")
    parser.add_argument("--fingerprint", help="Expected SHA-256 console certificate fingerprint")
    args = parser.parse_args()
    address = ipaddress.IPv4Address(args.console)
    if not any(address in ipaddress.IPv4Network(cidr) for cidr in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")):
        raise ValueError("Use the Protect console's private IPv4 address.")
    host = str(address)
    binary = Path.home() / "Applications/Camera Desk.app/Contents/MacOS/CameraDesk"
    if not binary.is_file():
        raise ValueError("Run scripts/install.sh first.")
    certificate = local_certificate(host, 443)
    if local_certificate(host, 7441) != certificate:
        raise ValueError("The Protect API and stream port returned different certificates.")
    digest = hashlib.sha256(certificate).hexdigest()
    if args.fingerprint:
        if args.fingerprint.lower().replace(":", "") != digest:
            raise ValueError("The certificate does not match the supplied fingerprint.")
    else:
        print(f"Console {host} certificate SHA-256")
        print(":".join(digest[i:i + 2] for i in range(0, len(digest), 2)))
        if input("Trust this console on your local network? [y/N] ").strip().lower() != "y":
            return
    if not sys.stdin.isatty():
        raise ValueError("Run setup in Terminal to enter the key securely.")
    key = getpass("Local Protect integration API key: ").strip()
    if not key:
        raise ValueError("A local Protect integration API key is required.")
    version = console_info(host, certificate, key)
    subject = subprocess.check_output(
        ["/usr/bin/openssl", "x509", "-noout", "-subject", "-nameopt", "RFC2253"],
        input=ssl.DER_cert_to_PEM_cert(certificate), text=True
    )
    name = re.search(r"(?:subject=\s*|,)CN=([a-zA-Z0-9.-]+)", subject)
    if not name:
        raise ValueError("The Protect stream certificate has no supported hostname.")
    profile = {"host": host, "key": key, "certificate": base64.b64encode(certificate).decode(),
               "certificateName": name.group(1)}
    subprocess.run([str(binary), "--configure"], input=json.dumps(profile).encode(), check=True)
    print(f"Connected to Protect {version}. Quit and reopen Camera Desk if it is running.")


if __name__ == "__main__":
    try:
        main()
    except (ValueError, KeyError, OSError, EOFError, subprocess.SubprocessError) as error:
        sys.exit(f"Setup failed: {error}")
