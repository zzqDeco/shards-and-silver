#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

check_metadata() {
  local short=${1#v}
  [[ $short =~ ^(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || {
    echo "Invalid release version: $1" >&2; exit 1;
  }
  local mac_ver ios_ver
  mac_ver=$(python3 -B -c 'import plistlib,sys; print(plistlib.load(open(sys.argv[1],"rb"))["CFBundleShortVersionString"])' macos/Info.plist)
  ios_ver=$(python3 -B -c 'import re,sys; m=re.search(r"^\s*MARKETING_VERSION:\s*[\"'\'']?([^\"'\''\s#]+)[\"'\'']?", open(sys.argv[1], encoding="utf-8").read(), re.M); print(m.group(1) if m else "")' project.yml)
  if [[ "$mac_ver" != "$short" ]]; then
    echo "macos/Info.plist CFBundleShortVersionString ($mac_ver) does not match $short" >&2; exit 1
  fi
  if [[ "$ios_ver" != "$short" ]]; then
    echo "project.yml MARKETING_VERSION ($ios_ver) does not match $short" >&2; exit 1
  fi
  if grep -Fq 'blob/v0.2.' scripts/release-notes.md; then
    echo 'scripts/release-notes.md still references stale blob/v0.2. links.' >&2; exit 1
  fi
}

if [[ $# -gt 0 && -z ${GITHUB_REF_NAME:-} ]]; then
  check_metadata "$1"
  echo "Verified release metadata for ${1#v}"
  exit 0
fi

: "${GITHUB_REPOSITORY:?}" "${GITHUB_SHA:?}" "${GITHUB_REF_NAME:?}" "${GH_TOKEN:?}"
version=${GITHUB_REF_NAME#release/}
[[ $GITHUB_REF_NAME == release/* && $version =~ ^v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)$ ]] || {
  echo 'Use a new release/vMAJOR.MINOR.PATCH branch.' >&2; exit 1;
}
if [[ $# -gt 0 && "${1#v}" != "${version#v}" ]]; then
  echo "Argument version (${1#v}) disagrees with branch version (${version#v})." >&2; exit 1
fi
check_metadata "${1:-$version}"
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
