"""Fake phone controller for testing the Godot game without a phone.

Sends Saber Hilt state packets (same wire format as the Android app) to the game,
sweeping the blade around, tapping Re-center once, and printing haptic feedback.

    python tools/fake_phone.py [--host 127.0.0.1] [--seconds 10] [--hz 120]
"""
import argparse
import math
import socket
import struct
import time

GAME_PORT = 47810


def quat_mul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return (
        aw * bx + ax * bw + ay * bz - az * by,
        aw * by - ax * bz + ay * bw + az * bx,
        aw * bz + ax * by - ay * bx + az * bw,
        aw * bw - ax * bx - ay * by - az * bz,
    )


def axis_angle(axis, ang):
    s = math.sin(ang / 2)
    return (axis[0] * s, axis[1] * s, axis[2] * s, math.cos(ang / 2))


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--seconds", type=float, default=10.0)
    ap.add_argument("--hz", type=float, default=120.0)
    args = ap.parse_args()

    sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
    sock.setblocking(False)
    dest = (args.host, GAME_PORT)
    seq = 0
    recenter = 0
    feedback = {}
    start = time.perf_counter()
    period = 1.0 / args.hz
    next_t = start
    while True:
        now = time.perf_counter()
        t = now - start
        if t > args.seconds:
            break
        if 0.5 < t and recenter == 0:
            recenter = 1
        # Android world frame: Z up. Yaw about Z, pitch about device X (tilts blade up).
        yaw = 0.6 * math.sin(t * 1.3) + 0.4  # +0.4 offset proves recenter isn't needed for drift-free yaw
        pitch = 0.45 + 0.3 * math.sin(t * 2.1)
        q = quat_mul(axis_angle((0, 0, 1), yaw), axis_angle((1, 0, 0), pitch))
        gyro = (0.3 * 2.1 * math.cos(t * 2.1), 0.0, 0.6 * 1.3 * math.cos(t * 1.3))
        pkt = struct.pack("<BBBBI4f3f", 0x53, 1, recenter & 0xFF, 1, seq & 0xFFFFFFFF, *q, *gyro)
        assert len(pkt) == 36
        sock.sendto(pkt, dest)
        seq += 1
        try:
            while True:
                data, _ = sock.recvfrom(64)
                if len(data) >= 5 and data[0] == 0x53 and data[1] == 2:
                    feedback[data[2]] = feedback.get(data[2], 0) + 1
        except (BlockingIOError, ConnectionResetError):
            pass
        next_t += period
        time.sleep(max(0.0, next_t - time.perf_counter()))
    names = {0: "heartbeat", 1: "ignite", 2: "block", 3: "deflect", 4: "player_hit", 5: "slash"}
    print("sent", seq, "packets; feedback received:", {names.get(k, k): v for k, v in feedback.items()})


if __name__ == "__main__":
    main()
