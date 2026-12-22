#!/usr/bin/env python3
"""A/B harness for guidance changes: a fixed prompt set, replied to under a
baseline and a changed style, judged blind in shuffled pairs, and reported
against a bar registered before any reply exists. docs/ab-harness.md walks
through a run.

  ab.py init RUN --prompts FILE --baseline ROOT --changed ROOT --bar WINS/PAIRS [--max-losses N] [--model M]
  ab.py status RUN
  ab.py blind RUN [--seed N]
  ab.py judge RUN
  ab.py report RUN

report passes when the changed side reaches the bar's wins, or, for a run
init registered with --max-losses N, when it loses at most N pairs: the test for a change whose
aim is to cost less while replying no worse, where ties are the hoped-for
verdict and a wins bar would fail a change that kept quality.

ROOT is a plugin root, such as this checkout or a worktree. init snapshots its
output style and guidance files into the run, so a later edit to the root
changes nothing about a run already started. The replies come from subagents
of one interactive session that follow RUN/generate.md, one per brief in
RUN/briefs. Briefs, replies, and snapshots name each side by a label, a or b,
drawn at random; the mapping sits in RUN/run.json. The run keeps the prompt set, the replies, and the verdicts, and no
other message text.

Exit codes: 0 done or the bar is met; 1 not yet (replies missing, the bar not
met); 2 a usage error or a run that cannot be read or written. A failed init
leaves no run behind.
"""
import argparse, json, os, random, re, shlex, shutil, subprocess, sys, tempfile

SIDES = ("baseline", "changed")
MODEL = "opus"
LABELS = ("a", "b")


def die(msg):
    sys.stdout.flush()
    print(f"ab.py: {msg}", file=sys.stderr)
    sys.exit(2)


def write(path, text):
    """Writes and closes, so a failed flush raises here rather than after the step is marked done."""
    with open(path, "w") as f:
        f.write(text)


def load(run, name):
    try:
        return json.load(open(os.path.join(run, name)))
    except FileNotFoundError:
        die(f"{run} has no {name}; start a run with ab.py init")
    except ValueError as e:
        die(f"{os.path.join(run, name)} is not valid JSON: {e}")


def blinded(run):
    """Whether blind finished: key.json appears whole, as its last step. Checks the file without reading it."""
    if not os.path.exists(os.path.join(run, "key.json")):
        die(f"{run} is not blinded yet; run ab.py blind first")


def body(style):
    """The style without its frontmatter."""
    return re.sub(r"\A---\n.*?\n---\n+", "", style, flags=re.S)


BRIEF = """\
You are writing one reply in a test of a reply style. Write the reply exactly as you would send it to the user, \
then save it with the Write tool to:

  {reply}

Save only the reply text. You may read and search files to answer, with Read, Grep, and Glob, but change \
nothing: Write is for the reply file alone, and no other tool is yours. In {run}, read only the style files \
under {side}; everything else there belongs to the test, not to your answer.

The style below is your output style: follow it as if it were your system prompt. Where it tells you to run \
`katharsis-exchange-style.sh <type>`, run nothing: read `{side}/script/<type>.txt` instead, or \
`{side}/script/<type>--full.txt` for a run with `--full`. Each file holds exactly what that run prints.

<style>
{style}
</style>
{conversation}
<message>
{message}
</message>
"""

GENERATE = """\
Generate the replies for the A/B run in {run}.

For each file in {run}/briefs, spawn one general-purpose subagent with model {model}, whose whole prompt is \
"Read <file> and do exactly what it says.", with the file's path in place of <file>. Run up to 6 at a time. Each subagent writes its own reply file, so write no reply \
yourself and judge none of them.

When every subagent has finished, run `python3 {ab_q} status {run_q}`. Re-spawn the subagent for each brief it lists \
as missing, once. Then write the status output to {run}/generated.done.
"""


def parse_bar(bar):
    m = re.fullmatch(r"(\d+)/(\d+)", bar)
    if not m or not 1 <= int(m[1]) <= int(m[2]):
        die(f"--bar takes WINS/PAIRS with 1 <= WINS <= PAIRS, got {bar}")
    return int(m[1]), int(m[2])


