#!/bin/bash
# Lädt Apples CoreML-Version von Depth Anything V2 Small (F16, ca. 50 MB) nach Models/.
set -euo pipefail
cd "$(dirname "$0")/.."

NAME="DepthAnythingV2SmallF16.mlpackage"
BASE="https://huggingface.co/apple/coreml-depth-anything-v2-small/resolve/main/$NAME"
DEST="Models/$NAME"

mkdir -p "$DEST/Data/com.apple.CoreML/weights"
curl -fL --retry 3 -o "$DEST/Manifest.json" "$BASE/Manifest.json"
curl -fL --retry 3 -o "$DEST/Data/com.apple.CoreML/model.mlmodel" "$BASE/Data/com.apple.CoreML/model.mlmodel"
curl -fL --retry 3 -o "$DEST/Data/com.apple.CoreML/weights/weight.bin" "$BASE/Data/com.apple.CoreML/weights/weight.bin"
echo "Modell liegt in $DEST"
