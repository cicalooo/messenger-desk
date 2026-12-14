#!/usr/bin/env python3
"""Opens links tapped in the Messenger window in the Linux default browser.

The companion app connects through `adb reverse` and sends one line per link:
"<token> <url>\n"; this replies "ok\n" once the browser is launched, or nothing
(the companion then opens the link on the phone). The token (env LINK_TOKEN) keeps
other phone apps and other local programs from opening URLs here.
Prints the listening port first, then serves until killed.
"""
import hmac
import os
import re
import signal
import socket
import subprocess

# http(s) only (no file:, javascript:, custom schemes), no whitespace/control chars
URL = re.compile(r"https?://[^\s\x00-\x1f\x7f]{1,8000}")


def handle(conn, token):
    conn.settimeout(2)
    line = conn.makefile("rb").readline(8192).rstrip(b"\n")
    got, _, url = line.partition(b" ")
    if not hmac.compare_digest(got, token):
        return
    try:
        url = url.decode("utf-8")
    except UnicodeDecodeError:
        return
    if not URL.fullmatch(url):
        return
    subprocess.Popen(["xdg-open", url], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
                     stderr=subprocess.DEVNULL, start_new_session=True)
    conn.sendall(b"ok\n")


def main():
    token = os.environ["LINK_TOKEN"].encode()
    assert len(token) >= 16, "LINK_TOKEN too short"
    signal.signal(signal.SIGCHLD, signal.SIG_IGN)  # reap xdg-open children
    server = socket.create_server(("127.0.0.1", 0))
    print(server.getsockname()[1], flush=True)
    while True:
        conn, _ = server.accept()
        with conn:
            try:
                handle(conn, token)
            except OSError:
                pass


if __name__ == "__main__":
    main()
