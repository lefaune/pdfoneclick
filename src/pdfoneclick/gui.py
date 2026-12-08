"""Interface graphique moderne et légère (Tkinter) pour PDFOneClick.

Fournit :
- L'installeur/désinstalleur en un clic (`run_installer_gui`) lancé au double-clic sur PDFOneClick.exe.
- La boîte de dialogue de découpage de pages (`ask_split_options`).
- Les alertes simples d'information et d'erreur.
"""

from __future__ import annotations

import sys
from dataclasses import dataclass

from pdfoneclick import __version__
from pdfoneclick.installer import (
    get_install_status,
    install_context_menu,
    uninstall_context_menu,
)

# Palette sobre et moderne (zéro dépendance externe)
COLOR_PRIMARY = "#DC2626"       # Rouge PDF
COLOR_PRIMARY_DARK = "#B91C1C"
COLOR_BG = "#F8FAFC"            # Gris très clair
COLOR_CARD = "#FFFFFF"          # Blanc pur
COLOR_BORDER = "#E2E8F0"
COLOR_TEXT = "#0F172A"
COLOR_MUTED = "#475569"
COLOR_SUCCESS_BG = "#DCFCE7"
COLOR_SUCCESS_FG = "#166534"
COLOR_INFO_BG = "#EFF6FF"
COLOR_INFO_FG = "#1E40AF"
COLOR_DANGER_BG = "#FEE2E2"
COLOR_DANGER_FG = "#991B1B"

FONT_FAMILY = "Segoe UI" if sys.platform == "win32" else "DejaVu Sans"


@dataclass(frozen=True)
class SplitDialogResult:
    spec: str
    use_subfolder: bool
    combine_single_file: bool
    open_folder: bool


