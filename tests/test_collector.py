"""Tests du collecteur multi-instances (simulation du menu contextuel Windows)."""

from __future__ import annotations

from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

from pdfoneclick.collector import collect_batch_files


def test_collect_batch_files_single_leader_gets_all(tmp_path: Path):
    batch_dir = tmp_path / "batches"
    files = [tmp_path / f"doc_{i}.pdf" for i in range(5)]
    for f in files:
        f.write_bytes(b"%PDF-1.4")

    def worker(p: Path):
        return collect_batch_files(p, debounce_seconds=0.15, batch_dir=batch_dir)

    with ThreadPoolExecutor(max_workers=5) as pool:
        results = list(pool.map(worker, files))

    leaders = [r for r in results if r is not None]
    workers = [r for r in results if r is None]

    assert len(leaders) == 1
    assert len(workers) == 4
    assert sorted(leaders[0]) == sorted(f.resolve() for f in files)


def test_collect_batch_files_separate_folders_isolated(tmp_path: Path):
    batch_dir = tmp_path / "batches"
    dir_a = tmp_path / "a"
    dir_b = tmp_path / "b"
    dir_a.mkdir()
    dir_b.mkdir()

    fa = dir_a / "1.pdf"
    fb = dir_b / "1.pdf"
    fa.write_bytes(b"%PDF-1.4")
    fb.write_bytes(b"%PDF-1.4")

    with ThreadPoolExecutor(max_workers=2) as pool:
        res_a, res_b = list(
            pool.map(
                lambda p: collect_batch_files(p, debounce_seconds=0.1, batch_dir=batch_dir),
                [fa, fb],
            )
        )

    assert res_a == [fa.resolve()]
    assert res_b == [fb.resolve()]
