#!/bin/sh
# Unit tests for the signing identity choice (scripts/signing.sh) and the public-tree privacy rule:
# no certificate hash anywhere in tracked files. No keychain access, no build.
set -u
cd "$(dirname "$0")/.."
ROOT=$(pwd)
. scripts/signing.sh
T=$(mktemp -d "${TMPDIR:-/tmp}/island-signtest.XXXXXX")
fail=0
ok()  { echo "  ok   $1"; }
bad() { echo "  FAIL $1"; fail=1; }
pick() { (unset CLAUDE_ISLAND_SIGN_ID CLAUDE_ISLAND_PUBLIC; eval "$1"; CLAUDE_ISLAND_LOCAL_ENV="$2" claude_island_sign_id); }
expect() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '$2', want '$3'"; }

echo "signing identity selection"
expect "no env, no local file -> ad-hoc" "$(pick : "$T/none.env")" "-"
printf 'CLAUDE_ISLAND_SIGN_ID=ABC123\n' > "$T/a.env"
expect "local file" "$(pick : "$T/a.env")" "ABC123"
printf '# comment\nexport CLAUDE_ISLAND_SIGN_ID="Apple Development"\r\n' > "$T/b.env"
expect "local file: export, quotes, CRLF, name with spaces" "$(pick : "$T/b.env")" "Apple Development"
printf 'CLAUDE_ISLAND_SIGN_ID=OLD\nCLAUDE_ISLAND_SIGN_ID=NEW\n' > "$T/c.env"
expect "local file: last line wins" "$(pick : "$T/c.env")" "NEW"
printf 'OTHER=1\n' > "$T/d.env"
expect "local file without the key -> ad-hoc" "$(pick : "$T/d.env")" "-"
expect "env beats local file" "$(pick 'CLAUDE_ISLAND_SIGN_ID=ENVID' "$T/a.env")" "ENVID"
expect "env '-' forces ad-hoc" "$(pick 'CLAUDE_ISLAND_SIGN_ID=-' "$T/a.env")" "-"
expect "public build is always ad-hoc (local file)" "$(pick 'CLAUDE_ISLAND_PUBLIC=1' "$T/a.env")" "-"
expect "public build is always ad-hoc (env)" "$(pick 'CLAUDE_ISLAND_PUBLIC=1; CLAUDE_ISLAND_SIGN_ID=ENVID' "$T/a.env")" "-"

echo "privacy"
git check-ignore -q scripts/local.env && ok "scripts/local.env is gitignored" || bad "scripts/local.env is NOT ignored"
if git ls-files -z | xargs -0 grep -IlE '\b[0-9A-F]{40}\b' 2>/dev/null | grep -v '^Package.resolved$' | grep -q .; then
  bad "a 40-hex (certificate SHA-1 like) string in tracked files: $(git ls-files -z | xargs -0 grep -IlE '\b[0-9A-F]{40}\b' | tr '\n' ' ')"
else ok "no certificate hashes in tracked files"; fi
rm -rf "$T"
[ $fail = 0 ] && echo PASS || echo FAILED
exit $fail
