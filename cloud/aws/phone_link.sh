#!/usr/bin/env bash
# Print the one-tap setup link for the phone: AWS pairing + power switch.
# Turn it into a QR code on the PC and scan it with the iPhone camera.
# Run on the server: sudo bash /srv/capswriter/app/cloud/aws/phone_link.sh
set -euo pipefail
NAME=$(tailscale status --json | python3 -c 'import json,sys; print(json.load(sys.stdin)["Self"]["DNSName"].rstrip("."))')
python3 - "$NAME" <<'PY'
import json, sys, urllib.parse
from pathlib import Path
power = json.loads(Path('/root/saykey-power.json').read_text())
query = urllib.parse.urlencode({'address': 'https://' + sys.argv[1],
    'token': Path('/srv/capswriter/private/bridge-token.txt').read_text().strip(),
    'power_url': power['url'], 'power_token': power['token']})
print('capswriterlab://pair?' + query)
PY
