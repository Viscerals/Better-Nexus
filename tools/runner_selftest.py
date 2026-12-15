#!/usr/bin/env python3
"""Fail-capable self-test of the per-test process timeouts in tools/run_prototype_tests.py,
of the timing lines that tools/ci_check.py prints from the runner's report, and of the
registered Python tests that tools/ci_check.py checks and runs.

    python tools/runner_selftest.py

It imports the runner and calls its main() with subprocess.run, shutil.which and the clock
replaced by controlled stand-ins. No Lua runtime is started and nothing waits for a timeout:
a timeout is a raised subprocess.TimeoutExpired, and elapsed time is a fake clock that each
stand-in process advances. It calls tools/ci_check.py's main() with every process replaced
by a stand-in: the runner writes a controlled report (or none) and exits with a chosen code,
and a registered Python test exits with a chosen code, times out or fails to start. No Python
test file is run. The only real processes are tiny byte-emitter children of this interpreter
(-c, at most 45 s each), which write known UTF-8 bytes to stdout and stderr and exit with a
chosen code: one stands in for a Lua test process and one for the Lua runner process, and the
captured output must decode to the expected text. Text capture that names no encoding is
decoded as cp1252 at this test's process boundary, also under python -X utf8. Each case
prints one "ok" line; any wrong result prints WRONG and the exit status is 1.
"""
from __future__ import annotations
import contextlib, importlib.util, io, json, os, pathlib, subprocess, sys, tempfile, types

ROOT = pathlib.Path(__file__).resolve().parents[1]
LONG = {'catalog_root_capacity': 120, 'sync_admission_traffic_acceptance': 120,
        'orb_bounded_recovery': 90, 'automation': 90, 'community_failure_hold': 90,
        'auto_reason_languages': 90, 'orb_reason_languages': 90,\
        'community_auto_share_public_best': 150}
# The registered Python tests, and the scope wording of tools/ci_check.py's Python lines.
PY = 'tools/tests/test_l10n_inventory.py'
CATALOG_PY = 'tools/tests/test_l10n_catalog.py'
PARITY_PY = 'tools/tests/test_l10n_parity.py'
REGISTRY_PY = 'tools/tests/test_l10n_registry.py'
GATE_PY = 'tools/tests/test_l10n_full_ui_gate.py'
# The intended registry, written out here and never read from the runner: the expected counts
# and lines below derive from this list.
PYTHON_REGISTRY = [PY, CATALOG_PY, PARITY_PY, REGISTRY_PY,
                   'tools/tests/test_l10n_registry_provenance.py',
                   'tools/tests/test_l10n_registry_consumers.py',
                   'tools/tests/test_l10n_registry_consumer_flow.py',
                   'tools/tests/test_l10n_registry_consumer_cli.py',
                   'tools/tests/test_l10n_consumer_witness.py',
                   GATE_PY]
REGISTERED = len(PYTHON_REGISTRY)
# The one Python file with its own limit (PYTHON_TEST_TIMEOUT_OVERRIDES); every other one gets 45 s.
PY_LIMITS = {GATE_PY: 90}


def py_limit(path) -> int:
    return PY_LIMITS.get(path, 45)
PY_SCOPE = '(separate processes; not counted with the listed Lua tests)'


