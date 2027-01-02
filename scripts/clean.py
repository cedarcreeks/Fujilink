"""Nothing about whoever writes this goes into the repository: no folders of theirs, no addresses, no photos, no logs.
Looks at what git has or is about to have. `--test` checks that it sees each of them."""
import re, subprocess, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
PICTURES = re.compile(r"\.(jpe?g|raf|png|heic|webp|tiff?|mov|mp4|icns|pdf)$", re.I)
WHERE = re.compile(r"^(brand|docs/img)/")
SAYS = [("a person's folder", re.compile(rb"/(?:Users|home)/[a-z][\w.-]+", re.I)),
        ("an address", re.compile(rb"[\w.+-]+@(?!users\.noreply\.github\.com)[\w-]+\.(?:com|es|org|net|io|me)\b", re.I)),
        ("a key", re.compile(rb"gh[pousr]_\w{30,}|github_pat_\w{30,}|-----BEGIN [A-Z ]*PRIVATE KEY")),
        ("a camera's photo", re.compile(rb"\AFUJIFILMCCD|Exif\0\0(?:II|MM)|<exif:GP[S]"))]


def problems(name, data):
    out = [f"{name}: {what}: {m.group()[:60]!r}" for what, r in SAYS if (m := r.search(data))]
    if PICTURES.search(name) and not WHERE.match(name): out.append(f"{name}: a picture outside brand/ and docs/img/")
    if name.endswith(".log"): out.append(f"{name}: a log")
    return out


if sys.argv[1:] == ["--test"]:
    bad = [("a.md", b"/Us" + b"ers/ana/x"), ("a.md", b"ana@" + b"mail.com"), ("a.md", b"gh" + b"p_" + b"a" * 36), ("a.JPG", b""), ("x.log", b""), ("brand/a.png", b"..Exi" + b"f\0\0II..")]
    good = [("a.md", b"274+x@users.noreply.github.com and ~/Pictures"), ("brand/a.png", b"\x89PNG"), ("a.yml", b"uses: actions/checkout@v5")]
    assert all(problems(*b) for b in bad) and not any(problems(*g) for g in good), [problems(*x) for x in bad + good]
names = subprocess.run(["git", "ls-files", "-z", "--cached", "--others", "--exclude-standard"], cwd=ROOT, capture_output=True, text=True, check=True).stdout.split("\0")
names = [n for n in names if n and (ROOT / n).is_file()]
found = [p for n in names for p in problems(n, (ROOT / n).read_bytes())]
print("\n".join(found) or f"clean: {len(names)} files")
sys.exit(bool(found))
