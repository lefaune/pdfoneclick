"""Installation et désinstallation autonomes de PDFOneClick sous Windows (HKCU, sans droits admin).

Utilise uniquement `winreg` (bibliothèque standard Windows) :
- Aucun droit administrateur requis.
- Aucune dépendance à PowerShell, cmd.exe ou winget (fonctionne même sur PC verrouillés par GPO).
"""

from __future__ import annotations

import os
import shutil
import sys
from dataclasses import dataclass
from pathlib import Path
from typing import Any, Protocol

SHELL_BASE_KEY = r"Software\Classes\SystemFileAssociations\.pdf\shell"
MERGE_KEY_NAME = "PDFOneClick_Merge"
SPLIT_KEY_NAME = "PDFOneClick_Split"
EXPLORER_KEY = r"Software\Microsoft\Windows\CurrentVersion\Explorer"
MULTI_INVOKE_VALUE = "MultipleInvokePromptMinimum"
MIN_MULTI_SELECT = 100


class RegistryBackend(Protocol):
    """Abstraction légère de HKCU pour permettre les tests unitaires hors Windows."""

    def set_value(self, subkey: str, name: str, value: Any, reg_type: str = "SZ") -> None: ...
    def get_value(self, subkey: str, name: str) -> Any | None: ...
    def key_exists(self, subkey: str) -> bool: ...
    def delete_tree(self, subkey: str) -> None: ...


class WindowsRegistryBackend:
    """Implémentation réelle utilisant `winreg` sur HKEY_CURRENT_USER."""

    def __init__(self) -> None:
        if sys.platform != "win32":
            raise RuntimeError("L'installation dans le menu contextuel est réservée à Windows.")
        import winreg

        self._winreg = winreg

    def set_value(self, subkey: str, name: str, value: Any, reg_type: str = "SZ") -> None:
        wr = self._winreg
        kind = wr.REG_DWORD if reg_type == "DWORD" else wr.REG_SZ
        with wr.CreateKeyEx(wr.HKEY_CURRENT_USER, subkey, 0, wr.KEY_SET_VALUE) as key:
            wr.SetValueEx(key, name, 0, kind, value)

    def get_value(self, subkey: str, name: str) -> Any | None:
        wr = self._winreg
        try:
            with wr.OpenKey(wr.HKEY_CURRENT_USER, subkey, 0, wr.KEY_QUERY_VALUE) as key:
                val, _ = wr.QueryValueEx(key, name)
                return val
        except FileNotFoundError:
            return None

    def key_exists(self, subkey: str) -> bool:
        wr = self._winreg
        try:
            with wr.OpenKey(wr.HKEY_CURRENT_USER, subkey, 0, wr.KEY_READ):
                return True
        except FileNotFoundError:
            return False

    def delete_tree(self, subkey: str) -> None:
        wr = self._winreg
        try:
            with wr.OpenKey(wr.HKEY_CURRENT_USER, subkey, 0, wr.KEY_ALL_ACCESS) as key:
                while True:
                    try:
                        child = wr.EnumKey(key, 0)
                    except OSError:
                        break
                    self.delete_tree(f"{subkey}\\{child}")
            wr.DeleteKey(wr.HKEY_CURRENT_USER, subkey)
        except FileNotFoundError:
            pass


@dataclass(frozen=True)
class InstallStatus:
    installed: bool
    install_dir: Path
    executable_path: Path


def default_install_dir() -> Path:
    local_app_data = os.environ.get("LOCALAPPDATA")
    if local_app_data:
        return Path(local_app_data) / "PDFOneClick"
    return Path.home() / "AppData" / "Local" / "PDFOneClick"


def _same_path(a: Path, b: Path) -> bool:
    try:
        return os.path.normcase(os.path.abspath(str(a))) == os.path.normcase(
            os.path.abspath(str(b))
        )
    except OSError:
        return False


def get_install_status(
    *,
    registry: RegistryBackend | None = None,
    install_dir: Path | None = None,
) -> InstallStatus:
    target_dir = install_dir or default_install_dir()
    target_exe = target_dir / "PDFOneClick.exe"

    if registry is None:
        if sys.platform != "win32":
            return InstallStatus(False, target_dir, target_exe)
        registry = WindowsRegistryBackend()

    merge_ok = registry.key_exists(f"{SHELL_BASE_KEY}\\{MERGE_KEY_NAME}\\command")
    split_ok = registry.key_exists(f"{SHELL_BASE_KEY}\\{SPLIT_KEY_NAME}\\command")
    return InstallStatus(installed=merge_ok and split_ok, install_dir=target_dir, executable_path=target_exe)