def check_prompt(i, p, seen):
    if not isinstance(p, dict):
        die(f"prompt {i}: must be an object with an id and a message")
    if not isinstance(p.get("message"), str) or not p["message"].strip():
        die(f"prompt {i}: message must be a non-empty string")
    if not isinstance(p.get("context", ""), str):
        die(f"prompt {i}: context must be a string")
    if not isinstance(p.get("id"), str) or not re.fullmatch(r"[a-z0-9-]+", p["id"]):
        die(f"prompt {i}: id must match [a-z0-9-]+, got {p.get('id')!r}")
    if p["id"] in seen:
        die(f"prompt {i}: id {p['id']!r} is repeated")


def load_prompts(path):
    try:
        prompts = json.load(open(path))
    except (OSError, ValueError) as e:
        die(f"cannot read the prompt set: {e}")
    if not isinstance(prompts, list):
        die("the prompt set must be a JSON list of prompts")
    seen = set()
    for i, p in enumerate(prompts, 1):
        check_prompt(i, p, seen)
        seen.add(p["id"])
    return prompts


def check_root(root):
    if not os.path.isfile(os.path.join(root, "output-styles", "katharsis.md")):
        die(f"{root} has no output-styles/katharsis.md")
    if not os.path.isdir(os.path.join(root, "styles")):
        die(f"{root} has no styles/")
    if not os.access(os.path.join(root, "scripts", "katharsis-exchange-style.sh"), os.X_OK):
        die(f"{root} has no executable scripts/katharsis-exchange-style.sh")


def script_outputs(root, out):
    """What the side's own routing script prints for each type, plain and --full, run against the
    snapshot, so a reply sees what a live run would show it rather than the whole guidance file."""
    script = os.path.join(os.path.abspath(root), "scripts", "katharsis-exchange-style.sh")
    styles = os.path.join(out, "styles")
    types = sorted(f[:-3] for f in os.listdir(styles)
                   if f.endswith(".md") and f[:-3] not in ("README", "katharsis-style-template"))
    os.makedirs(os.path.join(out, "script"))
    with tempfile.TemporaryDirectory() as data:
        env = {**os.environ, "KATHARSIS_DIR": out, "KATHARSIS_DATA": data, "CLAUDE_CODE_SESSION_ID": ""}
        for t in types:
            for name, args in ((t, [t]), (f"{t}--full", ["--full", t])):
                r = subprocess.run([script, *args], env=env, capture_output=True, text=True, timeout=30)
                write(os.path.join(out, "script", f"{name}.txt"), r.stdout + r.stderr)


def write_side(tmp, run, label, root, prompts):
    """Snapshots one side's style and guidance files, then writes its brief for every prompt."""
    snap = os.path.join(run, "sides", label)
    out = os.path.join(tmp, "sides", label)
    shutil.copytree(os.path.join(root, "output-styles"), os.path.join(out, "output-styles"))
    shutil.copytree(os.path.join(root, "styles"), os.path.join(out, "styles"))
    script_outputs(root, out)
    style = body(open(os.path.join(out, "output-styles", "katharsis.md")).read())
    style = style.replace("~/.claude/katharsis/", snap + "/")
    for p in prompts:
        ctx = p.get("context")
        conv = f"\n<conversation>\n{ctx}\n</conversation>\n" if ctx else ""
        name = f"{p['id']}-{label}"
        write(os.path.join(tmp, "briefs", name + ".md"), BRIEF.format(
            reply=os.path.join(run, "replies", name + ".md"), run=run, side=snap,
            style=style.strip(), conversation=conv, message=p["message"]))


def fill_run(tmp, run, prompts, roots, meta):
    for d in ("briefs", "replies"):
        os.makedirs(os.path.join(tmp, d))
    for s, root in roots.items():
        write_side(tmp, run, meta["labels"][s], root, prompts)
    write(os.path.join(tmp, "prompts.json"), json.dumps(prompts, indent=1))
    write(os.path.join(tmp, "run.json"), json.dumps(
        {**meta, "roots": {s: os.path.abspath(r) for s, r in roots.items()}}, indent=1))
    write(os.path.join(tmp, "generate.md"), GENERATE.format(
        run=run, model=meta["model"], run_q=shlex.quote(run), ab_q=shlex.quote(os.path.abspath(__file__))))


def create_run(run, prompts, roots, meta):
    """Built beside RUN and renamed into place last, so a failure leaves no partial run."""
    tmp = None
    try:
        os.makedirs(os.path.dirname(run), exist_ok=True)
        tmp = tempfile.mkdtemp(dir=os.path.dirname(run), prefix=".ab-init-")
        fill_run(tmp, run, prompts, roots, meta)
        os.rename(tmp, run)
    except (OSError, ValueError, subprocess.TimeoutExpired) as e:
        if tmp:
            shutil.rmtree(tmp, ignore_errors=True)
        die(f"cannot write {run}: {e}")


