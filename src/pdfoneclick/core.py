"""Logique métier PDF : fusion, découpage, analyse des plages de pages et nommage sûr."""

from __future__ import annotations

import re
from pathlib import Path
from typing import Iterable, Sequence

from pypdf import PdfReader, PdfWriter


def natural_sort_key(path: Path | str) -> list[int | str]:
    """Clé de tri naturel (ex. doc2.pdf avant doc10.pdf)."""
    name = Path(path).name.casefold()
    return [int(part) if part.isdigit() else part for part in re.split(r"(\d+)", name)]


def unique_path(path: Path) -> Path:
    """Retourne `path` s'il n'existe pas, sinon ajoute `_2`, `_3`, etc. avant l'extension."""
    if not path.exists():
        return path
    stem = path.stem
    suffix = path.suffix
    parent = path.parent
    counter = 2
    while True:
        candidate = parent / f"{stem}_{counter}{suffix}"
        if not candidate.exists():
            return candidate
        counter += 1


def get_page_count(pdf_path: Path | str) -> int:
    """Retourne le nombre de pages d'un fichier PDF."""
    reader = PdfReader(str(pdf_path))
    return len(reader.pages)


def parse_page_spec(
    spec: str,
    total_pages: int,
    *,
    combine_single_file: bool = False,
) -> list[list[int]]:
    """Analyse une spécification de pages/plages et retourne des groupes de pages (1-indexés).

    Exemples pour un document de 10 pages :
    - "" / "*" / "toutes" / "all" -> [[1], [2], ..., [10]] (une page par fichier)
    - "1-3, 4-6, 10" -> [[1, 2, 3], [4, 5, 6], [10]]
    - "2, 5" -> [[2], [5]]
    - "-3, 8-" -> [[1, 2, 3], [8, 9, 10]]

    Si `combine_single_file=True`, tous les groupes sont réunis en une seule liste.
    """
    if total_pages < 1:
        raise ValueError("Le document PDF ne contient aucune page.")

    cleaned = (spec or "").strip()
    if not cleaned or cleaned.lower() in {"*", "all", "toutes", "tout"}:
        groups = [[p] for p in range(1, total_pages + 1)]
        if combine_single_file:
            return [[p for g in groups for p in g]]
        return groups

    tokens = [t.strip() for t in re.split(r"[,;]+", cleaned) if t.strip()]
    if not tokens:
        return parse_page_spec("", total_pages, combine_single_file=combine_single_file)

    groups: list[list[int]] = []
    for token in tokens:
        if "-" in token:
            parts = token.split("-")
            if len(parts) != 2:
                raise ValueError(
                    f"Plage invalide '{token}'. Utilisez par exemple : 1-3, 5, 7-9."
                )
            start_raw, end_raw = parts[0].strip(), parts[1].strip()
            start = 1 if start_raw == "" else _parse_page_number(start_raw, total_pages)
            if end_raw == "" or end_raw.lower() in {"fin", "end"}:
                end = total_pages
            else:
                end = _parse_page_number(end_raw, total_pages)
            if start > end:
                raise ValueError(
                    f"Plage invalide '{token}' : la page de début ({start}) doit être "
                    f"inférieure ou égale à la page de fin ({end})."
                )
            groups.append(list(range(start, end + 1)))
        else:
            page = _parse_page_number(token, total_pages)
            groups.append([page])

    if combine_single_file:
        combined = [p for group in groups for p in group]
        return [combined]
    return groups


def _parse_page_number(raw: str, total_pages: int) -> int:
    if not raw.isdigit():
        raise ValueError(
            f"Numéro de page invalide '{raw}'. Utilisez des nombres (ex. 1-3, 5, 7-9)."
        )
    page = int(raw)
    if page < 1 or page > total_pages:
        raise ValueError(
            f"La page {page} est hors limites (le document contient {total_pages} pages)."
        )
    return page


def merge_pdfs(
    input_paths: Sequence[Path | str],
    output_path: Path | str | None = None,
    *,
    sort_naturally: bool = True,
) -> Path:
    """Fusionne deux ou plusieurs fichiers PDF en un nouveau fichier PDF.

    Ne modifie jamais les fichiers d'origine et n'écrase jamais un fichier existant.
    """
    paths = [Path(p).resolve() for p in input_paths]
    if len(paths) < 2:
        raise ValueError("Veuillez sélectionner au moins 2 fichiers PDF à fusionner.")

    for p in paths:
        if not p.is_file():
            raise FileNotFoundError(f"Fichier introuvable : {p}")

    if sort_naturally:
        paths = sorted(paths, key=natural_sort_key)

    if output_path is None:
        base_dir = paths[0].parent
        candidate = base_dir / f"{paths[0].stem}_fusion.pdf"
    else:
        candidate = Path(output_path)

    final_output = unique_path(candidate)
    final_output.parent.mkdir(parents=True, exist_ok=True)

    writer = PdfWriter()
    for pdf_path in paths:
        reader = PdfReader(str(pdf_path))
        for page in reader.pages:
            writer.add_page(page)

    with final_output.open("wb") as fh:
        writer.write(fh)

    return final_output


def split_pdf(
    input_path: Path | str,
    spec: str = "",
    *,
    output_dir: Path | str | None = None,
    use_subfolder: bool = True,
    combine_single_file: bool = False,
) -> list[Path]:
    """Découpe un PDF selon `spec` (par défaut : chaque page dans un fichier séparé).

    Retourne la liste des chemins de fichiers PDF créés.
    """
    src = Path(input_path).resolve()
    if not src.is_file():
        raise FileNotFoundError(f"Fichier introuvable : {src}")

    reader = PdfReader(str(src))
    total_pages = len(reader.pages)
    groups = parse_page_spec(spec, total_pages, combine_single_file=combine_single_file)

    if output_dir is not None:
        target_dir = Path(output_dir)
    elif use_subfolder:
        target_dir = src.parent / f"{src.stem}_pages"
    else:
        target_dir = src.parent

    target_dir.mkdir(parents=True, exist_ok=True)

    pad = max(2, len(str(total_pages)))
    created: list[Path] = []

    for group in groups:
        filename = _format_split_filename(src.stem, group, pad)
        out_path = unique_path(target_dir / filename)

        writer = PdfWriter()
        for page_num in group:
            writer.add_page(reader.pages[page_num - 1])

        with out_path.open("wb") as fh:
            writer.write(fh)
        created.append(out_path)

    return created


def _format_split_filename(stem: str, pages: Iterable[int], pad: int) -> str:
    page_list = list(pages)
    if len(page_list) == 1:
        return f"{stem}_page_{page_list[0]:0{pad}d}.pdf"

    is_contiguous = all(
        page_list[i] + 1 == page_list[i + 1] for i in range(len(page_list) - 1)
    )
    if is_contiguous:
        return f"{stem}_pages_{page_list[0]:0{pad}d}-{page_list[-1]:0{pad}d}.pdf"

    return f"{stem}_extrait.pdf"
