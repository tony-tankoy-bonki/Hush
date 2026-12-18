"""Fill in TestFlight's "What to Test" for the build this run just uploaded.

Usage: testflight_notes.py NOTES_FILE
Env: KEY_PATH, KEY_ID, ISSUER_ID, BUILD_NUMBER, BUNDLE_ID.

Apple lists a new build a few minutes after upload, so this waits for it
(up to 20 minutes). It never fails the run: the build is already uploaded,
and the notes can be typed in App Store Connect by hand.
"""
import json, os, sys, time, urllib.error, urllib.request

import jwt

API = "https://api.appstoreconnect.apple.com/v1"


def token():
    now = int(time.time())
    return jwt.encode({"iss": os.environ["ISSUER_ID"].strip(), "iat": now, "exp": now + 900,
                       "aud": "appstoreconnect-v1"}, open(os.environ["KEY_PATH"]).read(),
                      algorithm="ES256", headers={"kid": os.environ["KEY_ID"].strip(), "typ": "JWT"})


def call(method, path, body=None):
    req = urllib.request.Request(API + path, method=method,
                                 data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": "Bearer " + token(),
                                          "Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=30) as r:
        raw = r.read()
        return json.loads(raw) if raw else {}


def main():
    notes = open(sys.argv[1], encoding="utf-8").read().strip()[:4000]
    build_number = os.environ["BUILD_NUMBER"]
    bundle = os.environ.get("BUNDLE_ID", "com.tankoybonki.hush")

    apps = call("GET", f"/apps?filter[bundleId]={bundle}&limit=1")["data"]
    if not apps:
        print(f"::warning title=What to Test not set::No app with bundle ID {bundle}.")
        return
    app = apps[0]
    locale = app["attributes"].get("primaryLocale") or "en-US"

    build = None
    for _ in range(40):  # 40 x 30s = 20 minutes
        found = call("GET", f"/builds?filter[app]={app['id']}&filter[version]={build_number}&limit=1")["data"]
        if found:
            build = found[0]
            break
        time.sleep(30)
    if not build:
        print(f"::warning title=What to Test not set::Apple hasn't listed build {build_number} yet. "
              "Add the notes in App Store Connect > TestFlight.")
        return

    existing = call("GET", f"/builds/{build['id']}/betaBuildLocalizations")["data"]
    if existing:
        for loc in existing:
            call("PATCH", f"/betaBuildLocalizations/{loc['id']}",
                 {"data": {"type": "betaBuildLocalizations", "id": loc["id"],
                           "attributes": {"whatsNew": notes}}})
    else:
        call("POST", "/betaBuildLocalizations",
             {"data": {"type": "betaBuildLocalizations",
                       "attributes": {"locale": locale, "whatsNew": notes},
                       "relationships": {"build": {"data": {"type": "builds", "id": build["id"]}}}}})
    print(f"What to Test set for build {build_number} ({len(notes)} characters).")


try:
    main()
except urllib.error.HTTPError as e:
    print(f"::warning title=What to Test not set (HTTP {e.code})::" + e.read().decode("utf-8", "replace")[:500])
except Exception as e:  # never fail the upload run
    print(f"::warning title=What to Test not set::{e!r}")
