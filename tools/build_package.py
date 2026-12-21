#!/usr/bin/env python3
"""Build the installable Nexus addon ZIP from committed files. It never publishes anything.

Python 3.9+ and git. Run from a clean checkout:

    python tools/build_package.py --label test.9999-abcdef0      # internal package: dist/Nexus-<label>.zip
    python tools/build_package.py --label test.9999-abcdef0 --public   # package meant for a public test release
    python tools/build_package.py --stable                       # stable release package: dist/Better-Nexus-<version>.zip
    python tools/build_package.py --check                        # content checks only; writes nothing

The archive is built from the blobs of HEAD (not from working files, so the checkout's
line-ending setting does not matter), in sorted order, with one fixed timestamp and one fixed
host-system field. Two builds in the same environment give the same bytes. The compressed
bytes can differ between zlib builds (for example Linux and Windows Python 3.14), so compare
checksums only between builds from the same environment. File contents are always identical.
Content rule, the same one the published test.9027 package used, plus the
storage-only support component:
  * the seven top-level files in TOP_LEVEL. AGENTS.md is one of them so that an
    assistant opened in an installed copy is sent to the repository;
  * everything under core/, data/, logic/, third_party/, ui/;
  * of those, only .lua, .toc and .md files, plus exactly one image: the minimap
    texture ui/Textures/NexusMinimap.tga (TEXTURE_ASSETS), required, at that exact
    path and in one exact bounded TGA form; no other image, suffix or root;
  * and exactly one font: third_party/PTSans/PT_Sans-Web-Regular.ttf (FONT_ASSETS),
    required, at that exact path and with its exact pinned bytes, together with
    its licence text third_party/PTSans/OFL.md; no other font;
  * everything under companion/NexusSupport/, packaged as its own addon folder
    so WoW creates a separate SavedVariables file for support reports;
  * nothing else: no tests, tools, docs, .github, SavedVariables, logs or archives.
The archive therefore contains two addon directories: Nexus/ and NexusSupport/.
The companion is storage only: Nexus runs normally without it.
Two declared substitutions in data/Release.lua, and one in Nexus.toc, nothing else:
  * buildLabel "source" -> the label;
  * channel "development" -> "public-test" with --public, else "internal";
  * the Nexus.toc Version line "<version>" -> "<version> <label>" (with " internal" after it
    for an internal package), so the addon list names the same build as Release.lua. Only a
    label the addon displays (test.<number>-<hex>) is stamped; a test. label of any other
    form is refused; any other label runs as "source", and the TOC keeps the plain version. The repository copy stays build-neutral:
    its Version must equal Release.lua's version, on exactly one Version line.
A stable release package (--stable) is the other explicit form. It takes no label and no test
number: test numbers name test packages only. It needs a plain release version in
data/Release.lua (X.Y.Z, no prerelease and no build metadata) and makes ONE declared substitution:
  * channel "development" -> "stable".
buildLabel stays "source" and the Nexus.toc Version stays the plain version, so the package
announces and shows exactly <version>. Its asset is Better-Nexus-<version>.zip and its tag v<version>.
Only a "public-test" package states its test number to peers (as <version>+test.<N>), so an
internal or review package can never announce itself as a public update. tools/release_check.py
verifies that label, version, tag, asset name and announced identity agree.
A public release is a separate, human-authorized step (see RELEASE_SECURITY.md).
"""
from __future__ import annotations
import argparse, hashlib, pathlib, re, subprocess, sys, zipfile