def _center_window(win) -> None:
    win.update_idletasks()
    w = win.winfo_width()
    h = win.winfo_height()
    x = max(0, (win.winfo_screenwidth() - w) // 2)
    y = max(0, (win.winfo_screenheight() - h) // 2)
    win.geometry(f"+{x}+{y}")


def _draw_pdf_logo(parent, bg: str, size: int = 44):
    import tkinter as tk

    c = tk.Canvas(parent, width=size, height=size, bg=bg, highlightthickness=0)
    m = 4
    fold = 12
    x0, y0, x1, y1 = m + 3, m, size - m - 3, size - m
    c.create_polygon(
        x0, y0,
        x1 - fold, y0,
        x1, y0 + fold,
        x1, y1,
        x0, y1,
        fill="#FFFFFF",
        outline="",
    )
    c.create_polygon(
        x1 - fold, y0,
        x1 - fold, y0 + fold,
        x1, y0 + fold,
        fill="#FECACA",
        outline="",
    )
    c.create_rectangle(x0 + 6, y0 + 18, x1 - 6, y0 + 21, fill=COLOR_PRIMARY, outline="")
    c.create_rectangle(x0 + 6, y0 + 25, x1 - 11, y0 + 28, fill=COLOR_PRIMARY, outline="")
    return c


def _create_hidden_root():
    import tkinter as tk

    root = tk.Tk()
    root.withdraw()
    root.attributes("-topmost", True)
    return root


def show_error(title: str, message: str) -> None:
    try:
        from tkinter import messagebox

        root = _create_hidden_root()
        try:
            messagebox.showerror(title, message, parent=root)
        finally:
            root.destroy()
    except Exception:
        print(f"[ERREUR] {title}: {message}")


def show_info(title: str, message: str) -> None:
    try:
        from tkinter import messagebox

        root = _create_hidden_root()
        try:
            messagebox.showinfo(title, message, parent=root)
        finally:
            root.destroy()
    except Exception:
        print(f"[INFO] {title}: {message}")


def run_installer_gui() -> int:
    """Fenêtre graphique d'installation / désinstallation en 1 clic (sans droits admin)."""
    import tkinter as tk

    root = tk.Tk()
    root.title(f"PDFOneClick v{__version__} — Installation")
    root.configure(bg=COLOR_BG)
    root.resizable(False, False)

    # En-tête rouge PDF
    header = tk.Frame(root, bg=COLOR_PRIMARY, padx=22, pady=18)
    header.pack(fill="x")

    logo = _draw_pdf_logo(header, bg=COLOR_PRIMARY, size=46)
    logo.pack(side="left", padx=(0, 14))

    title_box = tk.Frame(header, bg=COLOR_PRIMARY)
    title_box.pack(side="left", fill="x", expand=True)

    tk.Label(
        title_box,
        text="PDFOneClick",
        font=(FONT_FAMILY, 16, "bold"),
        bg=COLOR_PRIMARY,
        fg="#FFFFFF",
        anchor="w",
    ).pack(fill="x")

    tk.Label(
        title_box,
        text="Fusionnez et découpez vos PDF en un clic droit — sans droits administrateur",
        font=(FONT_FAMILY, 9),
        bg=COLOR_PRIMARY,
        fg="#FEE2E2",
        anchor="w",
    ).pack(fill="x", pady=(2, 0))

    # Corps principal
    body = tk.Frame(root, bg=COLOR_BG, padx=22, pady=18)
    body.pack(fill="both", expand=True)

    # Bandeau de statut
    status_frame = tk.Frame(body, bg=COLOR_INFO_BG, padx=14, pady=10, highlightthickness=1, highlightbackground=COLOR_BORDER)
    status_frame.pack(fill="x", pady=(0, 14))

    status_label = tk.Label(
        status_frame,
        text="",
        font=(FONT_FAMILY, 10, "bold"),
        bg=COLOR_INFO_BG,
        fg=COLOR_INFO_FG,
        anchor="w",
        justify="left",
    )
    status_label.pack(fill="x")

    status_detail = tk.Label(
        status_frame,
        text="",
        font=(FONT_FAMILY, 9),
        bg=COLOR_INFO_BG,
        fg=COLOR_MUTED,
        anchor="w",
        justify="left",
    )
    status_detail.pack(fill="x", pady=(2, 0))

    # Boutons d'action
    actions = tk.Frame(body, bg=COLOR_BG)
    actions.pack(fill="x", pady=(0, 16))

    install_btn = tk.Button(
        actions,
        text="Installer dans le menu clic droit",
        font=(FONT_FAMILY, 11, "bold"),
        bg=COLOR_PRIMARY,
        fg="#FFFFFF",
        activebackground=COLOR_PRIMARY_DARK,
        activeforeground="#FFFFFF",
        relief="flat",
        cursor="hand2",
        padx=18,
        pady=10,
    )
    install_btn.pack(side="left", fill="x", expand=True)

    uninstall_btn = tk.Button(
        actions,
        text="Désinstaller",
        font=(FONT_FAMILY, 10),
        bg=COLOR_CARD,
        fg=COLOR_MUTED,
        activebackground=COLOR_DANGER_BG,
        activeforeground=COLOR_DANGER_FG,
        relief="flat",
        highlightthickness=1,
        highlightbackground=COLOR_BORDER,
        cursor="hand2",
        padx=14,
        pady=10,
    )
    uninstall_btn.pack(side="left", padx=(10, 0))

    # Carte mode d'emploi rapide
    guide = tk.Frame(body, bg=COLOR_CARD, padx=16, pady=14, highlightthickness=1, highlightbackground=COLOR_BORDER)
    guide.pack(fill="x")

    tk.Label(
        guide,
        text="Comment utiliser PDFOneClick ?",
        font=(FONT_FAMILY, 10, "bold"),
        bg=COLOR_CARD,
        fg=COLOR_TEXT,
        anchor="w",
    ).pack(fill="x", pady=(0, 8))

    steps = [
        (
            "1. Fusionner plusieurs PDF",
            "Sélectionnez 2 PDF ou plus → Clic droit → « Fusionner les PDF (PDFOneClick) ».\n"
            "Un nouveau fichier fusionné est créé aussitôt, sans toucher aux originaux.",
        ),
        (
            "2. Couper / Extraire des pages",
            "Clic droit sur un PDF → « Couper / Extraire des pages (PDFOneClick) ».\n"
            "Appuyez sur Entrée pour extraire page par page, ou indiquez des pages (ex. 1-3, 5).",
        ),
    ]

    for heading, desc in steps:
        tk.Label(
            guide,
            text=heading,
            font=(FONT_FAMILY, 9, "bold"),
            bg=COLOR_CARD,
            fg=COLOR_PRIMARY,
            anchor="w",
        ).pack(fill="x", pady=(4, 1))
        tk.Label(
            guide,
            text=desc,
            font=(FONT_FAMILY, 9),
            bg=COLOR_CARD,
            fg=COLOR_MUTED,
            anchor="w",
            justify="left",
            wraplength=460,
        ).pack(fill="x", pady=(0, 6))

    tk.Label(
        body,
        text=(
            "Astuce Windows 11 : si les options n'apparaissent pas directement au clic droit,\n"
            "cliquez sur « Afficher plus d'options » (ou faites Maj + Clic droit)."
        ),
        font=(FONT_FAMILY, 8),
        bg=COLOR_BG,
        fg=COLOR_MUTED,
        anchor="w",
        justify="left",
    ).pack(fill="x", pady=(10, 0))

    def refresh_status(feedback: tuple[str, str, str, str] | None = None) -> None:
        st = get_install_status()
        if feedback is not None:
            bg, fg, headline, detail = feedback
        elif st.installed:
            bg, fg = COLOR_SUCCESS_BG, COLOR_SUCCESS_FG
            headline = "✓  PDFOneClick est installé dans votre menu clic droit"
            detail = "Vous pouvez fermer cette fenêtre et faire un clic droit sur vos PDF."
        else:
            bg, fg = COLOR_INFO_BG, COLOR_INFO_FG
            headline = "Prêt à installer sur votre session Windows"
            detail = "Aucun droit administrateur ni logiciel supplémentaire n'est nécessaire."

        status_frame.configure(bg=bg)
        status_label.configure(bg=bg, fg=fg, text=headline)
        status_detail.configure(bg=bg, fg=fg, text=detail)

        if st.installed:
            install_btn.configure(text="Réinstaller / Mettre à jour")
            uninstall_btn.configure(state="normal")
        else:
            install_btn.configure(text="Installer dans le menu clic droit")
            uninstall_btn.configure(state="disabled")

    def on_install() -> None:
        try:
            install_context_menu()
            refresh_status(
                (
                    COLOR_SUCCESS_BG,
                    COLOR_SUCCESS_FG,
                    "✓  Installation réussie !",
                    "Les options sont disponibles immédiatement au clic droit sur vos fichiers PDF.",
                )
            )
        except Exception as exc:
            refresh_status(
                (
                    COLOR_DANGER_BG,
                    COLOR_DANGER_FG,
                    "Erreur lors de l'installation",
                    str(exc),
                )
            )

    def on_uninstall() -> None:
        try:
            uninstall_context_menu()
            refresh_status(
                (
                    COLOR_INFO_BG,
                    COLOR_INFO_FG,
                    "PDFOneClick a été désinstallé",
                    "Les entrées du menu clic droit ont été supprimées proprement.",
                )
            )
        except Exception as exc:
            refresh_status(
                (
                    COLOR_DANGER_BG,
                    COLOR_DANGER_FG,
                    "Erreur lors de la désinstallation",
                    str(exc),
                )
            )

    install_btn.configure(command=on_install)
    uninstall_btn.configure(command=on_uninstall)

    refresh_status()
    _center_window(root)
    root.mainloop()
    return 0


def ask_split_options(filename: str, total_pages: int) -> SplitDialogResult | None:
    """Affiche l'invite de découpage PDF. Retourne None si l'utilisateur annule."""
    import tkinter as tk

    result: list[SplitDialogResult | None] = [None]

    root = tk.Tk()
    root.title("PDFOneClick — Couper / Extraire des pages")
    root.configure(bg=COLOR_BG)
    root.resizable(False, False)
    root.attributes("-topmost", True)

    # En-tête
    header = tk.Frame(root, bg=COLOR_PRIMARY, padx=18, pady=14)
    header.pack(fill="x")

    logo = _draw_pdf_logo(header, bg=COLOR_PRIMARY, size=36)
    logo.pack(side="left", padx=(0, 12))

    page_label = "page" if total_pages == 1 else "pages"
    head_text = tk.Frame(header, bg=COLOR_PRIMARY)
    head_text.pack(side="left", fill="x", expand=True)

    tk.Label(
        head_text,
        text="Couper / Extraire des pages",
        font=(FONT_FAMILY, 12, "bold"),
        bg=COLOR_PRIMARY,
        fg="#FFFFFF",
        anchor="w",
    ).pack(fill="x")

    tk.Label(
        head_text,
        text=f"{filename}  •  {total_pages} {page_label}",
        font=(FONT_FAMILY, 9),
        bg=COLOR_PRIMARY,
        fg="#FEE2E2",
        anchor="w",
    ).pack(fill="x")

    # Contenu
    body = tk.Frame(root, bg=COLOR_BG, padx=20, pady=16)
    body.pack(fill="both", expand=True)

    tk.Label(
        body,
        text="Quelles pages souhaitez-vous couper / extraire ?",
        font=(FONT_FAMILY, 10, "bold"),
        bg=COLOR_BG,
        fg=COLOR_TEXT,
        anchor="w",
    ).pack(fill="x")

    tk.Label(
        body,
        text="Laissez vide et appuyez sur Entrée pour extraire chaque page une par une (par défaut).",
        font=(FONT_FAMILY, 9),
        bg=COLOR_BG,
        fg=COLOR_MUTED,
        anchor="w",
    ).pack(fill="x", pady=(2, 8))

    spec_var = tk.StringVar(value="")
    entry = tk.Entry(
        body,
        textvariable=spec_var,
        font=(FONT_FAMILY, 11),
        width=44,
        relief="solid",
        bd=1,
    )
    entry.pack(fill="x", ipady=5)

    tk.Label(
        body,
        text="Exemples :  1-3, 4-6  (2 PDF)   •   2, 5, 8  (3 PDF)   •   3-  (de la page 3 à la fin)",
        font=(FONT_FAMILY, 8),
        bg=COLOR_BG,
        fg=COLOR_MUTED,
        anchor="w",
    ).pack(fill="x", pady=(4, 12))

    subfolder_var = tk.BooleanVar(value=True)
    tk.Checkbutton(
        body,
        text="Placer les fichiers créés dans un sous-dossier",
        variable=subfolder_var,
        font=(FONT_FAMILY, 9),
        bg=COLOR_BG,
        fg=COLOR_TEXT,
        activebackground=COLOR_BG,
        anchor="w",
    ).pack(fill="x", pady=1)

    open_folder_var = tk.BooleanVar(value=True)
    tk.Checkbutton(
        body,
        text="Ouvrir le dossier automatiquement une fois terminé",
        variable=open_folder_var,
        font=(FONT_FAMILY, 9),
        bg=COLOR_BG,
        fg=COLOR_TEXT,
        activebackground=COLOR_BG,
        anchor="w",
    ).pack(fill="x", pady=1)

    combine_var = tk.BooleanVar(value=False)
    tk.Checkbutton(
        body,
        text="Regrouper toutes les pages choisies dans un seul PDF",
        variable=combine_var,
        font=(FONT_FAMILY, 9),
        bg=COLOR_BG,
        fg=COLOR_TEXT,
        activebackground=COLOR_BG,
        anchor="w",
    ).pack(fill="x", pady=(1, 14))

    btn_frame = tk.Frame(body, bg=COLOR_BG)
    btn_frame.pack(fill="x")

    def on_ok(_event=None):
        result[0] = SplitDialogResult(
            spec=spec_var.get().strip(),
            use_subfolder=subfolder_var.get(),
            combine_single_file=combine_var.get(),
            open_folder=open_folder_var.get(),
        )
        root.destroy()

    def on_cancel(_event=None):
        result[0] = None
        root.destroy()

    ok_btn = tk.Button(
        btn_frame,
        text="Couper / Extraire",
        font=(FONT_FAMILY, 10, "bold"),
        bg=COLOR_PRIMARY,
        fg="#FFFFFF",
        activebackground=COLOR_PRIMARY_DARK,
        activeforeground="#FFFFFF",
        relief="flat",
        cursor="hand2",
        padx=16,
        pady=8,
        command=on_ok,
    )
    ok_btn.pack(side="right")

    cancel_btn = tk.Button(
        btn_frame,
        text="Annuler",
        font=(FONT_FAMILY, 10),
        bg=COLOR_CARD,
        fg=COLOR_MUTED,
        relief="flat",
        highlightthickness=1,
        highlightbackground=COLOR_BORDER,
        cursor="hand2",
        padx=14,
        pady=8,
        command=on_cancel,
    )
    cancel_btn.pack(side="right", padx=(0, 8))

    root.bind("<Return>", on_ok)
    root.bind("<Escape>", on_cancel)
    root.protocol("WM_DELETE_WINDOW", on_cancel)

    _center_window(root)
    entry.focus_set()
    root.mainloop()
    return result[0]
