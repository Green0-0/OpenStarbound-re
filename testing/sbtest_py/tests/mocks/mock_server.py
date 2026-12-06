#!/usr/bin/env python3
"""Mock dist/starbound_server: listens on defaultConfiguration.gameServerPort until killed."""
import json
import socket
import sys
import time

boot = json.load(open(sys.argv[sys.argv.index("-bootconfig") + 1]))
port = boot["defaultConfiguration"]["gameServerPort"]
open(boot["logDirectory"] + "starbound_server.log", "w").write("[00:00:00.000] [Info] mock server on %d\n" % port)
s = socket.socket()
s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
s.bind(("127.0.0.1", port))
s.listen(8)
s.settimeout(0.5)
while True:
    try:
        c, _ = s.accept()
        c.close()
    except socket.timeout:
        pass
