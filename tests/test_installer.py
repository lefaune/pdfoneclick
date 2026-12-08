"""Tests unitaires de l'installeur/désinstalleur autonome Windows (HKCU)."""

from __future__ import annotations

from pathlib import Path
from typing import Any

from pdfoneclick.installer import (
    EXPLORER_KEY,
    MERGE_KEY_NAME,
    MIN_MULTI_SELECT,
    MULTI_INVOKE_VALUE,
    SHELL_BASE_KEY,
    SPLIT_KEY_NAME,
    get_install_status,
    install_context_menu,
    uninstall_context_menu,
)


class FakeRegistry:
    """Registre HKCU en mémoire pour tester l'installeur sur Linux et Windows."""

    def __init__(self) -> None:
        self.store: dict[str, dict[str, tuple[Any, str]]] = {}

    def set_value(self, subkey: str, name: str, value: Any, reg_type: str = "SZ") -> None:
        self.store.setdefault(subkey, {})[name] = (value, reg_type)

    def get_value(self, subkey: str, name: str) -> Any | None:
        entry = self.store.get(subkey, {}).get(name)
        return None if entry is None else entry[0]

    def key_exists(self, subkey: str) -> bool:
        prefix = subkey + "\\"
        return subkey in self.store or any(k.startswith(prefix) for k in self.store)

    def delete_tree(self, subkey: str) -> None:
        prefix = subkey + "\\"
        for k in [k for k in self.store if k == subkey or k.startswith(prefix)]:
            del self.store[k]


def test_install_frozen_exe_copies_binary_and_writes_hkcu(tmp_path: Path):
    reg = FakeRegistry()
    fake_src_exe = tmp_path / "Downloads" / "PDFOneClick.exe"
    fake_src_exe.parent.mkdir(parents=True)
    fake_src_exe.write_bytes(b"MZ-fake-exe-content")

    install_dir = tmp_path / "LocalAppData" / "PDFOneClick"

    assert not get_install_status(registry=reg, install_dir=install_dir).installed

    status = install_context_menu(
        registry=reg,
        install_dir=install_dir,
        source_executable=fake_src_exe,
        is_frozen=True,
    )

    assert status.installed is True
    expected_exe = install_dir / "PDFOneClick.exe"
    assert expected_exe.is_file()
    assert expected_exe.read_bytes() == b"MZ-fake-exe-content"

    merge_key = f"{SHELL_BASE_KEY}\\{MERGE_KEY_NAME}"
    split_key = f"{SHELL_BASE_KEY}\\{SPLIT_KEY_NAME}"

    assert reg.get_value(merge_key, "") == "Fusionner les PDF (PDFOneClick)"
    assert reg.get_value(merge_key, "MultiSelectModel") == "Player"
    assert reg.get_value(merge_key, "Icon") == f"{expected_exe},0"
    assert reg.get_value(f"{merge_key}\\command", "") == (
        f'"{expected_exe}" merge --context-menu "%1"'
    )

    assert reg.get_value(split_key, "") == "Couper / Extraire des pages (PDFOneClick)"
    assert reg.get_value(split_key, "MultiSelectModel") == "Single"
    assert reg.get_value(f"{split_key}\\command", "") == f'"{expected_exe}" split "%1"'

    assert reg.get_value(EXPLORER_KEY, MULTI_INVOKE_VALUE) == MIN_MULTI_SELECT
    assert get_install_status(registry=reg, install_dir=install_dir).installed is True


def test_uninstall_removes_registry_and_files(tmp_path: Path):
    reg = FakeRegistry()
    fake_src_exe = tmp_path / "PDFOneClick.exe"
    fake_src_exe.write_bytes(b"MZ")
    install_dir = tmp_path / "LocalAppData" / "PDFOneClick"

    install_context_menu(
        registry=reg,
        install_dir=install_dir,
        source_executable=fake_src_exe,
        is_frozen=True,
    )
    assert install_dir.exists()

    status = uninstall_context_menu(registry=reg, install_dir=install_dir)
    assert status.installed is False
    assert not get_install_status(registry=reg, install_dir=install_dir).installed
    assert not install_dir.exists()
