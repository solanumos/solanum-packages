import json
import os
import re
import subprocess
import sys
from pathlib import Path

TOP = Path("/") / os.environ["NAME"]
START = "---- Rust crates\n"
DOCS = Path("/usr/share/doc")
SHARED = Path("/usr/share/common-licenses")
PARTS = Path("/usr/lib/rustlib/x86_64-unknown-linux-gnu/lib")
ASIDE = ("debian", "tests", "examples", "benches")
PAPER = re.compile(r"licen[cs]e|copying|copyright|notice", re.I)
TITLE = re.compile(r"[\W_]*((the )?mit license( \(mit\))?)?[\W_]*", re.I)
NOTICE = re.compile(r"copyright\b|\(c\)|©", re.I)
MIT = """\
Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
"""
KNOWN = {
    "MIT": ("permission is hereby granted free of charge to any person obtaining a copy", "mit license"),
    "ISC": ("permission to use copy modify and or distribute this software for any purpose", "isc license"),
    "BSD-2-Clause": ("redistributions in binary form must reproduce the above copyright notice", "bsd license"),
    "BSD-3-Clause": ("redistributions in binary form must reproduce the above copyright notice", "bsd license"),
    "Zlib": ("altered source versions must be plainly marked as such", "zlib license"),
    "BSL-1.0": ("boost software license version 1 0", "boost software license"),
    "0BSD": ("permission to use copy modify and or distribute this software for any purpose", "0bsd"),
    "Unlicense": ("this is free and unencumbered software released into the public domain", "unlicense"),
    "Unicode-3.0": ("unicode license v3", "unicode inc"),
    "Unicode-DFS-2016": ("unicode inc license agreement data files and software", "unicode inc"),
    "Apache-2.0": ("terms and conditions for use reproduction and distribution", "apache license"),
    "MPL-2.0": ("mozilla public license version 2 0", "mozilla public license"),
    "GPL-3.0-or-later": ("gnu general public license version 3", "gnu general public license"),
}
ORDER = list(KNOWN)


def asked(*command):
    run = subprocess.run(command, cwd=TOP, capture_output=True, text=True)
    if run.returncode:
        sys.exit(run.stderr.strip())
    return run.stdout


def words(text):
    return re.sub(r"[^a-z0-9]+", " ", text.lower()).strip()


def read(path):
    raw = path.read_bytes()
    try:
        return raw.decode()
    except UnicodeDecodeError:
        return raw.decode("latin-1")


def linked():
    found = asked("/tools/linked").splitlines()
    packages = json.loads(asked("cargo", "metadata", "--format-version", "1", "--offline", "--locked", "--config", "/tools/crates.toml"))["packages"]
    return sorted((package for package in packages if called(package) in found), key=called)


def taken(crate, expression):
    parts = re.findall(r"[()/]|[^\s()/]+", expression or "")

    def one():
        part = parts.pop(0)
        if part == "(":
            found = either()
            parts.pop(0)
            return found
        if parts[:1] == ["WITH"]:
            return {" ".join([part, parts.pop(0), parts.pop(0)])}
        return {part}

    def both():
        found = one()
        while parts and parts[0].upper() == "AND":
            parts.pop(0)
            found = found | one()
        return found

    def either():
        found = [both()]
        while parts and (parts[0] == "/" or parts[0].upper() == "OR"):
            parts.pop(0)
            found.append(both())
        return min(found, key=lambda each: max(ORDER.index(name) if name in KNOWN else len(ORDER) for name in each))

    if not parts:
        sys.exit(f"{crate} names no licence in its Cargo.toml")
    found = either()
    if strange := sorted(found - KNOWN.keys()):
        sys.exit(f"{crate} is under {expression}, and licences doesn't know {strange[0]}: see whether it goes with GPL-3.0 before you add it")
    return found


def paragraphs(path):
    found = []
    for block in re.split(r"\n\s*\n", read(path)):
        fields = {}
        last = []
        for line in block.splitlines():
            if line.startswith("#"):
                continue
            if line[:1] in " \t":
                last.append("" if line.strip() == "." else line.strip())
            else:
                name, _, value = line.partition(":")
                last = fields[name] = [value.strip()]
        found.append(fields)
    return found


def about(files, listed):
    for fields in listed:
        if files in " ".join(fields.get("Files", [])).split():
            return fields
    return None


def holders(fields):
    names = [re.sub(r"\s*(<[^<>]*@[^<>]*>|\(see AUTHORS\.txt\))", "", line) for line in fields["Copyright"]]
    names = [re.sub(r"\s+", " ", re.sub(r"^copyright\s*(\(c\)|©)?:?\s*", "", name.strip(), flags=re.I)) for name in names]
    return ["Copyright " + "; ".join(name for name in names if name)]


