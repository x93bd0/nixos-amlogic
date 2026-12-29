import os
import random
import shutil
import subprocess
import sys
from pathlib import Path
from typing import Sequence


def run(cmd: Sequence[str | Path], stdout: int | None = None):
    return subprocess.run(cmd, check=True, text=True, stdout=stdout, stderr=sys.stderr)


def atomic_copy(source: Path, target: Path) -> None:
    tmp = target.with_name(target.name + f".tmp{random.randint(0,1000000)}")
    with open(source, "rb") as src, open(tmp, "wb") as dst:
        shutil.copyfileobj(src, dst)
        dst.flush()
        os.fsync(dst.fileno())
    os.replace(tmp, target)
