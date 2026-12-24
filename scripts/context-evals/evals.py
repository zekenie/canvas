#!/usr/bin/env python3
"""Context evals: real changes from this repository's history, asked of Claude Code headless, and what each whole thread costs.

    evals.py run ARM [--runs N] [--jobs N] [--only ID,ID] [--model M] [--effort E]
    evals.py report
    evals.py viewer

A task (tasks.json) is a landed commit. Each run starts from the commit before it, in a clone of its own outside any checkout
(so no other CLAUDE.md is read), with ARM's change applied (arms.json: a shell command run in the clone, or {setup, args}: the command and words added to claude's; a+b is both).
It's asked where that change would go, without editing, and scored by how many of the three source files the commit
changed most its answer names. Measured over the thread: every request's context (input, cache read and cache write),
summed, its largest, how many requests, the first (what a session starts with), and what each tool returned.
Runs sign in with the token in ~/.claude-eval-token (`claude setup-token`), which is never printed.
"""
import json, math, os, random, re, shutil, signal, statistics, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = subprocess.run(['git', 'rev-parse', '--path-format=absolute', '--git-common-dir'], cwd=HERE, capture_output=True, text=True).stdout.strip()
HOME = os.path.expanduser('~/Library/Caches/InfiniteCanvas/context-evals')
SOURCE = re.compile(r'(?!(Tests|docs|history|\.claude)/).*\.swift$')


def git(*words, cwd=HERE):
    return subprocess.run(['git', *words], cwd=cwd, capture_output=True, text=True, check=True).stdout


def facts(task):
    """The prompt and the answer key of a task, from its commit."""
    subject = git('log', '-1', '--format=%s', task['commit']).strip()
    changed = []
    for line in git('show', '--numstat', '--format=', task['commit']).splitlines():
        added, removed, path = line.split('\t')
        if SOURCE.match(path):
            changed.append(((int(added) if added != '-' else 0) + (int(removed) if removed != '-' else 0), path))
    key = [os.path.basename(path) for _, path in sorted(changed, reverse=True)[:3]]
    prompt = (f'We want this change in the app:\n\n{subject}\n\n'
              "Don't change any files. Find where in the code this would be done, and answer with the source files "
              'and functions you would change, with a sentence on why for each.')
    return prompt, key


def context(usage):
    """What a request sent: its input, cache read and cache write."""
    return usage.get('input_tokens', 0) + usage.get('cache_read_input_tokens', 0) + usage.get('cache_creation_input_tokens', 0)


def measure(log):
    usage, tools, returned, names, compactions, final = {}, {}, {}, {}, 0, {}
    for line in open(log, encoding='utf-8', errors='replace'):
        try:
            event = json.loads(line)
        except ValueError:
            continue
        kind = event.get('type')
        if kind == 'assistant':
            message = event['message']
            usage[message['id']] = (message.get('usage') or {}, event.get('parent_tool_use_id'))
            for block in message.get('content') or []:
                if block.get('type') == 'tool_use':
                    names[block['id']] = block['name']
                    tools[block['name']] = tools.get(block['name'], 0) + 1
        elif kind == 'user':
            for block in (event.get('message') or {}).get('content') or []:
                if isinstance(block, dict) and block.get('type') == 'tool_result':
                    name = names.get(block.get('tool_use_id'), '?')
                    returned[name] = returned.get(name, 0) + len(json.dumps(block.get('content')))
        elif kind == 'system' and event.get('subtype') == 'compact_boundary':
            compactions += 1
        elif kind in ('result', 'timeout'):
            final = event
    main = [context(u) for u, parent in usage.values() if not parent]
    return {'requests': len(main), 'tokens': sum(main), 'peak': max(main, default=0), 'first': main[0] if main else 0,
            'subagent_tokens': sum(context(u) for u, parent in usage.values() if parent),
            'output': sum(m.get('outputTokens', 0) for m in (final.get('modelUsage') or {}).values()),
            'compactions': compactions, 'tools': tools, 'returned_chars': returned, 'cost_usd': final.get('total_cost_usd'),
            'ended': 'error' if final.get('is_error') else final.get('subtype') or final.get('type') or 'no result', 'answer': final.get('result') or ''}


