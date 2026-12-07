#!/usr/bin/env python3
"""Runtime consumer witness for localization keys: an evidence report, not a gate (Refs #147).

Python 3.9+, standard library only. A `luajit` executable is needed; no network or game.

    python tools/l10n_consumer_witness.py                    # marked drivers; summary on stdout
    python tools/l10n_consumer_witness.py --output W.json    # also write the complete report
    python tools/l10n_consumer_witness.py --drivers all      # every listed fixture as a driver
    python tools/l10n_consumer_witness.py --drivers l10n_ui_panel,l10n_ui_orb --no-static

Why it exists. The static consumer receipt (tools/l10n_catalog.py --consumers) looks for a
syntactic proof that every declared key's localization result may flow into a client output. It
finds none for most keys, including keys whose text is shown, so since Dec 2026 test C2 of
tools/tests/test_l10n_registry_consumers.py blocks only on a broken reference in that receipt and
keeps its unbound keys as a diagnostic; the receipt and the exit status of --consumers are
unchanged. This tool neither reads that verdict nor changes the receipt. It adds an independent
observation: existing fixtures (the drivers) are run unchanged
under tests/prototype/l10n_witness_support.lua, which records what the real TOC-loaded product
code asks the real seam for and what it then shows. The exact evidence rule and its limits are
stated at the top of that file and repeated in the report (EVIDENCE_RULE, LIMITS).

Per declared key the report gives one class, strongest first:
  STATIC     the static receipt binds it (its own rule; unchanged).
  RENDERED   not static; in a passing driver that runs a pseudo session product code asked the
             seam for it and then showed that answer's own marked bytes on an observed output, the
             bytes belong to no other key, and with the arguments of the sampled calls every
             optional pack returns its own entry.
  REQUESTED  neither; in a passing driver product code asked the seam for it. That its answer is
             shown is not established here.
  NONE       none of these. No driver made product code ask for it. This is absence of evidence in
             these drivers, not evidence that the key has no consumer.
A driver that fails, times out or writes a malformed record contributes nothing and is reported.
`complete` is true only when every declared key is STATIC or RENDERED and the report lists no
problem (a failed driver, a product request for an undeclared key or a key of the wrong kind, an
optional pack that fell back to English for a sampled call, a key no declaration knows); the exit
status is 0 then, 1 otherwise, 2 when the runtime or an input is unavailable. Nothing is
written in the checkout. Synthetic offline evidence of the harness model only: never native
display, glyph, font, layout, translation quality or rights evidence.

This report is not a gate and CI does not run it. What CI does run is
tools/tests/test_l10n_consumer_witness.py, whose RenderedOutputRegressionTests use run_driver and
the probe to require that a listed set of keys on three real paths is still shown.
"""
from __future__ import annotations
import argparse, concurrent.futures, importlib.util, json, os, pathlib, re, shutil, subprocess, sys, tempfile, time

