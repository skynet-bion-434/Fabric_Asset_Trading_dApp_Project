#!/usr/bin/env bash
cd "$(dirname "$0")" || exit 1
[ -f "$HOME/.nvm/nvm.sh" ] && source "$HOME/.nvm/nvm.sh"
set -eo pipefail
unset FABRIC_NETWORK_DIR FABRIC_CHANNEL TRADING_RUNTIME DOCKER_HOST
export FABRIC_SAMPLES="${FABRIC_SAMPLES:-$HOME/fabric-lab/fabric-samples}"
rev=5789681b4f4d24e58fa40f19a69f5496892374b6
names="peer0.org1.example.com peer0.org2.example.com peer0.org3.example.com orderer.example.com couchdb0 couchdb1 couchdb4 ca_org1 ca_org2 ca_org3 ca_orderer"
die(){ echo "$*"; exit 1; }

for c in git curl jq docker; do command -v $c >/dev/null || die "missing $c, run: sudo apt install -y git curl jq docker.io docker-compose-v2"; done
docker info >/dev/null 2>&1 || die 'docker not reachable, run: sudo systemctl enable --now docker && sudo usermod -aG docker "$USER" && newgrp docker'
docker compose version >/dev/null 2>&1 || die "missing compose, run: sudo apt install -y docker-compose-v2"

node_ok(){ command -v node >/dev/null && node -e 'const [a,b]=process.versions.node.split(".").map(Number);process.exit(a>22||(a==22&&b>=12)?0:1)'; }
if ! node_ok; then
  [ -d "$HOME/.nvm" ] || git clone --branch v0.40.3 --depth 1 https://github.com/nvm-sh/nvm.git "$HOME/.nvm"
  set +e; source "$HOME/.nvm/nvm.sh"; nvm install 22; nvm use 22; set -e
  node_ok || die "could not get node 22"
fi

if [ ! -x "$FABRIC_SAMPLES/bin/peer" ] || [ ! -x "$FABRIC_SAMPLES/bin/fabric-ca-client" ]; then
  [ -e "$FABRIC_SAMPLES" ] && export FABRIC_SAMPLES="$HOME/fabric-lab-new/fabric-samples"
  if [ ! -x "$FABRIC_SAMPLES/bin/peer" ]; then
    mkdir -p "$(dirname "$FABRIC_SAMPLES")"
    (cd "$(dirname "$FABRIC_SAMPLES")"
    curl -fL https://raw.githubusercontent.com/hyperledger/fabric/f1f5e006a6301b5c98611b24a7ec4aeeda6c283a/scripts/install-fabric.sh -o install-fabric.sh
    bash install-fabric.sh --fabric-version 2.5.16 --ca-version 1.5.15 samples binary docker
    git -C fabric-samples checkout --detach $rev)
  fi
fi
git -C "$FABRIC_SAMPLES" cat-file -e "$rev:test-network/network.sh" 2>/dev/null || git -C "$FABRIC_SAMPLES" fetch https://github.com/hyperledger/fabric-samples.git $rev

for p in 3101 3102 3103; do ! curl -s -o /dev/null --max-time 2 http://127.0.0.1:$p || die "port $p is busy, press Ctrl+C in the terminal running the old app"; done

owner(){ docker inspect -f '{{index .Config.Labels "com.docker.compose.project.working_dir"}}' "$1" 2>/dev/null || true; }
conflict(){
  for n in $names; do
    o=$(owner $n)
    if docker container inspect $n >/dev/null 2>&1 && [[ "$o" != "$PWD/.runtime/"* ]]; then return 0; fi
  done
  [ ! -f .runtime/test-network/network.sh ] && docker volume ls -q | grep -q '^bracassetlab_'
}
reset_network(){
  echo
  echo "An old Fabric network is in the way. Resetting DELETES its containers and trading ledger."
  echo "Make sure nobody else on this PC still needs it."
  read -rp "Type yes to reset: " a
  [ "$a" = yes ] || die "nothing deleted"
  for n in $names; do docker rm -f $n >/dev/null 2>&1 || true; done
  docker ps -aq --filter label=com.docker.compose.project=bracassetlab | xargs -r docker rm -f >/dev/null
  docker ps -aq --filter name=^/dev-peer | xargs -r docker rm -f >/dev/null
  docker volume ls -q | { grep '^bracassetlab_' || true; } | xargs -r docker volume rm >/dev/null
  docker network rm bracassetlab_test >/dev/null 2>&1 || true
  rm -rf .runtime 2>/dev/null || docker run --rm -v "$PWD:/w" --entrypoint rm couchdb:3.4.2 -rf /w/.runtime
}

if [ "$1" = --reset ]; then
  reset_network
elif conflict; then
  bash scripts/select-network.sh trading --apply || true
  if conflict; then reset_network; fi
fi

npm ci
npm run network
npm run deploy
npm run auditor:join
node server/auditor.js &
trap "kill $! 2>/dev/null || true" EXIT
npm start
