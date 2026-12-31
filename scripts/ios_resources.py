"""Build closed, incremental iOS bundles and a complete offline seed from one snapshot."""

import argparse, ctypes, datetime, functools, hashlib, json, os, re, shutil, subprocess, tempfile, zipfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PUBLIC = ROOT / "apps/web/public"
BUNDLE = ROOT / "apps/mobile/ChinaTextbookStudy/Resources"
LICENSE = ROOT / "CONTENT-LICENSE.md"
RATE = os.getenv("AAC_BITRATE", "24k")
CACHE = Path(os.getenv("IOS_TRANSCODE_CACHE", str(ROOT / "dist/m4a-cache"))) / RATE
AUDIO = re.compile(r"^/audio/([a-zA-Z0-9_-]+/[a-zA-Z0-9_.-]+)\.(?:mp3|opus)(?:\?.*)?$")
TYPES = {".json", ".jpg", ".jpeg", ".png", ".webp", ".pdf"}


def sha(data):
    return hashlib.sha256(data).hexdigest()


def checksum(f):
    with f.open("rb") as fd:
        return hashlib.file_digest(fd, "sha256").hexdigest()


def write(path, obj):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(obj, ensure_ascii=False, indent=2) + "\n")
    tmp.replace(path)


def strings(x):
    if isinstance(x, str):
        yield x
    elif isinstance(x, list):
        for y in x:
            yield from strings(y)
    elif isinstance(x, dict):
        for y in x.values():
            yield from strings(y)


def inventory(snapshot, b):
    files, refs = {}, {}
    # A replacement reading library owns its artwork. Never inherit unrelated
    # pictures from the preceding release when an explicit library is present.
    artwork = snapshot if (snapshot / "story-images").is_dir() else PUBLIC
    for base, sub in (
        (snapshot / "data", "books"),
        (PUBLIC, "textbook-pages"),
        (artwork, "story-images"),
    ):
        for path in sorted((base / sub / b).rglob("*")):
            if path.suffix.lower() not in TYPES or not path.is_file():
                continue
            if path.is_symlink() or not path.resolve().is_relative_to(base.resolve()):
                raise ValueError(path)
            files[path.relative_to(base).as_posix()] = path
            if sub != "books" or path.suffix != ".json":
                continue
            doc = json.loads(path.read_bytes())
            for value in strings(doc):
                if not value.startswith("/audio/"):
                    continue
                m = AUDIO.fullmatch(value)
                if not m:
                    raise ValueError((path, value))
                refs["audio/" + m[1] + ".m4a"] = value.split("?")[0].lstrip("/")
    if f"books/{b}/outline.json" not in files or not refs:
        raise ValueError(b)
    files[LICENSE.name] = LICENSE
    return files, refs


def archive(dest, entries):
    tmp = dest.with_suffix(".partial")
    with zipfile.ZipFile(tmp, "w") as z:
        for name, data in entries:
            info = zipfile.ZipInfo(name, (2026, 1, 1, 0, 0, 0))
            info.compress_type = (
                zipfile.ZIP_DEFLATED
                if name.endswith((".json", ".md"))
                else zipfile.ZIP_STORED
            )
            info.external_attr = 0o100644 << 16
            z.writestr(info, data)
    tmp.replace(dest)
    return dict(name=dest.name, bytes=dest.stat().st_size, sha256=checksum(dest))


def meter():
    CACHE.mkdir(parents=True, exist_ok=True)
    c = ROOT / "scripts/tts/meter.c"
    lib = CACHE / ("meter-" + sha(c.read_bytes())[:10] + ".dylib")
    if not lib.exists():
        flags = subprocess.check_output(
            [
                "pkg-config",
                "--libs",
                "--cflags",
                "libavformat",
                "libavcodec",
                "libavutil",
            ],
            text=True,
        )
        subprocess.run(
            ["cc", "-shared", "-fPIC", "-O3", str(c), "-o", str(lib), *flags.split()],
            check=True,
        )
    return ctypes.CDLL(str(lib)).measure


