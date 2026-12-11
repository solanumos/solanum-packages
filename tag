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
key="$(awk '!/^[[:space:]]*(#|$)/ { for (i = 1; i < NF; i++) if ($i ~ /^(ssh-|ecdsa-|sk-)/) { print $i " " $(i + 1); exit } }' "$here/release-signers")"
[[ -n $key ]] || {
  echo "$here/release-signers holds no release key yet: add its public half as release namespaces=\"git\" ssh-ed25519 …" >&2
  exit 1
}
lines="$(sed -nE 's/^([a-z0-9][a-z0-9-]*) *= *"(v[0-9][^"]*)" *$/\1 \2/p' "$list")"
[[ -n $lines ]] || {
  echo "$list names no repository with a version tag" >&2
  exit 1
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
  echo "$repo $version on main: $(git -C "$repos/$repo" log -1 --format='%h %s' "$commit")"
  todo="$todo$repo $version $commit"$'\n'
done <<<"$lines"
[[ -n $todo ]] || {
  echo "Every tag $name names exists"
  exit 0
}
printf 'Sign these tags with the release key in your agent? [y/N] '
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
