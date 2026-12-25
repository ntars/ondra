#!/usr/bin/env python3
"""Normalize the names of bundled ELF dependencies for Android packaging.

Android extracts lib*.so from jniLibs. Termux versions its libraries, e.g.
libcrypto.so.4. The linker compares DT_NEEDED, DT_SONAME and the version
tables, so all references to a library must use the same packaged name.
Run after collecting the complete set of libraries. Requires pyelftools.
"""
import re
import sys
from pathlib import Path

from elftools.elf.elffile import ELFFile


def library_names(elf):
    for tag in elf.get_section_by_name('.dynamic').iter_tags():
        if tag.entry.d_tag == 'DT_NEEDED':
            yield tag.entry.d_val, tag.needed
        elif tag.entry.d_tag == 'DT_SONAME':
            yield tag.entry.d_val, tag.soname
    needs = elf.get_section_by_name('.gnu.version_r')
    if needs:
        for version, _ in needs.iter_versions():
            yield version.entry.vn_file, version.name
    definitions = elf.get_section_by_name('.gnu.version_d')
    if definitions:
        for version, names in definitions.iter_versions():
            if version.entry.vd_flags & 1:  # VER_FLG_BASE, not a symbol version.
                base = next(names)
                yield base.entry.vda_name, base.name


def patch(path):
    with path.open('r+b') as f:
        elf = ELFFile(f)
        strings = elf.get_section_by_name('.dynstr')
        pool = strings.data()
        updates = {}
        for index, name in library_names(elf):
            match = re.fullmatch(r'(lib[\w+.-]+\.so)(?:\.\d+)+', name)
            if not match:
                continue
            short = match[1]
            if not (path.parent / short).is_file():
                raise ValueError(f'{path.name}: {name} has no packaged {short}')
            if not pool.startswith(name.encode() + b'\0', index):
                raise ValueError(f'{path.name}: invalid .dynstr offset for {name}')
            updates[index] = (name, short)
        # Android 7+ supports $ORIGIN. Termux's absolute library paths refer
        # to another app's private directory, never this APK's native libs.
        for tag in elf.get_section_by_name('.dynamic').iter_tags('DT_RUNPATH'):
            paths = tag.runpath.split(':')
            if all(p == '/data/data/com.termux/files/usr/lib' for p in paths):
                updates[tag.entry.d_val] = (tag.runpath, '$ORIGIN')
        # Tables can share a string. Keep offsets and symbol versions intact.
        for index, (name, short) in updates.items():
            f.seek(strings['sh_offset'] + index)
            f.write(short.encode() + b'\0')
            print(f'{path.name}: {name} -> {short}')
    if updates:
        with path.open('rb') as f:
            pool = ELFFile(f).get_section_by_name('.dynstr').data()
            for index, (name, short) in updates.items():
                if not pool.startswith(short.encode() + b'\0', index):
                    raise ValueError(f'{path.name}: failed to normalize {name}')


if __name__ == '__main__':
    if len(sys.argv) < 2:
        sys.exit('usage: patch_android_needed.py <library.so> [...]')
    for arg in sys.argv[1:]:
        patch(Path(arg))
