#!/usr/bin/env bash
set -euo pipefail
umask 077

python3 - <<'PY'
import base64
import os
from pathlib import Path
import sys
sys.path.insert(0, "scripts")
from validate_profiles import validate_configuration
required = [
    "APPLE_TEAM_ID", "APP_BUNDLE_ID", "APPLE_CERTIFICATE_P12_BASE64",
    "APPLE_CERTIFICATE_PASSWORD", "APP_PROFILE_BASE64"
]
missing = [name for name in required if not os.environ.get(name)]
if missing:
    raise SystemExit("See README.md (TestFlight setup). Missing: " + ", ".join(missing))
validate_configuration(os.environ["APPLE_TEAM_ID"], os.environ["APP_BUNDLE_ID"])
directory = Path(os.environ["RUNNER_TEMP"]) / "buildcalc-signing"
directory.mkdir(parents=True, exist_ok=True)
for variable, filename in [
    ("APPLE_CERTIFICATE_P12_BASE64", "distribution.p12"),
    ("APP_PROFILE_BASE64", "app.mobileprovision"),
]:
    try:
        data = base64.b64decode("".join(os.environ[variable].split()), validate=True)
    except ValueError:
        raise SystemExit(variable + " is not valid Base64.")
    if not data:
        raise SystemExit(variable + " decoded to an empty file.")
    (directory / filename).write_bytes(data)
PY

signing_dir="$RUNNER_TEMP/buildcalc-signing"
security cms -D -i "$signing_dir/app.mobileprovision" > "$signing_dir/app.plist"
python3 scripts/validate_profiles.py

# Keychain Access on older macOS versions can export PKCS#12 files using
# legacy ciphers that newer hosted macOS runners refuse to import directly.
# Open the original with OpenSSL's legacy provider, then re-package the
# certificate/private key into a modern temporary PKCS#12 for `security import`.
cert_raw="$signing_dir/distribution-cert-raw.pem"
cert_pem="$signing_dir/distribution-cert.pem"
key_raw="$signing_dir/distribution-key-raw.pem"
key_pem="$signing_dir/distribution-key.pem"
normalized_p12="$signing_dir/distribution-normalized.p12"

if ! openssl pkcs12 -legacy -in "$signing_dir/distribution.p12" \
    -clcerts -nokeys -passin env:APPLE_CERTIFICATE_PASSWORD \
    -out "$cert_raw" 2>"$signing_dir/p12-cert.err"; then
  echo "Unable to open the Apple Distribution .p12 certificate." >&2
  echo "Check APPLE_CERTIFICATE_PASSWORD and APPLE_CERTIFICATE_P12_BASE64." >&2
  cat "$signing_dir/p12-cert.err" >&2 || true
  exit 1
fi

if ! openssl x509 -in "$cert_raw" -out "$cert_pem" 2>"$signing_dir/x509.err"; then
  echo "The .p12 opened, but its signing certificate could not be decoded." >&2
  cat "$signing_dir/x509.err" >&2 || true
  exit 1
fi

if ! openssl pkcs12 -legacy -in "$signing_dir/distribution.p12" \
    -nocerts -nodes -passin env:APPLE_CERTIFICATE_PASSWORD \
    -out "$key_raw" 2>"$signing_dir/p12-key.err"; then
  echo "Unable to extract the private key from the Apple Distribution .p12." >&2
  echo "Check APPLE_CERTIFICATE_PASSWORD." >&2
  cat "$signing_dir/p12-key.err" >&2 || true
  exit 1
fi

if ! openssl pkey -in "$key_raw" -out "$key_pem" 2>"$signing_dir/pkey.err"; then
  echo "The .p12 opened, but its private key could not be decoded." >&2
  cat "$signing_dir/pkey.err" >&2 || true
  exit 1
fi

normalized_password="$(openssl rand -hex 32)"
export NORMALIZED_P12_PASSWORD="$normalized_password"
if ! openssl pkcs12 -export \
    -inkey "$key_pem" \
    -in "$cert_pem" \
    -name "BuildCalc Distribution" \
    -out "$normalized_p12" \
    -passout env:NORMALIZED_P12_PASSWORD \
    2>"$signing_dir/p12-normalize.err"; then
  echo "Could not normalize the Apple Distribution identity for the hosted runner." >&2
  cat "$signing_dir/p12-normalize.err" >&2 || true
  exit 1
fi

keychain="$signing_dir/build.keychain-db"
keychain_password="$(openssl rand -hex 32)"
security create-keychain -p "$keychain_password" "$keychain"
security set-keychain-settings -lut 21600 "$keychain"
security unlock-keychain -p "$keychain_password" "$keychain"
security import "$normalized_p12" \
  -P "$normalized_password" -A -f pkcs12 -k "$keychain" > /dev/null
security set-key-partition-list -S apple-tool:,apple:,codesign: \
  -s -k "$keychain_password" "$keychain" > /dev/null
security list-keychains -d user -s "$keychain"

if ! security find-identity -v -p codesigning "$keychain" | grep -q "Apple Distribution"; then
  echo "Apple Distribution signing identity was not installed in the temporary keychain." >&2
  security find-identity -v -p codesigning "$keychain" >&2 || true
  exit 1
fi

echo "Apple Distribution signing identity installed successfully."
unset NORMALIZED_P12_PASSWORD normalized_password keychain_password
