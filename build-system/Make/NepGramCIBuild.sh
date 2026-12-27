#!/bin/bash
# Single source of truth for the NepGram CI build: used by both stages of the
# macos-26-intel checkpoint pipeline (checkpoint_build -> finish_build) so the
# bazel action keys match exactly and the disk cache written by stage 1 is
# hit by stage 2. Also used standalone when the build fits in one job.
set -euxo pipefail

SOURCE_DIR=/Users/Shared/telegram-ios
BAZEL_USER_ROOT=/private/var/tmp/_bazel_containerhost
CACHE_DIR=/Users/Shared/nepgram-bazel-cache

cd "$SOURCE_DIR"

BUILD_NUMBER_OFFSET="$(cat build_number_offset)"

export APP_VERSION=$(cat versions.json | python3 -c 'import json,sys;obj=json.load(sys.stdin);print(obj["app"]);')
export COMMIT_COUNT=$(git rev-list --count HEAD)
export COMMIT_COUNT="$(($COMMIT_COUNT+$BUILD_NUMBER_OFFSET))"
export BUILD_NUMBER="$COMMIT_COUNT"
echo "BUILD_NUMBER=$(echo $BUILD_NUMBER)" >> "$GITHUB_ENV"
echo "APP_VERSION=$(echo $APP_VERSION)" >> "$GITHUB_ENV"

python3 build-system/Make/ImportCertificates.py --path build-system/fake-codesigning/certs
# --overrideXcodeVersion is a Make.py top-level flag: it has to come before the `build`
# subcommand, otherwise argparse rejects it with "unrecognized arguments".
# --cacheDir is top-level as well and points bazel at the shared disk cache.
python3 -u build-system/Make/Make.py \
  --bazelUserRoot="$BAZEL_USER_ROOT" \
  --overrideXcodeVersion \
  --cacheDir="$CACHE_DIR" \
  build \
  --configurationPath="build-system/appstore-configuration.json" \
  --codesigningInformationPath=build-system/fake-codesigning \
  --configuration=release_arm64 \
  --buildNumber="$BUILD_NUMBER" \
  --outputBuildArtifactsPath=build/artifacts

# collect ipa (Make.py already placed Telegram.ipa here)
OUTPUT_PATH="build/artifacts"
mkdir -p "$OUTPUT_PATH"
if [ -f "$OUTPUT_PATH/Telegram.ipa" ]; then
  mv "$OUTPUT_PATH/Telegram.ipa" "$OUTPUT_PATH/NepGram.ipa"
elif [ -f "bazel-bin/Telegram/Telegram.ipa" ]; then
  cp "bazel-bin/Telegram/Telegram.ipa" "$OUTPUT_PATH/NepGram.ipa"
else
  echo "Telegram.ipa not found"; exit 1
fi
# Pillow may be missing on the runner; the script also falls back to sips.
python3 -m pip install --user --quiet pillow || true
python3 build-system/Make/PatchNepGramIPA.py "$OUTPUT_PATH/NepGram.ipa"
if [ -f "$OUTPUT_PATH/Telegram.DSYMs.zip" ]; then
  mv "$OUTPUT_PATH/Telegram.DSYMs.zip" "$OUTPUT_PATH/NepGram.DSYMs.zip"
fi
ls -la "$OUTPUT_PATH"
