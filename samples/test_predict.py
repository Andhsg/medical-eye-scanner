"""
Send one image + a sensor profile to the AI server and print the diagnosis.

Usage (server must be running, see README):
    python samples/test_predict.py path/to/eye.jpg jaundice
    python samples/test_predict.py path/to/eye.jpg default_image_only --url http://localhost:8765/eye-api
"""
import argparse
import base64
import json
import sys
import urllib.request
from pathlib import Path

HERE = Path(__file__).resolve().parent


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("image", help="eye photo (jpg/png)")
    ap.add_argument("profile", nargs="?", default="default_image_only",
                    help="key from samples/sensor_readings.json")
    ap.add_argument("--url", default="http://localhost:8765/eye-api")
    a = ap.parse_args()

    profiles = json.loads((HERE / "sensor_readings.json").read_text(encoding="utf-8"))
    if a.profile not in profiles or a.profile.startswith("_"):
        print("Unknown profile. Choose one of:", [k for k in profiles if not k.startswith("_")])
        return 1

    body = json.dumps({
        "image_base64": base64.b64encode(Path(a.image).read_bytes()).decode(),
        "sensor_data": profiles[a.profile],
    }).encode()
    req = urllib.request.Request(f"{a.url}/predict", data=body,
                                 headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(req, timeout=60) as r:
        res = json.loads(r.read())

    if not res.get("isSuccess"):
        print("Server error:", res.get("errorMessage"))
        return 2
    names = ["anemia", "jaundice", "conjunctivitis", "normal"]
    print(f"Prediction : {res['prediction']}  ({res['confidence']*100:.1f}%)")
    for n, p in zip(names, res["probabilities"]):
        print(f"  {n:<15}{p*100:6.1f}%")
    if res["confidence"] < 0.85:
        print("=> Below the app's 85% threshold: the app shows 'inconclusive' and asks to retake the photo.")
    print(f"Inference  : {res['inferenceTimeMs']} ms")
    return 0


if __name__ == "__main__":
    sys.exit(main())
