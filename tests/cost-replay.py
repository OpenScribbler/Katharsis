#!/usr/bin/env python3
"""Replay Claude Code transcripts to measure Katharsis's own token overhead.

Usage: cost-replay.py [--projects DIR] [--since YYYY-MM-DD] [--until YYYY-MM-DD]
                      [--root PLUGIN_ROOT] [--bar PERCENT]

Reads every transcript under DIR (default ~/.claude/projects) and prices, at
API list prices, what Katharsis added to each main-thread session: the style,
the prompt hook's lines, the guidance the routing script printed, the extra
request a script run made when it was alone in its request, and the request
each Katharsis Stop hold caused. It prices the same sessions a second time as
the plugin at PLUGIN_ROOT (default: this checkout) would have run them: its
style's size, the hook's trimmed lines and attached sections, no guidance printed
by the routing script, which only stamps, and no lone script run.

Prints both totals and the reduction, and exits 0 when the reduction is at
least --bar percent (default 80), 1 when it is not, and 2 on bad arguments.
Transcripts are read, never written, and no message text is printed.

A block of text is priced as written once to the cache on the first request
that carries it, then read from the cache on every later request of its
compaction epoch, or written again on a request that missed the cache. Token
counts come from characters at CPT characters per token.
"""
import argparse, glob, json, os, re, sys, time

CPT = 3.2

# $/MTok: base input, 5m cache write, 1h cache write, cache read, output.
PRICES = [
    ('fable-5-2', (8, 10, 16, .20, 40)), ('mythos-5-2', (8, 10, 16, .20, 40)),
    ('fable-5-1', (10, 12.5, 20, .25, 50)), ('fable', (10, 12.5, 20, 1, 50)),
    ('opus-5-6', (4, 5, 8, .2, 20)), ('opus-5-5', (4, 5, 8, .2, 20)), ('opus', (5, 6.25, 10, .5, 25)),
    ('sonnet-5-6', (2, 2.5, 4, .1, 10)), ('sonnet-5-5', (2, 2.5, 4, .1, 10)), ('sonnet', (2, 2.5, 4, .2, 10)),
    ('haiku-5', (.1, .125, .2, .01, .5)), ('haiku', (1, 1.25, 2, .1, 5)),
]

SCRIPT = re.compile(r'katharsis-exchange-style\.sh\s+[a-z-]+')
STATIC_LINES = ("Classify the user's message by exchange type", "Before sending the reply, re-read")
FIRST_ONLY = ('Autonomy level:', 'Katharsis codes continue')
NOTICE_CHARS = 70  # the stamp-only script's one line and END line


def price(model):
    return next((p for k, p in PRICES if k in (model or '')), None)


def request_cost(usage, p):
    """(input-side USD, output USD) for one request's usage block."""
    split = usage.get('cache_creation') or {}
    w1h = split.get('ephemeral_1h_input_tokens') or 0
    w5m = (usage.get('cache_creation_input_tokens') or 0) - w1h
    cost_in = ((usage.get('input_tokens') or 0) * p[0] + max(w5m, 0) * p[1] + w1h * p[2]
               + (usage.get('cache_read_input_tokens') or 0) * p[3])
    return cost_in / 1e6, (usage.get('output_tokens') or 0) * p[4] / 1e6


def style_body(root):
    text = open(os.path.join(root, 'output-styles', 'katharsis.md'), encoding='utf-8').read()
    return text.split('---', 2)[2] if text.startswith('---') else text


def plugin_sizes(root):
    styles = os.path.join(root, 'styles')
    attach = {os.path.basename(f)[:-3]: len(open(f, encoding='utf-8').read())
              for f in glob.glob(os.path.join(styles, 'attach', '*.md'))}
    return {'style': len(style_body(root)), 'attach': attach}


class Session:
    """One transcript's requests and the Katharsis blocks and extras in it."""

    def __init__(self):
        self.requests = []   # dicts: usage, model, ts, epoch, tools (list of tool_use ids)
        self.by_id = {}
        self.blobs = {'baseline': [], 'changed': []}   # (first request index, chars, epoch)
        self.extras = {'baseline': [], 'changed': []}  # (request index, kind)
        self.katharsis = False
        self.epoch = 0
        self.scripts = {}    # tool_use id -> (request index, type)
        self.attached = set()
        self.fired = set()   # epochs whose prompt hook has fired
        self.pending = []    # request indexes after a lone script run
        self.gone = set()    # those same requests: the changed plugin never makes them,
                             # and the baseline's roundtrip extra already prices them whole


def text_of(content):
    if isinstance(content, str):
        return content
    if isinstance(content, list):
        return ''.join(x.get('text', '') for x in content if isinstance(x, dict))
    return ''


