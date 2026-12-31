#!/bin/bash
set -euo pipefail
umask 077
[[ -n "${GH_TOKEN:-}" ]] || exit 21
[[ -n "${VAULT:-}" ]] || exit 22
VAULT=$(printf '%s' "$VAULT" | tr -d '[:space:]')
VAULT=${VAULT#https://github.com/}
VAULT=${VAULT%/}
VAULT=${VAULT%.git}
[[ "$VAULT" =~ ^lirasemurai/[a-zA-Z0-9._-]+$ ]] || exit 23
visibility=$(gh api "repos/$VAULT" --jq .visibility) || exit 24
[[ "$visibility" == private ]] || exit 25
case "$1" in
  fetch)
    mkdir private
    blob=74484010f69639327eeeb149dca41b9f61c7737e
    gh api "repos/$VAULT/git/blobs/$blob" --jq .content > private/input.b64 || exit 26
    python3 -m base64 -d private/input.b64 > private/SLUS_008.92 || exit 28
    [[ "$(git hash-object private/SLUS_008.92)" == "$blob" ]] || exit 27
    ;;
  deliver)
    test -s FF8-unsigned.ipa
    unzip -tq FF8-unsigned.ipa
    tag="ios-$GITHUB_RUN_ID-$GITHUB_RUN_ATTEMPT"
    gh release create "$tag" FF8-unsigned.ipa --repo "$VAULT" --target lionheart-ios --title "Lionheart iOS $tag" --notes "Unsigned private device build from $GITHUB_SHA" --latest=false
    ;;
  *) exit 2 ;;
esac
