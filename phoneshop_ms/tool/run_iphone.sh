#!/bin/bash
# Installs PS CG on the iPhone plugged into this Mac, pointed at the API on
# this Mac. Works when the Mac uses the iPhone's hotspot (Wi-Fi or USB): the
# Mac's address there changes between connections, so it is looked up each time.
#
#   tool/run_iphone.sh          release build: opens from the home screen on its own
#   tool/run_iphone.sh debug    debug build with hot reload (needs the cable plugged in)
set -euo pipefail
cd "$(dirname "$0")/.."
export LANG=en_US.UTF-8

# The Mac's address on the network it uses right now
iface=$(route -n get default 2>/dev/null | awk '/interface:/{print $2}')
ip=$(ipconfig getifaddr "$iface" 2>/dev/null || true)
if [ -z "$ip" ]; then
  echo "No network: turn on the iPhone's Personal Hotspot and connect the Mac to it." >&2
  exit 1
fi
api="http://$ip:8010"
echo "API: $api"

if ! curl -s -o /dev/null -m 3 "$api/api/products"; then
  echo "The API isn't answering on $api." >&2
  echo "Start it with: php ../phoneshop_api/artisan serve --host=0.0.0.0 --port=8010" >&2
  exit 1
fi

# The first plugged-in iPhone
device=$(flutter devices --machine 2>/dev/null \
  | python3 -c 'import json,sys; d=[x for x in json.load(sys.stdin) if x.get("targetPlatform")=="ios" and not x.get("emulator")]; print(d[0]["id"] if d else "")')
if [ -z "$device" ]; then
  echo "No iPhone found: plug it in, unlock it and tap Trust." >&2
  exit 1
fi

mode="--release"
[ "${1:-}" = "debug" ] && mode="--debug"
flutter run "$mode" -d "$device" --dart-define=API_HOST="$api"
