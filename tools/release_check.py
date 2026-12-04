#!/usr/bin/env python3
"""Release identity consistency check. It reads and compares; it never tags, uploads or publishes.

One declared identity is the source of every other name:

    data/Release.lua  version      1.20.0-beta.1          (release series)
    package label                  test.<N>-<commit>      (N orders builds of one series; the commit does not)
      -> Git tag                   v<version>-test.<N>
      -> release asset             Better-Nexus-test.<N>-<commit>.zip
      -> announced to peers        <version>+test.<N>     (public-test packages only, at most 32 bytes)
      -> shown in game             <version> test.<N>
      -> Nexus.toc Version         <version> test.<N>-<commit>   (" internal" after it for an internal package;
                                   the repository copy states the plain <version>)

    python tools/release_check.py --label test.9028-abcdef0
    python tools/release_check.py --label test.9028-abcdef0 --zip dist/Better-Nexus-test.9028-abcdef0.zip \\
        --tag v1.20.0-beta.1-test.9028 --sums SHA256SUMS.txt

Exit 1 on: an invalid label; a commit suffix that is not a prefix of the packaged commit; a tag or asset
name that differs from the derived one; a ZIP whose data/Release.lua states another label, version or
channel; a ZIP whose Nexus.toc has no Version line, more than one, or one that names another build; a
repository Nexus.toc whose Version is not the plain version; a public ZIP that is not marked public-test (or the reverse); a checksum file that does not
match; a package without exactly one Nexus/ui/Textures/NexusMinimap.tga in its exact 64x64 32-bit
top-left TGA form, with any other image or texture path variant, or whose Nexus.toc lists a texture;
a package without exactly one Nexus/third_party/PTSans/PT_Sans-Web-Regular.ttf as its exact pinned bytes
and its licence text Nexus/third_party/PTSans/OFL.md, with any other font, or whose Nexus.toc lists a font;
an announced identity above 32 bytes; a test number that is not above the newest existing
v<version>-test.<N> tag (with --require-newer).
A plain push, a branch or an archive tag publishes nothing: no workflow in this repository has a tag or
release trigger, and publication stays an explicit human-authorized step (RELEASE_SECURITY.md).
"""
from __future__ import annotations
import argparse, hashlib, pathlib, re, subprocess, sys, zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
LABEL = re.compile(r'^test\.([1-9]\d{0,9})-([0-9a-f]{7,12})$')
MAX_TEST = 2147483647
MAX_ANNOUNCE_BYTES = 32


def field(text: str, name: str) -> str | None:
    found = re.findall(r'^\s*' + name + r'\s*=\s*"([^"]*)"', text, flags=re.M)
    return found[0] if len(found) == 1 else None


