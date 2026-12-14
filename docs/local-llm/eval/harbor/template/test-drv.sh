#!/bin/bash
# drv grader (same rule as grade.sh): every output in expect.txt evaluates to
# the expected drvPath, or to one that drv-equiv.py finds equivalent.
# Writes reward.txt (1 or 0), detail.txt and changes.patch to /logs/verifier.
set -uo pipefail
V=/logs/verifier
mkdir -p "$V"
cd /app || { echo 0 > "$V/reward.txt"; echo "no /app" > "$V/detail.txt"; exit 0; }

git add -A
git diff --cached > "$V/changes.patch"
if [ ! -s "$V/changes.patch" ]; then
  echo 0 > "$V/reward.txt"; echo "no patch" > "$V/detail.txt"; exit 0
fi

declare -A attr=(
  [desktop]=nixosConfigurations.desktop.config.system.build.toplevel.drvPath
  [thinkpad]=nixosConfigurations.thinkpad.config.system.build.toplevel.drvPath
  [home]=homeConfigurations.krapp.activationPackage.drvPath
)
n=0; ok=0; why=()
while read -r name want; do
  n=$((n + 1))
  if ! got=$(nix eval --raw "git+file:///app#${attr[$name]}" 2> "$V/eval-$name.log"); then
    why+=("$name: does not evaluate"); continue
  fi
  if [ "$got" = "$want" ]; then ok=$((ok + 1)); why+=("$name: same"); continue; fi
  if [ ! -e "$want" ]; then why+=("$name: expected drv not in store"); continue; fi
  e=$(python3 /tests/drv-equiv.py "$want" "$got" 2>> "$V/eval-$name.log")
  if [ "$(jq -r '.equiv // false' <<< "$e" 2> /dev/null)" = true ]; then
    ok=$((ok + 1)); why+=("$name: equivalent ($(jq -r '.notes | join(", ")' <<< "$e"))")
  else
    why+=("$name: differs ($(jq -r '.why // "?"' <<< "$e" 2> /dev/null))")
  fi
done < /tests/expect.txt

printf '%s\n' "${why[@]}" > "$V/detail.txt"
if [ "$n" -gt 0 ] && [ "$ok" -eq "$n" ]; then echo 1 > "$V/reward.txt"; else echo 0 > "$V/reward.txt"; fi
