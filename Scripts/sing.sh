#!/bin/bash
set -euo pipefail
mkdir -p build/sing
cd build/sing
name=HTDemucs_SourceSeparation_F32
curl -fsSL --retry 3 "https://github.com/john-rocky/CoreML-Models/releases/download/demucs-v1/$name.mlpackage.zip" -o model.zip
echo 'f87aea86519c17674587d1356c3c636bbbcb72f85421411330967bb6f58468d8  model.zip' | shasum -a 256 -c -
unzip -oq model.zip
xcrun coremlcompiler compile "creative_apps/DemucsDemo/DemucsDemo/$name.mlpackage" .
ditto "$name.mlmodelc" Sing.mlmodelc
xcrun swiftc -O -target "$(uname -m)-apple-macosx15.0" ../../RixxMusic/Sing*.swift ../../RixxMusic/Equalizer.swift ../../Scripts/SingCheck.swift -o check-sing
./check-sing
