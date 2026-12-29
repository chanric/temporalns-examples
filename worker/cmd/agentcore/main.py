"""Launch the bundled Linux ARM64 Worker from AgentCore's Python entry point."""

import os
from pathlib import Path
import shutil
import tempfile

# The mounted ZIP may not preserve executable permissions.
worker = Path(tempfile.mkdtemp()) / "worker"
shutil.copyfile(Path(__file__).with_name("worker"), worker)
worker.chmod(0o700)
os.execv(worker, [str(worker)])
