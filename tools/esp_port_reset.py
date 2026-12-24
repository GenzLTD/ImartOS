#!/usr/bin/env python3
"""Pulse the ESP32 USB-Serial/JTAG reset lines from Windows.

PlatformIO / idf.py normally reset the board themselves. This helper is for the
cases observed on this project where the port stays in download mode or the
uploader reports "No serial data received":

    python tools/esp_port_reset.py COM4 --chip s3     # run the application
    python tools/esp_port_reset.py COM5 --chip c3     # run the application

Chip mapping verified on this project:
  * StickS3 (ESP32-S3): DTR high + RTS pulse boots the app.
  * AI Passport (ESP32-C3): DTR low + RTS pulse boots the app.

Requires pyserial (already present in the ESP-IDF / PlatformIO virtualenvs).
"""

from __future__ import annotations

import argparse
import sys
import time

import serial


def pulse(port: str, chip: str, baud: int) -> None:
    dtr = chip == "s3"
    handle = serial.Serial()
    handle.port = port
    handle.baudrate = baud
    handle.timeout = 0.2
    handle.dtr = dtr
    handle.rts = True
    handle.open()
    try:
        time.sleep(0.15)
        handle.rts = False
        time.sleep(0.1)
    finally:
        handle.close()
    print(f"{port}: reset pulse sent (chip={chip}, dtr={'high' if dtr else 'low'})")


def main() -> int:
    parser = argparse.ArgumentParser(description="Pulse ESP32 USB-Serial/JTAG reset lines")
    parser.add_argument("port", help="COM port, e.g. COM4")
    parser.add_argument("--chip", choices=("s3", "c3"), required=True)
    parser.add_argument("--baud", type=int, default=115200)
    args = parser.parse_args()
    try:
        pulse(args.port, args.chip, args.baud)
    except serial.SerialException as exc:
        print(f"{args.port}: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
