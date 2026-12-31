#!/bin/bash
set -euo pipefail
root=$PWD
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
cd "$tmp"
export GH_TOKEN=dummy VAULT=lirasemurai/dummy GITHUB_RUN_ID=1 GITHUB_RUN_ATTEMPT=1 GITHUB_SHA=test
export PATH="$tmp:$PATH"
cat > gh <<'MOCK'
#!/bin/bash
set -eu
case "$1" in
  api)
    if [[ "$2" == repos/lirasemurai/dummy ]]; then
      echo "$VISIBILITY"
    elif [[ "$2" == repos/lirasemurai/dummy/git/blobs/* ]]; then
      echo ZHVtbXkK
    else
      exit 1
    fi ;;
  release)
    test "$2" = create
    test "$3" = ios-1-1
    test "$4" = FF8-unsigned.ipa
    test "$5" = --repo
    test "$6" = lirasemurai/dummy
    touch delivered ;;
  *) exit 1 ;;
esac
MOCK
chmod +x gh
echo dummy > sample
zip -q FF8-unsigned.ipa sample
export VISIBILITY=public
if bash -x "$root/transfer.sh" deliver; then exit 1; fi
test ! -e delivered
export VISIBILITY=private
if bash -x "$root/transfer.sh" fetch; then exit 1; fi
grep -qx dummy private/SLUS_008.92
bash "$root/transfer.sh" deliver
test -f delivered
