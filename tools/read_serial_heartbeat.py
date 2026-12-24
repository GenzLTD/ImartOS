#!/usr/bin/env python3
"""Read a short window of ESP32 USB-Serial/JTAG output on Windows.

Used by tools/windows-acceptance.ps1 because the .NET SerialPort handle can be
invalidated when the board re-enumerates during a reset pulse.
"""

from __future__ import annotations

import argparse
import sys
import time

import serial


def main() -> int:
    parser = argparse.ArgumentParser(description="Read a short serial window")
    parser.add_argument("port")
    parser.add_argument("--seconds", type=float, default=3.0)
    parser.add_argument("--baud", type=int, default=115200)
    parser.add_argument("--dtr-low", action="store_true")
    args = parser.parse_args()

    handle = serial.Serial()
    handle.port = args.port
    handle.baudrate = args.baud
    handle.timeout = 0.2
    handle.dtr = not args.dtr_low
    handle.rts = False
    try:
        handle.open()
        end = time.time() + args.seconds
        chunks: list[bytes] = []
        while time.time() < end:
            chunks.append(handle.read(4096))
        handle.close()
    except serial.SerialException as exc:
        print(f"{args.port}: {exc}", file=sys.stderr)
        return 1

    data = b"".join(chunks)
    text = data.decode("utf-8", "replace")
    sys.stdout.write(text)
    return 0 if data else 2


if __name__ == "__main__":
    sys.exit(main())
