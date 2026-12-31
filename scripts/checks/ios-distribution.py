#!/usr/bin/env python3
"""Local macOS preflight for the exported apps/mobile IPA and portrait listings.

python3 scripts/checks/ios-distribution.py APP.ipa PHONE_DIR PAD_DIR --medium MEDIUM_DIR --version 1.0 --build 6

Hashes are in listing-*.png filename order. Only a temporary directory is written.
This check uses local trust roots and does not check revocation or App Store status.
"""
import argparse
import datetime
import hashlib
import json
from pathlib import Path
import plistlib
import re
import stat
import subprocess
import tempfile
import zipfile


BUNDLE = "com.wuwangzhang1216.congcongschool"
GROUPS = "com.apple.security.application-groups"
KVS = "com.apple.developer.ubiquity-kvstore-identifier"


class InvalidRelease(Exception):
    pass


def require(condition, message):
    if not condition:
        raise InvalidRelease(message)


def run(tool, *args):
    result = subprocess.run(["/usr/bin/" + tool, *args], capture_output=True)
    require(result.returncode == 0, tool + " failed")
    return result.stdout


def verify_bundle(bundle, widget, args, roots):
    identifier = BUNDLE + (".widget" if widget else "")
    info = plistlib.loads((bundle / "Info.plist").read_bytes())
    expected = {
        "CFBundleIdentifier": identifier,
        "CFBundlePackageType": "XPC!" if widget else "APPL",
        "CFBundleShortVersionString": args.version,
        "CFBundleVersion": args.build,
        "CFBundleSupportedPlatforms": ["iPhoneOS"],
        "MinimumOSVersion": "17.0",
        "UIDeviceFamily": [1, 2],
        "ITSAppUsesNonExemptEncryption": False,
    }
    for key, value in expected.items():
        require(info.get(key) == value, key + " mismatch")
    if widget:
        require(info["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension",
                "invalid widget extension")
    else:
        require(info.get("NSMicrophoneUsageDescription"), "missing microphone explanation")
        portrait = "UIInterfaceOrientationPortrait"
        require(info.get("UISupportedInterfaceOrientations~iphone") == [portrait]
                and set(info.get("UISupportedInterfaceOrientations~ipad", [])) == {
                    portrait, portrait + "UpsideDown",
                    "UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight",
                }, "unexpected supported orientations")

    run("codesign", "--verify", "--deep", "--strict", "-R=anchor apple generic", bundle)
    prefix = str(roots.parent / ("widget-cert" if widget else "app-cert"))
    signed = plistlib.loads(run("codesign", "-d", "--extract-certificates=" + prefix,
                                "--entitlements", "-", "--xml", bundle))
    leaf = Path(prefix + "0").read_bytes()
    profile = plistlib.loads(run("openssl", "smime", "-verify", "-inform", "DER", "-purpose",
                                 "any", "-CAfile", roots, "-in", bundle / "embedded.mobileprovision"))
    require(leaf in profile["DeveloperCertificates"], "signer missing from profile")
    now = datetime.datetime.now(datetime.timezone.utc).replace(tzinfo=None)
    require(profile["CreationDate"] <= now < profile["ExpirationDate"], "profile outside validity period")
    require("iOS" in profile["Platform"] and "ProvisionedDevices" not in profile
            and not profile.get("ProvisionsAllDevices"), "expected App Store provisioning")
    team, = profile["TeamIdentifier"]
    allowed = profile["Entitlements"]
    required = {
        "application-identifier": team + "." + identifier,
        "com.apple.developer.team-identifier": team,
        "beta-reports-active": True,
        "get-task-allow": False,
        GROUPS: ["group." + BUNDLE],
    }
    for key, value in required.items():
        require(allowed.get(key) == value and signed.get(key) == value, key + " mismatch")
    if not widget:
        required[KVS] = team + "." + BUNDLE
        require(allowed.get(KVS) in (team + ".*", required[KVS]), "profile missing iCloud KVS")
    require(signed == required, "unexpected signed entitlements or missing iCloud KVS")
    return team, leaf


def verify_on_demand(app):
    """Reject accidental embedding of build inputs, even under a new folder."""
    forbidden = {"SchoolVoices", "VoiceCorrections", "catalog.sqlite", "ios-manifest.json",
                 "lessons", "books", "story-images", "textbook-pages"}
    for path in app.rglob("*"):
        require(path.name not in forbidden and path.suffix not in {".zip", ".csta"},
                f"unexpected textbook resource {path.relative_to(app)}")
    manifest = json.loads((app / "ondemand-manifest.json").read_bytes())
    require(manifest.get("layout") == "on-demand-v1", "unsupported per-book package")
    books = manifest["books"]
    require(len(books) == 97, "incomplete download manifest")
    for book in books:
        require(book["data"]["name"] == f"data-{book['bookId']}.zip"
                and book["audio"]["name"] == f"audio-ios-{book['bookId']}.zip",
                "file belongs to a different book")
        require(book["audioRefCount"] > 0 and book["data"].get("release_tag") == "v1.9.7-ios-resources"
                and book["audio"].get("release_tag") in {"v1.9.5-ios-resources", "v1.9.6-ios-resources"},
                "unexpected resource route")
    workshop = (app / "number-workshop.json").read_text()
    require(len(json.loads(workshop)) == 18, "missing offline exercises")
    starter = app / "Starter/audio"
    clips = list(starter.rglob("*.m4a"))
    require(any(p.parent.name == "prompts" for p in clips), "missing offline prompts")
    for name in re.findall(r"/audio/([A-Za-z0-9_-]+/[A-Za-z0-9_.-]+)\.(?:mp3|opus|m4a)", workshop):
        require((starter / f"{name}.m4a").is_file(), "missing workshop recording " + name)
    require(all(p.read_bytes()[4:8] == b"ftyp" for p in clips), "invalid workshop audio")
    require(sum(p.stat().st_size for p in clips) < 5_000_000, "starter audio too large")
    return len(clips)


def verify_resources(app):
    starter_count = verify_on_demand(app)
    for folder, reasons in [
        (app, {"UserDefaults": ["CA92.1"], "FileTimestamp": ["C617.1"]}),
        (app / "ZIPFoundation_ZIPFoundation.bundle", {"FileTimestamp": ["0A2A.1"]}),
    ]:
        privacy = plistlib.loads((folder / "PrivacyInfo.xcprivacy").read_bytes())
        require(privacy["NSPrivacyTracking"] is False and privacy["NSPrivacyTrackingDomains"] == []
                and privacy["NSPrivacyCollectedDataTypes"] == [], "privacy declarations changed")
        apis = {item["NSPrivacyAccessedAPIType"]: item["NSPrivacyAccessedAPITypeReasons"]
                for item in privacy["NSPrivacyAccessedAPITypes"]}
        require(apis == {"NSPrivacyAccessedAPICategory" + k: v for k, v in reasons.items()},
                "privacy API reasons changed")
    for name in ("Assets.car", "AppIcon60x60@2x.png", "AppIcon76x76@2x~ipad.png"):
        require((app / name).stat().st_size, "empty " + name)
    catalog = json.loads(run("xcrun", "assetutil", "--info", app / "Assets.car"))
    skins = ["", "Graduate", "Glasses", "Party", "Crown", "Wizard", "Astronaut",
             "Sunglasses", "Pirate", "Headphones", "Laurel", "Bowtie"]
    poses = ["Wave", "Think", "Cheer", "Oops"]
    expected = {"Panda" + skin + pose for skin in skins for pose in poses}
    available = {asset["Name"] for asset in catalog
                 if asset.get("AssetType") == "Image" and asset.get("Idiom") == "universal"
                 and asset.get("Opaque") is False and asset.get("PixelHeight", 0) >= 600}
    require(expected <= available, "incomplete mascot wardrobe")
    require(json.loads((app / "privacy-policy.json").read_bytes())["sections"], "empty privacy policy")
    index = json.loads((app / "seed-index.json").read_bytes())["books"]
    books = json.loads((app / "ondemand-manifest.json").read_bytes())["books"]
    ids = {book["id"] for book in index}
    require(ids and len(ids) == len(index) == len(books) and ids == {book["bookId"] for book in books},
            "book index and download manifest disagree")
    for book in books:
        for asset in (book["data"], book["audio"]):
            require(asset["name"] and asset["bytes"] > 0 and re.fullmatch("[a-f0-9]{64}", asset["sha256"]),
                    "invalid download metadata")
    return {"starterAudio": starter_count, "books": len(books), "privacyManifests": 2,
            "mascotOutfits": len(skins), "mascotImages": len(expected)}


def screenshots(folder, dimensions, count):
    files = sorted(folder.glob("listing-*.png"))
    require(len(files) == count, "expected %d listing screenshots, found %d" % (count, len(files)))
    hashes = []
    for number, file in enumerate(files, 1):
        metadata = run("sips", "-g", "format", "-g", "hasAlpha", "-g", "pixelWidth",
                       "-g", "pixelHeight", file.resolve()).decode()
        fields = dict(line.strip().split(": ", 1) for line in metadata.splitlines()[1:] if ": " in line)
        require(fields.get("format") == "png" and fields.get("hasAlpha") == "no"
                and (int(fields["pixelWidth"]), int(fields["pixelHeight"])) == dimensions,
                "screenshot %d must be opaque %dx%d PNG" % (number, *dimensions))
        hashes.append(hashlib.sha256(file.read_bytes()).hexdigest())
    require(len(set(hashes)) == count, "duplicate screenshots")
    return {"count": count, "pixels": dimensions, "opaque": True, "sha256": hashes}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path)
    parser.add_argument("phone", type=Path)
    parser.add_argument("pad", type=Path)
    parser.add_argument("--medium", type=Path, help="Additional 1206 × 2622 iPhone screenshots")
    parser.add_argument("--version", required=True)
    parser.add_argument("--build", required=True)
    parser.add_argument("--count", type=int, choices=range(1, 11), default=5)
    args = parser.parse_args()
    report = {"ok": False}
    stage = "IPA"
    try:
        report["sha256"] = hashlib.sha256(args.ipa.read_bytes()).hexdigest()
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            with zipfile.ZipFile(args.ipa) as archive:
                for entry in archive.infolist():
                    path = Path(entry.filename)
                    require(not path.is_absolute() and ".." not in path.parts
                            and not stat.S_ISLNK(entry.external_attr >> 16), "unsafe IPA entry")
            run("ditto", "-x", "-k", args.ipa.resolve(), root / "extracted")
            app, = (root / "extracted" / "Payload").glob("*.app")
            widget, = (app / "PlugIns").glob("*.appex")
            roots = root / "roots.pem"
            roots.write_bytes(run("security", "find-certificate", "-a", "-c", "Apple Root CA", "-p",
                                  "/System/Library/Keychains/SystemRootCertificates.keychain"))
            stage = "app"
            signer = verify_bundle(app, False, args, roots)
            stage = "widget"
            require(verify_bundle(widget, True, args, roots) == signer, "different app and widget signers")
            report["appAndWidget"] = {"version": args.version, "build": args.build, "families": [1, 2],
                                     "signatures": True, "appStoreProfiles": True, "entitlements": True}
            stage = "resources"
            report[stage] = verify_resources(app)
        for stage, folder, dimensions in [("iPhone", args.phone, (1320, 2868)), ("iPad", args.pad, (2064, 2752))]:
            report[stage] = screenshots(folder, dimensions, args.count)
        if args.medium is not None:
            stage = "iPhoneMedium"
            report[stage] = screenshots(args.medium, (1206, 2622), args.count)
        report["ok"] = True
    except Exception as error:
        # Paths, raw profile fields and signing diagnostics must stay out of reports.
        report["stage"] = stage
        report["error"] = str(error) if isinstance(error, InvalidRelease) else type(error).__name__
    print(json.dumps(report, indent=2))
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
