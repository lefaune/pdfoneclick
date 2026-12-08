"""Regroupement multi-instances pour le menu contextuel Windows.

Sous Windows, cliquer sur une commande de menu contextuel avec N fichiers sélectionnés
lance N processus distincts (`"%1"`). Ce module regroupe ces appels en un seul lot :
- La première instance crée une file temporaire et devient « leader ».
- Les autres instances y ajoutent leur chemin et se terminent immédiatement.
- Après un court délai sans nouvel ajout (`debounce_seconds`), le leader récupère
  tous les chemins et exécute l'opération une seule fois.
"""

from __future__ import annotations

import hashlib
import os
import tempfile
import time
from contextlib import contextmanager
from pathlib import Path
from typing import Iterator

STALE_LOCK_SECONDS = 10.0


def _batch_key(file_path: Path) -> str:
    parent = os.path.normcase(os.path.abspath(str(file_path.parent)))
    return hashlib.sha256(parent.encode("utf-8")).hexdigest()[:16]


@contextmanager
def _file_lock(lock_path: Path, timeout: float = 5.0) -> Iterator[None]:
    """Verrou inter-processus portable (Windows & POSIX) basé sur O_CREAT | O_EXCL."""
    deadline = time.monotonic() + timeout
    fd: int | None = None
    while True:
        try:
            fd = os.open(str(lock_path), os.O_CREAT | os.O_EXCL | os.O_WRONLY)
            break
        except FileExistsError:
            try:
                mtime = lock_path.stat().st_mtime
                if time.time() - mtime > STALE_LOCK_SECONDS:
                    lock_path.unlink(missing_ok=True)
                    continue
            except FileNotFoundError:
                continue

            if time.monotonic() >= deadline:
                raise TimeoutError(f"Impossible d'acquérir le verrou {lock_path}")
            time.sleep(0.01)

    try:
        os.write(fd, str(os.getpid()).encode("ascii"))
        os.close(fd)
        fd = None
        yield
    finally:
        if fd is not None:
            os.close(fd)
        lock_path.unlink(missing_ok=True)


def collect_batch_files(
    file_path: Path | str,
    *,
    debounce_seconds: float = 0.45,
    max_wait_seconds: float = 5.0,
    batch_dir: Path | None = None,
) -> list[Path] | None:
    """Enregistre `file_path` dans le lot courant pour son dossier parent.

    - Retourne `list[Path]` (tous les fichiers du lot, dédupliqués) si cette instance
      est le leader responsable d'exécuter l'action.
    - Retourne `None` si une autre instance (leader) prend déjà en charge ce lot.
    """
    resolved = Path(file_path).resolve()
    root = batch_dir or (Path(tempfile.gettempdir()) / "pdfoneclick_batches")
    root.mkdir(parents=True, exist_ok=True)

    key = _batch_key(resolved)
    queue_path = root / f"{key}.queue"
    lock_path = root / f"{key}.lock"

    with _file_lock(lock_path):
        is_leader = not queue_path.exists()
        with queue_path.open("a", encoding="utf-8") as fh:
            fh.write(f"{resolved}\n")

    if not is_leader:
        return None

    start = time.monotonic()
    while True:
        time.sleep(0.05)
        now = time.monotonic()
        if now - start >= max_wait_seconds:
            break
        try:
            last_mod = queue_path.stat().st_mtime
        except FileNotFoundError:
            return []
        if time.time() - last_mod >= debounce_seconds:
            break

    with _file_lock(lock_path):
        if not queue_path.exists():
            return []
        raw_lines = queue_path.read_text(encoding="utf-8").splitlines()
        queue_path.unlink(missing_ok=True)

    seen: set[str] = set()
    result: list[Path] = []
    for line in raw_lines:
        stripped = line.strip()
        if not stripped:
            continue
        norm = os.path.normcase(stripped)
        if norm not in seen:
            seen.add(norm)
            result.append(Path(stripped))

    return result