ROOT = pathlib.Path(__file__).resolve().parents[1]
SCHEMA = 'nexus.l10n.consumer_witness'
SCHEMA_VERSION = 1
RECORD_VERSION = '2'
PROBE = 'tests/prototype/l10n_witness_support.lua'
PSEUDO_SUPPORT = 'tests/prototype/l10n_pseudo_support.lua'
FIXTURES = 'tests/prototype'
CLASSES = ('STATIC', 'RENDERED', 'REQUESTED', 'NONE')
OUTPUTS = ('widget', 'tooltip', 'chat', 'menu', 'popup')
DEFAULT_TIMEOUT = 120
# Reasons of core/Localization.lua for a request that names no key (UNKNOWN) or a key of the other
# kind (WRONG_KIND). Any other reason is the seam's documented fallback for a known key.
UNKNOWN_KEY_REASONS = ('invalid_key', 'unknown_key')
WRONG_KIND_REASONS = ('wrong_key_kind', 'format_requires_arguments')
EVIDENCE_RULE = (
    'RENDERED: in a driver that loads the pseudo-session support and passes unchanged under the probe, '
    'a caller whose nearest stack frame outside the probe and the seam file is a TOC-loaded product '
    'file asked the real seam for the key and was answered a marked pack entry (every line one '
    'balanced marked span); afterwards product code handed an observed output a text holding a '
    'balanced marked span equal byte for byte to one whole line of an answer given for that key, and '
    'no other key was answered those bytes before. Observed outputs: a chat line, a stock dropdown '
    'item text and a text or button of a dialog given to StaticPopup_Show, when product code makes the '
    'call; widget text that is visible and unchanged at a later checkpoint; tooltip lines product '
    'code showed that are still shown on a visible owner at a later checkpoint (a checkpoint is '
    'control back in test code or the harness on the main thread with no product file on the '
    'calling stack, at a read, not at a change; or the end of the driver). And each optional pack '
    'returns its own entry for the first two product calls of that key with their actual arguments. '
    'REQUESTED: only the first clause up to "asked the real seam for the key", in any driver.')
LIMITS = (
    'offline harness model only: not native display, glyph, font or layout evidence; visibility is '
    'the shown state of a widget and its ancestors, and anchors, alpha, size and clipping are not '
    'modelled',
    'one run per driver: a key a driver does not make the product show is absent, which is not '
    'evidence that it has no consumer; text shown only during start-up work paced by the real clock '
    'can differ between runs',
    'two keys with the same pseudo text are never told apart; neither is RENDERED by that text',
    'a driver is trusted test code; a driver that feeds seam text into product code could place a '
    "key's marked text on an output",
    'no stack frame exists for a tail call: a product function returning the seam call directly is '
    'attributed to its caller (not counted for a test caller), and a driver function that tail-calls '
    'the seam or an output while product code calls it is attributed to that product code',
    'outputs a driver replaces wholesale are not observed; a text cut short is never counted; the '
    'hover fields of a stock dropdown item are not counted',
    'a seam instance a driver compiles from a string (not loadfile or dofile of the seam file) is not '
    'instrumented; a text a test hides before it reads anything is not counted',
    'the language clause asks a private instance of the real seam with the real packs for the first '
    'two product calls of a key; the output is observed in the pseudo session only',
)


class WitnessError(ValueError):
    """A malformed witness record or an unusable input. `code` names the reason."""

    def __init__(self, code, detail=''):
        super().__init__(code + (': ' + detail if detail else ''))
        self.code, self.detail = code, detail


def find_luajit(explicit=None):
    return explicit or shutil.which('luajit')


def listed_fixtures(root=ROOT):
    """The Lua test names tools/run_prototype_tests.py lists, in order (read from its file)."""
    previous = sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        spec = importlib.util.spec_from_file_location(
            'run_prototype_tests_for_witness', pathlib.Path(root) / 'tools' / 'run_prototype_tests.py')
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
    finally:
        sys.dont_write_bytecode = previous
    return list(module.NAMES)


def marked_drivers(root=ROOT):
    """Every listed fixture that loads the pseudo-session support, itself or through a
    tests/prototype/*_support.lua file it names: the drivers that can give RENDERED evidence.
    Derived from the bytes, so a new pseudo fixture is followed."""
    root = pathlib.Path(root)
    needle = PSEUDO_SUPPORT.encode('ascii')
    memo = {}

    def loads(path, depth):
        if path not in memo:
            try:
                data = (root / path).read_bytes()
            except OSError:
                data = b''
            memo[path] = needle in data or (depth > 0 and any(
                loads(match.decode('ascii'), depth - 1)
                for match in re.findall(rb'tests/prototype/[A-Za-z0-9_]+_support\.lua', data)))
        return memo[path]
    return [name for name in listed_fixtures(root) if loads(FIXTURES + '/' + name + '.lua', 2)]