ROOT = pathlib.Path(__file__).resolve().parents[1]
TOP_LEVEL = ['AGENTS.md', 'AI_POLICY.md', 'LICENSE.md', 'Nexus.toc', 'README-PROTOTYPE.md', 'THIRD_PARTY.md', 'UPSTREAM.md']
RUNTIME_DIRS = ['core', 'data', 'logic', 'third_party', 'ui']
# Packaged as its own addon folder, not inside Nexus/.
COMPANION_DIR = 'companion/NexusSupport'
COMPANION_ADDON = 'NexusSupport'
ALLOWED_SUFFIXES = {'.lua', '.toc', '.md'}
# The one runtime file that is not Lua, TOC or Markdown: the minimap button
# texture that ui/Panel.lua names. It is admitted at this exact, case-exact
# path only (archive member Nexus/ui/Textures/NexusMinimap.tga); every other
# image, a case or path variant, and any copy in the support component stays
# an unexpected file type. It is data, never a Nexus.toc entry.
TEXTURE_ASSETS = ('ui/Textures/NexusMinimap.tga',)
# Its exact form: uncompressed true-colour TGA (type 2), 64x64, 32-bit BGRA,
# 8 alpha bits, top-left origin (descriptor 0x28); no image ID, colour map,
# RLE or footer, so the file is exactly the header and the pixels.
TEXTURE_HEADER = bytes((0, 0, 2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 64, 0, 64, 0, 32, 0x28))
TEXTURE_BYTES = len(TEXTURE_HEADER) + 64 * 64 * 4   # 16402
IMAGE_SUFFIXES = {'.tga', '.blp', '.png', '.jpg', '.jpeg', '.bmp'}
# The one bundled font: PT Sans Regular (SIL Open Font License 1.1, see
# THIRD_PARTY.md), which ui/LayoutMetrics.lua names for a Russian session. It
# is admitted at this exact, case-exact path only (archive member
# Nexus/third_party/PTSans/PT_Sans-Web-Regular.ttf) and only as these exact
# bytes: its size and SHA-256. Its licence text must be packaged beside it.
# Every other font, a changed copy, a case or path variant, and any copy in
# the support component stays an unexpected file type. Data, never a
# Nexus.toc entry.
FONT_ASSETS = {'third_party/PTSans/PT_Sans-Web-Regular.ttf':
               (442960, '9cc831490532009bae2b3ce0d39c62adfc889060beb421593bfd9d2396d0f10a')}
FONT_LICENSE = 'third_party/PTSans/OFL.md'
FONT_SUFFIXES = {'.ttf', '.otf', '.ttc'}
LABEL =re.compile(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,47}$')
SOURCE_LABEL = b'buildLabel = "source"'
SOURCE_CHANNEL = b'channel = "development"'
STABLE_CHANNEL = b'channel = "stable"'
RUNTIME_LABEL = re.compile(r'test\.([1-9]\d{0,9})-[0-9a-f]{7,12}')   # used with fullmatch
MAX_TEST = 2147483647
# A stable release version, as data/Release.lua's ReleaseIdentity and
# logic/Version.lua read one: three plain numbers, nothing after them.
STABLE_VERSION = re.compile(r'(0|[1-9]\d{0,9})\.(0|[1-9]\d{0,9})\.(0|[1-9]\d{0,9})')   # used with fullmatch


def git(*args: str) -> bytes:
    return subprocess.check_output(['git', '-c', 'core.quotepath=false', *args], cwd=ROOT)


def committed_files() -> dict[str, bytes]:
    names = [n for n in git('ls-tree', '-r', '-z', '--name-only', 'HEAD').decode().split('\0') if n]
    wanted = [n for n in names if n in TOP_LEVEL or n.split('/', 1)[0] in RUNTIME_DIRS
              or n.startswith(COMPANION_DIR + '/')]
    return {n: git('cat-file', 'blob', 'HEAD:' + n) for n in sorted(wanted)}


def companion_files(files: dict[str, bytes]) -> dict[str, bytes]:
    prefix = COMPANION_DIR + '/'
    return {n[len(prefix):]: d for n, d in files.items() if n.startswith(prefix)}


def toc_directive(toc: str, name: str) -> str | None:
    """The value of a TOC directive, read as WoW reads it: a line that starts
    with ## and the directive name, not a substring anywhere in the file."""
    for line in toc.splitlines():
        stripped = line.strip()
        if not stripped.startswith('##'):
            continue
        body = stripped[2:].lstrip()
        key, sep, value = body.partition(':')
        if sep and key.strip().lower() == name.lower():
            return value.strip()
    return None


def toc_lines(toc: bytes) -> list[str]:
    """The lines of a TOC split exactly as toc_directive splits them, each with
    its own line end, so that joining them gives back the same bytes."""
    return toc.decode('utf-8', 'surrogateescape').splitlines(keepends=True)


def toc_directive_lines(toc: bytes, name: str) -> list[int]:
    """Indexes of every line WoW reads as the directive (the rule toc_directive
    applies), so a missing or a duplicate line can be counted."""
    found = []
    for index, line in enumerate(toc_lines(toc)):
        stripped = line.strip()
        if not stripped.startswith('##'):
            continue
        key, sep, _ = stripped[2:].lstrip().partition(':')
        if sep and key.strip().lower() == name.lower():
            found.append(index)
    return found


def runtime_label(label: str | None) -> bool:
    """True for exactly the labels the addon shows with a test number:
    data/Release.lua's RuntimeBuildLabel and ReleaseIdentity rules."""
    m = RUNTIME_LABEL.fullmatch(label or '')
    return bool(m) and int(m.group(1)) <= MAX_TEST


