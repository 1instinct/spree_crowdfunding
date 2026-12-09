#!/usr/bin/env bash
# Runs rspec; if it fails, reruns only the failed examples once.
#
# Why: admin specs fail once on a cold SassC asset cache ("Incompatible units:
# 'px' and 'em'") and pass on rerun. A retry of only the failed examples absorbs
# that. A failure that survives the retry still fails the job.
set -uo pipefail
status=tmp/rspec_status.txt
support=.github/scripts/rspec_status.rb # sets example_status_persistence_file_path
mkdir -p tmp
rm -f "$status"

if bundle exec rspec -r "./$support"; then
  exit 0
fi

# Never retry when nothing ran (load error, syntax error): --only-failures could
# select zero examples and turn a broken run green.
if ! grep -q ' failed ' "$status" 2>/dev/null; then
  echo "::error::rspec failed without recording any failed example; not retrying"
  exit 1
fi

echo "::warning::rspec had failures; rerunning only the failed examples once (known cold SassC cache flake)"
bundle exec rspec -r "./$support" --only-failures