def _number(value):
    """ASCII decimal digits only (str.isdigit also accepts other digit characters)."""
    return bool(value) and value.isascii() and value.isdigit()


def parse_record(text):
    """One probe record as a dict. Raises WitnessError for anything but a complete,
    well-formed record of the known version; a record is never partly accepted."""
    lines = text.split('\n')
    if lines and lines[-1] == '':
        lines.pop()
    rows = [line.split('\t') for line in lines]
    if not rows or rows[0] != ['WITNESS', RECORD_VERSION]:
        raise WitnessError('record-version', repr(lines[:1]))
    if len(rows) < 6 or rows[-1] != ['END']:
        raise WitnessError('record-incomplete')
    head = {row[0]: row for row in rows[1:5]}
    if [row[0] for row in rows[1:5]] != ['DRIVER', 'STATUS', 'SESSION', 'PACKS']:
        raise WitnessError('record-structure', 'header rows')
    if len(head['DRIVER']) != 2 or len(head['STATUS']) != 3 or head['STATUS'][1] not in ('ok', 'error'):
        raise WitnessError('record-structure', 'DRIVER or STATUS')
    if len(head['SESSION']) != 5 or not all(_number(value) for value in head['SESSION'][1:]):
        raise WitnessError('record-structure', 'SESSION')
    if len(head['PACKS']) != 2:
        raise WitnessError('record-structure', 'PACKS')
    packs = [value for value in head['PACKS'][1].split(',') if value]
    record = {'driver': head['DRIVER'][1], 'status': head['STATUS'][1], 'message': head['STATUS'][2],
              'markedLines': int(head['SESSION'][1]), 'saturated': head['SESSION'][2] != '0',
              'tooltipsNotShown': int(head['SESSION'][3]), 'widgetsNeverSeen': int(head['SESSION'][4]),
              'packs': packs, 'requests': {}, 'rendered': {}, 'refused': []}
    for row in rows[5:-1]:
        kind = row[0]
        if kind == 'R':
            if len(row) != 6 or not row[1] or not _number(row[2]) or int(row[2]) < 1 \
                    or row[3] not in ('0', '1') or row[1] in record['requests']:
                raise WitnessError('record-row', '\t'.join(row)[:120])
            languages = [value for value in row[4].split(',') if value]
            if not set(languages) <= set(packs):
                raise WitnessError('record-row', 'language outside PACKS: ' + row[1])
            record['requests'][row[1]] = {
                'count': int(row[2]), 'marked': row[3] == '1', 'languages': languages,
                'sites': [value for value in row[5].split(',') if value]}
        elif kind == 'S':
            outputs = row[2].split(',') if len(row) == 3 else []
            if len(row) != 3 or not outputs or not set(outputs) <= set(OUTPUTS) \
                    or len(outputs) != len(set(outputs)) or row[1] in record['rendered']:
                raise WitnessError('record-row', '\t'.join(row)[:120])
            request = record['requests'].get(row[1])
            # The probe writes a key's S row right after its R row and only for a marked answer.
            if not request or not request['marked']:
                raise WitnessError('record-row', 'output without a marked product request: ' + row[1])
            record['rendered'][row[1]] = outputs
        elif kind == 'U':
            if len(row) != 4:
                raise WitnessError('record-row', '\t'.join(row)[:120])
            record['refused'].append({'key': row[1], 'reason': row[2], 'site': row[3]})
        else:
            raise WitnessError('record-row', 'unknown row ' + kind[:20])
    return record