def install_context_menu(
    *,
    registry: RegistryBackend | None = None,
    install_dir: Path | None = None,
    source_executable: Path | None = None,
    is_frozen: bool | None = None,
) -> InstallStatus:
    """Installe PDFOneClick dans %LOCALAPPDATA%\\PDFOneClick et dans le menu clic droit HKCU."""
    if registry is None:
        registry = WindowsRegistryBackend()

    frozen = getattr(sys, "frozen", False) if is_frozen is None else is_frozen
    target_dir = install_dir or default_install_dir()
    target_dir.mkdir(parents=True, exist_ok=True)

    if frozen:
        src_exe = Path(source_executable or sys.executable).resolve()
        target_exe = target_dir / "PDFOneClick.exe"
        if not _same_path(src_exe, target_exe):
            shutil.copy2(src_exe, target_exe)
        merge_cmd = f'"{target_exe}" merge --context-menu "%1"'
        split_cmd = f'"{target_exe}" split "%1"'
        icon_value = f"{target_exe},0"
    else:
        # Mode développement (lancé via Python directement, sans .exe PyInstaller)
        python_exe = Path(source_executable or sys.executable).resolve()
        pythonw = python_exe.with_name("pythonw.exe")
        runner = pythonw if pythonw.exists() else python_exe
        run_script = Path(__file__).resolve().with_name("run.py")
        target_exe = runner
        merge_cmd = f'"{runner}" "{run_script}" merge --context-menu "%1"'
        split_cmd = f'"{runner}" "{run_script}" split "%1"'
        icon_value = "shell32.dll,70"

    merge_key = f"{SHELL_BASE_KEY}\\{MERGE_KEY_NAME}"
    registry.set_value(merge_key, "", "Fusionner les PDF (PDFOneClick)")
    registry.set_value(merge_key, "Icon", icon_value)
    registry.set_value(merge_key, "MultiSelectModel", "Player")
    registry.set_value(f"{merge_key}\\command", "", merge_cmd)

    split_key = f"{SHELL_BASE_KEY}\\{SPLIT_KEY_NAME}"
    registry.set_value(split_key, "", "Couper / Extraire des pages (PDFOneClick)")
    registry.set_value(split_key, "Icon", icon_value)
    registry.set_value(split_key, "MultiSelectModel", "Single")
    registry.set_value(f"{split_key}\\command", "", split_cmd)

    # Permet d'afficher le menu contextuel même au-delà de 15 PDF sélectionnés
    current_limit = registry.get_value(EXPLORER_KEY, MULTI_INVOKE_VALUE)
    if not isinstance(current_limit, int) or current_limit < MIN_MULTI_SELECT:
        registry.set_value(EXPLORER_KEY, MULTI_INVOKE_VALUE, MIN_MULTI_SELECT, reg_type="DWORD")

    return InstallStatus(installed=True, install_dir=target_dir, executable_path=target_exe)


def uninstall_context_menu(
    *,
    registry: RegistryBackend | None = None,
    install_dir: Path | None = None,
) -> InstallStatus:
    """Supprime PDFOneClick du menu contextuel Windows et nettoie %LOCALAPPDATA%\\PDFOneClick."""
    if registry is None:
        registry = WindowsRegistryBackend()

    registry.delete_tree(f"{SHELL_BASE_KEY}\\{MERGE_KEY_NAME}")
    registry.delete_tree(f"{SHELL_BASE_KEY}\\{SPLIT_KEY_NAME}")

    target_dir = install_dir or default_install_dir()
    target_exe = target_dir / "PDFOneClick.exe"

    if target_dir.exists():
        # Si l'utilisateur lance l'exécutable installé lui-même, Windows verrouille le .exe :
        # on ignore uniquement l'erreur de suppression du fichier en cours d'exécution.
        try:
            shutil.rmtree(target_dir)
        except OSError:
            pass

    return InstallStatus(installed=False, install_dir=target_dir, executable_path=target_exe)
