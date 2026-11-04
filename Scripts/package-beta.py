#!/usr/bin/env python3
"""Package an internal, ad-hoc beta. Does not sign, notarize, or upload."""
import hashlib
import json
import pathlib
import plistlib
import shutil
import subprocess
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent


def run(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def main():
    if run("git", "status", "--porcelain"):
        raise SystemExit("Source must be committed before packaging.")
    commit = run("git", "rev-parse", "HEAD")
    app = ROOT / ".build/p1-release/DockKeys.app"
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    if info.get("DockKeysSourceCommit") != commit or info.get("DockKeysSourceClean") is not True:
        raise SystemExit("Rebuild the release app from the current clean commit before packaging.")
    binary = app / "Contents/MacOS/DockKeys"
    if run("lipo", "-archs", str(binary)) != "arm64":
        raise SystemExit("Expected an Apple Silicon-only binary.")
    run("codesign", "--verify", "--deep", "--strict", str(app))
    signature = subprocess.run(["codesign", "-dv", str(app)], capture_output=True, text=True, check=True).stderr
    if "Signature=adhoc" not in signature:
        raise SystemExit("This packager is only for internal ad-hoc builds.")
    for language in ("en", "zh-Hans"):
        resource = app / "Contents/Resources/DockKeys_DockKeysCore.bundle/Contents/Resources" / (language + ".lproj/Localizable.strings")
        if not resource.is_file():
            raise SystemExit("Missing localization: " + language)
    if not (app / "Contents/Resources/DockKeys.icns").is_file():
        raise SystemExit("Missing app icon.")
    output = ROOT / ".build/beta"
    output.mkdir(parents=True, exist_ok=True)
    name = f"DockKeys-{info['CFBundleShortVersionString']}-build{info['CFBundleVersion']}-internal-arm64-{commit[:7]}"
    archive = output / (name + ".zip")
    if archive.exists():
        raise SystemExit("Archive already exists; preserve it or remove it explicitly before rebuilding.")
    with tempfile.TemporaryDirectory(dir=output) as temp:
        stage = pathlib.Path(temp) / name
        stage.mkdir()
        shutil.copytree(app, stage / "DockKeys.app", symlinks=True)
        for source, destination in [("install.zh-Hans.md", "README.zh-Hans.md"), ("install.en.md", "README.en.md"), ("test-matrix.md", "TESTING.md")]:
            shutil.copy2(ROOT / "docs/beta" / source, stage / destination)
        metadata = {
            "version": info["CFBundleShortVersionString"], "build": info["CFBundleVersion"],
            "sourceCommit": commit, "bundleIdentifier": info["CFBundleIdentifier"],
            "architecture": "arm64", "minimumOSDeclared": info["LSMinimumSystemVersion"],
            "runtimeVerifiedOS": "27.2", "channel": "internal-beta",
            "signing": "ad-hoc", "notarized": False, "readyForPublicDistribution": False,
            "buildConfiguration": "release", "hostOS": run("sw_vers", "-productVersion"),
            "toolchain": run("swift", "--version"),
            "executableSHA256": hashlib.sha256(binary.read_bytes()).hexdigest(),
        }
        (stage / "manifest.json").write_text(json.dumps(metadata, ensure_ascii=False, indent=2) + "\n")
        try:
            run("ditto", "-c", "-k", "--sequesterRsrc", "--keepParent", str(stage), str(archive))
            extracted = pathlib.Path(temp) / "roundtrip"
            run("ditto", "-x", "-k", str(archive), str(extracted))
            restored = extracted / name / "DockKeys.app"
            run("codesign", "--verify", "--deep", "--strict", str(restored))
            if hashlib.sha256((restored / "Contents/MacOS/DockKeys").read_bytes()).hexdigest() != metadata["executableSHA256"]:
                raise RuntimeError("Archive roundtrip changed executable.")
            if run("git", "status", "--porcelain") or run("git", "rev-parse", "HEAD") != commit:
                raise RuntimeError("Source changed while packaging.")
        except Exception:
            archive.unlink(missing_ok=True)
            raise
    digest = hashlib.sha256(archive.read_bytes()).hexdigest()
    archive.with_suffix(".zip.sha256").write_text(digest + "  " + archive.name + "\n")
    print(archive)
    print("Internal ad-hoc artifact only: Developer ID signing and notarization are still required for normal external distribution.")


if __name__ == "__main__":
    main()
