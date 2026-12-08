' Lanceur silencieux PDFOneClick : execute PowerShell sans fenetre noire.
Option Explicit

Dim fso, shell, scriptDir, psScript, cmd, i, arg
Set fso = CreateObject("Scripting.FileSystemObject")
Set shell = CreateObject("WScript.Shell")

scriptDir = fso.GetParentFolderName(WScript.ScriptFullName)
psScript = fso.BuildPath(scriptDir, "pdfoneclick.ps1")

cmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File """ & psScript & """"

For i = 0 To WScript.Arguments.Count - 1
    arg = Replace(WScript.Arguments(i), """", """""")
    cmd = cmd & " """ & arg & """"
Next

shell.Run cmd, 0, False
