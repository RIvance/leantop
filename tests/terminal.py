"""Exercise the installed executable in a controlling PTY, including shell job control."""

import contextlib
import fcntl
import os
import pty
import select
import signal
import struct
import subprocess
import sys
import termios
import time


class Terminal:
    def __init__(self, master, slave, process):
        self.master = master
        self.slave = slave
        self.process = process
        self.pending = b""

    def resize(self, width, height):
        fcntl.ioctl(self.slave, termios.TIOCSWINSZ, struct.pack("HHHH", height, width, 0, 0))

    def send(self, keys):
        os.write(self.master, keys)

    def through(self, marker, timeout=5):
        deadline = time.monotonic() + timeout
        while marker not in self.pending:
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not select.select([self.master], [], [], remaining)[0]:
                raise AssertionError(f"Timed out waiting for {marker!r}, process status {self.process.poll()}")
            self.pending += os.read(self.master, 65536)
        end = self.pending.index(marker) + len(marker)
        result, self.pending = self.pending[:end], self.pending[end:]
        return result

    def frame(self, expected):
        # Every monochrome frame begins at home and ends with the style reset.
        for _ in range(100):
            self.through(b"\x1b[H")
            text = self.through(b"\x1b[0m").removesuffix(b"\x1b[0m").decode().replace("\r", "")
            if expected in text:
                return text
        raise AssertionError(f"No frame contained {expected!r}")

    def quit(self, keys):
        self.send(keys)
        self.through(b"\x1b[?25h\x1b[?1049l")
        assert self.process.wait(timeout=3) == 0


@contextlib.contextmanager
def monitor(binary, color):
    master, slave = pty.openpty()
    saved = termios.tcgetattr(slave)
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 32, 110, 0, 0))
    proc = subprocess.Popen(
        [binary, "--color" if color else "--no-color", "--interval", "250"],
        stdin=slave, stdout=slave, stderr=subprocess.PIPE, start_new_session=True,
        preexec_fn=lambda: fcntl.ioctl(0, termios.TIOCSCTTY, 0),
        env={**os.environ, "TERM": "xterm-256color", "NO_COLOR": "1"},
    )
    try:
        terminal = Terminal(master, slave, proc)
        terminal.through(b"\x1b[?1049h")
        yield terminal, saved
        assert termios.tcgetattr(slave) == saved, "terminal input flags changed after exit"
        assert proc.stderr.read() == b"", "unexpected diagnostic"
    finally:
        if proc.poll() is None:
            proc.kill()
        proc.wait()
        proc.stderr.close()
        os.close(master)
        os.close(slave)


def test_browser(binary):
    with monitor(binary, color=False) as (terminal, saved):
        initial = terminal.frame("● LIVE")
        assert all(panel in initial for panel in ("CPU", "MEMORY", "NETWORK", "STORAGE", "PROCESSES"))
        assert not (termios.tcgetattr(terminal.slave)[3] & termios.ICANON)
        terminal.send(b" ")
        terminal.frame("PAUSED")
        terminal.send(b"/" + str(terminal.process.pid).encode() + b"\r")
        assert "leantop" in terminal.frame("Esc clear")
        terminal.send(b"s")
        terminal.frame("RSS ↓")
        terminal.send(b"r")
        terminal.frame("RSS ↑")
        terminal.send(b"\r")
        terminal.frame(f"PID {terminal.process.pid}")
        terminal.send(b"\x1b")
        terminal.frame("Esc clear")
        terminal.send(b"\x1b")
        terminal.frame("/ filter")
        terminal.send("/界".encode())
        terminal.frame("界▏")
        terminal.send(b"\x1bp")
        terminal.frame("/ filter")
        assert "NETWORK" not in terminal.frame("PROCESSES")
        terminal.resize(46, 12)
        terminal.send(b"?")
        help_text = terminal.frame("Keyboard help / quit")
        assert "KEYBOARD" in help_text
        terminal.send(b"?")
        terminal.frame("PROCESSES")
        terminal.resize(10, 5)
        terminal.frame("Resize to")
        terminal.resize(80, 24)
        terminal.send(b"p ")
        terminal.frame("NETWORK")
        terminal.frame("● LIVE")
        os.kill(terminal.process.pid, signal.SIGTSTP)
        terminal.through(b"\x1b[?1049l")
        deadline = time.monotonic() + 3
        while time.monotonic() < deadline:
            pid, status = os.waitpid(terminal.process.pid, os.WUNTRACED | os.WNOHANG)
            if pid:
                assert os.WIFSTOPPED(status)
                break
            time.sleep(0.01)
        else:
            raise AssertionError("job did not suspend")
        assert termios.tcgetattr(terminal.slave) == saved
        os.kill(terminal.process.pid, signal.SIGCONT)
        terminal.frame("● LIVE")
        terminal.quit(b"q")


def test_cli(binary):
    for args in (["--sort", "bogus"], ["--interval", "0"], ["--filter"], ["--bad"]):
        result = subprocess.run([binary, *args], capture_output=True, timeout=5)
        assert result.returncode == 2 and not result.stdout and b"leantop:" in result.stderr
    for args in ([], ["--once"]):
        result = subprocess.run(
            [binary, *args, "--color", "--interval", "250", "--filter", "no such process!"],
            capture_output=True, timeout=5, check=True,
        )
        assert b"SNAPSHOT" in result.stdout and b"No matching processes" in result.stdout
        assert b"\x1b" not in result.stdout and not result.stderr
    with monitor(binary, color=True) as (terminal, _):
        terminal.through(b"38;2;")
        terminal.quit(b"\x03")


if __name__ == "__main__":
    test_browser(sys.argv[1])
    test_cli(sys.argv[1])
