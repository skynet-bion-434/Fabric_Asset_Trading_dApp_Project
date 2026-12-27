#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1
[ -f "$HOME/.nvm/nvm.sh" ] && source "$HOME/.nvm/nvm.sh"
set -e
unset FABRIC_NETWORK_DIR FABRIC_CHANNEL TRADING_RUNTIME
export FABRIC_SAMPLES="${FABRIC_SAMPLES:-$HOME/fabric-lab/fabric-samples}"
for c in git curl jq node npm docker; do command -v $c >/dev/null || { echo "missing: $c"; exit 1; }; done
node -e 'const [a,b]=process.versions.node.split(".").map(Number);process.exit(a>22||(a==22&&b>=12)?0:1)' || { echo "need node 22.12+"; exit 1; }
docker info >/dev/null 2>&1 || { echo "docker not running or no permission"; exit 1; }
[ -x "$FABRIC_SAMPLES/bin/peer" ] || { echo "fabric samples not found at $FABRIC_SAMPLES"; exit 1; }
npm ci
npm run network
npm run deploy
npm run auditor:join
node server/auditor.js &
trap "kill $! 2>/dev/null" EXIT
npm start