def stable_version(version: str | None) -> bool:
    """True for exactly the versions the addon runs as a stable release."""
    m = STABLE_VERSION.fullmatch(version or '')
    return bool(m) and all(int(part) <= MAX_TEST for part in m.groups())


def stable_asset(version: str) -> str:
    return f'Better-Nexus-{version}.zip'


def release_version(release: bytes) -> str | None:
    found = re.findall(rb'^\s*version\s*=\s*"([^"]*)"', release, flags=re.M)
    return found[0].decode('utf-8') if len(found) == 1 else None


def toc_version(version: str, label: str, public: bool) -> str:
    """The packaged Nexus.toc Version: the same version and label that the
    packaged data/Release.lua states, and "internal" unless the package is public."""
    return f'{version} {label}' + ('' if public else ' internal')


def stamp_toc_version(toc: bytes, value: str) -> bytes:
    lines = toc_lines(toc)
    [index] = toc_directive_lines(toc, 'Version')   # check() allows exactly one
    content = lines[index].splitlines()[0]
    lines[index] = '## Version: ' + value + lines[index][len(content):]
    return ''.join(lines).encode('utf-8', 'surrogateescape')


# The client build Nexus is written for, and the saved variables every earlier
# version wrote. Losing either line breaks loading or the player's saved data.
NEXUS_INTERFACE = '30300'
NEXUS_SAVED_VARIABLES = ('NexusDB', 'WishlistRealizerDB')


def nexus_toc_identity_problems(toc: str) -> list[str]:
    """Nexus.toc must name the 3.3.5a interface and both saved variables, each
    read from its own directive so prose in another line cannot satisfy it."""
    problems = []
    interface = toc_directive(toc, 'Interface')
    if interface != NEXUS_INTERFACE:
        problems.append(f'Nexus.toc must declare Interface: {NEXUS_INTERFACE}; found {interface}')
    saved = toc_directive(toc, 'SavedVariables')
    names = saved.replace(',', ' ').split() if saved else []
    for name in NEXUS_SAVED_VARIABLES:
        if name not in names:
            problems.append(f'Nexus.toc must declare SavedVariables: {name}')
    return problems


def companion_toc_problems(toc: str, toc_name: str) -> list[str]:
    """Rules the storage-only component must satisfy, each read from its own
    directive so prose in a Notes line cannot satisfy them."""
    problems = []
    saved = toc_directive(toc, 'SavedVariables')
    names = saved.replace(',', ' ').split() if saved else []
    if 'NexusSupportDB' not in names:
        problems.append(f'{toc_name} must declare SavedVariables: NexusSupportDB')
    for name in names:
        if name != 'NexusSupportDB':
            problems.append(f'{toc_name} must not declare other saved variables: {name}')
    for directive in ('Dependencies', 'RequiredDeps'):
        value = toc_directive(toc, directive)
        if value:
            problems.append(f'{toc_name} must not depend on another addon: {directive}: {value}')
    if (toc_directive(toc, 'LoadOnDemand') or '').strip() != '1':
        problems.append(f'{toc_name} must declare LoadOnDemand: 1; it loads only for an explicit report action')
    return problems


def texture_problems(data: bytes | None, where: str) -> list[str]:
    """The exact bounded form of the minimap texture. The packager applies it to
    the committed file and tools/release_check.py to the packaged copy."""
    if data is None:
        return [f'missing the minimap texture {where}']
    if len(data) != TEXTURE_BYTES:
        return [f'{where} must be exactly {TEXTURE_BYTES} bytes (64x64 32-bit TGA, no footer); found {len(data)}']
    header = data[:len(TEXTURE_HEADER)]
    if header != TEXTURE_HEADER:
        return [f'{where} is not an uncompressed 64x64 32-bit BGRA top-left TGA with 8 alpha bits '
                f'and no image ID or colour map: header {header.hex()}']
    pixels = data[len(TEXTURE_HEADER):]
    if not any(pixels[3::4]):
        return [f'{where} has no visible pixel']
    for offset in range(0, len(pixels), 4):
        if pixels[offset + 3] == 0 and (pixels[offset] or pixels[offset + 1] or pixels[offset + 2]):
            index = offset // 4
            return [f'{where} carries colour in a fully transparent pixel (x {index % 64}, y {index // 64})']
    return []


