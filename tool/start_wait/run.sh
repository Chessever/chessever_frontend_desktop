#!/bin/bash
# run.sh <browser>: start-up wait before and after, then stored data across a deploy. Builds: old, b198, b199.
K=$1; node onlygstatic.mjs & X=$!; sleep 0.5; P=8800
for D in 0 50 150; do for M in "old old" "b198 built"; do set -- $M; P=$((P+1)); node serve.mjs $P $1 $2 $D & S=$!; sleep 0.7; echo "== $K, line of $D ms, $1"; timeout 45 node visits.mjs $P $K 5 2>&1 | cut -c1-240; kill $S; done; done
P=$((P+1)); AGE=9 FORGET=1 node serve.mjs $P b198 built 20 & S=$!; sleep 0.7; echo "== $K, stored data across a deploy"; AGE=9 timeout 90 node day.mjs $P $K 2>&1 | cut -c1-300; kill $S $X
