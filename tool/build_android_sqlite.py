"""Build the private sqlite3 CLI with NDK clang, alongside the Android runtime."""
from argparse import ArgumentParser
from hashlib import sha3_256
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory
from time import sleep
from urllib.request import urlopen
from zipfile import ZipFile

NAME = "sqlite-amalgamation-3550000"
URL = f"https://www.sqlite.org/2026/{NAME}.zip"
SHA3 = "d1ae05ff834bde94ce8d795034d3727ea12fae09711b96703539ba580b824214"
DEST = Path(__file__).resolve().parents[1] / "android/app/src/main/jniLibs/arm64-v8a"


def build(ndk: Path, archive: Path | None) -> None:
    compiler = next(
        path for path in (ndk / "toolchains/llvm/prebuilt").glob("*/bin/clang*")
        if path.name in ("clang", "clang.exe")
    )
    with TemporaryDirectory() as tmp:
        work = Path(tmp)
        if archive is None:
            archive = work / f"{NAME}.zip"
            for attempt in range(3):
                try:
                    with urlopen(URL, timeout=90) as response:
                        archive.write_bytes(response.read())
                    break
                except OSError:
                    if attempt == 2:
                        raise
                    sleep(2 ** attempt)
        if sha3_256(archive.read_bytes()).hexdigest() != SHA3:
            raise ValueError("Unexpected SQLite source digest")
        with ZipFile(archive) as z:
            for name in ("sqlite3.c", "sqlite3.h", "sqlite3ext.h", "shell.c"):
                (work / name).write_bytes(z.read(f"{NAME}/{name}"))
        DEST.mkdir(exist_ok=True, parents=True)
        run([compiler, "--target=aarch64-linux-android24", "-Os", "-fPIE", "-pie",
             "-Wl,-z,max-page-size=16384", "-DSQLITE_ENABLE_FTS5",
             "-DSQLITE_OMIT_LOAD_EXTENSION", "-DSQLITE_TEMP_STORE=3",
             "sqlite3.c", "shell.c", "-lm", "-o", DEST / "libondra_sqlite.so"],
            cwd=work, check=True)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("ndk", type=Path)
    parser.add_argument("--archive", type=Path)
    args = parser.parse_args()
    build(args.ndk.resolve(), args.archive)
