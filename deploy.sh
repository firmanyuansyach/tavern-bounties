#!/usr/bin/env bash
# Tavern Bounties — deploy runbook for the Onyx testnet (Gnome Tavern Hackathon).
#
# DO NOT RUN until `gno test` is green AND gnomod.toml points at the real
# deployer address (see README.md "Module path placeholder"). A realm
# cannot be redeployed at the same path, so this script simulates first
# and asks for confirmation before broadcasting.
#
# Usage:
#   ./deploy.sh <gnokey-name> [gas-wanted]
# Example:
#   ./deploy.sh tavern-dev
#
# Prerequisites:
#   - gno toolchain v1.8.1 in PATH (~/.gno/bin)
#   - deployer key exists:  gnokey add <name>   (testnet-only key)
#   - deployer funded:      https://faucet.gno.land (hCaptcha, one time)
#   - gnomod.toml module = "gno.land/r/<g1-deployer>/tavernbounties"
set -euo pipefail

KEY="${1:-}"
GAS_WANTED="${2:-5000000}"
CHAINID="onyx-1"
REMOTE="https://rpc.onyx.testnets.gno.land:443"

if [ -z "$KEY" ]; then
	echo "usage: $0 <gnokey-name> [gas-wanted]" >&2
	exit 1
fi

export PATH="$HOME/.gno/bin:$PATH"

# Resolve the deployer address and the module path from gnomod.toml.
DEPLOYER="$(gnokey list --json 2>/dev/null | python3 -c "import json,sys; print([k['address'] for k in json.load(sys.stdin) if k['name']=='$KEY'][0])" 2>/dev/null || true)"
if [ -z "$DEPLOYER" ]; then
	echo "key '$KEY' not found. Create it first: gnokey add $KEY" >&2
	exit 1
fi
PKGPATH="$(grep '^module' gnomod.toml | cut -d'"' -f2)"
echo "deployer: $DEPLOYER"
echo "pkgpath:  $PKGPATH"
echo "chain:    $CHAINID ($REMOTE)"
case "$PKGPATH" in
	*/dev/*)
		echo "ERROR: gnomod.toml still uses the local-test path (dev)." >&2
		echo "Update module to gno.land/r/$DEPLOYER/tavernbounties and re-run gno test first." >&2
		exit 1
		;;
esac

# 1. Sanity: tests must be green.
echo "=== 1. gno test ==="
GNOROOT="${GNOROOT:-$HOME/gno-src}" gno test .

# 2. Simulate the deploy to measure gas (fee must be in ugnot).
echo "=== 2. simulate addpkg ==="
SIM_OUT="$(gnokey maketx addpkg \
	-pkgpath "$PKGPATH" \
	-pkgdir . \
	-gas-fee 1ugnot \
	-gas-wanted "$GAS_WANTED" \
	-chainid "$CHAINID" \
	-remote "$REMOTE" \
	-simulate only \
	"$KEY" 2>&1)"
echo "$SIM_OUT"
GAS_USED="$(echo "$SIM_OUT" | grep -oE 'gas_used[^0-9]*[0-9]+' | grep -oE '[0-9]+' | head -1 || true)"
echo "simulated gas used: ${GAS_USED:-unknown}"

# 3. Broadcast (fee: 1 ugnot per 1000 gas floor + storage deposit 100 ugnot/byte).
read -r -p "Broadcast the deploy? [y/N] " ans
case "$ans" in
	y|Y)
		;;
	*)
		echo "aborted; nothing was broadcast."
		exit 0
		;;
esac
echo "=== 3. broadcast addpkg ==="
gnokey maketx addpkg \
	-pkgpath "$PKGPATH" \
	-pkgdir . \
	-gas-fee 1ugnot \
	-gas-wanted "$GAS_WANTED" \
	-chainid "$CHAINID" \
	-remote "$REMOTE" \
	"$KEY"

echo "=== 4. smoke test (read-only) ==="
echo "board: https://latest.testnets.gno.land/r/$DEPLOYER/tavernbounties"
gnokey query --remote "$REMOTE" "auth/accounts/$DEPLOYER" 2>&1 | head -5 || true
echo "Done. Verify the realm renders at the board URL above, then record"
echo "the live link + this deploy tx in the README and the DoraHacks Build."