def arm_spec(table, arm):
    """An arm's setup commands and the words it adds to claude's; `a+b` is both, in order."""
    setups, extra = [], []
    for name in arm.split('+'):
        spec = table[name]
        setup, words = (spec, []) if isinstance(spec, str) else (spec.get('setup'), spec.get('args', []))
        setups += [setup] if setup else []
        extra += words
    return setups, extra


def run_one(arm, spec, task, n, model, effort):
    setups, extra = spec
    name = f"{task['id']}.{arm}.{n}"
    clone = os.path.join(HOME, 'clones', name)
    shutil.rmtree(clone, ignore_errors=True)
    git('clone', '-q', '--shared', '--no-checkout', REPO, clone)
    git('checkout', '-q', task['commit'] + '^', cwd=clone)
    git('remote', 'remove', 'origin', cwd=clone)
    for setup in setups:
        subprocess.run(setup, shell=True, cwd=clone, check=True, env={**os.environ, 'EVALS': HERE})
    if setups:
        git('add', '-A', cwd=clone)
        git('commit', '-q', '--amend', '--no-edit', cwd=clone)  # part of the commit the run starts from, so nothing shows as changed
    prompt, key = facts(task)
    env = {k: os.environ[k] for k in ('HOME', 'PATH', 'USER', 'LOGNAME', 'LANG', 'TMPDIR') if k in os.environ}
    with open(os.path.expanduser('~/.claude-eval-token')) as f:
        env.update(SHELL='/bin/zsh', CANVAS_SOCKET=os.path.join(clone, 'no-app.sock'), CLAUDE_CODE_OAUTH_TOKEN=f.read().strip())
    words = ['claude', '-p', prompt, '--model', model, '--effort', effort, '--output-format', 'stream-json', '--verbose',
             '--no-session-persistence', '--strict-mcp-config', '--setting-sources', 'project',
             '--permission-mode', 'bypassPermissions', *(word.replace('{clone}', clone) for word in extra),
             '--disallowedTools', 'Edit', 'Write', 'NotebookEdit']
    log = os.path.join(HOME, 'logs', name + '.jsonl')
    start = time.time()
    with open(log, 'w') as f:
        process = subprocess.Popen(words, cwd=clone, env=env, stdin=subprocess.DEVNULL, stdout=f, stderr=subprocess.STDOUT, start_new_session=True)
        try:
            process.wait(timeout=task.get('minutes', 25) * 60)
        except subprocess.TimeoutExpired:
            f.write(json.dumps({'type': 'timeout'}) + '\n')
        try:
            os.killpg(process.pid, signal.SIGTERM)  # what it left running, or itself on a timeout
        except ProcessLookupError:
            pass
        process.wait()
    result = {'task': task['id'], 'arm': arm, 'run': n, 'model': model, 'effort': effort, 'seconds': round(time.time() - start),
              **measure(log), 'key': key}
    result['score'] = round(sum(k in result['answer'] for k in key) / max(len(key), 1), 2)
    with open(os.path.join(HOME, 'results', name + '.json'), 'w') as f:
        json.dump(result, f, indent=1)
    shutil.rmtree(clone, ignore_errors=True)
    print(f"{name}: {result['tokens'] / 1000:.0f}k tokens over {result['requests']} requests, score {result['score']}, "
          f"{result['ended']}, {result['seconds']} s", flush=True)


