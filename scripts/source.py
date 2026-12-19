import hashlib
import json
import pathlib
import re
import sys
from datetime import datetime, timezone

repo, version = sys.argv[1:]
if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
    raise SystemExit("Invalid version")
ipa = pathlib.Path("dist/GemmaPocket.ipa")
digest = hashlib.sha256(ipa.read_bytes()).hexdigest()
base = f"https://github.com/{repo}/releases/download/v{version}"
source = {
    "name": "Gemma Pocket",
    "identifier": "com.gokis2.gemmapocket.source",
    "sourceURL": f"https://github.com/{repo}/releases/latest/download/source.json",
    "apps": [{
        "name": "Gemma Pocket",
        "bundleIdentifier": "com.gokis2.gemmapocket",
        "developerName": "Gemma Pocket",
        "subtitle": "Your private AI, on iPhone",
        "localizedDescription": "Native chat client for a private LM Studio server. Requires your own HTTPS server and API token. Unsigned IPA; a compatible sideloading tool must sign it.",
        "iconURL": f"{base}/icon.png",
        "tintColor": "218F79",
        "versions": [{
            "version": version,
            "date": datetime.now(timezone.utc).isoformat(timespec="seconds"),
            "downloadURL": f"{base}/GemmaPocket.ipa",
            "size": ipa.stat().st_size,
            "minOSVersion": "17.0",
            "sha256": digest,
            "localizedDescription": "Build verified by GitHub Actions; device installation not tested."
        }],
        "appPermissions": {"entitlements": [], "privacy": {"NSLocalNetworkUsageDescription": "Connect to your private LM Studio server."}}
    }],
    "news": []
}
pathlib.Path("dist/source.json").write_text(json.dumps(source, indent=2) + "\n", encoding="utf-8")
pathlib.Path("dist/SHA256SUMS.txt").write_text(f"{digest}  GemmaPocket.ipa\n", encoding="utf-8")