def font_problems(data: bytes | None, where: str, name: str) -> list[str]:
    """The exact pinned bytes of the bundled font. The packager applies it to
    the committed file and tools/release_check.py to the packaged copy."""
    if data is None:
        return [f'missing the bundled font {where}']
    size, digest = FONT_ASSETS[name]
    found = hashlib.sha256(data).hexdigest()
    if len(data) != size or found != digest:
        return [f'{where} is not the admitted font file ({size} bytes, SHA-256 {digest}); '
                f'found {len(data)} bytes, SHA-256 {found}']
    return []


def toc_font_entries(toc: str) -> list[str]:
    """TOC entries that name a font. WoW loads every TOC entry as code."""
    listed = [l.strip().replace('\\', '/') for l in toc.splitlines() if l.strip() and not l.lstrip().startswith('#')]
    return [e for e in listed if e in FONT_ASSETS or pathlib.PurePosixPath(e).suffix.lower() in FONT_SUFFIXES]


def toc_texture_entries(toc: str) -> list[str]:
    """TOC entries that name an image. WoW loads every TOC entry as code, so a
    texture must never be listed there."""
    listed = [l.strip().replace('\\', '/') for l in toc.splitlines() if l.strip() and not l.lstrip().startswith('#')]
    return [e for e in listed if e in TEXTURE_ASSETS or pathlib.PurePosixPath(e).suffix.lower() in IMAGE_SUFFIXES]


