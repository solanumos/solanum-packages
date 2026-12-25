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
at() {
  local commit origin fetched
  [[ -d $repos/$1 ]] || {
    echo "there's no repository $repos/$1" >&2
    exit 1
  }
  commit="$(git -C "$repos/$1" rev-parse -q --verify "refs/heads/main^{commit}")" || {
    echo "$repos/$1 has no main branch to tag" >&2
    exit 1
  }
  origin="$(git -C "$repos/$1" rev-parse -q --verify "refs/remotes/origin/main^{commit}")" || {
    echo "$repos/$1 has no origin/main to check its main against" >&2
    exit 1
  }
  [[ $commit == "$origin" ]] || {
    echo "$1's main isn't origin/main, so bring it level with origin before tagging" >&2
    exit 1
  }
  fetched="$(git -C "$repos/$1" rev-parse --path-format=absolute --git-path FETCH_HEAD)"
  if [[ -f $fetched ]]; then
    fetched="origin fetched $(ago "$(date -r "$fetched" +%s)")"
  else
    fetched="origin never fetched"
  fi
  echo "$1 $2 on main: $(git -C "$repos/$1" log -1 --format='%h %s, committed %cs' "$commit"); $fetched$3"
  todo="$todo$1 $2 $commit"$'\n'
}
past() {
  local count
  count="$(git -C "$repos/$1" rev-list --no-merges --count "refs/tags/$2..refs/heads/main" 2>/dev/null)" || count=0
  case "$count" in
  0) echo "$1 has $2 already" ;;
  1) echo "$1 has $2 already, and 1 commit since isn't in it" ;;
  *) echo "$1 has $2 already, and $count commits since aren't in it" ;;
  esac
}
todo=""
libraries=""
while read -r repo version; do
  if git -C "$repos/$repo" rev-parse -q --verify "refs/tags/$version" >/dev/null 2>&1; then
    from="refs/tags/$version"
  else
    from=refs/heads/main
  fi
  library="$(git -C "$repos/$repo" show "$from:package/common" 2>/dev/null)" || continue
  libraries="$libraries$library $repo"$'\n'
done <<<"$lines"
while read -r library; do
  [[ -n $library ]] || continue
  built="$(awk -v library="$library" '$1 == library { printf "%s%s", n++ ? ", " : "", $2 }' <<<"$libraries")"
  if git -C "$repos/solanum-common" rev-parse -q --verify "refs/tags/$library" >/dev/null 2>&1; then
    git -C "$repos/solanum-common" -c gpg.ssh.program=ssh-keygen -c gpg.ssh.allowedSignersFile="$scratch/release-signers" \
      -c gpg.openpgp.program=false -c gpg.x509.program=false verify-tag "refs/tags/$library" >/dev/null 2>&1 || {
      echo "solanum-common's $library isn't signed with a key in release-signers, so what's built on it can't be released: $built. raise gives them all a new version" >&2
      exit 1
    }
    past solanum-common "$library"
    continue
  fi
  number="$(git -C "$repos/solanum-common" show refs/heads/main:Cargo.toml 2>/dev/null | sed -n 's/^version = "\(.*\)"$/\1/p' | head -n 1)" || number=""
  [[ $number == "$library" ]] || {
    echo "solanum-common's main is at version ${number:-none}, and these are built on $library: $built. raise brings them all to one version" >&2
    exit 1
  }
  at solanum-common "$library" ", the library of $built"
done < <(cut -d ' ' -f 1 <<<"$libraries" | sort -u)
while read -r repo version; do
  if git -C "$repos/$repo" rev-parse -q --verify "refs/tags/$version" >/dev/null 2>&1; then
    past "$repo" "$version"
    continue
  fi
  at "$repo" "$version" ""
done <<<"$lines"
[[ -n $todo ]] || {
  echo "Every tag $name names exists"
  exit 0
}
printf '%s\n' "$keys"
[[ $(ssh-add -L 2>/dev/null) == *" $blob"* ]] || {
  echo "The release key $signer isn't in your agent, so nothing was tagged. ssh-add -t 1h, with the key's file, puts it there for an hour" >&2
  exit 1
}
printf 'Sign these tags with the release key %s, in your agent? [y/N] ' "$signer"
read -r answer || answer=""
[[ $answer == [yY]* ]] || {
  echo "Nothing was tagged"
  exit 1
}
while read -r repo version commit; do
  [[ -n $repo ]] || continue
  git -C "$repos/$repo" -c gpg.format=ssh -c gpg.ssh.program=ssh-keygen -c user.signingkey="key::$key" tag -s -m "$version" "$version" "$commit" </dev/null
  echo "Signed $repo $version"
done <<<"$todo"