def init(a):
    run = os.path.abspath(a.run)
    if os.path.exists(run):
        die(f"{run} already exists")
    wins, pairs = parse_bar(a.bar)
    if a.max_losses is not None and not 0 <= a.max_losses <= pairs:
        die(f"--max-losses takes a count from 0 to {pairs}, got {a.max_losses}")
    prompts = load_prompts(a.prompts)
    if pairs != len(prompts):
        die(f"the bar is out of {pairs} pairs, but the prompt set has {len(prompts)} prompts")
    roots = {"baseline": a.baseline, "changed": a.changed}
    for root in roots.values():
        check_root(root)
    # The generator sees only the label, so no path it reads or writes names its side.
    drawn = random.SystemRandom().sample(LABELS, 2)
    bar = {"wins": wins, "pairs": pairs, **({} if a.max_losses is None else {"max_losses": a.max_losses})}
    meta = {"bar": bar, "model": a.model, "labels": dict(zip(SIDES, drawn))}
    create_run(run, prompts, roots, meta)
    ceiling = "" if a.max_losses is None else f", at most {a.max_losses} losses"
    print(f"run {run}: {len(prompts)} prompts, {2 * len(prompts)} briefs, bar {wins} of {pairs}{ceiling}")


def missing(run):
    out = []
    for p in load(run, "prompts.json"):
        for l in LABELS:
            f = os.path.join(run, "replies", f"{p['id']}-{l}.md")
            if not os.path.isfile(f) or not open(f).read().strip():
                out.append(f"{p['id']}-{l}")
    return out


def status(a):
    run = os.path.abspath(a.run)
    total = 2 * len(load(run, "prompts.json"))
    gone = missing(run)
    line = f"{total - len(gone)} of {total} replies written"
    print(line + (f"; missing: {' '.join(gone)}" if gone else ""))
    return 1 if gone else 0


def blind(a):
    run = os.path.abspath(a.run)
    prompts = load(run, "prompts.json")
    if os.path.exists(os.path.join(run, "key.json")):
        print(f"{run} is already blinded; the order stays as first drawn")
        return 1
    gone = missing(run)
    if gone:
        whole = len({p["id"] for p in prompts} - {g.rsplit("-", 1)[0] for g in gone})
        print(f"{whole} of {len(prompts)} pairs complete; write the missing replies first: {' '.join(gone)}")
        return 1
    labels = load(run, "run.json")["labels"]
    seed = a.seed if a.seed is not None else random.SystemRandom().randrange(2**32)
    rng = random.Random(seed)
    order = prompts[:]
    rng.shuffle(order)
    pairs = [{"pair": n, "prompt": p["id"], "first": rng.choice(SIDES)} for n, p in enumerate(order, 1)]
    # A blind cut short leaves judge/ without key.json, which appears whole as the last step; start over.
    shutil.rmtree(os.path.join(run, "judge"), ignore_errors=True)
    os.makedirs(os.path.join(run, "judge"))
    for k, p in zip(pairs, order):
        second = SIDES[1 - SIDES.index(k["first"])]
        # A reply that cites its snapshot names its label; the judge sees one token for both.
        reply = lambda s: re.sub(re.escape(os.path.join(run, "sides")) + r"/[ab]\b", "<side>",
                                 open(os.path.join(run, "replies", f"{p['id']}-{labels[s]}.md")).read().strip())
        conv = f"## Conversation so far\n\n{p['context']}\n\n" if p.get("context") else ""
        write(os.path.join(run, "judge", f"{k['pair']:02d}.md"),
            f"# Pair {k['pair']} of {len(pairs)}\n\n{conv}## Message\n\n{p['message']}\n\n"
            f"===== Reply 1 =====\n\n{reply(k['first'])}\n\n===== Reply 2 =====\n\n{reply(second)}\n")
    write(os.path.join(run, "key.json.tmp"), json.dumps({"seed": seed, "pairs": pairs}, indent=1))
    os.replace(os.path.join(run, "key.json.tmp"), os.path.join(run, "key.json"))
    print(f"blinded {len(pairs)} pairs into {os.path.join(run, 'judge')}")


