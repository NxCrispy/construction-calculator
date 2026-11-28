"""Validate the decoded App Store provisioning profile without logging secrets."""
import datetime as dt
import os
from pathlib import Path
import plistlib
import re


def validate_profile(profile, team, bundle_id, now=None):
    now = now or dt.datetime.now(dt.timezone.utc)
    if profile.get("TeamIdentifier") != [team]:
        raise ValueError("Provisioning profile belongs to a different Apple team.")
    entitlements = profile.get("Entitlements", {})
    prefixes = profile.get("ApplicationIdentifierPrefix", [])
    if entitlements.get("application-identifier") not in {p + "." + bundle_id for p in prefixes}:
        raise ValueError("Provisioning profile has the wrong bundle ID (expected " + bundle_id + ").")
    if "ProvisionedDevices" in profile or profile.get("ProvisionsAllDevices"):
        raise ValueError("Use an App Store Connect distribution profile, not Ad Hoc or Enterprise.")
    if entitlements.get("get-task-allow", False):
        raise ValueError("A development profile cannot be used for this export.")
    expiration = profile.get("ExpirationDate")
    if not isinstance(expiration, dt.datetime):
        raise ValueError("Provisioning profile has no expiration date.")
    if expiration.tzinfo is None:
        expiration = expiration.replace(tzinfo=dt.timezone.utc)
    if expiration <= now:
        raise ValueError("Provisioning profile has expired.")
    uuid = profile.get("UUID", "")
    if not re.fullmatch(r"[0-9A-Fa-f]{8}(?:-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}", uuid):
        raise ValueError("Provisioning profile UUID is invalid.")
    return uuid


def validate_configuration(team, bundle_id):
    if not re.fullmatch(r"[A-Z0-9]{10}", team):
        raise ValueError("APPLE_TEAM_ID must be your 10-character Apple Team ID.")
    if not re.fullmatch(r"[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+){2,}", bundle_id):
        raise ValueError("APP_BUNDLE_ID must be a bundle ID such as com.thinkkey.buildcalc.")
    if bundle_id.startswith("com.example."):
        raise ValueError("Replace the example APP_BUNDLE_ID before signing.")


def main():
    team, bundle_id = os.environ["APPLE_TEAM_ID"], os.environ["APP_BUNDLE_ID"]
    validate_configuration(team, bundle_id)
    directory = Path(os.environ["RUNNER_TEMP"]) / "buildcalc-signing"
    profile = plistlib.loads((directory / "app.plist").read_bytes())
    uuid = validate_profile(profile, team, bundle_id)
    with open(os.environ["GITHUB_ENV"], "a") as output:
        output.write("APP_PROFILE_UUID=" + uuid + "\n")
    destination = Path.home() / "Library/Developer/Xcode/UserData/Provisioning Profiles"
    destination.mkdir(parents=True, exist_ok=True)
    (destination / (uuid + ".mobileprovision")).write_bytes((directory / "app.mobileprovision").read_bytes())
    print("App Store profile matches the app and Apple team.")


if __name__ == "__main__":
    try:
        main()
    except (KeyError, ValueError, OSError, plistlib.InvalidFileException) as error:
        raise SystemExit(str(error))