def run_driver(root, name, luajit, timeout=DEFAULT_TIMEOUT, overlay=None, driver_path=None):
    """Run one driver under the probe. Returns {'name', 'status', 'seconds', 'record' or None,
    'detail'}: status PASS only for exit 0 with a complete record whose own status is ok. The
    record of any other outcome is dropped, never partly used. `overlay` (a file path) and
    `driver_path` (a driver outside tests/prototype) serve the registered controls only."""
    root = pathlib.Path(root)
    driver = driver_path or FIXTURES + '/' + name + '.lua'
    start = time.monotonic()
    with tempfile.TemporaryDirectory(prefix='nexus-l10n-witness-') as scratch:
        record_path = pathlib.Path(scratch) / 'record.tsv'
        command = [luajit, PROBE, str(driver), str(record_path)]
        if overlay:
            command.append(str(overlay))
        try:
            process = subprocess.run(command, cwd=root, capture_output=True, timeout=timeout)
        except subprocess.TimeoutExpired:
            return {'name': name, 'status': 'TIMEOUT', 'seconds': round(time.monotonic() - start, 3),
                    'record': None, 'detail': 'no result within %s s' % timeout}
        except OSError as error:
            return {'name': name, 'status': 'LAUNCH_FAILED', 'seconds': round(time.monotonic() - start, 3),
                    'record': None, 'detail': '%s: %s' % (type(error).__name__, error)}
        seconds = round(time.monotonic() - start, 3)
        tail = (process.stderr or b'').decode('utf-8', 'replace').strip()[-400:]
        try:
            record = parse_record(record_path.read_bytes().decode('utf-8', 'replace'))
        except OSError:
            return {'name': name, 'status': 'FAIL', 'seconds': seconds, 'record': None,
                    'detail': 'no record written; exit %s; %s' % (process.returncode, tail)}
        except WitnessError as error:
            return {'name': name, 'status': 'FAIL', 'seconds': seconds, 'record': None,
                    'detail': 'malformed record (%s)' % error}
    status, detail = judge(process.returncode, record, tail)
    return {'name': name, 'status': status, 'seconds': seconds,
            'record': record if status == 'PASS' else None, 'detail': detail}


def judge(returncode, record, tail=''):
    """(status, detail) of one complete record: PASS only for exit 0, the record's own status ok, a
    probe that kept counting and a language oracle that loaded its packs. Anything else is FAIL and
    its record is dropped whole."""
    if returncode != 0 or record['status'] != 'ok':
        return 'FAIL', 'exit %s; %s' % (returncode, record['message'] or tail)
    if record['saturated']:
        return 'FAIL', 'the probe stopped counting (too many distinct marked answers)'
    if not record['packs']:
        return 'FAIL', 'the language oracle loaded no pack: the language clause cannot be judged'
    return 'PASS', ''


def run_drivers(root, names, luajit, jobs=None, timeout=DEFAULT_TIMEOUT):
    """Run every named driver, each in its own process; the results in the given order."""
    jobs = max(1, int(jobs or min(8, os.cpu_count() or 1)))
    with concurrent.futures.ThreadPoolExecutor(jobs) as pool:
        return list(pool.map(lambda name: run_driver(root, name, luajit, timeout), names))


def merge(results, rendering=None):
    """The witness of the passing drivers: per key its requests, its outputs and the optional
    packs that returned their own entry in every sampled call. A failed driver gives nothing.
    `rendering` names the drivers whose outputs count (the marked drivers); None: every driver."""
    keys, refused, packs = {}, [], None
    for result in results:
        record = result.get('record')
        if result['status'] != 'PASS' or record is None:
            continue
        if packs is None:
            packs = list(record['packs'])
        elif packs != record['packs']:
            raise WitnessError('pack-set-differs', result['name'])
        for key, request in record['requests'].items():
            row = keys.setdefault(key, {'requestedBy': [], 'renderedBy': [], 'sites': [], 'fallback': set()})
            row['requestedBy'].append(result['name'])
            row['sites'].extend(site for site in request['sites'] if site not in row['sites'])
            row['fallback'] |= set(record['packs']) - set(request['languages'])
        if rendering is None or result['name'] in rendering:
            for key, outputs in record['rendered'].items():
                keys[key]['renderedBy'].append({'driver': result['name'], 'outputs': list(outputs)})
        for row in record['refused']:
            refused.append(dict(row, driver=result['name']))
    for row in keys.values():
        row['fallback'] = sorted(row['fallback'])
    return {'keys': keys, 'refused': refused, 'packs': packs or []}


