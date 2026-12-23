#!/bin/bash
# Usage: ./run_regression.sh [num_seeds]   (default 50)
n=${1:-50}; pass=0; fail=0; noresult=0
for s in $(seq 1 $n); do
  out=$(./simv -no_save +vcs+lic+wait +ntb_random_seed=$s)
  if ! echo "$out" | grep -q "RESULT:"; then
    noresult=$((noresult+1)); echo "NO RESULT seed $s (license/crash)"
  elif echo "$out" | grep -q ", 0 errors" && echo "$out" | grep -q "LEFTOVER in scoreboard: 0$"; then
    pass=$((pass+1))
  else
    fail=$((fail+1)); echo "FAIL seed $s"
  fi
done
echo "PASSED $pass / $n   FAILED $fail   NO RESULT $noresult"
