#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Ingo Ruhnke <grumbel@gmail.com>
"""Serve a single loose file to the Win32 filesystem probe over loopback."""

import argparse
from pathlib import Path
import socketserver
import struct


REQUEST = struct.Struct("<II")
RESPONSE = struct.Struct("<BI")
MAX_READ = 64 * 1024


class ReadHandler(socketserver.StreamRequestHandler):
    def handle(self):
        self.connection.settimeout(5)
        try:
            request = self.rfile.read(REQUEST.size)
            if len(request) == REQUEST.size:
                self.wfile.write(self.read_file(*REQUEST.unpack(request)))
        except OSError:
            return

    def read_file(self, offset, size):
        if size > MAX_READ:
            return RESPONSE.pack(1, 0)
        try:
            with self.server.loose_file.open("rb") as source:
                source.seek(offset)
                data = source.read(size)
        except OSError:
            return RESPONSE.pack(1, 0)
        return RESPONSE.pack(0, len(data)) + data


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("file", type=Path)
    args = parser.parse_args()
    loose_file = args.file.resolve()
    if not loose_file.is_file():
        parser.error("expected a regular file")

    with socketserver.TCPServer(("127.0.0.1", 0), ReadHandler) as server:
        server.loose_file = loose_file
        print(server.server_address[1], flush=True)
        server.serve_forever()


if __name__ == "__main__":
    main()