def check(files: dict[str, bytes]) -> list[str]:
    problems = [f'missing top-level file: {n}' for n in TOP_LEVEL if n not in files]
    for name in files:
        if (pathlib.PurePosixPath(name).suffix.lower() not in ALLOWED_SUFFIXES and name not in TEXTURE_ASSETS
                and name not in FONT_ASSETS):
            problems.append(f'unexpected file type in package: {name}')
    # The referenced minimap texture is required, in its exact form.
    for name in TEXTURE_ASSETS:
        problems.extend(texture_problems(files.get(name), name))
    # The bundled font is required as its exact bytes, with its licence text.
    for name in FONT_ASSETS:
        problems.extend(font_problems(files.get(name), name, name))
    if FONT_LICENSE not in files:
        problems.append(f'missing the bundled font licence text: {FONT_LICENSE}')

    # The companion is its own addon: its TOC must load exactly its own files,
    # it must declare its own SavedVariables, and it must not depend on Nexus.
    companion = companion_files(files)
    if not companion:
        problems.append(f'missing the support component under {COMPANION_DIR}/')
    else:
        companion_toc_name = COMPANION_ADDON + '.toc'
        if companion_toc_name not in companion:
            problems.append(f'the support component has no {companion_toc_name}')
        else:
            ctoc = companion[companion_toc_name].decode('utf-8', 'replace')
            clisted = [l.strip().replace('\\', '/') for l in ctoc.splitlines()
                       if l.strip() and not l.lstrip().startswith('#')]
            for entry in clisted:
                if entry not in companion:
                    problems.append(f'{companion_toc_name} loads a file that is not packaged: {entry}')
            for name in companion:
                if name.endswith('.lua') and name not in clisted:
                    problems.append(f'packaged support file is not loaded by {companion_toc_name}: {name}')
            problems.extend(companion_toc_problems(ctoc, companion_toc_name))

    toc = files.get('Nexus.toc', b'').decode('utf-8', 'replace')
    listed = [l.strip().replace('\\', '/') for l in toc.splitlines() if l.strip() and not l.lstrip().startswith('#')]
    for entry in listed:
        if entry not in files:
            problems.append(f'Nexus.toc loads a file that is not packaged: {entry}')
    problems.extend(nexus_toc_identity_problems(toc))
    for entry in toc_texture_entries(toc):
        problems.append(f'Nexus.toc must not load a texture as code: {entry}')
    for entry in toc_font_entries(toc):
        problems.append(f'Nexus.toc must not load a font as code: {entry}')
    unloaded = [n for n in files if n.endswith('.lua') and n not in listed
                and not n.startswith(COMPANION_DIR + '/')]
    for name in unloaded:
        problems.append(f'packaged Lua file is not loaded by Nexus.toc: {name}')
    if files.get('data/Release.lua', b'').count(SOURCE_LABEL) != 1:
        problems.append('data/Release.lua must contain exactly one buildLabel = "source"')
    if files.get('data/Release.lua', b'').count(SOURCE_CHANNEL) != 1:
        problems.append('data/Release.lua must contain exactly one channel = "development"')
    # The repository TOC is build-neutral: one Version line, the plain release
    # version. Packaging stamps it; a source checkout never names a build.
    version = release_version(files.get('data/Release.lua', b''))
    version_lines = toc_directive_lines(files.get('Nexus.toc', b''), 'Version')
    if version is None:
        problems.append('data/Release.lua must contain exactly one version field')
    if len(version_lines) != 1:
        problems.append(f'Nexus.toc must contain exactly one ## Version line; found {len(version_lines)}')
    elif version is not None and toc_directive(toc, 'Version') != version:
        problems.append(f'Nexus.toc Version {toc_directive(toc, "Version")} must equal the data/Release.lua '
                        f'version {version} in the repository; packaging adds the build label')
    return problems


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument('--label', help='display build label, for example test.9999-abcdef0')
    ap.add_argument('--check', action='store_true', help='content checks only; no archive is written')
    ap.add_argument('--public', action='store_true', help='mark the package as a public test build (it will state its test number to peers)')
    ap.add_argument('--stable', action='store_true', help='build the stable release package of the data/Release.lua version (no label, no test number)')
    ap.add_argument('--allow-dirty', action='store_true', help='package HEAD although the working tree has changes')
    ns = ap.parse_args()
    if ns.stable and (ns.label or ns.public):
        ap.error('--stable takes no --label and no --public: a stable release has no test number')
    if not ns.check and not ns.label and not ns.stable:
        ap.error('give --label, --stable, or --check')
    if ns.label and not LABEL.fullmatch(ns.label):
        ap.error('label: letters, digits, dot, underscore and hyphen; at most 48 characters')
    # A test label the addon would read differently from this tool (a leading
    # zero, a number above 2147483647, upper-case hex) is refused, so the
    # packaged TOC and Release.lua can never describe two different builds.
    if ns.label and ns.label.startswith('test.') and not runtime_label(ns.label):
        ap.error('a test label must be test.<1 to 2147483647, no leading zero>-<7 to 12 lower-case hex digits>')
    if ns.public and not runtime_label(ns.label):
        ap.error('--public needs a label of the form test.<number>-<7 to 12 hex digits>')
    if ns.label and not runtime_label(ns.label):
        print('NOTE: the addon shows only labels of the form test.<number>-<7 to 12 hex digits>; this label will display as "source".')

    files = committed_files()
    problems = check(files)
    for p in problems:
        print('PACKAGE PROBLEM:', p)
    print(f'package content: {len(files)} files from commit {git("rev-parse", "HEAD").decode().strip()}')
    if problems:
        return 1
    version = release_version(files['data/Release.lua'])
    if ns.stable and not stable_version(version):
        print(f'PACKAGE PROBLEM: --stable needs a plain release version X.Y.Z in data/Release.lua; found {version}. '
              'A prerelease is packaged with --label test.<N>-<commit>.')
        return 1
    if ns.check:
        print('content checks passed; no archive was written')
        return 0
    if git('status', '--porcelain').strip() and not ns.allow_dirty:
        print('The working tree has uncommitted changes. The archive is built from HEAD; commit first or pass --allow-dirty.')
        return 1

    if ns.stable:
        out = ROOT / 'dist' / stable_asset(version)
    else:
        out = ROOT / 'dist' / (f'Better-Nexus-{ns.label}.zip' if ns.public else f'Nexus-{ns.label}.zip')
    if out.exists():
        print(f'Refusing to overwrite {out}')
        return 1
    out.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(out, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as z:
        for name, data in files.items():
            if name == 'data/Release.lua' and ns.stable:
                data = data.replace(SOURCE_CHANNEL, STABLE_CHANNEL)
            elif name == 'data/Release.lua':
                data = data.replace(SOURCE_LABEL, f'buildLabel = "{ns.label}"'.encode())
                channel = 'public-test' if ns.public else 'internal'
                data = data.replace(SOURCE_CHANNEL, f'channel = "{channel}"'.encode())
            if name == 'Nexus.toc' and runtime_label(ns.label):
                data = stamp_toc_version(data, toc_version(version, ns.label, ns.public))
            if name.startswith(COMPANION_DIR + '/'):
                archive_name = COMPANION_ADDON + '/' + name[len(COMPANION_DIR) + 1:]
            else:
                archive_name = 'Nexus/' + name
            info = zipfile.ZipInfo(archive_name, (2026, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 3   # same header on every platform
            info.external_attr = 0o100644 << 16
            z.writestr(info, data)
    print(f'{out.relative_to(ROOT)}  {out.stat().st_size} bytes  sha256 {hashlib.sha256(out.read_bytes()).hexdigest()}')
    print('Install paths: Interface/AddOns/Nexus/Nexus.toc and '
          'Interface/AddOns/NexusSupport/NexusSupport.toc (storage only for support reports; '
          'Nexus runs without it). This tool did not publish or install anything.')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