def run(arms, runs=1, jobs=3, only=None, model='claude-opus-5-5', effort='max'):
    """Every task RUNS times on each of ARMS (comma-separated), the arms interleaved; a run that has a result already is skipped."""
    table = json.load(open(os.path.join(HERE, 'arms.json')))
    tasks = [t for t in json.load(open(os.path.join(HERE, 'tasks.json'))) if not only or t['id'] in only.split(',')]
    for folder in ('clones', 'logs', 'results'):
        os.makedirs(os.path.join(HOME, folder), exist_ok=True)
    work = [(arm, arm_spec(table, arm), t, n) for n in range(1, int(runs) + 1) for t in tasks for arm in arms.split(',')
            if not finished(os.path.join(HOME, 'results', f"{t['id']}.{arm}.{n}.json"))]
    print(f'{len(work)} runs, {jobs} at a time', flush=True)
    with ThreadPoolExecutor(int(jobs)) as pool:
        for (arm, _, task, n), done in [(w, pool.submit(run_one, *w, model, effort)) for w in work]:
            try:
                done.result()
            except Exception as error:
                print(f"{task['id']}.{arm}.{n} failed: {error}", flush=True)
    if shutil.which('otel-desktop-viewer'):
        viewer()


def finished(path):
    """Whether a run has a result and ended as it should: one cut short (a timeout, an error such as a usage limit) is run again, and counts for nothing."""
    try:
        return json.load(open(path)).get('ended') == 'success'
    except (OSError, ValueError):
        return False


def report():
    folder = os.path.join(HOME, 'results')
    rows = [json.load(open(os.path.join(folder, p))) for p in sorted(os.listdir(folder)) if p.endswith('.json')]
    short = [f"{r['task']}.{r['arm']}.{r['run']} ({r['ended']})" for r in rows if r.get('ended') != 'success']
    rows = [r for r in rows if r.get('ended') == 'success']
    if short:
        print('left out, as they were cut short (the next run does them again): ' + ', '.join(short))
    arms = list(dict.fromkeys(r['arm'] for r in rows))
    k = lambda x: f'{x / 1000:.0f}k'
    totals = dict.fromkeys(arms, 0)
    print(f"{'task':26}" + ''.join(f'{arm + ": runs, tokens (range), requests, score":>48}' for arm in arms))
    for task in dict.fromkeys(r['task'] for r in rows):
        line = f'{task:26}'
        for arm in arms:
            got = [r for r in rows if r['task'] == task and r['arm'] == arm]
            if not got:
                line += f"{'-':>48}"
                continue
            tokens = [r['tokens'] for r in got]
            totals[arm] += statistics.median(tokens)
            line += (f'{len(got)}, {k(statistics.median(tokens))} ({k(min(tokens))}-{k(max(tokens))}), '
                     f"{statistics.median(r['requests'] for r in got):.0f}, {statistics.mean(r['score'] for r in got):.2f}").rjust(48)
        print(line)
    print('the medians summed: ' + ', '.join(f'{arm} {k(total)}' for arm, total in totals.items()))
    for arm in arms[1:] if arms and arms[0] == 'main' else []:
        both = {t: ([r['tokens'] for r in rows if r['task'] == t and r['arm'] == 'main'], [r['tokens'] for r in rows if r['task'] == t and r['arm'] == arm])
                for t in dict.fromkeys(r['task'] for r in rows)}
        both = {t: v for t, v in both.items() if v[0] and v[1]}
        if both:
            change, often = shuffled(both)
            print(f'{arm} against main, per task in the middle: {100 * (math.exp(change) - 1):+.0f}% over {len(both)} tasks; '
                  f'shuffled labels make a change as big {often:.0%} of the time')


def shuffled(both, times=20000):
    """The mean over tasks of the log ratio of the arm's runs to main's, and how often shuffling the labels within each task gives one as big."""
    def change(split):
        return statistics.mean(statistics.mean(math.log(x) for x in b) - statistics.mean(math.log(x) for x in a) for a, b in split)
    seen, rng, more = change(both.values()), random.Random(1), 0
    for _ in range(times):
        split = []
        for a, b in both.values():
            pool = rng.sample(a + b, len(a) + len(b))
            split.append((pool[:len(a)], pool[len(a):]))
        more += abs(change(split)) >= abs(seen) - 1e-12
    return seen, more / times