def on_assistant(s, o):
    m = o.get('message') or {}
    rid = o.get('requestId') or m.get('id')
    if not rid:
        return
    if rid not in s.by_id:
        s.by_id[rid] = len(s.requests)
        s.requests.append({'usage': {}, 'model': m.get('model'), 'ts': o.get('timestamp', ''),
                           'epoch': s.epoch, 'tools': []})
    i = s.by_id[rid]
    r = s.requests[i]
    r['usage'] = m.get('usage') or r['usage']
    for c in m.get('content') or []:
        if isinstance(c, dict) and c.get('type') == 'tool_use':
            r['tools'].append(c.get('id'))
            hit = SCRIPT.search(json.dumps(c.get('input', {})))
            if hit:
                s.katharsis = True
                s.scripts[c.get('id')] = i


def changed_hook_lines(lines, first_fire):
    """The lines the changed hook keeps: none on an untyped turn but a
    compaction resume, which keeps all but its untyped line, and the autonomy
    and counters lines only on an epoch's first typed turn."""
    untyped = [l for l in lines if l.startswith('Untyped turn')]
    if untyped and not all(l.startswith('Untyped turn (compaction-resume)') for l in untyped):
        return []
    keep = [l for l in lines if not l.startswith(STATIC_LINES) and not l.startswith('Untyped turn')]
    return keep if first_fire else [l for l in keep if not l.startswith(FIRST_ONLY)]


def attach_for(s, sizes, text):
    """Attached sections the changed hook adds for a fire whose baseline text is text."""
    wanted = []
    if 'Open questions:' in text or 'Recheck ' in text:
        wanted.append('questions')
    if 'Autonomy level:' in text:
        wanted.append('calls')
    chars = 0
    for name in wanted:
        if (s.epoch, name) not in s.attached and name in sizes['attach']:
            s.attached.add((s.epoch, name))
            chars += sizes['attach'][name]
    return chars


def on_prompt_hook(s, sizes, content):
    text = '\n'.join(content)
    nxt = len(s.requests)
    s.blobs['baseline'].append((nxt, len(text), s.epoch))
    lines = text.split('\n')
    if not changed_hook_lines(lines, True) and any(l.startswith('Untyped turn') for l in lines):
        return  # the changed hook stays silent on an untyped turn and waits for a typed one
    first = s.epoch not in s.fired
    s.fired.add(s.epoch)
    kept = '\n'.join(changed_hook_lines(lines, first))
    s.blobs['changed'].append((nxt, len(kept) + attach_for(s, sizes, text), s.epoch))


def on_attachment(s, sizes, a):
    kind = a.get('type')
    nxt = len(s.requests)
    if kind == 'output_style_instructions' and 'katharsis' in (a.get('style') or {}).get('name', '').lower():
        s.katharsis = True
        s.blobs['baseline'].append((nxt, len((a.get('style') or {}).get('prompt', '')), s.epoch))
        s.blobs['changed'].append((nxt, sizes['style'], s.epoch))
    elif kind == 'hook_additional_context' and a.get('hookName') == 'prompt.submit':
        on_prompt_hook(s, sizes, a.get('content') or [])


def is_katharsis_hold(text, scripts_src):
    body = text.split('\n', 1)[1].lstrip('[').strip() if '\n' in text else ''
    return len(body) > 15 and (body[:40] in scripts_src or 'Katharsis' in body[:200])


def on_script_result(s, x):
    i = s.scripts.pop(x['tool_use_id'])
    nxt = len(s.requests)
    s.blobs['baseline'].append((nxt, len(text_of(x.get('content'))), s.epoch))
    alone = len(s.requests[i]['tools']) == 1
    if alone:
        s.extras['baseline'].append((nxt, 'roundtrip'))
        s.extras['baseline'].append((i, 'script-output'))
        s.pending.append(nxt)  # drop_untooled_reads removes it when the turn made no other tool call
        s.gone.add(nxt)
    s.blobs['changed'].append((nxt, NOTICE_CHARS, s.epoch))


def on_user(s, sizes, o, scripts_src):
    m = o.get('message') or {}
    c = m.get('content')
    if o.get('isCompactSummary'):
        s.epoch += 1
    if isinstance(c, list):
        for x in c:
            if isinstance(x, dict) and x.get('type') == 'tool_result' and x.get('tool_use_id') in s.scripts:
                on_script_result(s, x)
    elif isinstance(c, str) and c.startswith('Stop hook feedback') and is_katharsis_hold(c, scripts_src):
        for side in ('baseline', 'changed'):
            s.extras[side].append((len(s.requests), 'hold'))


