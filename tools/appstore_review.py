#!/usr/bin/env python3
"""Sends a version that App Store Connect already has to Apple's review. Used by .github/workflows/app-store-review.yml.

  python3 tools/appstore_review.py look NOTES.md   show the versions and the build; changes nothing
  python3 tools/appstore_review.py send NOTES.md   make the version, pick the build, add the notes, ask for the review

After Apple says yes, the version goes to everyone by itself. "App Store build" uploads the build first.
The key comes from the environment (KEY, KEY_ID, ISSUER) and is never printed.
"""
import base64, json, os, re, subprocess, sys, tempfile, time
import urllib.error, urllib.parse, urllib.request

API = "https://api.appstoreconnect.apple.com/v1"
BUNDLE = "com.matixthemathclub.app"
PLATFORMS = {"IOS": "iPhone and iPad", "MAC_OS": "Mac"}
ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")


class No(Exception):
    pass


def say(text):
    print(text)
    if os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as f:
            f.write(text + "\n\n")


def b64(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def token():
    now = int(time.time())
    body = b64(json.dumps({"alg": "ES256", "kid": os.environ["KEY_ID"], "typ": "JWT"}).encode()) + "." + b64(
        json.dumps({"iss": os.environ["ISSUER"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}).encode())
    fd, path = tempfile.mkstemp()  # only this user can read it
    try:
        with os.fdopen(fd, "w") as f:
            f.write(os.environ["KEY"].strip() + "\n")
        der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", path], input=body.encode(),
                             stdout=subprocess.PIPE, stderr=subprocess.DEVNULL).stdout
    finally:
        os.remove(path)
    if not der:
        raise No("The key APPLE_API_KEY_P8 does not work.")
    # openssl gives two numbers in a small envelope; Apple wants them as 32 + 32 bytes.
    parts, i = [], 2
    for _ in range(2):
        n = der[i + 1]
        parts.append(der[i + 2:i + 2 + n].lstrip(b"\0").rjust(32, b"\0"))
        i += 2 + n
    return body + "." + b64(b"".join(parts))


def call(method, path, body=None, **query):
    url = API + path + ("?" + urllib.parse.urlencode(query) if query else "")
    data = json.dumps({"data": body}).encode() if body is not None else None
    r = urllib.request.Request(url, data, {"Authorization": "Bearer " + token(), "Content-Type": "application/json"}, method=method)
    try:
        with urllib.request.urlopen(r, timeout=60) as f:
            text = f.read()
            return json.loads(text) if text else {}
    except urllib.error.HTTPError as e:
        try:
            found = json.load(e)["errors"]
            more = [x for v in found for l in (v.get("meta", {}).get("associatedErrors", {}) or {}).values() for x in l]
            why = " / ".join(x.get("detail") or x.get("title", "") for x in found + more)
        except Exception:
            why = "no reason given"
        raise No(f"Apple said no ({e.code}): {why}")


def link(kind, i):
    return {"data": {"type": kind, "id": i}}


def one(app, platform, name, number, notes, send):
    label = PLATFORMS[platform]
    versions = call("GET", f"/apps/{app}/appStoreVersions", **{"filter[platform]": platform, "limit": 5})["data"]
    for v in versions[:3]:
        say(f"{label}: {v['attributes']['versionString']}, {v['attributes']['appStoreState']}")
    builds = call("GET", "/builds", **{"filter[app]": app, "filter[version]": number, "filter[preReleaseVersion.version]": name,
                                       "filter[preReleaseVersion.platform]": platform, "limit": 1})["data"]
    state = builds[0]["attributes"]["processingState"] if builds else "not there yet"
    say(f"{label}: build {name} ({number}) is {state}")
    for b in call("GET", "/builds", **{"filter[app]": app, "filter[preReleaseVersion.platform]": platform,
                                      "sort": "-uploadedDate", "limit": 4})["data"]:
        say(f"{label}: build {b['attributes']['version']}, encryption answer: {b['attributes']['usesNonExemptEncryption']}")
    if not send:
        return
    if state != "VALID":
        raise No(f"Build {number} is not ready at Apple yet. Try again a bit later.")
    waiting = call("GET", "/reviewSubmissions", **{"filter[app]": app, "filter[platform]": platform,
                   "filter[state]": "READY_FOR_REVIEW,WAITING_FOR_REVIEW,IN_REVIEW,UNRESOLVED_ISSUES"})["data"]
    if any(s["attributes"]["state"] != "READY_FOR_REVIEW" for s in waiting):
        raise No("Something is already in review, or Apple asked a question. Look in App Store Connect first.")
    if builds[0]["attributes"]["usesNonExemptEncryption"] is None:
        # A legal answer, so the owner picks it when starting the button. It is never filled in by itself.
        if os.environ.get("NO_EXPORT_PAPERS") != "yes":
            raise No("Apple asks about encryption for this build. Answer it in App Store Connect, or pick the answer on the button.")
        call("PATCH", f"/builds/{builds[0]['id']}", {"type": "builds", "id": builds[0]["id"],
                                                     "attributes": {"usesNonExemptEncryption": False}})
    same = [v for v in versions if v["attributes"]["appStoreState"] in ("PREPARE_FOR_SUBMISSION", "DEVELOPER_REJECTED")]
    want = {"versionString": name, "releaseType": "AFTER_APPROVAL"}
    if same:
        v = same[0]["id"]
        call("PATCH", f"/appStoreVersions/{v}", {"type": "appStoreVersions", "id": v, "attributes": want})
    else:
        v = call("POST", "/appStoreVersions", {"type": "appStoreVersions", "attributes": dict(want, platform=platform),
                                               "relationships": {"app": link("apps", app)}})["data"]["id"]
    call("PATCH", f"/appStoreVersions/{v}/relationships/build", {"type": "builds", "id": builds[0]["id"]})
    # The very first version of an app has no "What's New".
    if any(x["attributes"]["appStoreState"] in ("READY_FOR_SALE", "REPLACED_WITH_NEW_VERSION") for x in versions):
        for l in call("GET", f"/appStoreVersions/{v}/appStoreVersionLocalizations")["data"]:
            call("PATCH", f"/appStoreVersionLocalizations/{l['id']}", {"type": "appStoreVersionLocalizations", "id": l["id"],
                                                                       "attributes": {"whatsNew": notes}})
    s = waiting[0]["id"] if waiting else call("POST", "/reviewSubmissions", {
        "type": "reviewSubmissions", "attributes": {"platform": platform}, "relationships": {"app": link("apps", app)}})["data"]["id"]
    if not call("GET", f"/reviewSubmissions/{s}/items")["data"]:
        call("POST", "/reviewSubmissionItems", {"type": "reviewSubmissionItems", "relationships": {
            "reviewSubmission": link("reviewSubmissions", s), "appStoreVersion": link("appStoreVersions", v)}})
    call("PATCH", f"/reviewSubmissions/{s}", {"type": "reviewSubmissions", "id": s, "attributes": {"submitted": True}})
    say(f"**{label}: {name} ({number}) was sent to Apple's review.** It goes to everyone after Apple says yes.")


def main():
    if len(sys.argv) != 3 or sys.argv[1] not in ("look", "send"):
        sys.exit(__doc__)
    with open(os.path.join(ROOT, "Matix.xcodeproj", "project.pbxproj"), encoding="utf-8") as f:
        p = f.read()
    name = re.search(r"MARKETING_VERSION = ([\d.]+);", p).group(1)
    number = re.search(r"CURRENT_PROJECT_VERSION = (\d+);", p).group(1)
    with open(sys.argv[2], encoding="utf-8") as f:
        found = re.search(rf"^## {re.escape(name)}[ \t]*\n(.*?)(?=^## |\Z)", f.read(), re.M | re.S)
    if not found or not found.group(1).strip():
        sys.exit(f"::error::release-notes.md in the Android repo has no text for {name}.")
    notes, bad = found.group(1).strip(), 0
    try:
        app = call("GET", "/apps", **{"filter[bundleId]": BUNDLE})["data"][0]["id"]
    except No as e:
        sys.exit(f"::error::{e}")
    for platform in os.environ.get("PLATFORMS", "IOS MAC_OS").split():
        try:
            one(app, platform, name, number, notes, sys.argv[1] == "send")
        except No as e:
            print(f"::error::{PLATFORMS[platform]}: {e}")
            bad = 1
    sys.exit(bad)


if __name__ == "__main__":
    main()