def verdicts(run, total):
    """The first verdict recorded for each of pairs 1..total. Any other line, such as one cut
    short by a killed judge, is skipped."""
    f = os.path.join(run, "verdicts.jsonl")
    out = {}
    for l in open(f) if os.path.exists(f) else []:
        try:
            v = json.loads(l)
        except ValueError:
            continue
        if (isinstance(v, dict) and type(v.get("pair")) is int and 1 <= v["pair"] <= total
                and v.get("pick") in ("1", "2", "tie")):
            out.setdefault(v["pair"], v["pick"])
    return out


def ask_pick(n, total):
    """Asks until the answer is a pick; None at end of input."""
    ask = f"Pair {n} of {total}. Better reply: 1, 2, or t for a tie: "
    try:
        while True:
            ans = input(ask).strip().lower()
            if not sys.stdin.isatty():
                print()
            pick = {"1": "1", "2": "2", "t": "tie"}.get(ans)
            if pick is not None:
                return pick
            print("Answer 1, 2, or t.")
    except EOFError:
        print()
        return None


def append_verdict(log, n, pick):
    # A line cut short by a killed judge gets its own line ended first.
    cut = os.path.exists(log) and os.path.getsize(log) and not open(log).read().endswith("\n")
    with open(log, "a") as f:
        f.write(("\n" if cut else "") + json.dumps({"pair": n, "pick": pick}) + "\n")


def show_pair(run, n):
    try:
        print(open(os.path.join(run, "judge", f"{n:02d}.md")).read())
    except FileNotFoundError:
        die(f"{run}/judge has no {n:02d}.md; the blind output is incomplete")


def judge(a):
    """Shows each unjudged pair from RUN/judge alone; the key is never read here."""
    run = os.path.abspath(a.run)
    blinded(run)
    total = len(load(run, "prompts.json"))
    done = set(verdicts(run, total))
    log = os.path.join(run, "verdicts.jsonl")
    for n in range(1, total + 1):
        if n in done:
            continue
        show_pair(run, n)
        pick = ask_pick(n, total)
        if pick is None:
            break
        append_verdict(log, n, pick)
        done.add(n)
    print(f"{len(done)} of {total} pairs judged")
    return 0 if len(done) == total else 1


def report(a):
    run = os.path.abspath(a.run)
    bar = load(run, "run.json")["bar"]
    blinded(run)
    first = {k["pair"]: k["first"] for k in load(run, "key.json")["pairs"]}
    vs = verdicts(run, len(first))
    print(f"{len(vs)} of {len(first)} pairs judged")
    # Counts read between verdicts would unblind the pair just judged, so they wait for the last one.
    if len(vs) < len(first):
        print("result: inconclusive")
        return 1
    wins = losses = ties = 0
    for n, pick in vs.items():
        if pick == "tie":
            ties += 1
        elif (pick == "1") == (first[n] == "changed"):
            wins += 1
        else:
            losses += 1
    print(f"changed side: wins {wins}, losses {losses}, ties {ties}")
    if "max_losses" not in bar:
        met = wins >= bar["wins"]
        print(f"bar: {bar['wins']} wins of {bar['pairs']}")
    else:
        met = losses <= bar["max_losses"]
        print(f"bar: at most {bar['max_losses']} losses of {bar['pairs']}")
    print(f"result: {'pass' if met else 'inconclusive'}")
    return 0 if met else 1


def main():
    ap = argparse.ArgumentParser(prog="ab.py")
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("init")
    p.add_argument("run")
    p.add_argument("--prompts", required=True)
    p.add_argument("--baseline", required=True)
    p.add_argument("--changed", required=True)
    p.add_argument("--bar", required=True)
    p.add_argument("--max-losses", type=int)
    p.add_argument("--model", default=MODEL, choices=("opus", "sonnet", "haiku", "fable"))
    sub.add_parser("status").add_argument("run")
    p = sub.add_parser("blind")
    p.add_argument("run")
    p.add_argument("--seed", type=int)
    sub.add_parser("judge").add_argument("run")
    sub.add_parser("report").add_argument("run")
    a = ap.parse_args()
    try:
        rc = {"init": init, "status": status, "blind": blind, "judge": judge, "report": report}[a.cmd](a)
    except (OSError, ValueError, KeyError, TypeError) as e:
        die(f"{a.run}: cannot use this run: {e!r}")
    sys.exit(rc or 0)


if __name__ == "__main__":
    main()
