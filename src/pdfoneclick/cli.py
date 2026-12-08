"""Point d'entrée CLI et GUI de PDFOneClick.

- Sans argument (double-clic sur PDFOneClick.exe) : ouvre l'installeur graphique en 1 clic.
- `merge` : fusionne deux ou plusieurs PDF (appelé par le menu contextuel Windows).
- `split` : coupe / extrait des pages d'un PDF (appelé par le menu contextuel Windows).
- `install` / `uninstall` : installation ou désinstallation silencieuse en ligne de commande.
"""

from __future__ import annotations

import argparse
import os
import sys
from pathlib import Path

from pdfoneclick.collector import collect_batch_files
from pdfoneclick.core import get_page_count, merge_pdfs, split_pdf
from pdfoneclick.gui import ask_split_options, run_installer_gui, show_error, show_info
from pdfoneclick.installer import install_context_menu, uninstall_context_menu


def _open_folder_if_windows(folder: Path) -> None:
    if sys.platform == "win32" and hasattr(os, "startfile"):
        try:
            os.startfile(str(folder))  # type: ignore[attr-defined]
        except OSError:
            pass


def _handle_merge(args: argparse.Namespace) -> int:
    raw_files = [Path(f) for f in args.files]

    # Mode menu contextuel Windows : Windows lance une instance par fichier sélectionné.
    if args.context_menu and len(raw_files) == 1:
        collected = collect_batch_files(raw_files[0])
        if collected is None:
            return 0
        files = collected
    else:
        files = raw_files

    if len(files) < 2:
        msg = (
            "Veuillez sélectionner au moins 2 fichiers PDF pour les fusionner.\n"
            "(Maintenez Ctrl ou Maj pour sélectionner plusieurs fichiers.)"
        )
        if args.no_gui:
            print(msg, file=sys.stderr)
        else:
            show_info("PDFOneClick — Fusionner les PDF", msg)
        return 1

    try:
        output = merge_pdfs(files, output_path=args.output)
    except Exception as exc:
        if args.no_gui:
            print(f"Erreur lors de la fusion : {exc}", file=sys.stderr)
        else:
            show_error("PDFOneClick — Erreur de fusion", str(exc))
        return 1

    if args.no_gui:
        print(f"PDF fusionné créé : {output}")
    return 0


def _handle_split(args: argparse.Namespace) -> int:
    pdf_path = Path(args.file)
    if not pdf_path.is_file():
        msg = f"Fichier introuvable : {pdf_path}"
        if args.no_gui:
            print(msg, file=sys.stderr)
        else:
            show_error("PDFOneClick — Erreur", msg)
        return 1

    try:
        total_pages = get_page_count(pdf_path)
    except Exception as exc:
        msg = f"Impossible de lire le PDF '{pdf_path.name}' :\n{exc}"
        if args.no_gui:
            print(msg, file=sys.stderr)
        else:
            show_error("PDFOneClick — Erreur de lecture", msg)
        return 1

    open_folder = False
    if args.no_gui or args.pages is not None:
        spec = args.pages or ""
        use_subfolder = not args.no_subfolder
        combine_single = args.single_file
    else:
        choice = ask_split_options(pdf_path.name, total_pages)
        if choice is None:
            return 0
        spec = choice.spec
        use_subfolder = choice.use_subfolder
        combine_single = choice.combine_single_file
        open_folder = choice.open_folder

    try:
        created = split_pdf(
            pdf_path,
            spec=spec,
            output_dir=args.output_dir,
            use_subfolder=use_subfolder,
            combine_single_file=combine_single,
        )
    except Exception as exc:
        if args.no_gui:
            print(f"Erreur lors du découpage : {exc}", file=sys.stderr)
        else:
            show_error("PDFOneClick — Erreur de découpage", str(exc))
        return 1

    if args.no_gui:
        print(f"{len(created)} fichier(s) créé(s) dans {created[0].parent}")
    elif open_folder and created:
        _open_folder_if_windows(created[0].parent)
    return 0


def _handle_install(args: argparse.Namespace) -> int:
    try:
        status = install_context_menu()
        if not args.silent:
            print(f"PDFOneClick installé dans {status.install_dir}")
        return 0
    except Exception as exc:
        if not args.silent:
            print(f"Erreur d'installation : {exc}", file=sys.stderr)
        return 1


def _handle_uninstall(args: argparse.Namespace) -> int:
    try:
        uninstall_context_menu()
        if not args.silent:
            print("PDFOneClick désinstallé.")
        return 0
    except Exception as exc:
        if not args.silent:
            print(f"Erreur de désinstallation : {exc}", file=sys.stderr)
        return 1


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(
        prog="pdfoneclick",
        description="Fusionner et découper des fichiers PDF en un clic.",
    )
    sub = parser.add_subparsers(dest="command")

    p_merge = sub.add_parser("merge", help="Fusionner deux ou plusieurs PDF.")
    p_merge.add_argument("files", nargs="+", help="Fichiers PDF à fusionner.")
    p_merge.add_argument("-o", "--output", default=None, help="Chemin du PDF de sortie.")
    p_merge.add_argument(
        "--context-menu",
        action="store_true",
        help="Active le regroupement multi-instances pour le menu contextuel Windows.",
    )
    p_merge.add_argument(
        "--no-gui",
        action="store_true",
        help="Désactive les boîtes de dialogue (sortie console uniquement).",
    )
    p_merge.set_defaults(func=_handle_merge)

    p_split = sub.add_parser("split", help="Couper / extraire des pages d'un PDF.")
    p_split.add_argument("file", help="Fichier PDF à découper.")
    p_split.add_argument(
        "-p",
        "--pages",
        default=None,
        help="Spécification des pages (ex. '1-3, 5'). Vide = une page par fichier.",
    )
    p_split.add_argument(
        "-o",
        "--output-dir",
        default=None,
        help="Dossier de destination.",
    )
    p_split.add_argument(
        "--no-subfolder",
        action="store_true",
        help="Écrit directement dans le dossier du PDF source.",
    )
    p_split.add_argument(
        "--single-file",
        action="store_true",
        help="Regroupe toutes les pages extraites dans un seul fichier PDF.",
    )
    p_split.add_argument(
        "--no-gui",
        action="store_true",
        help="Désactive les boîtes de dialogue (utilise le mode une page par fichier par défaut).",
    )
    p_split.set_defaults(func=_handle_split)

    p_install = sub.add_parser("install", help="Installer dans le menu contextuel Windows.")
    p_install.add_argument("--silent", action="store_true", help="Mode silencieux.")
    p_install.set_defaults(func=_handle_install)

    p_uninstall = sub.add_parser("uninstall", help="Désinstaller du menu contextuel Windows.")
    p_uninstall.add_argument("--silent", action="store_true", help="Mode silencieux.")
    p_uninstall.set_defaults(func=_handle_uninstall)

    return parser


def main(argv: list[str] | None = None) -> int:
    effective_argv = sys.argv[1:] if argv is None else argv
    if not effective_argv:
        return run_installer_gui()

    parser = build_parser()
    args = parser.parse_args(effective_argv)
    if not hasattr(args, "func"):
        return run_installer_gui()
    return args.func(args)


if __name__ == "__main__":
    raise SystemExit(main())
