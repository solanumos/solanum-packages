# solanum-packages

How Solanum's Debian packages are made: the script that builds each one from its repository, the default theme their templates are filled with, and the tools that make Solanum's signed apt repository from signed tags.

## Sending out a new version

Once the changes are on `main` of their repositories, one command does the rest.

```sh
./round             # where things stand, what comes next, and who does it
./round go          # does all that needs nobody, and stops where it needs you
./round everyone    # gives everyone what the testers have
./round try         # shows a whole round with made-up packages and keys, without network
```

`round` keeps no notes. It reads the repositories, `releases/chert.toml`, the built packages, the signed lists and what's online each time. So it can be stopped anywhere, and `./round go` goes on from there. Where it needs you, it prints the line to type and why.

What happens in a round, in this order:

1. Every `main` is brought level with its origin.
2. If solanum-common changed, it gets the next version, and everything built on it takes that one.
3. You say what's new, one plain sentence for each change.
4. The changed repositories get the new version in `releases/chert.toml`. This repository always gets it too, so the package `solanum` carries the version of the whole. If `theme.toml` or `fill` changed, every repository with templates gets it as well, since their packages hold the theme's colours. A change to `inside` reaches a repository only with its next version, and `round` names those that stay as they were built. `./round go 1.1.0` asks for a version of your own.
5. **You** say yes, and the new commits go to origin.
6. **You** load the release key and say yes to the tags.
7. What's new is built. What's published already is taken as it is.
8. **You** sign the testers' list.
9. **You** say yes to what goes out. It's first installed and updated to in a container, and goes out only if that works.
10. `round` fetches from outside what computers get, and says when it's all there. GitHub takes up to 15 minutes.
11. The testers have it. **You** try it, and `./round everyone` gives it to everyone, with one more signature and one more yes.

If a version turns out bad, undo the change in its repository and make the next version. Whoever has the bad one keeps it until then, since apt never installs an older version by itself. There's no quick way yet to keep it from the others: until the next version is out, they get the bad one.

`round` works with the clones beside this one. These say where the rest is: `SOLANUM_REPOSITORY` the packages and lists as they're built, `SOLANUM_SERVED` the clone of the package source, `SOLANUM_ADDRESS` where computers get it, `SOLANUM_RELEASE_KEY` the file of the key that signs tags.

## What's new

The words for version 1.0.1 are the file `package/solanum/files/usr/share/solanum/whats-new/1.0.1`: plain text, one sentence on each line. `./round go` asks for them, or you write the file yourself before. The package `solanum` brings them to every computer in `/usr/share/solanum/whats-new/`. Nothing shows them there yet.

## The tools behind it

| | |
| --- | --- |
| `level` | brings every `main` level with its origin |
| `raise` | gives solanum-common a version and builds the others on it |
| `tag` | signs the version tags that are missing |
| `release` | builds every repository at its tag, or with `new` only what isn't published yet |
| `index` | writes the list `chert-next` for testers, or `chert` for everyone |
| `sign` | shows what a list changes, and signs it |
| `check` | installs the list, and updates to it from every list there ever was |
| `publish` | copies the signed lists that passed `check`, and their packages, to the package source |
| `rehearse` | makes a whole release from copies of the real repositories, with keys that are thrown away |

GPL-3.0.