_verified_durations = {}


def check(measure, name, data):
    # Share decode results only for byte-identical media in this build.
    key = sha(data)
    if key in _verified_durations:
        return _verified_durations[key]
    peak = ctypes.c_int()
    ms = measure(data, len(data), ctypes.byref(peak))
    if ms < 250 or peak.value < 50:
        raise ValueError(("silent/truncated", name, ms, peak.value))
    _verified_durations[key] = ms
    return ms


def to_aac(src, measure):
    name = str(src)
    data = src.read_bytes()
    check(measure, name, data)
    path = CACHE / (sha(data) + ".m4a")
    if not path.exists():
        with tempfile.TemporaryDirectory(dir=CACHE) as td:
            tmp = Path(td) / "out.m4a"
            subprocess.run(
                [
                    "ffmpeg",
                    "-nostdin",
                    "-loglevel",
                    "error",
                    "-threads",
                    "1",
                    "-i",
                    str(src),
                    "-vn",
                    "-map_metadata",
                    "-1",
                    "-ac",
                    "1",
                    "-c:a",
                    "aac",
                    "-b:a",
                    RATE,
                    str(tmp),
                ],
                check=True,
            )
            check(measure, name, tmp.read_bytes())
            tmp.replace(path)
    else:
        check(measure, name, path.read_bytes())
    return path


def build(args):
    dest = args.out
    dest.mkdir(parents=True, exist_ok=True)
    if any(dest.glob("*.zip")):
        raise ValueError("Use a new output directory to avoid mixing releases")
    if not re.fullmatch(r"[0-9]+k", RATE):
        raise ValueError(RATE)
    prior = {}
    locations = {}
    if args.previous:
        manifest = json.loads((args.previous / "online-manifest.json").read_bytes())
        if RATE != manifest["aacBitrate"] or not args.previous_tag:
            raise ValueError("Specify verified previous tag and bitrate")
        for row in manifest["books"]:
            for kind in ["data", "audio"]:
                item = row[kind]
                existing = args.previous / "packs" / item["name"]
                if not existing.exists():
                    continue
                if checksum(existing) != item["sha256"]:
                    raise ValueError(existing)
                prior[row["bookId"], kind] = (
                    existing,
                    {"release_tag": args.previous_tag, **item},
                )
                if kind == "audio":
                    with zipfile.ZipFile(existing) as z:
                        for name in z.namelist():
                            if name.endswith(".m4a"):
                                locations.setdefault(name, existing)
    print("verified archives", len(prior), "cached voices", len(locations), flush=True)

    @functools.lru_cache(12)
    def opened(path):
        return zipfile.ZipFile(path)

    index = args.snapshot / "data/index.json"
    books = {b["id"] for b in json.loads(index.read_bytes())["books"]}
    selected = set(args.books) if args.books else books
    if not selected <= books:
        raise ValueError(selected - books)
    all_books = {b: inventory(args.snapshot, b) for b in sorted(selected)}
    refs = {k: v for _, audio in all_books.values() for k, v in audio.items()}
    missing = sorted(refs.keys() - locations.keys())
    print(
        "books",
        len(selected),
        "unique",
        len(refs),
        "to convert/validate",
        len(missing),
        flush=True,
    )
    measure = meter()

    def convert(name):
        src = args.snapshot / refs[name]
        if not src.exists():
            src = PUBLIC / refs[name]
        return name, to_aac(src, measure)

    with ThreadPoolExecutor(max_workers=int(os.getenv("JOBS", "5"))) as pool:
        fresh = dict(pool.map(convert, missing))

    def clip(name):
        return (
            fresh[name].read_bytes()
            if name in fresh
            else opened(locations[name]).read(name)
        )

    output = []
    for b, (files, voices) in all_books.items():
        row = dict(bookId=b, audioRefCount=len(voices))
        for kind in ["data", "audio"]:
            if (b, kind) in prior:
                path, item = prior[b, kind]
                z = opened(path)
                names = {x for x in z.namelist() if not x.endswith("/")}
                same = (
                    (
                        names == set(files)
                        and all(files[x].read_bytes() == z.read(x) for x in names)
                    )
                    if kind == "data"
                    else (
                        names == set(voices) | {LICENSE.name}
                        and z.read(LICENSE.name) == LICENSE.read_bytes()
                    )
                )
                if same:
                    row[kind] = item
                    continue
            if kind == "data":
                row[kind] = archive(
                    dest / ("data-" + b + ".zip"),
                    ((name, f.read_bytes()) for name, f in sorted(files.items())),
                )
            else:

                def clips():
                    yield LICENSE.name, LICENSE.read_bytes()
                    for name in sorted(voices):
                        yield name, clip(name)

                row[kind] = archive(dest / ("audio-ios-" + b + ".zip"), clips())
        output.append(row)
        print("built", b, len(voices), flush=True)
    shutil.copyfile(index, dest / "seed-index.json")
    shutil.copyfile(LICENSE, dest / LICENSE.name)
    write(
        dest / "ios-manifest.json",
        dict(
            generatedAt=datetime.datetime.now(datetime.timezone.utc).isoformat(),
            aacBitrate=RATE,
            books=output,
        ),
    )
    print("new archives", len(list(dest.glob("*.zip"))), flush=True)


