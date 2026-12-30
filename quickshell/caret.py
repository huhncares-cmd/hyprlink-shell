#!/usr/bin/env python3
"""Where the text cursor is, and text for it. Wayland tells this only to the input method, so for a
moment this is one. Speaks the protocol itself: there is no Wayland library for Python in the packages.

  caret.py            prints how far it is to the right and the lower edge of the screen, and how high
                      the line is: {"right": 1, "below": 2, "height": 3}, or {} if nobody knows
  caret.py --type 😀  puts the text in as soon as a window waits for text; ends with 1 if none does
"""

from __future__ import annotations

import array
import json
import os
import socket
import struct
import sys
import time

WIDE = 1 << 15  # more than all screens together
TALL = 1 << 13


class Wayland:
    """A connection with only what is needed here. Names of messages are the numbers of the protocol."""

    def __init__(self) -> None:
        name = os.environ.get("WAYLAND_DISPLAY") or "wayland-0"
        self.sock = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
        self.sock.connect(name if name.startswith("/") else os.path.join(os.environ["XDG_RUNTIME_DIR"], name))
        self.last = 1
        self.buffer = b""
        self.handlers = {1: self._display}
        self.globals: dict[str, tuple[int, int]] = {}
        self.registry = self.new(lambda op, data: self._global(op, data))
        self.send(1, 1, self.registry)

    def new(self, handler=None) -> int:
        self.last += 1
        self.handlers[self.last] = handler or (lambda _op, _data: None)
        return self.last

    def send(self, target: int, op: int, *args: int | str, fd: int | None = None) -> None:
        body = b""
        for arg in args:
            if isinstance(arg, str):
                raw = arg.encode() + b"\0"
                body += struct.pack("=I", len(raw)) + raw + b"\0" * (-len(raw) % 4)
            else:
                body += struct.pack("=i" if arg < 0 else "=I", arg)
        packet = struct.pack("=II", target, (len(body) + 8) << 16 | op) + body
        files = [(socket.SOL_SOCKET, socket.SCM_RIGHTS, array.array("i", [fd]))] if fd is not None else []
        self.sock.sendmsg([packet], files)

    def read(self, seconds: float) -> bool:
        """Handles the next events; False if none came in time."""
        self.sock.settimeout(max(0.001, seconds))
        try:
            got = self.sock.recv(65536)
        except TimeoutError:
            return False
        if not got:
            raise ConnectionError("the compositor closed the connection")
        self.buffer += got
        while len(self.buffer) >= 8:
            target, head = struct.unpack_from("=II", self.buffer)
            size = head >> 16
            if len(self.buffer) < size:
                break
            data, self.buffer = self.buffer[8:size], self.buffer[size:]
            self.handlers.get(target, lambda _op, _data: None)(head & 0xFFFF, data)
        return True

    def sync(self, seconds: float = 1.0) -> None:
        """Waits until the compositor has handled everything that was sent."""
        done: list[bool] = []
        self.send(1, 0, self.new(lambda _op, _data: done.append(True)))
        until = time.monotonic() + seconds
        while not done:
            if not self.read(until - time.monotonic()):
                raise TimeoutError("no answer from the compositor")

    def bind(self, name: str, version: int, handler=None) -> int:
        number, offered = self.globals[name]
        obj = self.new(handler)
        self.send(self.registry, 0, number, name, min(version, offered), obj)
        return obj

    def _display(self, op: int, data: bytes) -> None:
        if op == 0:
            raise ConnectionError(data[12:].rstrip(b"\0").decode(errors="replace"))

    def _global(self, op: int, data: bytes) -> None:
        if op == 0:
            number, size = struct.unpack_from("=II", data)
            name = data[8 : 7 + size].decode()
            self.globals[name] = (number, struct.unpack_from("=I", data, 8 + (size + 3) // 4 * 4)[0])


class InputMethod:
    def __init__(self) -> None:
        self.wl = Wayland()
        self.wl.sync()
        self.active = False
        self.changes = 0
        self.refused = False
        manager = self.wl.bind("zwp_input_method_manager_v2", 1)
        seat = self.wl.bind("wl_seat", 1)
        self.id = self.wl.new(self._event)
        self.wl.send(manager, 0, seat, self.id)
        self._next = False

    def _event(self, op: int, _data: bytes) -> None:
        if op in (0, 1):  # activate, deactivate: count from the next "done"
            self._next = op == 0
        elif op == 5:
            self.changes += 1
            self.active = self._next
        elif op == 6:  # there is a real input method
            self.refused = True

    def wait(self, seconds: float) -> bool:
        until = time.monotonic() + seconds
        while not self.active and not self.refused and self.wl.read(until - time.monotonic()):
            pass
        return self.active and not self.refused

    def type(self, text: str) -> None:
        self.wl.send(self.id, 0, text)
        self.wl.send(self.id, 3, self.changes)
        self.wl.sync()

    def caret(self) -> dict:
        """The compositor only says where the cursor is as seen from a window of the input method. That
        window is below the cursor, but moved so that it fits on the screen: to the left as far as
        needed, or above the line. So the size at which it moves tells how far away the edges are."""
        wl = self.wl
        seen: list[tuple[int, int, int, int]] = []
        compositor, shm = wl.bind("wl_compositor", 4), wl.bind("wl_shm", 1)
        surface = wl.new()  # new numbers have to arrive in the order they were given out
        wl.send(compositor, 0, surface)
        popup = wl.new(lambda _op, data: seen.append(struct.unpack("=4i", data)))
        wl.send(self.id, 4, popup, surface)
        fd = os.open(os.environ["XDG_RUNTIME_DIR"], os.O_TMPFILE | os.O_RDWR, 0o600)
        os.ftruncate(fd, WIDE * 4)
        pool = wl.new()
        wl.send(shm, 0, pool, WIDE * 4, fd=fd)
        os.close(fd)

        def show(width: int, height: int) -> tuple[int, int, int, int]:
            """Everything stays transparent: the memory is full of zeros."""
            buffer = wl.new()
            wl.send(pool, 0, buffer, 0, width, height, width * 4, 0)
            wl.send(surface, 1, buffer, 0, 0)
            wl.send(surface, 6)
            seen.clear()
            wl.sync()
            return seen[-1]

        moved, _y, _w, line = show(WIDE, 1)
        right = moved - WIDE  # minus the distance to the right edge of the screen
        low, high = 0, TALL
        while high - low > 1:  # the greatest height that still fits below the cursor
            middle = (low + high) // 2
            if show(1, middle)[1] < 0:
                low = middle
            else:
                high = middle
        return {"right": -right, "below": low, "height": line}


def main() -> int:
    try:
        method = InputMethod()
        if sys.argv[1:2] == ["--type"]:
            if not method.wait(0.8):
                return 1
            method.type(sys.argv[2])
            return 0
        found = method.caret() if method.wait(0.15) else {}
    except (OSError, KeyError, IndexError, struct.error) as exc:
        print(f"caret: {exc!r}", file=sys.stderr)
        if sys.argv[1:2] == ["--type"]:
            return 1
        found = {}
    print(json.dumps(found))
    return 0


if __name__ == "__main__":
    sys.exit(main())