def read_session(path, sizes, scripts_src):
    s = Session()
    with open(path, errors='ignore') as fh:
        for line in fh:
            if '"timestamp"' not in line:
                continue
            try:
                o = json.loads(line)
            except ValueError:
                continue
            kind = o.get('type')
            if kind == 'assistant':
                on_assistant(s, o)
            elif kind == 'attachment':
                on_attachment(s, sizes, o.get('attachment') or {})
            elif kind == 'user':
                on_user(s, sizes, o, scripts_src)
            elif kind == 'system' and o.get('subtype') == 'compact_boundary':
                s.epoch += 1
    drop_untooled_reads(s)
    return s


def drop_untooled_reads(s):
    """A lone script run followed by a request with no tool call is a no-tool turn:
    the changed plugin skips its script, so its stamp line goes."""
    for nxt in s.pending:
        if nxt < len(s.requests) and not s.requests[nxt]['tools']:
            s.blobs['changed'] = [b for b in s.blobs['changed'] if b[0] != nxt]


def write_rate(usage, p):
    """The cache write rate a request paid: 5m when it wrote only 5m entries, else 1h."""
    w1h = (usage.get('cache_creation') or {}).get('ephemeral_1h_input_tokens') or 0
    return p[1] if (usage.get('cache_creation_input_tokens') or 0) > 0 and w1h == 0 else p[2]


def blob_cost(s, start, chars, epoch, priced):
    tokens, total, first = chars / CPT, 0.0, True
    for j in range(start, len(s.requests)):
        if priced[j] is None or j in s.gone:
            continue
        if s.requests[j]['epoch'] != epoch:
            break
        p, usage = priced[j]
        read = usage.get('cache_read_input_tokens') or 0
        whole = read + (usage.get('cache_creation_input_tokens') or 0) + (usage.get('input_tokens') or 0)
        rate = write_rate(usage, p) if first or read < 0.5 * whole else p[3]
        first = False
        total += tokens * rate / 1e6
    return total


def extra_cost(s, j, kind, priced):
    if j >= len(s.requests) or priced[j] is None:
        return 0.0
    p, usage = priced[j]
    cost_in, cost_out = request_cost(usage, p)
    if kind == 'roundtrip':
        return ((usage.get('cache_read_input_tokens') or 0) * p[3] + (usage.get('input_tokens') or 0) * p[0]) / 1e6
    if kind == 'script-output':
        return cost_out
    return cost_in + cost_out


def session_cost(s, side, since, until):
    priced = [(price(r['model']), r['usage']) if price(r['model']) and since <= r['ts'][:10] < until else None
              for r in s.requests]
    total = sum(blob_cost(s, *b, priced) for b in s.blobs[side])
    return total + sum(extra_cost(s, j, k, priced) for j, k in s.extras[side])


def main(argv):
    ap = argparse.ArgumentParser(prog='cost-replay.py')
    ap.add_argument('--projects', default=os.path.expanduser('~/.claude/projects'))
    ap.add_argument('--since', default='2026-10-22')
    ap.add_argument('--until', default='9999-12-31')
    ap.add_argument('--root', default=os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
    ap.add_argument('--bar', type=float, default=80.0)
    a = ap.parse_args(argv)
    if not os.path.isdir(a.projects):
        print(f'no projects directory at {a.projects}', file=sys.stderr)
        return 2
    sizes = plugin_sizes(a.root)
    scripts_src = ''.join(open(f, errors='ignore').read() for f in glob.glob(os.path.join(a.root, 'scripts', '*')) if os.path.isfile(f))
    try:
        cutoff = time.mktime(time.strptime(a.since, '%Y-%m-%d'))
    except ValueError:
        print(f'--since takes a date as YYYY-MM-DD, got {a.since}', file=sys.stderr)
        return 2
    base = changed = 0.0
    sessions = 0
    for path in glob.glob(os.path.join(a.projects, '*', '*.jsonl')):
        if os.path.getmtime(path) < cutoff:
            continue
        s = read_session(path, sizes, scripts_src)
        if not s.katharsis:
            continue
        sessions += 1
        base += session_cost(s, 'baseline', a.since, a.until)
        changed += session_cost(s, 'changed', a.since, a.until)
    cut = 100 * (1 - changed / base) if base else 0.0
    print(f'sessions: {sessions}')
    print(f'style: {sizes["style"]} chars; attach: {sizes["attach"]}')
    print(f'baseline overhead: ${base:,.4f}')
    print(f'changed overhead: ${changed:,.4f}')
    print(f'reduction: {cut:.1f}% (bar {a.bar:g}%)')
    return 0 if base and cut >= a.bar else 1


if __name__ == '__main__':
    sys.exit(main(sys.argv[1:]))
