"""Keep Apple's certificate limit from blocking uploads.

GitHub's Mac runners start empty, so every signed archive makes Xcode create a
fresh "Apple Development" certificate through the API key. Apple allows only a
few, and once they're used up every upload fails with "Your account has
reached the maximum number of certificates".

Usage:
  signing_certs.py list            print the team's certificates (no secrets)
  signing_certs.py clean           revoke development certificates that Xcode
                                   made through the API key ("Created via API")

Only development certificates named "Created via API" are touched. They are
used only while a build is being signed; TestFlight and App Store builds and
distribution certificates are left alone.
Env: KEY_PATH, KEY_ID, ISSUER_ID.
"""
import json, os, sys, time, urllib.error, urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com/v1"
DEV_TYPES = {"DEVELOPMENT", "IOS_DEVELOPMENT"}


def token():
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ISSUER_ID"].strip(), "iat": now, "exp": now + 900,
                       "aud": "appstoreconnect-v1"}, open(os.environ["KEY_PATH"]).read(),
                      algorithm="ES256", headers={"kid": os.environ["KEY_ID"].strip(), "typ": "JWT"})


def call(method, path):
    req = urllib.request.Request(API + path, method=method,
                                 headers={"Authorization": "Bearer " + token()})
    with urllib.request.urlopen(req, timeout=30) as r:
        raw = r.read()
        return json.loads(raw) if raw else {}


def certs():
    return call("GET", "/certificates?limit=200&fields[certificates]=name,certificateType,expirationDate,displayName")["data"]


def main(mode):
    all_certs = certs()
    for c in all_certs:
        a = c["attributes"]
        print(f"{a.get('certificateType')}: {a.get('name')} (expires {str(a.get('expirationDate'))[:10]})")
    if mode != "clean":
        return
    ours = [c for c in all_certs
            if c["attributes"].get("certificateType") in DEV_TYPES
            and "Created via API" in (c["attributes"].get("name") or "")]
    for c in ours:
        call("DELETE", f"/certificates/{c['id']}")
    print(f"Revoked {len(ours)} development certificate(s) made by earlier runs.")


try:
    main(sys.argv[1] if len(sys.argv) > 1 else "list")
except urllib.error.HTTPError as e:
    # Never block the upload on this; the archive step reports the real error.
    print(f"::warning title=Certificate check failed (HTTP {e.code})::" + e.read().decode("utf-8", "replace")[:500])