def evidence_report(declared, static_bindings, witness, results):
    """The per-key classes for the declared keys (in the given order). `static_bindings` maps a
    key to the static receipt's binding (None: no static receipt was read; nothing is STATIC)."""
    declared_set = set(declared)
    rows, counts = [], dict.fromkeys(CLASSES, 0)
    for key in declared:
        seen = witness['keys'].get(key)
        binding = None if static_bindings is None else static_bindings.get(key, 'UNBOUND')
        if binding not in (None, 'UNBOUND'):
            cls = 'STATIC'
        elif seen and seen['renderedBy'] and not seen['fallback']:
            cls = 'RENDERED'
        elif seen:
            cls = 'REQUESTED'
        else:
            cls = 'NONE'
        counts[cls] += 1
        row = {'key': key, 'class': cls, 'staticBinding': binding}
        if seen:
            row.update({'requestedBy': len(seen['requestedBy']), 'sites': seen['sites'][:6],
                        'renderedBy': seen['renderedBy'][:4], 'languageFallback': seen['fallback']})
        rows.append(row)
    failed = [result['name'] for result in results if result['status'] != 'PASS']
    problems = []
    for key in sorted(set(witness['keys']) - declared_set):
        problems.append({'code': 'witness-undeclared-key', 'key': key})
    # A product request for a key no declaration knows, or for a key of the other kind, is a
    # broken reference. Every other refusal is reported under refusedRequests, never as a problem:
    # a refused argument set or an over-limit result is the seam's documented fallback path, and a
    # declared key is unknown only to a seam instance a fixture loaded with a reduced catalog.
    refused_only = []
    for row in witness['refused']:
        if row['reason'] in WRONG_KIND_REASONS or (
                row['reason'] in UNKNOWN_KEY_REASONS and row['key'] not in declared_set):
            problems.append(dict(row, code='witness-broken-reference'))
        else:
            refused_only.append(row)
    for key in sorted(declared_set & set(witness['keys'])):
        if witness['keys'][key]['fallback']:
            problems.append({'code': 'witness-language-fallback', 'key': key,
                             'packs': witness['keys'][key]['fallback']})
    for name in failed:
        problems.append({'code': 'witness-driver-failed', 'driver': name})
    complete = not problems and counts['REQUESTED'] == 0 and counts['NONE'] == 0
    return {'schema': SCHEMA, 'schemaVersion': SCHEMA_VERSION, 'tool': 'tools/l10n_consumer_witness.py',
            'status': 'EVIDENCE_REPORT_NOT_A_GATE', 'evidenceRule': EVIDENCE_RULE, 'limits': list(LIMITS),
            'staticReceipt': 'read' if static_bindings is not None else 'not_read',
            'packs': witness['packs'], 'counts': dict(counts, keys=len(declared), problems=len(problems)),
            'complete': complete, 'problems': problems, 'keys': rows,
            'refusedRequests': refused_only,
            'drivers': [{'name': result['name'], 'status': result['status'], 'seconds': result['seconds'],
                         'detail': result['detail'],
                         'requested': len(result['record']['requests']) if result['record'] else 0,
                         'rendered': len(result['record']['rendered']) if result['record'] else 0,
                         'tooltipsNotShown': result['record']['tooltipsNotShown'] if result['record'] else 0,
                         'widgetsNeverSeen': result['record']['widgetsNeverSeen'] if result['record'] else 0}
                        for result in results]}


