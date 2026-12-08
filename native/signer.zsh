#!/bin/zsh -f
set -euo pipefail
cd "${0:A:h:h}"
[[ $(uname -m) == arm64 ]] || { echo "本机签名工具需要 Apple 芯片" >&2; exit 1; }
mkdir -p .build
stage=$(mktemp -d .build/signer.XXXXXXXX)
trap 'rm -rf -- "$stage"' EXIT
asset=apple-codesign-0.29.0-aarch64-apple-darwin
/usr/bin/curl -fLsS --retry 3 --max-time 90 --proto '=https' --proto-redir '=https' \
    "https://github.com/indygreg/apple-platform-rs/releases/download/apple-codesign%2F0.29.0/$asset.tar.gz" -o "$stage/archive"
echo "d1a532150adaf90048260d76359261aa716abafc45c53c5dc18845029184334a  $stage/archive" | /usr/bin/shasum -a 256 -c -
/usr/bin/tar -xzf "$stage/archive" -C "$stage" --strip-components 1 "$asset/rcodesign"
mv -n "$stage/rcodesign" .build/rcodesign
