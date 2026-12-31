#!/bin/sh
# Run the logic tests in the BrightScript simulator.
cd "$(dirname "$0")/.." || exit 1
root=$PWD
export PYTHONUTF8=1
python3 tests/make_fixtures.py || exit 1
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/app"
cp -r app/source app/data app/manifest "$work/app"
cp tests/tests.brs "$work/app/source/main.brs"
(cd "$work/app" && python3 -m zipfile -c ../app.zip *)
(cd tests && python3 -m zipfile -c "$work/usb.zip" fixtures dlna usb mkv) # keeps Unicode names
out=$("$root/node_modules/.bin/brs-cli" -x "$work/usb.zip" "$work/app.zip" 2>&1)
echo "$out" | grep -vE 'Network Gateway|spawnSync'
echo "$out" | grep -qE 'RESULT passed= *[0-9]+ *failed= *0'
