"""Lanceur léger appelé par le menu contextuel Windows (via pythonw.exe)."""

from __future__ import annotations

import sys
from pathlib import Path

# Ajoute le dossier parent (`app/`) au sys.path pour importer `pdfoneclick` sans installation pip.
APP_DIR = Path(__file__).resolve().parent.parent
if str(APP_DIR) not in sys.path:
    sys.path.insert(0, str(APP_DIR))

from pdfoneclick.cli import main

if __name__ == "__main__":
    raise SystemExit(main())
