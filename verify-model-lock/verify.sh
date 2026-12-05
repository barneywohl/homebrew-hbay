#!/usr/bin/env bash
set -euo pipefail
umask 077

if [[ "$(uname -s)-$(uname -m)" != Linux-x86_64 ]]; then
  echo "This action requires an x86-64 Linux runner." >&2
  exit 2
fi

version=0.2.12
release=https://github.com/barneywohl/homebrew-hbay/releases/download/hbay-0.2.12-native-812978e42-20261201
manifest_sha=567b0f10e28f23dfcc20fc9886df0a6e57681de4fa28140e9ea741fa7907d7b7
archive=hbay-linux-x86_64.tar.gz
scratch=$(mktemp -d "${RUNNER_TEMP:?}/hbay-lock.XXXXXXXX")
trap 'rm -- "$scratch"/{SHA256SUMS,SHA256SUMS.sig,hbay-linux-x86_64.tar.gz,hbay} 2>/dev/null || true; rmdir -- "$scratch"' EXIT
test -f "$HBAY_LOCK"
test -f "$HBAY_PUBLISHER_KEYS"

https=(curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' --max-time 90)
"${https[@]}" --max-filesize 65536 "$release/SHA256SUMS" -o "$scratch/SHA256SUMS"
"${https[@]}" --max-filesize 64 "$release/SHA256SUMS.sig" -o "$scratch/SHA256SUMS.sig"
printf '%s  %s\n' "$manifest_sha" "$scratch/SHA256SUMS" | sha256sum -c -
openssl pkeyutl -verify -pubin -inkey "$GITHUB_ACTION_PATH/release-key.pem" -rawin \
  -in "$scratch/SHA256SUMS" -sigfile "$scratch/SHA256SUMS.sig"

"${https[@]}" --max-filesize 30000000 "$release/$archive" -o "$scratch/$archive"
(cd "$scratch"; awk -v archive="$archive" '$2 == archive' SHA256SUMS | sha256sum -c --strict -)
tar -xOzf "$scratch/$archive" hbay > "$scratch/hbay"
chmod 0700 "$scratch/hbay"
"$scratch/hbay" about --json | jq -e --arg version "$version" '.packageVersion == $version'
# Action inputs are positional arguments, never interpolated into shell code.
unset HUGGING_BAY_BASE_URL HBAY_BASE_URL
"$scratch/hbay" fetch "$HBAY_LOCK" --dir "$HBAY_MODEL_DIR" --keys "$HBAY_PUBLISHER_KEYS"
"$scratch/hbay" verify --lock "$HBAY_LOCK" --dir "$HBAY_MODEL_DIR" --keys "$HBAY_PUBLISHER_KEYS"