def load_runner():
    """A fresh copy of the runner module for each case, so no stand-in leaks into the next."""
    spec = importlib.util.spec_from_file_location('run_prototype_tests', ROOT / 'tools' / 'run_prototype_tests.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class FakeProcesses:
    """Stands in for subprocess.run and time.monotonic.

    outcomes maps a test name to an exit code or 'timeout' (default exit 0).
    elapsed maps a test name to the seconds its process takes (default 0.5).
    All values are exact binary fractions, so the runner's elapsed time is exact."""

    def __init__(self, outcomes=None, elapsed=None):
        self.outcomes = outcomes or {}
        self.elapsed = elapsed or {}
        self.now = 1000.0
        self.calls = []   # (test name, timeout keyword passed to subprocess.run)
        self.commands = []   # every command passed to subprocess.run

    def monotonic(self) -> float:
        return self.now

    def run(self, command, **kwargs):
        name = pathlib.PurePosixPath(command[-1]).stem
        self.calls.append((name, kwargs.get('timeout')))
        self.commands.append(list(command))
        self.now += self.elapsed.get(name, 0.5)
        outcome = self.outcomes.get(name, 0)
        if outcome == 'timeout':
            raise subprocess.TimeoutExpired(command, kwargs.get('timeout'), output='partial out', stderr='partial err')
        return subprocess.CompletedProcess(command, outcome, stdout=f'{name} out', stderr='')


def run_main(runner, fake: FakeProcesses, *args: str):
    """Call runner.main() with the stand-ins; return (exit status, report or None, stderr)."""
    runner.subprocess = types.SimpleNamespace(run=fake.run, TimeoutExpired=subprocess.TimeoutExpired)
    runner.shutil = types.SimpleNamespace(which=lambda exe: '/stand-in/luajit' if exe == 'luajit' else None)
    runner.time = types.SimpleNamespace(monotonic=fake.monotonic)
    with tempfile.TemporaryDirectory() as tmp:
        out = pathlib.Path(tmp) / 'report.json'
        saved_argv = sys.argv
        sys.argv = ['run_prototype_tests.py', '--runtime', 'luajit', '--output', str(out), *args]
        err = io.StringIO()
        try:
            with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(err):
                try:
                    code = runner.main()
                except SystemExit as exc:
                    code = exc.code
        finally:
            sys.argv = saved_argv
        report = json.loads(out.read_text(encoding='utf-8')) if out.is_file() else None
    return code, report, err.getvalue()


def rows(report) -> dict:
    return {r['test']: r for r in report['results']} if report else {}


def counts(report):
    """(passed, failed, not_run) from the report, or None when no report was written."""
    return (report['passed'], report['failed'], report['not_run']) if report else None


def controlled_report(names, overrides: dict) -> dict:
    """A runner report written without a runner: each test PASS in 0.25 s at its configured limit,
    then per-test overrides (None removes the key; a NOT_RUN override replaces the whole row)."""
    runner = load_runner()
    results = []
    for n in names:
        if overrides.get(n, {}).get('status') == 'NOT_RUN':
            results.append({'test': n, 'status': 'NOT_RUN', 'reason': overrides[n].get('reason', 'stand-in')})
            continue
        row = {'test': n, 'status': 'PASS', 'exit': 0, 'seconds': 0.25, 'timeout_seconds': runner.timeout_for(n),
               'stdout': '', 'stderr': ''}
        row.update(overrides.get(n, {}))
        results.append({k: v for k, v in row.items() if v is not None})
    return {'schema': 'nexus-prototype-tests/1', 'runtime': 'LuaJIT', 'results': results}


def load_ci_check():
    """A fresh copy of tools/ci_check.py, so no stand-in leaks into the next case."""
    spec = importlib.util.spec_from_file_location('ci_check', ROOT / 'tools' / 'ci_check.py')
    ci = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(ci)
    return ci


def python_test_name(argument, root) -> str:
    """The repository-relative POSIX path of a Python test process's script argument."""
    try:
        return pathlib.Path(argument).relative_to(root).as_posix()
    except ValueError:
        return str(argument)


def ci_check_call(report: dict, *args: str, python=None, prepare=None, runner_exit=None):
    """Call tools/ci_check.py main() with every process replaced by a stand-in.

    The runner process writes `report`. Any other process is a registered Python test: python
    maps its path to an exit code, 'timeout' (TimeoutExpired with partial bytes output, 0.25 s
    after the limit it was given) or 'launch' (FileNotFoundError); the default is exit 0 after
    0.5 s. The clock is
    fake and starts at 2000.0. prepare(ci) may change the module before main() runs. A report
    of None makes the runner process write no report. The runner process prints 'runner out'
    and 'runner err' and exits runner_exit; by default 0 when it writes a report and 1 when not.
    Returns code (an exception is returned as the exit status), out (stdout lines), calls
    ((command, keywords) of every process started, in order) and report (the --output file
    afterwards, or None)."""
    ci = load_ci_check()
    outcomes = python or {}
    calls = []
    clock = [2000.0]
    if runner_exit is None:
        runner_exit = 1 if report is None else 0

    def fake_run(command, **kwargs):
        calls.append((list(command), kwargs))
        if any(str(part).endswith('run_prototype_tests.py') for part in command):
            if report is not None:
                pathlib.Path(command[command.index('--output') + 1]).write_text(json.dumps(report), encoding='utf-8')
            return subprocess.CompletedProcess(command, runner_exit, stdout='runner out', stderr='runner err')
        name = python_test_name(command[-1], ci.ROOT)
        outcome = outcomes.get(name, 0)
        if outcome == 'timeout':
            clock[0] += kwargs.get('timeout', 45) + 0.25
            raise subprocess.TimeoutExpired(command, kwargs.get('timeout'), output=b'py partial out',
                                            stderr=b'py partial err')
        clock[0] += 0.5
        if outcome == 'launch':
            raise FileNotFoundError(2, 'stand-in launch failure')
        return subprocess.CompletedProcess(command, outcome, stdout=f'{name} out', stderr=f'{name} err')
    ci.subprocess = types.SimpleNamespace(run=fake_run, TimeoutExpired=subprocess.TimeoutExpired)
    ci.time = types.SimpleNamespace(monotonic=lambda: clock[0])
    out = io.StringIO()
    written = None
    with tempfile.TemporaryDirectory() as tmp:
        output = pathlib.Path(tmp) / 'report.json'
        saved_argv = sys.argv
        sys.argv = ['ci_check.py', '--output', str(output), *args]
        try:
            if prepare:
                prepare(ci)
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(io.StringIO()):
                code = ci.main()
        except Exception as exc:
            code = f'raised {exc!r}'
        finally:
            sys.argv = saved_argv
        if output.is_file():
            try:
                written = json.loads(output.read_text(encoding='utf-8'))
            except ValueError:
                written = None
    return types.SimpleNamespace(code=code, out=out.getvalue().splitlines(), calls=calls, report=written)


def relative_output_call(report: dict, shard):
    """Call tools/ci_check.py main() from another working directory with a relative --output.

    The stand-in runner resolves its --output argument as a real child process does: against the
    working directory ci_check starts it in. It writes the report only inside the temporary
    directory, so a wrong destination writes nothing into the repository. Returns the exit status,
    the stdout lines, the path the runner was asked to write (resolved) and the path the caller
    named (resolved)."""
    ci = load_ci_check()
    asked = []
    with tempfile.TemporaryDirectory() as tmp:
        home = pathlib.Path(tmp).resolve()
        named = home / 'out' / 'report.json'

        def fake_run(command, **kwargs):
            target = pathlib.Path(command[command.index('--output') + 1])
            if not target.is_absolute():
                target = pathlib.Path(kwargs['cwd']) / target
            target = target.resolve()
            asked.append(target)
            if home in target.parents:
                target.write_text(json.dumps(report), encoding='utf-8')
            return subprocess.CompletedProcess(command, 0, stdout='runner out', stderr='runner err')
        ci.subprocess = types.SimpleNamespace(run=fake_run, TimeoutExpired=subprocess.TimeoutExpired)
        out = io.StringIO()
        saved_argv, saved_cwd = sys.argv, os.getcwd()
        sys.argv = ['ci_check.py', '--output', os.path.join('out', 'report.json'), '--only', ','.join(shard)]
        os.chdir(home)
        try:
            with contextlib.redirect_stdout(out), contextlib.redirect_stderr(io.StringIO()):
                code = ci.main()
        except Exception as exc:
            code = f'raised {exc!r}'
        finally:
            os.chdir(saved_cwd)
            sys.argv = saved_argv
    return code, out.getvalue().splitlines(), (asked or [None])[0], named


def run_ci_check(report: dict, *args: str):
    """Call tools/ci_check.py main() with its runner replaced by one that writes `report` and every
    registered Python test exiting 0. Return (exit status, stdout lines); an exception is returned
    as the exit status."""
    result = ci_check_call(report, *args)
    return result.code, result.out


def python_row(report) -> dict:
    """The first Python test row that tools/ci_check.py added to its report, or {}."""
    results = ((report or {}).get('python_tests') or {}).get('results') or [{}]
    return results[0] if isinstance(results[0], dict) else {}


def with_runner(python_tests=None, root=None, overrides=None):
    """A prepare(ci) for ci_check_call: a fresh runner, optionally with other PYTHON_TESTS or
    PYTHON_TEST_TIMEOUT_OVERRIDES, and optionally another repository root for the Python inventory."""
    def prepare(ci):
        runner = load_runner()
        if python_tests is not None:
            runner.PYTHON_TESTS = list(python_tests)
            # A case that registers other files keeps only the overrides of files it registers,
            # so its own inventory problem stays the only one (14a checks a stray override).
            runner.PYTHON_TEST_TIMEOUT_OVERRIDES = {
                path: limit for path, limit in getattr(runner, 'PYTHON_TEST_TIMEOUT_OVERRIDES', {}).items()
                if path in runner.PYTHON_TESTS}
        if overrides is not None:
            runner.PYTHON_TEST_TIMEOUT_OVERRIDES = dict(overrides)
        ci.runner_module = lambda: runner
        if root is not None:
            ci.ROOT = root
    return prepare


def main() -> int:
    failures: list[str] = []

    def expect(name: str, good: bool, detail: str = '') -> None:
        print(('ok   ' if good else 'WRONG') + f' {name}' + ('' if good else f': {detail}'))
        if not good:
            failures.append(name)

    # 1. The declared values.
    runner = load_runner()
    expect('the default per-test timeout is 45 s',
           getattr(runner, 'DEFAULT_TIMEOUT_SECONDS', None) == 45,
           f'DEFAULT_TIMEOUT_SECONDS={getattr(runner, "DEFAULT_TIMEOUT_SECONDS", None)!r}')
    expect('the timeout map is exactly catalog_root_capacity=120, sync_admission_traffic_acceptance=120, orb_bounded_recovery=90, automation=90, community_failure_hold=90, auto_reason_languages=90, orb_reason_languages=90 and community_auto_share_public_best=150',
           getattr(runner, 'TEST_TIMEOUT_SECONDS', None) == LONG,
           f'TEST_TIMEOUT_SECONDS={getattr(runner, "TEST_TIMEOUT_SECONDS", None)!r}')

    # 2. The complete inventory, every process exits 0.
    runner = load_runner()
    fake = FakeProcesses()
    code, report, err = run_main(runner, fake)
    passed = dict(fake.calls)
    names = list(runner.NAMES)
    expect('every listed test is started exactly once',
           [n for n, _ in fake.calls] == names, f'{len(fake.calls)} calls for {len(names)} tests')
    ordinary = [n for n in names if n not in LONG]
    expect(f'an ordinary test gets 45 s ({len(ordinary)} tests, e.g. parse={passed.get("parse")})',
           all(passed.get(n) == 45 for n in ordinary),
           'not 45: ' + ', '.join(f'{n}={passed.get(n)}' for n in ordinary if passed.get(n) != 45))
    raised = {n: t for n, t in fake.calls if t != 45}
    expect('exactly catalog_root_capacity and sync_admission_traffic_acceptance get 120 s and orb_bounded_recovery,'
           ' automation, community_failure_hold, auto_reason_languages and orb_reason_languages 90 s, and community_auto_share_public_best 150 s, nothing else',
           raised == LONG, f'tests not at 45 s: {raised}')
    r = rows(report)
    expect('each row records the timeout passed to subprocess.run as timeout_seconds',
           bool(r) and all(r.get(n, {}).get('timeout_seconds') == t for n, t in fake.calls),
           'mismatch: ' + ', '.join(n for n, t in fake.calls if r.get(n, {}).get('timeout_seconds') != t)[:300])
    expect('each row records the measured elapsed time as seconds',
           bool(r) and all(r[n].get('seconds') == 0.5 for n in r),
           'seconds values: ' + str(sorted({str(r[n].get('seconds')) for n in r})))
    expect(f'all pass: PASS rows, counts passed={len(names)} failed=0 not_run=0, exit 0',
           code == 0 and report is not None and all(x['status'] == 'PASS' and x['exit'] == 0 for x in r.values())
           and counts(report) == (len(names), 0, 0),
           f'exit {code}, counts {counts(report)}, {err.strip()}')

    # 3. A nonzero exit is FAIL, for an ordinary and a long test.
    runner = load_runner()
    fake = FakeProcesses(outcomes={'parse': 1, 'catalog_root_capacity': 3})
    code, report, err = run_main(runner, fake, '--only', 'parse,catalog_root_capacity,sync_admission_traffic_acceptance')
    r = rows(report)
    got = {n: (x['status'], x.get('exit'), x.get('timeout_seconds')) for n, x in r.items()}
    want = {'parse': ('FAIL', 1, 45), 'catalog_root_capacity': ('FAIL', 3, 120),
            'sync_admission_traffic_acceptance': ('PASS', 0, 120)}
    expect('a nonzero exit is FAIL with its exit code and configured timeout',
           got == want, f'{got}')
    expect('FAIL is counted as failed (passed=1 failed=2 not_run=0) and the exit status is 1',
           code == 1 and counts(report) == (1, 2, 0),
           f'exit {code}, counts {counts(report)}, {err.strip()}')

    # 4. TimeoutExpired is TIMEOUT; configured timeout and elapsed time are separate fields.
    runner = load_runner()
    fake = FakeProcesses(outcomes={'catalog_root_capacity': 'timeout'}, elapsed={'catalog_root_capacity': 121.25})
    code, report, err = run_main(runner, fake, '--only', 'parse,catalog_root_capacity')
    row = rows(report).get('catalog_root_capacity', {})
    expect('a long test that times out is TIMEOUT with timeout_seconds=120 and seconds=121.25 (measured)',
           fake.calls == [('parse', 45), ('catalog_root_capacity', 120)]
           and row.get('status') == 'TIMEOUT' and row.get('timeout_seconds') == 120 and row.get('seconds') == 121.25
           and 'exit' not in row and row.get('stdout') == 'partial out' and row.get('stderr') == 'partial err',
           f'calls {fake.calls}, row {row}')
    expect('TIMEOUT is counted as failed (passed=1 failed=1 not_run=0) and the exit status is 1',
           code == 1 and counts(report) == (1, 1, 0),
           f'exit {code}, counts {counts(report)}, {err.strip()}')
    runner = load_runner()
    fake = FakeProcesses(outcomes={'parse': 'timeout'}, elapsed={'parse': 45.75})
    code, report, err = run_main(runner, fake, '--only', 'parse')
    row = rows(report).get('parse', {})
    expect('an ordinary test that times out is TIMEOUT with timeout_seconds=45 and seconds=45.75 (measured), exit 1',
           fake.calls == [('parse', 45)] and row.get('status') == 'TIMEOUT' and row.get('timeout_seconds') == 45
           and row.get('seconds') == 45.75 and code == 1 and counts(report) == (0, 1, 0),
           f'calls {fake.calls}, row {row}, exit {code}')

    # 5. No listed test needs a separate archive: the retired reference option is refused
    # before anything runs, and the two engine tests run like every other test.
    runner = load_runner()
    fake = FakeProcesses()
    code, report, err = run_main(runner, fake, '--reference', 'anywhere', '--only', 'parse')
    expect('the retired --reference option is refused: nonzero exit, nothing started, no report',
           code not in (0, None) and fake.calls == [] and report is None,
           f'exit {code}, calls {fake.calls}, report written {report is not None}')
    runner = load_runner()
    fake = FakeProcesses()
    code, report, err = run_main(runner, fake, '--only', 'echoweaver_planner,echoweaver_orb_policy,parse')
    expect('the engine tests run at 45 s like every other test and no row is NOT_RUN, exit 0',
           fake.calls == [('echoweaver_planner', 45), ('echoweaver_orb_policy', 45), ('parse', 45)]
           and counts(report) == (3, 0, 0) and code == 0,
           f'calls {fake.calls}, counts {counts(report)}, exit {code}')

    # 6. A timeout-map name that is not a listed test is refused before anything runs.
    runner = load_runner()
    runner.TEST_TIMEOUT_SECONDS = dict(getattr(runner, 'TEST_TIMEOUT_SECONDS', {}), catalog_root_capacty=120)
    fake = FakeProcesses()
    code, report, err = run_main(runner, fake, '--only', 'parse')
    expect('a timeout-map name that is not in NAMES is refused: nonzero exit, nothing started, no report',
           code not in (0, None) and fake.calls == [] and report is None and 'catalog_root_capacty' in err,
           f'exit {code}, calls {fake.calls}, report written {report is not None}, stderr {err.strip()!r}')

    # 7. tools/ci_check.py timing lines, complete inventory, all pass. startup_budget has no
    # timeout_seconds; transport is the sixth slowest and must not be printed.
    names = list(load_runner().NAMES)
    code, out = run_ci_check(controlled_report(names, {
        'catalog_root_capacity': {'seconds': 71.25}, 'sync_admission_traffic_acceptance': {'seconds': 88.5},
        'startup_budget': {'seconds': 40.75, 'timeout_seconds': None}, 'boot': {'seconds': 30.5},
        'orbs': {'seconds': 20.25}, 'transport': {'seconds': 3.0}}))
    unchanged = [f'inventory: {len(names)} listed tests',
                 f'python inventory: {REGISTERED} registered Python test files {PY_SCOPE}',
                 'runtime: LuaJIT',
                 f'passed {len(names)}, failed 0, NOT RUN 0, no result row 0, listed {len(names)}',
                 'RESULT: no listed test failed; every listed test ran']
    timing = ['timing: automation PASS 0.25 s (limit 90 s)',
              'timing: community_failure_hold PASS 0.25 s (limit 90 s)',
              'timing: orb_bounded_recovery PASS 0.25 s (limit 90 s)',
              'timing: catalog_root_capacity PASS 71.25 s (limit 120 s)',
              'timing: sync_admission_traffic_acceptance PASS 88.5 s (limit 120 s)',
              'timing: orb_reason_languages PASS 0.25 s (limit 90 s)',
              'timing: auto_reason_languages PASS 0.25 s (limit 90 s)',\
              'timing: community_auto_share_public_best PASS 0.25 s (limit 150 s)',
              'timing: startup_budget PASS 40.75 s (limit unknown s)',
              'timing: boot PASS 30.5 s (limit 45 s)',
              'timing: orbs PASS 20.25 s (limit 45 s)']
    python = [f'python: {path} PASS 0.5 s (limit {py_limit(path)} s)' for path in PYTHON_REGISTRY] + [
              f'python: passed {REGISTERED}, failed 0, registered {REGISTERED} {PY_SCOPE}']
    expect('ci_check prints the raised limits, then the five slowest, each test once, then the lines of all'
           ' registered Python tests in registry order, just before RESULT',
           out == unchanged[:-1] + timing + python + unchanged[-1:], ' | '.join(out[-13:]))
    expect('ci_check output without the timing and Python run lines is the Lua output plus the Python inventory'
           ' line, exit 0',
           [line for line in out if not line.startswith(('timing: ', 'python: '))] == unchanged and code == 0,
           f'exit {code}')

    # 8. The same with a FAIL, a TIMEOUT, a missing seconds, a NOT_RUN row and a shard.
    shard = ['parse', 'boot', 'catalog_root_capacity', 'sync_admission_traffic_acceptance', 'orbs']
    code, out = run_ci_check(controlled_report(shard, {
        'orbs': {'status': 'NOT_RUN', 'reason': 'stand-in skip'},
        'parse': {'status': 'FAIL', 'exit': 1, 'seconds': 2.5, 'stdout': 'parse out', 'stderr': 'parse err'},
        'catalog_root_capacity': {'status': 'TIMEOUT', 'exit': None, 'seconds': 120.5, 'stdout': 'partial'},
        'sync_admission_traffic_acceptance': {'seconds': None}}), '--only', ','.join(shard))
    unchanged = [f'inventory: {len(names)} listed tests',
                 f'python inventory: {REGISTERED} registered Python test files {PY_SCOPE}',
                 '--- parse: FAIL', 'parse out', 'parse err',
                 '--- catalog_root_capacity: TIMEOUT', 'partial', '',
                 'runtime: LuaJIT',
                 'passed 2, failed 2, NOT RUN 1, no result row 0, listed 5',
                 'NOT RUN (not a pass): orbs: stand-in skip',
                 'PARTIAL: a shard was selected; this is not a complete run',
                 'RESULT: FAILED']
    timing = ['timing: catalog_root_capacity TIMEOUT 120.5 s (limit 120 s)',
              'timing: sync_admission_traffic_acceptance PASS unknown s (limit 120 s)',
              'timing: parse FAIL 2.5 s (limit 45 s)',
              'timing: boot PASS 0.25 s (limit 45 s)']
    python = [f'python: NOT SELECTED in a shard (not run, not a pass): {path}' for path in PYTHON_REGISTRY]
    expect('ci_check timing lines show TIMEOUT and FAIL rows and print a missing seconds as unknown;'
           ' a shard prints every registered Python test as NOT SELECTED',
           out == unchanged[:-1] + timing + python + unchanged[-1:], ' | '.join(out[-13:]))
    expect('ci_check output without the timing and Python run lines is unchanged apart from the Python inventory'
           ' line: failure printing, counts, RESULT: FAILED, exit 1',
           [line for line in out if not line.startswith(('timing: ', 'python: '))] == unchanged and code == 1,
           f'exit {code}')

    # 9. A NOT_RUN row in a complete inventory is never a pass: RESULT FAILED, exit 1. Every registered
    # Python test still runs as a separate process and is counted apart from the Lua tests.
    code, out = run_ci_check(controlled_report(names, {'parse': {'status': 'NOT_RUN', 'reason': 'stand-in skip'}}))
    expect(f'a NOT_RUN row is printed as NOT RUN and fails the check, exit 1; the {REGISTERED} Python tests stay'
           ' separate',
           'NOT RUN (not a pass): parse: stand-in skip' in out and out[-1] == 'RESULT: FAILED' and code == 1
           and f'python: passed {REGISTERED}, failed 0, registered {REGISTERED} {PY_SCOPE}' in out,
           f'exit {code}, last {out[-2:]}')

    # 10. The Python test registry: apart from NAMES, never passed to the Lua runtime, never counted there.
    runner = load_runner()
    registered = getattr(runner, 'PYTHON_TESTS', None)
    expect(f'PYTHON_TESTS registers exactly {", ".join(PYTHON_REGISTRY[:-1])} then {PYTHON_REGISTRY[-1]}, apart'
           ' from the Lua NAMES',
           registered == PYTHON_REGISTRY and not set(registered) & set(runner.NAMES), f'PYTHON_TESTS={registered!r}')
    expect('a Python test process gets 45 s',
           getattr(runner, 'PYTHON_TEST_TIMEOUT_SECONDS', None) == 45,
           f'PYTHON_TEST_TIMEOUT_SECONDS={getattr(runner, "PYTHON_TEST_TIMEOUT_SECONDS", None)!r}')
    expect(f'the Python override map is exactly {GATE_PY}=90, nothing else',
           getattr(runner, 'PYTHON_TEST_TIMEOUT_OVERRIDES', None) == PY_LIMITS,
           f'PYTHON_TEST_TIMEOUT_OVERRIDES={getattr(runner, "PYTHON_TEST_TIMEOUT_OVERRIDES", None)!r}')
    fake = FakeProcesses()
    code, report, err = run_main(runner, fake)
    not_lua = [c for c in fake.commands
               if not (len(c) == 2 and c[1].startswith('tests/prototype/') and c[1].endswith('.lua'))]
    expect('the runner passes only tests/prototype/*.lua files to the Lua runtime and counts only NAMES, exit 0',
           not not_lua and len(fake.commands) == len(runner.NAMES) and counts(report) == (len(runner.NAMES), 0, 0)
           and code == 0, f'non-Lua commands {not_lua[:3]}, counts {counts(report)}, exit {code}')
    expect('the runner report lists the registered Python tests as run by ci_check, not by the runner',
           report is not None and report.get('registered_python_tests') == PYTHON_REGISTRY
           and 'not run or counted by this runner' in str(report.get('python_tests_scope', '')).lower(),
           f'registered_python_tests={(report or {}).get("registered_python_tests")!r}')

    # 11. ci_check's Python inventory: this checkout, then a missing, a duplicate, a malformed and an
    # unregistered entry. Each is refused before any process starts. Each case keeps every default entry
    # registered and present, so that only its intended problem arises.
    check = getattr(load_ci_check(), 'check_python_inventory', None)
    found = check(list(registered or [])) if callable(check) else 'tools/ci_check.py has no check_python_inventory'
    expect('every tools/tests/test_*.py file in this checkout is registered, and every registered file exists',
           found == [], f'{found}')
    complete = controlled_report(names, {})
    for case, tests, problem in (
            ('a registered Python test without a file',
             PYTHON_REGISTRY + ['tools/tests/test_stand_in_missing.py'],
             'Python test listed but no file: tools/tests/test_stand_in_missing.py'),
            ('a Python test registered twice', PYTHON_REGISTRY + [PY],
             f'Python test listed more than once: {PY}'),
            ('a registered entry outside tools/tests',
             PYTHON_REGISTRY + ['../outside/test_stand_in.py'],
             'Python test entry is not a tools/tests/test_*.py path: ../outside/test_stand_in.py')):
        result = ci_check_call(complete, prepare=with_runner(python_tests=tests))
        expect(f'{case} fails the inventory check: exit 1, nothing started',
               result.code == 1 and result.calls == [] and f'INVENTORY PROBLEM: {problem}' in result.out,
               f'exit {result.code}, {len(result.calls)} processes, {result.out[:4]}')
    with tempfile.TemporaryDirectory() as tmp:
        base = pathlib.Path(tmp)
        for rel in PYTHON_REGISTRY + ['tools/tests/test_stand_in_unregistered.py',
                                      'tools/tests/nested/test_stand_in_nested.py', 'tools/tests/stand_in_helper.py']:
            (base / rel).parent.mkdir(parents=True, exist_ok=True)
            (base / rel).write_text('', encoding='utf-8')
        result = ci_check_call(complete, prepare=with_runner(root=base))
    problem = ('INVENTORY PROBLEM: Python test file not listed in PYTHON_TESTS of tools/run_prototype_tests.py'
               ' (it would never run): tools/tests/nested/test_stand_in_nested.py,'
               ' tools/tests/test_stand_in_unregistered.py')
    expect('an unregistered tools/tests/test_*.py file, also in a subdirectory, fails the inventory check: exit 1,'
           ' nothing started; a file not named test_*.py is not a test',
           result.code == 1 and result.calls == [] and problem in result.out
           and not any('stand_in_helper' in line for line in result.out),
           f'exit {result.code}, {len(result.calls)} processes, {result.out[:4]}')

    # 12. --inventory-only checks both inventories and starts no test.
    result = ci_check_call(complete, '--inventory-only')
    expect('--inventory-only reports both inventories, starts no process and exits 0',
           result.code == 0 and result.calls == [] and result.out == [
               f'inventory: {len(names)} listed tests',
               f'python inventory: {REGISTERED} registered Python test files {PY_SCOPE}',
               'inventory check passed; no test was executed'],
           f'exit {result.code}, {len(result.calls)} processes, {result.out}')

    # 13. A complete run: the Lua runner once, then each registered Python test as its own process.
    result = ci_check_call(complete)
    commands = [command for command, _ in result.calls]
    lua_command = commands[0] if commands else []
    lua_ok = (len(lua_command) > 1 and str(lua_command[1]).endswith('run_prototype_tests.py')
              and '--only' not in lua_command
              and not any(marker in str(part) for part in lua_command
                          for marker in (pathlib.PurePosixPath(path).stem for path in PYTHON_REGISTRY)))
    py_calls = result.calls[1:] if len(result.calls) == 1 + len(PYTHON_REGISTRY) else []
    expect('a complete run starts the Lua runner once, without --only or a Python test, then each registered'
           ' Python test',
           len(commands) == 1 + len(PYTHON_REGISTRY) and lua_ok, f'{len(commands)} processes: {[c[:2] for c in commands]}')
    py_ok = len(py_calls) == len(PYTHON_REGISTRY) and all(
        py_command == [sys.executable, '-B', str(ROOT / path)] and py_keywords.get('cwd') == ROOT
        and py_keywords.get('timeout') == py_limit(path) and not py_keywords.get('shell')
        and py_keywords.get('capture_output') is True
        for path, (py_command, py_keywords) in zip(PYTHON_REGISTRY, py_calls))
    expect('each registered Python test runs, in registry order, as [this interpreter, -B, its file] from the'
           f' repository root, without a shell, with captured output and a 45 s limit ({GATE_PY}: 90 s)',
           py_ok, f'calls {py_calls}')
    pyrep = (result.report or {}).get('python_tests') or {}
    py_rows = [r for r in (pyrep.get('results') or []) if isinstance(r, dict)]
    rows_ok = ([r.get('test') for r in py_rows] == PYTHON_REGISTRY
               and all(r.get('status') == 'PASS' and r.get('exit') == 0 and r.get('seconds') == 0.5
                       and r.get('timeout_seconds') == py_limit(r.get('test')) for r in py_rows))
    expect('all passing Python tests are PASS (exit 0, 0.5 s, their own limit) in the report and the output, counted'
           f' {REGISTERED}/0 of {REGISTERED} registered; the Lua counts stay Lua-only, exit 0',
           result.code == 0 and rows_ok and pyrep.get('selected') is True
           and pyrep.get('registered') == PYTHON_REGISTRY
           and (pyrep.get('passed'), pyrep.get('failed')) == (REGISTERED, 0)
           and all(f'python: {path} PASS 0.5 s (limit {py_limit(path)} s)' in result.out for path in PYTHON_REGISTRY)
           and f'python: passed {REGISTERED}, failed 0, registered {REGISTERED} {PY_SCOPE}' in result.out
           and f'passed {len(names)}, failed 0, NOT RUN 0, no result row 0, listed {len(names)}' in result.out
           and result.out[-1:] == ['RESULT: no listed test failed; every listed test ran'],
           f'exit {result.code}, rows {py_rows}, last {result.out[-4:]}')

    # 14. A nonzero exit, a timeout and a launch failure of one Python test each fail the check, attributed
    # to that named test; every other registered Python test still runs as its own process and passes in the
    # same run. The first test fails in each way; then the registry test, which is no longer the last one,
    # and the full visible-UI gate test, which is now last.
    def failed_worker(case, path, outcome, status, seconds, exit_code, stdout, stderr, label):
        result = ci_check_call(complete, python={path: outcome})
        pyrep = (result.report or {}).get('python_tests') or {}
        py_rows = [r for r in (pyrep.get('results') or []) if isinstance(r, dict)]
        others = [p for p in PYTHON_REGISTRY if p != path]
        rows_ok = [r.get('test') for r in py_rows] == PYTHON_REGISTRY and all(
            (r.get('status'), r.get('exit'), r.get('seconds'), r.get('timeout_seconds'))
            == ((status, exit_code, seconds, py_limit(path)) if r.get('test') == path
                else ('PASS', 0, 0.5, py_limit(r.get('test'))))
            for r in py_rows)
        tail = [f'--- python {path}: {status}', stdout, stderr] + [
            f'python: {p} {status} {seconds} s (limit {py_limit(p)} s)' if p == path
            else f'python: {p} PASS 0.5 s (limit {py_limit(p)} s)'
            for p in PYTHON_REGISTRY] + [
            f'python: passed {REGISTERED - 1}, failed 1, registered {REGISTERED} {PY_SCOPE}', 'RESULT: FAILED']
        expect(f'{case} of {label} is {status}, printed and counted apart from the Lua tests while'
               f' {", ".join(others[:-1])} and {others[-1]} still run and pass, exit 1',
               result.code == 1 and len(result.calls) == 1 + len(PYTHON_REGISTRY)
               and result.out[-len(tail):] == tail
               and f'passed {len(names)}, failed 0, NOT RUN 0, no result row 0, listed {len(names)}' in result.out
               and rows_ok and (pyrep.get('passed'), pyrep.get('failed')) == (REGISTERED - 1, 1),
               f'exit {result.code}, last {result.out[-len(tail):]}, rows {py_rows}')

    for case, outcome, status, seconds, exit_code, stdout, stderr in (
            ('a nonzero exit', 1, 'FAIL', 0.5, 1, f'{PY} out', f'{PY} err'),
            ('a timeout', 'timeout', 'TIMEOUT', 45.25, None, 'py partial out', 'py partial err'),
            ('a launch failure', 'launch', 'LAUNCH_FAILED', 0.5, None, '',
             'FileNotFoundError: [Errno 2] stand-in launch failure')):
        failed_worker(case, PY, outcome, status, seconds, exit_code, stdout, stderr, 'the first Python test')
    failed_worker('a nonzero exit', REGISTRY_PY, 1, 'FAIL', 0.5, 1, f'{REGISTRY_PY} out', f'{REGISTRY_PY} err',
                  f'{REGISTRY_PY}, not the last Python test,')
    failed_worker('a nonzero exit', GATE_PY, 1, 'FAIL', 0.5, 1, f'{GATE_PY} out', f'{GATE_PY} err',
                  f'the last Python test {GATE_PY}')
    failed_worker('a timeout', GATE_PY, 'timeout', 'TIMEOUT', 90.25, None, 'py partial out', 'py partial err',
                  f'the last Python test {GATE_PY}')

    # 14a. An override naming a file that PYTHON_TESTS does not register (a misspelt path would
    # silently keep 45 s) is an inventory problem: exit 1, no process started.
    stray = 'tools/tests/test_l10n_full_ui_gates.py'
    result = ci_check_call(complete, prepare=with_runner(overrides={GATE_PY: 90, stray: 90}))
    expect('a Python override for an unregistered file fails the inventory before any process starts, exit 1',
           result.code == 1 and result.calls == []
           and any(line.startswith('INVENTORY PROBLEM: PYTHON_TEST_TIMEOUT_OVERRIDES') and stray in line
                   for line in result.out),
           f'exit {result.code}, {len(result.calls)} processes, {result.out[-3:]}')

    # 14b. A complete run whose Lua report lacks one listed test is not complete, even with every registered
    # Python test passing; with no runner report at all, no Python test is started.
    result = ci_check_call(controlled_report([n for n in names if n != 'boot'], {}))
    pyrep = (result.report or {}).get('python_tests') or {}
    expect(f'a listed Lua test without a result row fails a complete run although all {REGISTERED} Python tests'
           ' run and pass, exit 1',
           result.code == 1 and len(result.calls) == 1 + len(PYTHON_REGISTRY)
           and f'passed {len(names) - 1}, failed 0, NOT RUN 0, no result row 1, listed {len(names)}' in result.out
           and f'python: passed {REGISTERED}, failed 0, registered {REGISTERED} {PY_SCOPE}' in result.out
           and (pyrep.get('passed'), pyrep.get('failed')) == (REGISTERED, 0) and result.out[-1:] == ['RESULT: FAILED'],
           f'exit {result.code}, {len(result.calls)} processes, last {result.out[-3:]}')
    result = ci_check_call(None)
    expect('without a runner report no Python test starts and nothing is counted as passed, exit 1',
           result.code == 1 and len(result.calls) == 1
           and result.out[-1:] == ['RESULT: the runner wrote no report; nothing is counted as passed']
           and not any(line.startswith('python: ') for line in result.out),
           f'exit {result.code}, {len(result.calls)} processes, last {result.out[-3:]}')

    # 14c. The Lua runner's own exit status counts apart from its report. A nonzero runner exit fails the check
    # even when the report it wrote shows every listed test passed: the report is kept and records the exit, the
    # runner's output and exit are printed, and no success RESULT line appears. Exit 0 alone is not enough: with
    # no report the check still fails. 3221225794 is 0xC0000142, a Windows process-initialization failure.
    success = 'RESULT: no listed test failed; every listed test ran'
    no_report = 'RESULT: the runner wrote no report; nothing is counted as passed'
    all_lua = f'passed {len(names)}, failed 0, NOT RUN 0, no result row 0, listed {len(names)}'

    def runner_failed(runner_code):
        return (f'LUA RUNNER FAILED: tools/run_prototype_tests.py exited {runner_code};'
                ' the run is not accepted, whatever its report shows')

    def runner_block(out, runner_code):
        """The runner's exit and output tails, printed before the Lua summary as a failed test's are."""
        block = [f'--- Lua runner: exit {runner_code}', 'runner out', 'runner err']
        starts = [i for i in range(len(out)) if out[i:i + 3] == block]
        return bool(starts) and 'runtime: LuaJIT' in out and starts[0] < out.index('runtime: LuaJIT')

    for runner_code in (17, 1, 3221225794):
        result = ci_check_call(complete, runner_exit=runner_code)
        pyrep = (result.report or {}).get('python_tests') or {}
        expect(f'a Lua runner exit {runner_code} after a complete all-PASS report fails the check: the exit and'
               ' runner output are printed, the report is kept and records the exit, every registered Python test'
               ' still runs, no success RESULT line, exit 1',
               result.code == 1 and result.out[-2:] == [runner_failed(runner_code), 'RESULT: FAILED']
               and success not in result.out and runner_block(result.out, runner_code) and all_lua in result.out
               and (result.report or {}).get('lua_runner_exit') == runner_code
               and len(result.calls) == 1 + len(PYTHON_REGISTRY)
               and (pyrep.get('passed'), pyrep.get('failed')) == (REGISTERED, 0),
               f'exit {result.code}, lua_runner_exit {(result.report or {}).get("lua_runner_exit")!r},'
               f' last {result.out[-3:]}')
    result = ci_check_call(controlled_report(names, {'parse': {'status': 'FAIL', 'exit': 1, 'stdout': 'parse out',
                                                               'stderr': 'parse err'}}), runner_exit=1)
    expect('a Lua runner exit 1 with a FAIL row prints both the failed test and the runner failure, exit 1',
           result.code == 1 and result.out[-2:] == [runner_failed(1), 'RESULT: FAILED']
           and result.out[2:5] == ['--- parse: FAIL', 'parse out', 'parse err'] and runner_block(result.out, 1)
           and f'passed {len(names) - 1}, failed 1, NOT RUN 0, no result row 0, listed {len(names)}' in result.out,
           f'exit {result.code}, out {result.out[:8]}, last {result.out[-3:]}')
    result = ci_check_call(controlled_report(['parse', 'boot'], {}), '--only', 'parse,boot', runner_exit=17)
    expect('a Lua runner exit 17 after an all-PASS shard report fails the shard, which stays PARTIAL with every'
           ' Python test NOT SELECTED and only the runner started, exit 1',
           result.code == 1 and len(result.calls) == 1 and result.out[-2:] == [runner_failed(17), 'RESULT: FAILED']
           and success not in result.out and runner_block(result.out, 17)
           and 'PARTIAL: a shard was selected; this is not a complete run' in result.out
           and all(f'python: NOT SELECTED in a shard (not run, not a pass): {path}' in result.out
                   for path in PYTHON_REGISTRY),
           f'exit {result.code}, {len(result.calls)} processes, last {result.out[-3:]}')
    result = ci_check_call(None, runner_exit=17)
    expect('a Lua runner exit 17 without a report prints the exit and runner output, starts no Python test and'
           ' counts nothing as passed, exit 1',
           result.code == 1 and len(result.calls) == 1 and result.report is None
           and result.out[-2:] == [runner_failed(17), no_report]
           and 'runner out' in result.out and 'runner err' in result.out
           and not any(line.startswith(('python: ', 'passed ')) for line in result.out),
           f'exit {result.code}, {len(result.calls)} processes, last {result.out[-3:]}')
    result = ci_check_call(None, runner_exit=0)
    expect('control: a Lua runner exit 0 without a report still fails, starts no Python test, counts nothing as'
           ' passed and reports no runner failure, exit 1',
           result.code == 1 and len(result.calls) == 1 and result.report is None and result.out[-1:] == [no_report]
           and not any(line.startswith(('python: ', 'passed ', 'LUA RUNNER FAILED')) for line in result.out),
           f'exit {result.code}, {len(result.calls)} processes, last {result.out[-3:]}')
    result = ci_check_call(complete, runner_exit=0)
    expect('control: a Lua runner exit 0 with a complete all-PASS report and every Python test passing stays a'
           ' success without runner output or a runner failure line; the report records exit 0, exit 0',
           result.code == 0 and result.out[-1:] == [success] and len(result.calls) == 1 + len(PYTHON_REGISTRY)
           and (result.report or {}).get('lua_runner_exit') == 0
           and not any(line.startswith(('--- Lua runner', 'LUA RUNNER FAILED')) or line in ('runner out', 'runner err')
                       for line in result.out),
           f'exit {result.code}, lua_runner_exit {(result.report or {}).get("lua_runner_exit")!r},'
           f' last {result.out[-3:]}')

    # 15. A --only shard runs the selected Lua tests only; each Python test is NOT SELECTED, never a pass.
    result = ci_check_call(controlled_report(['parse', 'boot'], {}), '--only', 'parse,boot')
    pyrep = (result.report or {}).get('python_tests') or {}
    expect('a --only shard starts only the Lua runner for the shard, prints every registered Python test as NOT'
           ' SELECTED and stays PARTIAL, exit 0',
           result.code == 0 and len(result.calls) == 1 and result.calls[0][0][-2:] == ['--only', 'parse,boot']
           and all(f'python: NOT SELECTED in a shard (not run, not a pass): {path}' in result.out
                   for path in PYTHON_REGISTRY)
           and 'PARTIAL: a shard was selected; this is not a complete run' in result.out
           and pyrep.get('selected') is False and pyrep.get('results') == [],
           f'exit {result.code}, {len(result.calls)} processes, out {result.out[-4:]}, python_tests {pyrep}')

    # 16. A registered entry must already be spelt canonically. A '.' segment or a repeated, leading or trailing
    # '/' names the canonical file again; it is refused as malformed before any process starts, beside the
    # canonical entry or alone. The traversal entry is a control, refused before and after this check. Here
    # tools/tests holds only the canonical file, so the complete output of each case is known.
    with tempfile.TemporaryDirectory() as tmp:
        base = pathlib.Path(tmp)
        (base / PY).parent.mkdir(parents=True, exist_ok=True)
        (base / PY).write_text('', encoding='utf-8')
        lua_inventory = f'inventory: {len(names)} listed tests'
        unlisted = ('INVENTORY PROBLEM: Python test file not listed in PYTHON_TESTS of tools/run_prototype_tests.py'
                    f' (it would never run): {PY}')
        result = ci_check_call(complete, '--inventory-only', prepare=with_runner(python_tests=[PY], root=base))
        expect('control: the canonical entry alone passes the inventory check when tools/tests holds only that'
               ' file, exit 0, nothing started',
               result.code == 0 and result.calls == [] and result.out == [
                   lua_inventory, f'python inventory: 1 registered Python test files {PY_SCOPE}',
                   'inventory check passed; no test was executed'],
               f'exit {result.code}, {len(result.calls)} processes, {result.out[-4:]}')
        for entry in ('tools/tests/./test_l10n_inventory.py', 'tools//tests/test_l10n_inventory.py',
                      './tools/tests/test_l10n_inventory.py', 'tools/tests/test_l10n_inventory.py/',
                      'tools/tests/../test_l10n_inventory.py'):
            malformed = f'INVENTORY PROBLEM: Python test entry is not a tools/tests/test_*.py path: {entry}'
            result = ci_check_call(complete, prepare=with_runner(python_tests=[PY, entry], root=base))
            expect(f'{entry} beside the canonical entry is refused as malformed, the only inventory problem:'
                   ' exit 1, nothing started',
                   result.code == 1 and result.calls == [] and result.out == [
                       lua_inventory, f'python inventory: 2 registered Python test files {PY_SCOPE}', malformed],
                   f'exit {result.code}, {len(result.calls)} processes, {result.out[-4:]}')
            result = ci_check_call(complete, prepare=with_runner(python_tests=[entry], root=base))
            expect(f'{entry} alone is refused as malformed and leaves the canonical file unregistered: exit 1,'
                   ' nothing started',
                   result.code == 1 and result.calls == [] and result.out == [
                       lua_inventory, f'python inventory: 1 registered Python test files {PY_SCOPE}', malformed,
                       unlisted],
                   f'exit {result.code}, {len(result.calls)} processes, {result.out[-4:]}')

    # UTF-8 capture at both capture seams. Tiny children of this interpreter write known UTF-8
    # bytes (the continuation byte 0x81 in both streams) straight to stdout and stderr and exit
    # with the stand-in's code; one stands in for a Lua test process, one for the Lua runner
    # process. The capture keywords of the code under test reach subprocess.run unchanged, except
    # that a child is bounded to 45 s and text capture that names no encoding decodes as cp1252
    # at this boundary: a missing encoding fails on every host, also under python -X utf8, and an
    # explicit encoding of the code under test wins. Nothing here sets an environment variable.
    byte_out = b'diagnostic \xc5\x81\xc3\xb3d\xc5\xba'
    byte_err = b'error \xe2\x82\xac \xc5\x81'
    # The expected text, written as code points apart from the bytes above.
    text_out = 'diagnostic Łódź'
    text_err = 'error € Ł'
    emitter = ('import sys; out, err, code = sys.argv[1:]; sys.stdout.buffer.write(bytes.fromhex(out));'
               ' sys.stderr.buffer.write(bytes.fromhex(err)); sys.exit(int(code))')

    def byte_child(stand_in, started: list):
        """A subprocess.run for the code under test: stand_in keeps its bookkeeping and chooses the
        exit code, then a real byte-emitter child runs with the caller's capture keywords."""
        def run(command, **kwargs):
            planned = stand_in(command, **kwargs)
            forwarded = dict(kwargs)
            if forwarded.get('encoding') is None and (forwarded.get('text') or forwarded.get('universal_newlines')
                                                      or forwarded.get('errors') is not None):
                forwarded['encoding'] = 'cp1252'
            forwarded['timeout'] = min(45, forwarded.get('timeout') or 45)
            started.append(forwarded.get('encoding'))
            return subprocess.run([sys.executable, '-I', '-X', 'utf8=0', '-c', emitter, byte_out.hex(),
                                   byte_err.hex(), str(planned.returncode)], **forwarded)
        return run

    started = []
    direct = byte_child(lambda command, **kwargs: subprocess.CompletedProcess(command, 7), started)
    try:
        proc = direct(['stand-in'], capture_output=True)
        raw = (proc.returncode, proc.stdout, proc.stderr)
    except Exception as exc:
        raw = f'raised {exc!r}'
    expect('control: a byte child writes exactly the known bytes to stdout and stderr and exits with the'
           ' stand-in code 7', raw == (7, byte_out, byte_err), f'got {raw!r}')
    try:
        proc = direct(['stand-in'], capture_output=True, encoding='utf-8')
        explicit = (proc.returncode, proc.stdout, proc.stderr)
    except Exception as exc:
        explicit = f'raised {exc!r}'
    expect('control: an explicit utf-8 of the caller wins at this boundary and decodes both streams to exactly'
           ' the expected text', explicit == (7, text_out, text_err), f'got {explicit!r}')
    # Without an encoding the cp1252 decoder refuses byte 0x81: subprocess.run raises on POSIX; on
    # Windows its reader thread fails (reported on stderr, captured here) and leaves no output.
    with contextlib.redirect_stderr(io.StringIO()):
        try:
            proc = direct(['stand-in'], capture_output=True, text=True)
            legacy = (proc.returncode, proc.stdout, proc.stderr)
        except UnicodeDecodeError:
            legacy = 'UnicodeDecodeError'
        except Exception as exc:
            legacy = f'raised {exc!r}'
    expect('control: text capture that names no encoding decodes as cp1252 at this boundary and cannot give'
           ' the expected text',
           started == [None, 'utf-8', 'cp1252'] and (legacy == 'UnicodeDecodeError' or (
               isinstance(legacy, tuple) and legacy[0] == 7 and legacy[1:] != (text_out, text_err))),
           f'got {legacy!r}, decoders {started!r}')

    # The runner: one existing test, whose process is a byte child that exits 1.
    runner = load_runner()
    fake = FakeProcesses(outcomes={'parse': 1})
    started = []
    boundary = types.SimpleNamespace(run=byte_child(fake.run, started), monotonic=fake.monotonic)
    try:
        code, report, err = run_main(runner, boundary, '--only', 'parse')
    except Exception as exc:   # a decoding error is a wrong result, never a pass
        code, report, err = f'raised {exc!r}', None, ''
    report = report or {}
    row = (report.get('results') or [{}])[0]
    expect('a Lua test whose process writes UTF-8 bytes and exits 1 is one FAIL row (exit 1, 0.5 s of 45 s)'
           ' holding exactly the decoded stdout and stderr; one byte child ran instead of Lua, exit 1',
           code == 1 and err == '' and fake.calls == [('parse', 45)] and len(started) == 1
           and fake.commands == [['/stand-in/luajit', 'tests/prototype/parse.lua']]
           and len(report.get('results') or []) == 1 and report.get('failed') == 1 and report.get('passed') == 0
           and row.get('status') == 'FAIL' and row.get('exit') == 1 and row.get('seconds') == 0.5
           and row.get('timeout_seconds') == 45 and row.get('stdout') == text_out and row.get('stderr') == text_err,
           f'exit {code!r}, stdout {row.get("stdout")!r}, stderr {row.get("stderr")!r}, decoders {started!r},'
           f' runner stderr {err.strip().splitlines()[-1:]!r}')

    # tools/ci_check.py: its Lua runner process is a byte child that exits 17 and writes no report.
    started = []
    runner_exit_17 = ('LUA RUNNER FAILED: tools/run_prototype_tests.py exited 17; the run is not accepted,'
                      ' whatever its report shows')
    no_report_line = 'RESULT: the runner wrote no report; nothing is counted as passed'

    def byte_runner(ci):
        ci.subprocess.run = byte_child(ci.subprocess.run, started)

    result = ci_check_call(None, prepare=byte_runner, runner_exit=17)
    expect('a Lua runner whose process writes UTF-8 bytes, exits 17 and writes no report: ci_check prints'
           ' exactly its decoded stdout and stderr, then the runner failure and the no-report result; one byte'
           ' child ran, no Python test started and nothing counts as passed, exit 1',
           result.code == 1 and len(result.calls) == 1 and len(started) == 1 and result.report is None
           and result.out[-4:] == [text_out, text_err, runner_exit_17, no_report_line]
           and not any(line.startswith(('python: ', 'passed ')) or line in ('runner out', 'runner err')
                       for line in result.out),
           f'exit {result.code!r}, last {result.out[-4:]!r}, decoders {started!r}')

    # ci_check started in another directory with a relative --output: the runner, which ci_check
    # starts in the repository root, must be given the file the caller named.
    relative_shard = ['parse', 'boot']
    code, out, asked, named = relative_output_call(controlled_report(relative_shard, {}), relative_shard)
    expect('ci_check started in another directory with a relative --output hands the runner the file the'
           ' caller named, reads the report there and passes the shard',
           code == 0 and asked == named and 'RESULT: the runner wrote no report; nothing is counted as passed' not in out,
           f'exit {code!r}, runner was asked to write {str(asked)!r}, caller named {str(named)!r}, last {out[-1:]!r}')

    if failures:
        print('RESULT: FAILED:', '; '.join(failures))
        return 1
    print('RESULT: per-test timeouts, result rows, counts, exit status, ci_check timing lines, the registered'
          ' Python tests and the UTF-8 decoding of captured runner and ci_check output behave as declared; no'
          ' Lua runtime or Python test file was started, only tiny byte-emitter children')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
