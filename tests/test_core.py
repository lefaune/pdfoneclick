"""Tests unitaires pour la logique PDF (fusion, découpage, plages, nommage sûr)."""

from __future__ import annotations

from pathlib import Path

import pytest
from pypdf import PdfReader, PdfWriter

from pdfoneclick.cli import main as cli_main
from pdfoneclick.core import (
    get_page_count,
    merge_pdfs,
    natural_sort_key,
    parse_page_spec,
    split_pdf,
    unique_path,
)


def _make_pdf(path: Path, num_pages: int) -> Path:
    """Crée un PDF valide contenant `num_pages` pages de tailles distinctes pour vérification."""
    writer = PdfWriter()
    for i in range(num_pages):
        # Hauteur unique par page (200 + i) pour vérifier précisément l'ordre des pages
        writer.add_blank_page(width=200, height=200 + i)
    with path.open("wb") as fh:
        writer.write(fh)
    return path


def _page_heights(pdf_path: Path) -> list[int]:
    reader = PdfReader(str(pdf_path))
    return [int(page.mediabox.height) for page in reader.pages]


class TestParsePageSpec:
    def test_empty_defaults_to_page_by_page(self):
        assert parse_page_spec("", 4) == [[1], [2], [3], [4]]
        assert parse_page_spec("   ", 3) == [[1], [2], [3]]
        assert parse_page_spec("toutes", 2) == [[1], [2]]
        assert parse_page_spec("*", 2) == [[1], [2]]

    def test_ranges_and_single_pages(self):
        assert parse_page_spec("1-3, 5, 7-8", 10) == [[1, 2, 3], [5], [7, 8]]
        assert parse_page_spec("2; 4", 5) == [[2], [4]]

    def test_open_ended_ranges(self):
        assert parse_page_spec("-3, 8-", 10) == [[1, 2, 3], [8, 9, 10]]
        assert parse_page_spec("4-fin", 6) == [[4, 5, 6]]

    def test_combine_single_file(self):
        assert parse_page_spec("1-2, 5", 6, combine_single_file=True) == [[1, 2, 5]]

    def test_invalid_specs_raise(self):
        with pytest.raises(ValueError, match="hors limites"):
            parse_page_spec("0", 5)
        with pytest.raises(ValueError, match="hors limites"):
            parse_page_spec("6", 5)
        with pytest.raises(ValueError, match="début"):
            parse_page_spec("5-2", 5)
        with pytest.raises(ValueError, match="invalide"):
            parse_page_spec("abc", 5)
        with pytest.raises(ValueError, match="invalide"):
            parse_page_spec("1-2-3", 5)


class TestMergePdfs:
    def test_merge_multiple_natural_order(self, tmp_path: Path):
        p10 = _make_pdf(tmp_path / "doc10.pdf", 1)
        p2 = _make_pdf(tmp_path / "doc2.pdf", 2)
        p1 = _make_pdf(tmp_path / "doc1.pdf", 3)

        out = merge_pdfs([p10, p2, p1])
        assert out == tmp_path / "doc1_fusion.pdf"
        assert get_page_count(out) == 6
        assert _page_heights(out) == [200, 201, 202, 200, 201, 200]

    def test_merge_does_not_overwrite_existing(self, tmp_path: Path):
        a = _make_pdf(tmp_path / "a.pdf", 1)
        b = _make_pdf(tmp_path / "b.pdf", 1)

        out1 = merge_pdfs([a, b])
        out2 = merge_pdfs([a, b])
        assert out1.name == "a_fusion.pdf"
        assert out2.name == "a_fusion_2.pdf"
        assert out1.exists() and out2.exists()

    def test_merge_requires_at_least_two_files(self, tmp_path: Path):
        a = _make_pdf(tmp_path / "a.pdf", 1)
        with pytest.raises(ValueError, match="au moins 2"):
            merge_pdfs([a])


class TestSplitPdf:
    def test_split_default_page_by_page(self, tmp_path: Path):
        src = _make_pdf(tmp_path / "rapport.pdf", 4)
        created = split_pdf(src)

        assert len(created) == 4
        assert [p.name for p in created] == [
            "rapport_page_01.pdf",
            "rapport_page_02.pdf",
            "rapport_page_03.pdf",
            "rapport_page_04.pdf",
        ]
        assert all(p.parent == tmp_path / "rapport_pages" for p in created)
        assert [_page_heights(p) for p in created] == [[200], [201], [202], [203]]

    def test_split_custom_ranges_no_subfolder(self, tmp_path: Path):
        src = _make_pdf(tmp_path / "livre.pdf", 6)
        created = split_pdf(src, "1-3, 5-6", use_subfolder=False)

        assert [p.name for p in created] == [
            "livre_pages_01-03.pdf",
            "livre_pages_05-06.pdf",
        ]
        assert all(p.parent == tmp_path for p in created)
        assert _page_heights(created[0]) == [200, 201, 202]
        assert _page_heights(created[1]) == [204, 205]

    def test_split_combine_single_file(self, tmp_path: Path):
        src = _make_pdf(tmp_path / "doc.pdf", 5)
        created = split_pdf(src, "1, 3, 5", combine_single_file=True)

        assert len(created) == 1
        assert created[0].name == "doc_extrait.pdf"
        assert _page_heights(created[0]) == [200, 202, 204]


class TestHelpersAndCli:
    def test_natural_sort_key(self):
        names = ["file10.pdf", "file2.pdf", "File1.pdf"]
        assert sorted(names, key=natural_sort_key) == ["File1.pdf", "file2.pdf", "file10.pdf"]

    def test_unique_path(self, tmp_path: Path):
        f = tmp_path / "test.pdf"
        assert unique_path(f) == f
        f.write_bytes(b"")
        assert unique_path(f) == tmp_path / "test_2.pdf"

    def test_cli_merge_and_split_headless(self, tmp_path: Path):
        a = _make_pdf(tmp_path / "01.pdf", 2)
        b = _make_pdf(tmp_path / "02.pdf", 3)

        rc = cli_main(["merge", "--no-gui", str(a), str(b)])
        assert rc == 0
        merged = tmp_path / "01_fusion.pdf"
        assert merged.exists()
        assert get_page_count(merged) == 5

        rc2 = cli_main(["split", "--no-gui", "-p", "1-2, 4", str(merged)])
        assert rc2 == 0
        out_dir = tmp_path / "01_fusion_pages"
        assert (out_dir / "01_fusion_pages_01-02.pdf").exists()
        assert (out_dir / "01_fusion_page_04.pdf").exists()