def static_receipt(root):
    """The static consumer receipt of the checkout through its own CLI (unchanged), as
    (declared keys in order, {key: binding})."""
    process = subprocess.run([sys.executable, '-B', str(pathlib.Path(root) / 'tools' / 'l10n_catalog.py'),
                              '--root', str(root), '--registry', '--consumers'], capture_output=True)
    try:
        receipt = json.loads(process.stdout.decode('utf-8'))['consumers']
        rows = receipt['keys']
    except (ValueError, KeyError, TypeError):
        raise WitnessError('static-receipt-unavailable', 'exit %s; %s' % (
            process.returncode, process.stderr.decode('utf-8', 'replace')[-300:]))
    return [row['key'] for row in rows], {row['key']: row['binding'] for row in rows}


def declared_keys(root):
    """The declared keys from the registry block of core/Localization.lua (no Lua is run)."""
    previous = sys.dont_write_bytecode
    sys.dont_write_bytecode = True
    try:
        spec = importlib.util.spec_from_file_location(
            'l10n_catalog_for_witness', pathlib.Path(root) / 'tools' / 'l10n_catalog.py')
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
    finally:
        sys.dont_write_bytecode = previous
    source = (pathlib.Path(root) / 'core' / 'Localization.lua').read_bytes()
    return list(module.parse_registry_declarations(source))


def main(argv=None):
    parser = argparse.ArgumentParser(description='Runtime consumer witness (evidence report, not a gate).')
    parser.add_argument('--root', type=pathlib.Path, default=ROOT)
    parser.add_argument('--drivers', default='marked',
                        help="'marked' (default: every listed pseudo-session fixture), 'all' (every "
                             'listed fixture) or a comma-separated list of listed fixture names')
    parser.add_argument('--jobs', type=int, default=None)
    parser.add_argument('--timeout', type=int, default=DEFAULT_TIMEOUT)
    parser.add_argument('--luajit', default=None)
    parser.add_argument('--no-static', action='store_true',
                        help='do not read the static receipt: nothing is STATIC in the report')
    parser.add_argument('--output', type=pathlib.Path, default=None)
    options = parser.parse_args(argv)
    root = options.root.resolve()
    luajit = find_luajit(options.luajit)
    if not luajit:
        print('RESULT: NOT_RUN (no luajit on PATH; the witness needs the runtime)')
        return 2
    listed = listed_fixtures(root)
    if options.drivers == 'marked':
        names = marked_drivers(root)
    elif options.drivers == 'all':
        names = listed
    else:
        names = options.drivers.split(',')
        unknown = [name for name in names if name not in listed]
        if unknown or len(names) != len(set(names)):
            parser.error('unknown or duplicate driver: ' + ', '.join(unknown or names))
    try:
        if options.no_static:
            declared, bindings = declared_keys(root), None
        else:
            declared, bindings = static_receipt(root)
        start = time.monotonic()
        results = run_drivers(root, names, luajit, options.jobs, options.timeout)
        report = evidence_report(declared, bindings, merge(results, set(marked_drivers(root))), results)
    except WitnessError as error:
        print('RESULT: FAILED (%s)' % error)
        return 2
    report['seconds'] = round(time.monotonic() - start, 3)
    counts = report['counts']
    for driver in report['drivers']:
        if driver['status'] != 'PASS':
            print('driver: %s %s %s' % (driver['name'], driver['status'], driver['detail'][:200]))
    print('drivers: %d run, %d passed, %.1f s' % (
        len(results), sum(result['status'] == 'PASS' for result in results), report['seconds']))
    print('keys: %(keys)d declared; STATIC %(STATIC)d, RENDERED %(RENDERED)d, REQUESTED %(REQUESTED)d, '
          'NONE %(NONE)d; problems %(problems)d' % counts)
    if options.output:
        options.output.write_text(json.dumps(report, indent=1, sort_keys=True) + '\n', encoding='utf-8')
        print('REPORT', options.output.resolve())
    print('RESULT: %s (evidence report; the static receipt is unchanged and is not judged here)'
          % ('COMPLETE' if report['complete'] else 'INCOMPLETE'))
    return 0 if report['complete'] else 1


if __name__ == '__main__':
    raise SystemExit(main())
