#!/bin/bash
# Double-click in Finder to build & install Browser Picker.
cd "$(dirname "$0")"
bash ./build.sh
status=$?
echo
echo "Exit code: $status"