def steps(log):
    """A run's log as steps: each request, with the context it sent, and each tool call; and when the run began and ended."""
    found, calls, times = {}, {}, []
    for line in open(log, encoding='utf-8', errors='replace'):
        try:
            event = json.loads(line)
        except ValueError:
            continue
        times += [event['written_at']] if 'written_at' in event else []
        if event.get('type') == 'assistant':
            message, parent = event['message'], event.get('parent_tool_use_id')
            found.setdefault(message['id'], {'kind': 'model', 'name': message.get('model'), 'source_step_id': message['id'], 'parent_step_id': parent,
                                             'start_time': event.get('timestamp'), 'input_tokens': context(message.get('usage') or {})})
            for block in message.get('content') or []:
                if block.get('type') == 'tool_use':
                    found[block['id']] = calls[block['id']] = {'kind': 'tool', 'name': block['name'], 'source_step_id': block['id'],
                                                               'turn_step_id': message['id'], 'parent_step_id': parent, 'start_time': event.get('timestamp')}
        elif event.get('type') == 'user':
            for block in (event.get('message') or {}).get('content') or []:
                if isinstance(block, dict) and block.get('tool_use_id') in calls:
                    calls[block['tool_use_id']].update(end_time=event.get('timestamp'), status='error' if block.get('is_error') else 'ok')
    return [{k: v for k, v in step.items() if v is not None} for step in found.values()], times[:1] + times[-1:]


def viewer():
    """Every run so far, in OTel Desktop Viewer's evals: a run there for each arm, a case for each task, and each run a result of it,
    graded by how many of the key's files it found, with its requests and tool calls as steps. Sent again, a run replaces what was sent of it."""
    tasks, prompts = {t['id']: t for t in json.load(open(os.path.join(HERE, 'tasks.json')))}, {}
    folder, path = os.path.join(HOME, 'results'), os.path.join(HOME, 'viewer.jsonl')
    with open(path, 'w') as out:
        for p in sorted(os.listdir(folder)):
            if not p.endswith('.json'):
                continue
            try:
                r, name = json.load(open(os.path.join(folder, p))), p[:-len('.json')]
            except ValueError:
                continue  # a run writing it now; the next send has it
            if r['task'] not in prompts:
                prompts[r['task']] = facts(tasks[r['task']])[0] if r['task'] in tasks else None
            done, (start, end) = steps(os.path.join(HOME, 'logs', name + '.jsonl'))
            ok = r['ended'] == 'success'
            out.write(json.dumps({
                'evaluation': 'context-evals', 'experiment': r['arm'], 'source': 'jsonl', 'source_eval_id': f"context-evals {r['arm']}",
                'model': r['model'], 'agent': 'claude-code', 'prompt_variant': r['arm'],
                'case_id': r['task'], 'input': prompts[r['task']], 'target': r['key'], 'source_result_id': name, 'repeat_index': r['run'] - 1,
                'status': 'ok' if ok else 'error', 'error_message': None if ok else r['ended'], 'output': r['answer'],
                'start_time': start, 'end_time': end, 'duration_s': r['seconds'],
                'input_tokens': r['tokens'], 'output_tokens': r['output'], 'cost': r['cost_usd'], 'cost_currency': 'USD',
                'grades': [{'name': 'key_files_found', 'score': r['score']}],
                'extras': {k: r[k] for k in ('effort', 'peak', 'first', 'requests', 'subagent_tokens', 'compactions', 'tools', 'returned_chars')},
                'steps': done}) + '\n')
    if subprocess.run(['otel-desktop-viewer', 'import', path]).returncode:
        print('not sent: is OTel Desktop Viewer open?')


if __name__ == '__main__':
    command, *rest = sys.argv[1:]
    positional = [w for w in rest if not w.startswith('--')]
    options = dict(re.match(r'--([^=]+)=(.*)', w).groups() for w in rest if w.startswith('--'))
    {'run': run, 'report': report, 'viewer': viewer}[command](*positional, **options)
