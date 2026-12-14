# Sourced by build-app.sh (and scripts/test-signing.sh). Picks the code signing identity:
#   1. $CLAUDE_ISLAND_SIGN_ID if set (a certificate SHA-1 or name; "-" = ad-hoc)
#   2. CLAUDE_ISLAND_SIGN_ID=... in scripts/local.env (gitignored; your own development identity)
#   3. "-" (ad-hoc), what a fresh clone and every public release use
# Public builds (CLAUDE_ISLAND_PUBLIC=1) are always ad-hoc: a developer identity's certificate name
# can contain personal data and must never ship.
claude_island_sign_id() {
  if [ "${CLAUDE_ISLAND_PUBLIC:-0}" = "1" ]; then echo "-"; return 0; fi
  if [ -n "${CLAUDE_ISLAND_SIGN_ID:-}" ]; then echo "$CLAUDE_ISLAND_SIGN_ID"; return 0; fi
  _ci_env="${CLAUDE_ISLAND_LOCAL_ENV:-${ROOT:-.}/scripts/local.env}"
  if [ -f "$_ci_env" ]; then
    _ci_v=$(sed -n 's/^[[:space:]]*\(export[[:space:]]*\)\{0,1\}CLAUDE_ISLAND_SIGN_ID[[:space:]]*=[[:space:]]*//p' "$_ci_env" \
      | tail -n 1 | tr -d "\"'\r" | sed 's/[[:space:]]*$//')
    if [ -n "$_ci_v" ]; then echo "$_ci_v"; return 0; fi
  fi
  echo "-"
}
