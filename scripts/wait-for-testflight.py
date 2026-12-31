"""Read the state of the uploaded build without changing TestFlight groups or settings."""

import base64
import json
import os
from pathlib import Path
import subprocess
import sys
import time
from urllib.error import HTTPError, URLError
from urllib.parse import urlencode
from urllib.request import Request, urlopen


def base64url(data):
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def sign_jwt(key_id, issuer_id):
    key = Path.home() / ".appstoreconnect" / "private_keys" / f"AuthKey_{key_id}.p8"
    now = int(time.time())
    header = base64url(json.dumps({"alg": "ES256", "kid": key_id, "typ": "JWT"}).encode())
    claims = base64url(json.dumps({"iss": issuer_id, "iat": now - 30, "exp": now + 300, "aud": "appstoreconnect-v1"}).encode())
    payload = f"{header}.{claims}"
    der = subprocess.run(["openssl", "dgst", "-sha256", "-sign", str(key)], input=payload.encode(), capture_output=True, check=True).stdout
    # ES256 JWTs use a 64-byte r || s signature. The OpenSSL result is a DER sequence of two integers.
    if len(der) < 8 or der[0] != 0x30 or der[1] != len(der) - 2:
        raise ValueError("The App Store Connect key did not produce an ECDSA signature.")
    index, output = 2, bytearray()
    for _ in range(2):
        if der[index] != 2:
            raise ValueError("Invalid ECDSA signature integer.")
        size = der[index + 1]
        output.extend(int.from_bytes(der[index + 2:index + 2 + size], "big").to_bytes(32, "big"))
        index += 2 + size
    return f"{payload}.{base64url(output)}"


def request(path, params=None):
    token = sign_jwt(os.environ["ASC_KEY_ID"], os.environ["ASC_ISSUER_ID"])
    query = "?" + urlencode(params) if params else ""
    request = Request("https://api.appstoreconnect.apple.com/v1/" + path + query,
                      headers={"Authorization": "Bearer " + token, "Accept": "application/json"})
    with urlopen(request, timeout=25) as response:
        return json.load(response)


def wait(app, marketing, build):
    limit = time.monotonic() + int(os.environ.get("ASC_PROCESSING_TIMEOUT_SECONDS", "1800"))
    auth_retries = 2
    while time.monotonic() < limit:
        try:
            response = request("builds", {"filter[app]": app, "filter[version]": build,
                                          "include": "preReleaseVersion", "limit": 20})
            versions = {item["id"]: item["attributes"] for item in response.get("included", [])
                        if item["type"] == "preReleaseVersions"}
            for item in response["data"]:
                relation = item.get("relationships", {}).get("preReleaseVersion", {}).get("data") or {}
                train = versions.get(relation.get("id"), {})
                if train.get("version") != marketing or train.get("platform") != "IOS":
                    continue
                state = item["attributes"]["processingState"]
                print(f"App Store Connect {marketing} ({build}) — {state}", flush=True)
                if state in {"FAILED", "INVALID"}:
                    raise SystemExit("Apple rejected this build during processing. Review App Store Connect and the delivery email.")
                if state == "VALID":
                    try:
                        detail = request(f"builds/{item['id']}/buildBetaDetail")["data"]["attributes"]
                        print("TestFlight internal state:", detail.get("internalBuildState", "unknown"), flush=True)
                        print("TestFlight external state:", detail.get("externalBuildState", "unknown"), flush=True)
                        groups = request(f"builds/{item['id']}/betaGroups", {"limit": 200})["data"]
                        print("TestFlight groups assigned to this build:", len(groups), flush=True)
                    except (HTTPError, URLError, TimeoutError, KeyError) as error:
                        print(f"::warning::Apple accepted the build but its beta group details could not be queried ({error}).")
                    return True
            else:
                print(f"Waiting for the Apple processing record for {marketing} ({build}).", flush=True)
        except HTTPError as error:
            if error.code == 401 and auth_retries:
                auth_retries -= 1
                print("Retrying App Store Connect with a fresh token.", flush=True)
                time.sleep(10)
                continue
            if error.code in {401, 403, 404}:
                print(f"::warning::Upload succeeded but this API key could not confirm build processing (HTTP {error.code}).", flush=True)
                return
            if error.code != 429 and error.code < 500:
                print(f"::warning::Upload succeeded but the processing request was rejected (HTTP {error.code}).", flush=True)
                return
            print(f"App Store Connect returned HTTP {error.code}; retrying.", flush=True)
        except (URLError, TimeoutError) as error:
            print(f"App Store Connect unavailable ({error}); retrying.", flush=True)
        time.sleep(30)
    print(f"::warning::Apple received {marketing} ({build}), but processing was still pending at the end of the wait.", flush=True)


if __name__ == "__main__":
    if not wait(*sys.argv[1:4]) and "--require-valid" in sys.argv[4:]:
        raise SystemExit("Could not confirm a valid build in App Store Connect.")