def debian(folder):
    owner = re.split("[:,]", asked("dpkg-query", "-S", str(folder)))[0]
    found = paragraphs(DOCS / owner / "copyright")
    texts = {fields["License"][0]: "\n".join(fields["License"][1:]) for fields in found if "License" in fields and "Files" not in fields}
    texts.setdefault("MIT", texts.get("Expat", ""))
    return holders(about("*", found)), texts


def notices(text):
    at = text.lower().find("permission is hereby granted")
    if at < 0 or words(text[at:]) != words(MIT):
        return None
    lines = [line.strip() for line in text[:at].splitlines()]
    lines = [line for line in lines if not TITLE.fullmatch(line)]
    return lines if all(NOTICE.match(line) for line in lines) else None


def papers(folder):
    found = {}
    for path in sorted(folder.rglob("*")):
        where = path.relative_to(folder).parts
        if where[0] not in ASIDE and path.is_file() and path.suffix not in (".rs", ".toml") and any(PAPER.search(part) for part in where):
            found[path] = read(path)
    return found


def called(package):
    return f"{package['name']} {package['version'].split('+')[0]}"


def look(package):
    folder = Path(package["manifest_path"]).parent
    crate = called(package)
    wanted = taken(crate, package["license"])
    texts = papers(folder)
    kinds = {path: {kind for kind in KNOWN if any(mark in words(text) for mark in KNOWN[kind])} for path, text in texts.items()}
    said = []
    missing = set(wanted)
    for path, text in texts.items():
        beside = path.parent == folder or any(kinds[other] & wanted for other in texts if other.parent == path.parent)
        if kinds[path] and not kinds[path] & wanted and beside:
            continue
        missing -= {kind for kind in wanted if KNOWN[kind][0] in words(text)}
        lines = notices(text)
        if lines is not None:
            under_mit.setdefault(crate, [])
            said += [line for line in lines if line not in said]
        elif words(text) == ours:
            under_ours.setdefault(crate, [])
        else:
            quoted.setdefault(words(text), (text, []))[1].append(f"{crate}, {path.relative_to(folder)}")
    named, kept = debian(folder)
    for kind in sorted(missing):
        text = kept.get(kind, "")
        if KNOWN[kind][0] not in words(text) and (SHARED / kind).is_file():
            text = read(SHARED / kind)
        if KNOWN[kind][0] not in words(text):
            sys.exit(f"neither {crate} nor Debian's package of it has the words of {kind}")
        if words(text) == words(MIT):
            under_mit.setdefault(crate, [])
        else:
            quoted.setdefault(words(text), (text, []))[1].append(f"{crate}, {kind}")
    for group in (under_mit, under_ours):
        if crate in group:
            group[crate] = said or named


def library():
    rust = f"rust {asked('rustc', '--version').split()[1]}"
    listed = paragraphs(DOCS / "libstd-rust-dev" / "copyright")
    under_mit[f"{rust}, its standard library"] = holders(about("library/*", listed))
    for part in sorted({re.sub(r"^lib|-[0-9a-f]+\.rlib$", "", path.name).replace("_", "-") for path in PARTS.glob("*.rlib")}):
        fields = about(f"vendor/{part}-*/*", listed)
        if fields:
            if taken(f"{rust}'s {part}", fields["License"][0]) != {"MIT"}:
                sys.exit(f"{rust}'s {part} isn't under the MIT licence, where licences takes its whole standard library to be")
            under_mit[f"{rust}, {part} in it"] = holders(fields)


def rows(crates):
    return "".join(f"  {crate}: {'; '.join(lines)}\n" for crate, lines in sorted(crates.items(), key=lambda each: each[0].lower()))


def quote(text):
    lines = re.sub(r"[\r\f]", "", text).strip("\n").splitlines()
    return "".join(f"  | {line}".rstrip() + "\n" for line in lines)


under_mit = {}
under_ours = {}
quoted = {}
ours = words(read(TOP / "LICENSE"))
for package in linked():
    look(package)
library()
there = TOP / "THIRD-PARTY-LICENSES"
before = read(there).split(START)[0].rstrip("\n") if there.is_file() else ""
out = [f"{before}\n\n" if before else "", START]
out.append("\nThe programs of this repository have the Rust crates below and Rust's standard library built in, from Debian 13's sources of them.")
out.append(" licences in solanum-packages wrote this part from those sources, and writes it anew when they change.\n")
out.append(f"\nUnder the MIT licence, whose words follow the list:\n\n{rows(under_mit)}\n{quote(MIT)}")
if under_ours:
    out.append(f"\nUnder the GPL, as this repository is:\n\n{rows(under_ours)}")
if quoted:
    out.append("\nWith words of their own, from the file or for the licence named beside each:\n")
for text, crates in sorted(quoted.values(), key=lambda each: each[1][0].lower()):
    out.append("\n" + "".join(f"  {crate}\n" for crate in crates) + "\n" + quote(text))
sys.stdout.write("".join(out))
