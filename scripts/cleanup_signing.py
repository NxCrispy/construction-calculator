"""Remove only this workflow's temporary signing material."""
import os
from pathlib import Path
import plistlib
import re
import shutil
import subprocess

directory = Path(os.environ["RUNNER_TEMP"]) / "buildcalc-signing"
if directory.exists():
    try:
        uuid = plistlib.loads((directory / "app.plist").read_bytes()).get("UUID", "")
        if re.fullmatch(r"[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}", uuid):
            profile = Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles" / (uuid + ".mobileprovision")
            profile.unlink(missing_ok=True)
    except (OSError, plistlib.InvalidFileException):
        pass
    keychain = directory / "build.keychain-db"
    if keychain.exists():
        subprocess.run(["security", "delete-keychain", str(keychain)], check=False, capture_output=True)
    shutil.rmtree(directory)
print("Temporary signing material removed.")
