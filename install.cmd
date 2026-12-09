@echo off
rem Copyright (C) 2026 Samuel Szulik (https://github.com/ffsfdfhbdg01)
rem SPDX-License-Identifier: GPL-3.0-or-later (see LICENSE and NOTICE)
rem Double-click installer for Windows: runs install.ps1 for the current user.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" %*
echo.
pause
