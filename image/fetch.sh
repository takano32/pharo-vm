#!/bin/bash
# A released Pharo 15 image as <dir>/Pharo.image
set -eu
mkdir -p "$1"; cd "$1"
curl -fsSL -o i.zip https://files.pharo.org/image/150/Pharo15.0-SNAPSHOT.build.394.sha.4c4afc94b6.arch.64bit.zip
unzip -q i.zip; rm i.zip; mv *.image Pharo.image; mv *.changes Pharo.changes