def derive(version: str, label: str) -> dict:
    m = LABEL.fullmatch(label)
    if not m:
        raise ValueError('label must be test.<number>-<7 to 12 lowercase hex digits>')
    number = int(m.group(1))
    if number > MAX_TEST:
        raise ValueError('test number is above 2147483647')
    return {'version': version, 'label': label, 'test': number, 'commit': m.group(2),
            'tag': f'v{version}-test.{number}', 'asset': f'Better-Nexus-{label}.zip',
            'announce': f'{version}+test.{number}', 'display': f'{version} test.{number}',
            'toc': f'{version} {label}'}


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--label', required=True)
    ap.add_argument('--zip', type=pathlib.Path, help='package to inspect')
    ap.add_argument('--tag', help='tag that the release will use')
    ap.add_argument('--asset', help='asset file name that the release will use (default: the name of --zip)')
    ap.add_argument('--sums', type=pathlib.Path, help='SHA256SUMS file to verify against --zip')
    ap.add_argument('--commit', help='full commit the package was built from (default: HEAD)')
    ap.add_argument('--internal', action='store_true', help='the package is an internal one and must NOT be public-test')
    ap.add_argument('--require-newer', action='store_true', help='the test number must be above every existing tag of the same series')
    ns = ap.parse_args()

    problems: list[str] = []
    source = (ROOT / 'data' / 'Release.lua').read_text(encoding='utf-8')
    version = field(source, 'version')
    if not version:
        print('RELEASE PROBLEM: data/Release.lua has no single version field'); return 1
    if field(source, 'buildLabel') != 'source' or field(source, 'channel') != 'development':
        problems.append('the repository copy of data/Release.lua must state buildLabel "source" and channel "development"')
    try:
        identity = derive(version, ns.label)
    except ValueError as exc:
        print('RELEASE PROBLEM:', exc); return 1
    if ns.internal:
        identity['toc'] += ' internal'
    sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
    from build_package import (toc_directive, toc_directive_lines, TEXTURE_ASSETS, TEXTURE_BYTES,
                               texture_problems, toc_texture_entries, FONT_ASSETS, FONT_LICENSE,
                               font_problems, toc_font_entries)
    # The one admitted image, as an archive member: exact path, exact case.
    archive_textures = ['Nexus/' + n for n in TEXTURE_ASSETS]
    # The one admitted font, likewise.
    archive_fonts = {'Nexus/' + n: n for n in FONT_ASSETS}

    def toc_version_problem(toc: bytes, where: str, wanted: str) -> str | None:
        lines = toc_directive_lines(toc, 'Version')
        if len(lines) != 1:
            return f'{where} must have exactly one ## Version line; found {len(lines)}'
        value = toc_directive(toc.decode('utf-8', 'replace'), 'Version')
        return None if value == wanted else f'{where} Version {value} differs from {wanted}'

    source_toc = (ROOT / 'Nexus.toc').read_bytes()
    problem = toc_version_problem(source_toc, 'the repository Nexus.toc', version)
    if problem:
        problems.append(problem + ' (the repository copy must stay build-neutral)')
    if len(identity['announce'].encode()) > MAX_ANNOUNCE_BYTES:
        problems.append(f'announced identity {identity["announce"]} is above {MAX_ANNOUNCE_BYTES} bytes; peers would refuse it')

    commit = ns.commit or subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=ROOT, text=True).strip()
    if not commit.startswith(identity['commit']):
        problems.append(f'label commit {identity["commit"]} is not a prefix of the packaged commit {commit}')
    if ns.tag and ns.tag != identity['tag']:
        problems.append(f'tag {ns.tag} differs from the derived tag {identity["tag"]}')
    asset = ns.asset or (ns.zip.name if ns.zip else None)
    if asset and not ns.internal and asset != identity['asset']:
        problems.append(f'asset {asset} differs from the derived asset {identity["asset"]}')

    if ns.sums and not ns.zip:
        problems.append('--sums needs --zip; no checksum was verified')
    if ns.require_newer:
        if not subprocess.check_output(['git', 'tag', '--list'], cwd=ROOT, text=True).split():
            problems.append('--require-newer: this clone has no tags at all; fetch tags first (git fetch --tags)')
        tags = subprocess.check_output(['git', 'tag', '--list', f'v{version}-test.*'], cwd=ROOT, text=True).split()
        numbers = [int(t.rsplit('.', 1)[1]) for t in tags if t.rsplit('.', 1)[1].isdigit()]
        print(f'--require-newer: compared with {len(numbers)} existing tag(s) of series v{version}-test.*'
              + ('' if numbers else ' (none found: nothing was compared; other release lines are not visible to this check)'))
        if numbers and identity['test'] <= max(numbers):
            problems.append(f'test number {identity["test"]} is not above the newest existing tag test.{max(numbers)}; clients would not see it as newer')

    if ns.zip:
        if not ns.zip.is_file():
            problems.append(f'no such package: {ns.zip}')
        else:
            with zipfile.ZipFile(ns.zip) as z:
                names = [n for n in z.namelist() if not n.endswith('/')]
                packaged = z.read('Nexus/data/Release.lua').decode('utf-8') if 'Nexus/data/Release.lua' in names else ''
                packaged_toc = z.read('Nexus/Nexus.toc') if 'Nexus/Nexus.toc' in names else None
            if packaged_toc is None:
                problems.append('the package has no Nexus/Nexus.toc')
            else:
                problem = toc_version_problem(packaged_toc, 'packaged Nexus.toc', identity['toc'])
                if problem:
                    problems.append(problem)
                for entry in toc_texture_entries(packaged_toc.decode('utf-8', 'replace')):
                    problems.append(f'packaged Nexus.toc must not load a texture as code: {entry}')
                for entry in toc_font_entries(packaged_toc.decode('utf-8', 'replace')):
                    problems.append(f'packaged Nexus.toc must not load a font as code: {entry}')
            # Exactly two addon folders: the addon, and the storage-only
            # support component that owns the report SavedVariables file.
            stray = [n for n in names
                     if not n.startswith('Nexus/') and not n.startswith('NexusSupport/')]
            if stray:
                problems.append('the package has entries outside Nexus/ and NexusSupport/: '
                                + ', '.join(sorted(stray)[:4]))
            companion = [n for n in names if n.startswith('NexusSupport/')]
            if not companion:
                problems.append('the package has no NexusSupport/ support component')
            elif 'NexusSupport/NexusSupport.toc' not in companion:
                problems.append('NexusSupport/ has no NexusSupport.toc')
            else:
                with zipfile.ZipFile(ns.zip) as z:
                    ctoc = z.read('NexusSupport/NexusSupport.toc').decode('utf-8', 'replace')
                # The same rules the packager applies, applied again to the
                # artefact, because this tool inspects packages it did not build.
                sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
                from build_package import companion_toc_problems, ALLOWED_SUFFIXES
                problems.extend(companion_toc_problems(ctoc, 'NexusSupport.toc'))
                for name in names:
                    if (pathlib.PurePosixPath(name).suffix.lower() not in ALLOWED_SUFFIXES
                            and name not in archive_textures and name not in archive_fonts):
                        problems.append(f'unexpected file type in the package: {name}')
                    if '..' in pathlib.PurePosixPath(name).parts:
                        problems.append(f'package entry escapes its folder: {name}')
            # The referenced minimap texture: present exactly once, read only
            # when its declared size is the exact bounded size, then held to
            # the same form the packager requires.
            for member in archive_textures:
                count = names.count(member)
                if count != 1:
                    problems.append(f'the package must hold {member} exactly once; found {count}')
                    continue
                with zipfile.ZipFile(ns.zip) as z:
                    size = z.getinfo(member).file_size
                    data = z.read(member) if size == TEXTURE_BYTES else None
                if data is None:
                    problems.append(f'{member} must be exactly {TEXTURE_BYTES} bytes; the archive declares {size}')
                else:
                    problems.extend(texture_problems(data, member))
            # The bundled font: present exactly once, read only when its
            # declared size is the pinned size, then held to the pinned bytes;
            # and its licence text beside it.
            for member, source in archive_fonts.items():
                count = names.count(member)
                if count != 1:
                    problems.append(f'the package must hold {member} exactly once; found {count}')
                    continue
                with zipfile.ZipFile(ns.zip) as z:
                    size = z.getinfo(member).file_size
                    data = z.read(member) if size == FONT_ASSETS[source][0] else None
                if data is None:
                    problems.append(f'{member} must be exactly {FONT_ASSETS[source][0]} bytes; the archive declares {size}')
                else:
                    problems.extend(font_problems(data, member, source))
            if names.count('Nexus/' + FONT_LICENSE) != 1:
                problems.append(f'the package must hold Nexus/{FONT_LICENSE} exactly once')
            if field(packaged, 'version') != version:
                problems.append(f'packaged version {field(packaged, "version")} differs from {version}')
            if field(packaged, 'buildLabel') != ns.label:
                problems.append(f'packaged buildLabel {field(packaged, "buildLabel")} differs from the label {ns.label}')
            wanted = 'internal' if ns.internal else 'public-test'
            if field(packaged, 'channel') != wanted:
                problems.append(f'packaged channel {field(packaged, "channel")} must be {wanted}')
            if ns.sums:
                digest = hashlib.sha256(ns.zip.read_bytes()).hexdigest()
                rows = [l.split() for l in ns.sums.read_text(encoding='utf-8').splitlines() if l.strip()]
                if [digest, asset] not in [[r[0].lower(), r[-1].lstrip('*')] for r in rows if len(r) >= 2]:
                    problems.append(f'{ns.sums.name} has no line "{digest}  {asset}"')

    for key in ('version', 'label', 'test', 'tag', 'asset', 'announce', 'display', 'toc'):
        print(f'{key:9} {identity[key]}')
    for p in problems:
        print('RELEASE PROBLEM:', p)
    if problems:
        return 1
    print('release identity is consistent; nothing was tagged, uploaded or published')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
