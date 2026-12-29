"""Window title and installer script for the Windows project made by `flutter create`."""

import os
import re
import uuid
from pathlib import Path

name = re.sub(r'[\\/:*?"<>|{}]', "", os.environ["APP_NAME"]).strip() or "IDONT"
app_id = os.environ["APP_ID"]
if not re.fullmatch(r"[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+", app_id):
    raise SystemExit("APP_ID must look like com.example.vpn")

main = Path("windows/runner/main.cpp")
title = "".join(f"\\x{ord(c):04x}\" L\"" if ord(c) > 126 else c for c in name if ord(c) <= 0xFFFF)
text, count = re.subn(r'window\.Create\(L"[^"]*"', lambda _: f'window.Create(L"{title}"', main.read_text())
if not count:
    raise SystemExit("Unexpected main.cpp from this Flutter version")
main.write_text(text)

Path("installer.iss").write_text(f"""[Setup]
AppId={uuid.uuid5(uuid.NAMESPACE_DNS, app_id)}
AppName={name}
AppVersion=1.0.0
DefaultDirName={{localappdata}}\\Programs\\{app_id}
DefaultGroupName={name}
PrivilegesRequired=lowest
OutputDir=out
OutputBaseFilename=Setup
Compression=lzma2
SolidCompression=yes
CloseApplications=yes

[Files]
Source: "build\\windows\\x64\\runner\\Release\\*"; DestDir: "{{app}}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{{autoprograms}}\\{name}"; Filename: "{{app}}\\idont_client.exe"
Name: "{{autodesktop}}\\{name}"; Filename: "{{app}}\\idont_client.exe"

[Run]
Filename: "{{app}}\\idont_client.exe"; Flags: nowait postinstall skipifsilent
""", encoding="utf-8-sig")
