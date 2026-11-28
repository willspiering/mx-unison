#!/usr/bin/env python3
"""Stand-in for mxctl.py used only by the screenshot harness.

It never touches HID++, sysfs, Bluetooth or Hyprland. `serve` exits with
code 3 ("a peer is already serving") so Service.qml reads the synthetic
status.json that capture.sh wrote, and every command is accepted and dropped.
"""
import json
import os
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))


def fixture():
    with open(os.path.join(HERE, "fixture.json"), encoding="utf-8") as fh:
        data = json.load(fh)
    data["ts"] = int(time.time())
    return data


def main():
    op = sys.argv[1] if len(sys.argv) > 1 else ""
    if op == "discover":
        print(json.dumps(fixture()))
    elif op == "serve":
        sys.exit(3)
    elif op == "write-cmd":
        sys.stdin.read()
    # runtime-dir, cleanup and anything else: nothing to do.


if __name__ == "__main__":
    main()
