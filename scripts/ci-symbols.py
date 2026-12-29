import base64
import hashlib
import json
import os
import re
import subprocess
import tempfile
from pathlib import Path


ORG = "dimasike"


def validate_token(token):
    try:
        prefix, encoded, secret = token.split("_")
        payload = json.loads(base64.b64decode(encoded, validate=True))
    except ValueError:
        raise SystemExit("Expected a Sentry organization token.") from None
    if (prefix != "sntrys" or not secret or not isinstance(payload, dict) or payload.get("org") != ORG or
            str(payload.get("url")).rstrip("/") not in {"https://sentry.io", "https://de.sentry.io",
                                                        "https://dimasike.sentry.io"}):
        raise SystemExit("Expected a Sentry token for the Dimasike organization.")


def binary_uuid(path):
    output = subprocess.check_output(["xcrun", "dwarfdump", "--uuid", path], text=True)
    match = re.fullmatch(r"UUID: ([0-9A-Fa-f-]{36}) \(arm64\) .+\n?", output)
    if not match:
        raise SystemExit(f"Expected a single arm64 UUID for {path.name}.")
    return match[1]


def symbols(archive):
    app = archive / "Products/Applications/Moji Moji.app"
    framework = app / "Contents/Frameworks/AccessibilitySupport.framework"
    files = []
    for binary, bundle in ((app / "Contents/MacOS/MojiMoji", app),
                           (framework / "AccessibilitySupport", framework)):
        dwarf = archive / "dSYMs" / (bundle.name + ".dSYM") / "Contents/Resources/DWARF" / binary.name
        if not dwarf.is_file() or dwarf.resolve() != dwarf or binary_uuid(binary) != binary_uuid(dwarf):
            raise SystemExit(f"Missing or mismatched release symbols for {bundle.name}.")
        files.append(dwarf)
    return files


def upload(files, token):
    with tempfile.TemporaryDirectory() as directory:
        cli = Path(directory) / "sentry-cli"
        release = json.loads(subprocess.check_output(["gh", "api", "repos/getsentry/sentry-cli/releases/latest"]))
        asset, = [item for item in release["assets"] if item["name"] == "sentry-cli-Darwin-arm64"]
        subprocess.run(["curl", "-fsSL", "--retry", "3", "--proto", "=https", "--proto-redir", "=https",
                        asset["browser_download_url"], "-o", cli], check=True)
        if "sha256:" + hashlib.sha256(cli.read_bytes()).hexdigest() != asset["digest"]:
            raise SystemExit("Unexpected Sentry CLI checksum.")
        cli.chmod(0o700)
        for file in files:
            uuid = binary_uuid(file).lower()
            result = subprocess.run(
                [cli, "debug-files", "upload", "--org", ORG, "--project", "moji-moji", "--type", "dsym",
                 "--id", uuid, "--no-sources", "--wait", file],
                cwd=directory, text=True, capture_output=True,
                env={"HOME": directory, "PATH": os.environ["PATH"], "SENTRY_AUTH_TOKEN": token,
                     "SENTRY_DISABLE_UPDATE_CHECK": "1"})
            lines = {line.strip() for line in result.stdout.splitlines()}
            accepted = any(line.startswith(f"OK {uuid} ") for line in lines)
            existing = "> Nothing to upload, all files are on the server" in lines
            if result.returncode or "> Found 1 debug information file" not in lines or not (accepted or existing):
                raise SystemExit(f"Sentry did not confirm {file.name} symbols for {uuid}.")


def main():
    token = os.environ.pop("SENTRY_AUTH_TOKEN", "")
    if not token:
        return
    if not (os.environ["GITHUB_EVENT_NAME"] == "workflow_dispatch" and
            os.environ["GITHUB_REPOSITORY"] == "DimaMishchenko/moji-moji" and
            os.environ["GITHUB_REF"] == "refs/heads/main" and
            os.environ["RUNNER_ENVIRONMENT"] == "github-hosted"):
        raise SystemExit("Only upload symbols for a manual release on main.")
    validate_token(token)
    archive = Path(os.environ["RUNNER_TEMP"]).resolve() / "MojiMoji.xcarchive"
    upload(symbols(archive), token)
    with open(os.environ["GITHUB_OUTPUT"], "a") as output:
        print("uploaded=true", file=output)


if __name__ == "__main__":
    main()
