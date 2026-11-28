import os
from pathlib import Path
import plistlib
from validate_profiles import validate_configuration

team, bundle_id = os.environ["APPLE_TEAM_ID"], os.environ["APP_BUNDLE_ID"]
validate_configuration(team, bundle_id)
options = {
    "method": "app-store-connect",
    "destination": "export",
    "teamID": team,
    "signingStyle": "manual",
    "signingCertificate": "Apple Distribution",
    "manageAppVersionAndBuildNumber": False,
    "stripSwiftSymbols": True,
    "uploadSymbols": True,
    "provisioningProfiles": {bundle_id: os.environ["APP_PROFILE_UUID"]},
}
Path("build/ExportOptions.plist").write_bytes(plistlib.dumps(options))
