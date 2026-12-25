"""Validate the ARM64 runtime inside a finished Ondra APK, without unpacking it."""
from argparse import ArgumentParser
from io import BytesIO
from pathlib import Path
from posixpath import dirname, join, normpath
from re import fullmatch
from stat import S_ISLNK
from zipfile import ZipFile

from patch_android_needed import ELFFile, library_names


ABI = "lib/arm64-v8a/"
SYSTEM = {"libc.so", "libm.so", "libdl.so", "liblog.so", "libandroid.so"}
REQUIRED = {"libapp.so", "libflutter.so", "libnode.so", "libondra_sqlite.so"}
ADDONS = (
    "node_modules/ondra-android-fs/publish.node",
    "node_modules/@deepseek-ai/node-addon-system-android-arm64/bin/system.node",
    "node_modules/node-addon-require-builtin-android-arm64/prebuilt/android-arm64-napi-v9.node",
)


def verify_elf(data: bytes, name: str, libraries: set[str]) -> None:
    elf = ELFFile(BytesIO(data))
    if elf["e_machine"] != "EM_AARCH64" or elf.elfclass != 64:
        raise ValueError(f"{name}: not ARM64")
    if name in ("libnode.so", "libondra_sqlite.so") and not elf["e_entry"]:
        raise ValueError(f"{name}: missing executable entry point")
    for _, needed in library_names(elf):
        if needed not in SYSTEM and needed not in libraries and needed != Path(name).name:
            raise ValueError(f"{name}: missing dependency {needed}")
    if name == "libnode.so":
        dynamic = elf.get_section_by_name(".dynamic")
        paths = [p for tag in dynamic.iter_tags("DT_RUNPATH") for p in tag.runpath.split(":")]
        if "$ORIGIN" not in paths:
            raise ValueError("libnode.so cannot resolve packaged libraries in its own directory")


def verify(apk_file: Path, *, arm64_only: bool = False) -> None:
    with ZipFile(apk_file) as apk:
        if arm64_only:
            foreign = {item.split("/")[1] for item in apk.namelist()
                       if item.startswith("lib/") and item.endswith(".so")
                       and not item.startswith(ABI)}
            if foreign:
                raise ValueError(f"Unexpected ABIs in ARM64 package: {sorted(foreign)}")
        libs = {item.removeprefix(ABI) for item in apk.namelist()
                if item.startswith(ABI) and item.endswith(".so")}
        missing = REQUIRED - libs
        if missing:
            raise ValueError(f"Missing ARM64 files: {sorted(missing)}")
        # Only inspect the kernel and its libraries. Flutter's own engine uses
        # additional Android platform APIs unrelated to the private runtime.
        for name in sorted(libs - {"libapp.so", "libflutter.so", "libdartjni.so"}):
            verify_elf(apk.read(ABI + name), name, libs)
        with ZipFile(BytesIO(apk.read("assets/ondra-dsh.zip"))) as kernel:
            for path in ("lib/bin.js", "profile/package.json", "profile/cordis.yml", "security.patch.yml",
                         "node_modules/@deepseek-ai/dsh-app-boot/package.json",
                         "node_modules/@deepseek-ai/dsh-sdk-jsonrpc-server/lib/ondra-status.mjs"):
                if not kernel.read(path):
                    raise ValueError(f"Missing or empty kernel entry {path}")
            for addon in ADDONS:
                verify_elf(kernel.read(addon), addon, libs)
            sdk = kernel.read("node_modules/@deepseek-ai/dsh-sdk-jsonrpc-server/lib/index.js")
            if b"import('./ondra-status.mjs')" not in sdk or b"installStatusEvents(" not in sdk:
                raise ValueError("Missing opt-in Android status event integration")
            if b"ondraPersonaId" not in sdk or b"get('ondra-persona-core')" not in sdk:
                raise ValueError("Missing Android persona identity check")
            if not kernel.read("node_modules/ondra-android-fs/index.cjs"):
                raise ValueError("Missing Android storage adapter")
            for entry in kernel.infolist():
                if not S_ISLNK(entry.external_attr >> 16):
                    continue
                link = entry.filename
                value = kernel.read(entry).decode()
                target = normpath(join(dirname(link), value))
                if (not link.startswith("node_modules/")
                        or not fullmatch(r"(?:\.\./)+\.dedupe/[a-zA-Z0-9@+._-]+", value)
                        or dirname(target) != "node_modules/.dedupe"):
                    raise ValueError(f"Invalid dependency link {link} -> {target}")
                if not kernel.read(join(target, "package.json")):
                    raise ValueError(f"Missing shared dependency {target}")
            print(f"{apk_file.name}: {len(libs)} ARM64 libraries, "
                  f"{len(kernel.namelist())} kernel entries, {len(ADDONS)} N-API bindings checked")


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--arm64-only", action="store_true",
                        help="also reject JNI libraries for any other architecture")
    parser.add_argument("apks", nargs="+", type=Path)
    args = parser.parse_args()
    for apk in args.apks:
        verify(apk, arm64_only=args.arm64_only)
