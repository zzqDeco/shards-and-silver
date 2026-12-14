#!/bin/bash
set -euo pipefail
: "${GITHUB_REPOSITORY:?}" "${GITHUB_SHA:?}" "${GITHUB_REF_NAME:?}" "${GH_TOKEN:?}"
version=${GITHUB_REF_NAME#release/}
[[ $GITHUB_REF_NAME == release/* && $version =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || {
  echo 'Use a new release/vMAJOR.MINOR.PATCH branch.' >&2; exit 1;
}
repo="repos/$GITHUB_REPOSITORY"
for ref in main "$GITHUB_REF_NAME"; do
  [[ $(gh api "$repo/git/ref/heads/$ref" --jq .object.sha) == "$GITHUB_SHA" ]] || {
    echo "Head mismatch for $ref" >&2; exit 1;
  }
done
runs=$(gh api "$repo/actions/workflows/ci.yml/runs?branch=main&event=push&head_sha=$GITHUB_SHA&per_page=1" --jq '.workflow_runs[0] | [.head_sha,.conclusion] | join(" ")')
[[ "$runs" == "$GITHUB_SHA success" ]] || { echo 'The latest main CI run must have passed for this commit.' >&2; exit 1; }
tags=$(gh api "$repo/git/matching-refs/tags/$version" --jq '.[].ref')
if grep -Fxq "refs/tags/$version" <<<"$tags";then echo 'Tag already exists.' >&2;exit 1;fi
versions=$(gh api --paginate "$repo/releases?per_page=100" --jq '.[].tag_name')
if grep -Fxq "$version" <<<"$versions";then echo 'Release already exists.' >&2;exit 1;fi
echo "Verified $version on $GITHUB_SHA"
