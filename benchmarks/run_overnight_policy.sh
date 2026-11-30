#!/usr/bin/env bash
# Interleave larger prespecified holdouts while using one simulation worker.
set -eu
cd "$(dirname "$0")/.."
if [ ! -x .build/overnight-policy ]; then
  scripts/roc build --opt=speed --output=.build/overnight-policy src/SimplePolicyStudy.roc
fi
if [ ! -x .build/overnight-policy-fit ]; then
  scripts/roc build --opt=speed --output=.build/overnight-policy-fit src/PolicyClassFit.roc
fi
export OPENBLAS_NUM_THREADS=1
python3 -u benchmarks/policy_class.py --until 512
python3 -u benchmarks/policy_retention.py 512
scripts/roc build --opt=speed --output=.build/overnight-buying src/SimplePolicyStudy.roc
python3 tests/verify_policy_class.py .build/overnight-buying
python3 tests/verify_buy_challengers.py
python3 -u benchmarks/policy_buy_challengers.py --until 256
python3 -u benchmarks/policy_class.py --until 2048
python3 -u benchmarks/policy_retention.py 2048
python3 -u benchmarks/policy_buy_challengers.py --until 1024
python3 -u benchmarks/policy_class.py --until 8192
python3 -u benchmarks/policy_retention.py 8192
python3 -u benchmarks/policy_buy_challengers.py --until 4096
