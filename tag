#!/usr/bin/env bash
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
name="${1:-}"
repos="${SOLANUM_REPOS:-$(dirname "$here")}"
[[ -n $name ]] || {
  echo "usage: tag NAME" >&2
  exit 1
}
list="$here/releases/$name.toml"
[[ -f $list ]] || {
  echo "there's no $list" >&2
  exit 1
}
scratch="$(mktemp -d)"
trap 'rm -rf "$scratch"' EXIT
keys="$("$here/signers" "$scratch/release-signers")"
read -r signer _ type blob _ <"$scratch/release-signers"
key="$type $blob"
lines="$(sed -nE 's/^([a-z0-9][a-z0-9-]*) *= *"(v[0-9][^"]*)" *$/\1 \2/p' "$list")"
[[ -n $lines ]] || {
  echo "$list names no repository with a version tag" >&2
  exit 1
}
now="$(date +%s)"
ago() {
  local seconds=$((now - $1))
  if ((seconds < 120)); then
    echo "under 2 minutes ago"
  elif ((seconds < 7200)); then
    echo "$((seconds / 60)) minutes ago"
  elif ((seconds < 172800)); then
    echo "$((seconds / 3600)) hours ago"
  else
    echo "$((seconds / 86400)) days ago"
  fi
}
todo=""
while read -r repo version; do
  [[ -d $repos/$repo ]] || {
    echo "there's no repository $repos/$repo" >&2
    exit 1
  }
  if git -C "$repos/$repo" rev-parse -q --verify "refs/tags/$version" >/dev/null; then
    echo "$repo has $version already"
    continue
  fi
  commit="$(git -C "$repos/$repo" rev-parse -q --verify "refs/heads/main^{commit}")" || {
    echo "$repos/$repo has no main branch to tag" >&2
    exit 1
  }
  origin="$(git -C "$repos/$repo" rev-parse -q --verify "refs/remotes/origin/main^{commit}")" || {
    echo "$repos/$repo has no origin/main to check its main against" >&2
    exit 1
  }
  [[ $commit == "$origin" ]] || {
    echo "$repo's main isn't origin/main, so bring it level with origin before tagging" >&2
    exit 1
  }
  fetched="$(git -C "$repos/$repo" rev-parse --path-format=absolute --git-path FETCH_HEAD)"
  if [[ -f $fetched ]]; then
    fetched="origin fetched $(ago "$(date -r "$fetched" +%s)")"
  else
    fetched="origin never fetched"
  fi
  echo "$repo $version on main: $(git -C "$repos/$repo" log -1 --format='%h %s, committed %cs' "$commit"); $fetched"
  todo="$todo$repo $version $commit"$'\n'
done <<<"$lines"
[[ -n $todo ]] || {
  echo "Every tag $name names exists"
  exit 0
}
printf '%s\n' "$keys"
printf 'Sign these tags with the release key %s, in your agent? [y/N] ' "$signer"
read -r answer || answer=""
[[ $answer == [yY]* ]] || {
  echo "Nothing was tagged"
  exit 1
}
while read -r repo version commit; do
  [[ -n $repo ]] || continue
  git -C "$repos/$repo" -c gpg.format=ssh -c user.signingkey="key::$key" tag -s -m "$version" "$version" "$commit" </dev/null
  echo "Signed $repo $version"
done <<<"$todo"