def seed(path, previous, output, ids):
    manifest = json.loads((path / "ios-manifest.json").read_bytes())
    lookup = {r["bookId"]: r for r in manifest["books"]}
    legacy = {}
    if output.exists():
        with zipfile.ZipFile(output) as old:
            if "seed-upgrade.json" in old.namelist():
                legacy = json.loads(old.read("seed-upgrade.json"))["legacy"]
            for name in old.namelist():
                if (name.startswith("data/books/") and name.endswith(".json")) or (
                    name.startswith("audio/") and name.endswith(".m4a")
                ):
                    values = legacy.setdefault(name, [])
                    h = sha(old.read(name))
                    if h not in values:
                        values.append(h)
    receipts = {}

    def stream():
        seen = set()
        yield LICENSE.name, LICENSE.read_bytes()
        for b in ids:
            r = lookup[b]
            kit = {}
            for kind in ["data", "audio"]:
                spec = r[kind]
                file = path / spec["name"]
                if not file.exists():
                    file = previous / "packs" / spec["name"]
                if checksum(file) != spec["sha256"]:
                    raise ValueError(file)
                with zipfile.ZipFile(file) as z:
                    for name in sorted(z.namelist()):
                        if name.endswith("/") or name == LICENSE.name:
                            continue
                        dest = ("data/" if kind == "data" else "") + name
                        data = z.read(name)
                        kit[dest] = sha(data)
                        if dest not in seen:
                            yield dest, data
                            seen.add(dest)
            receipts[b] = dict(
                fingerprint=r["data"]["sha256"] + "\n" + r["audio"]["sha256"], files=kit
            )
        yield (
            "seed-upgrade.json",
            json.dumps(dict(books=receipts, legacy=legacy)).encode(),
        )

    print(archive(output, stream()))


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("books", nargs="*")
    p.add_argument(
        "--out",
        type=Path,
        default=Path(os.getenv("IOS_ASSETS_OUT", "/tmp/release-assets-ios")),
    )
    p.add_argument("--previous", type=Path)
    p.add_argument("--previous-tag")
    p.add_argument("--snapshot", type=Path, default=PUBLIC)
    p.add_argument("--seed", type=Path)
    args = p.parse_args()
    if args.seed:
        seed(args.out, args.previous, args.seed, args.books or ["g1up", "g1up-2026"])
    else:
        build(args)
