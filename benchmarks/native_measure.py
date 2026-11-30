"""Measure a single Linux process without compiler time or inherited RSS."""
import os
from pathlib import Path
import tempfile
import time


def measure(executable, arguments):
    exe = str(executable)
    with tempfile.TemporaryFile() as output:
        start = time.perf_counter()
        pid = os.posix_spawn(exe, [exe, *arguments], os.environ,
                             file_actions=[(os.POSIX_SPAWN_DUP2, output.fileno(), 1)])
        peak = 0
        while True:
            ended, status, stats = os.wait4(pid, os.WNOHANG)
            if ended:
                break
            try:
                text = Path(f"/proc/{pid}/status").read_text()
                peak = max(peak, *(int(s.split()[1]) for s in text.splitlines()
                                   if s.startswith("VmHWM:")), 0)
            except FileNotFoundError:
                pass
            time.sleep(0.002)
        elapsed = time.perf_counter() - start
        if os.waitstatus_to_exitcode(status) != 0:
            raise RuntimeError(f"child failed with status {status}: {arguments}")
        output.seek(0)
        return output.read().decode().strip(), elapsed, stats.ru_utime + stats.ru_stime, peak
