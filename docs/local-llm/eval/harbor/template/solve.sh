#!/bin/bash
# Oracle: apply the real commit's diff.
set -euo pipefail
cd /app
git apply /solution/ref.patch
