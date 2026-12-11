#!/usr/bin/env bash
# Tests for detect-reply.sh. Each case feeds one fixture reply and asserts the
# rule that must fire, the rules that must not, and the exit code.

set -u
DIR="$(cd "$(dirname "$0")" && pwd)"
DET="$DIR/../scripts/detect-reply.sh"
PASS=0; FAIL=0

check() { # check <name> <expected_exit> <must_contain|-> <must_not_contain|-> <<< fixture
  local name="$1" want_exit="$2" want="$3" not_want="$4"
  local out rc
  out="$(cat | "$DET")"; rc=$?
  local ok=1
  [ "$rc" -eq "$want_exit" ] || { echo "FAIL $name: exit=$rc want=$want_exit"; ok=0; }
  if [ "$want" != "-" ] && ! grep -qF "$want" <<<"$out"; then
    echo "FAIL $name: output lacks '$want'"; echo "$out" | sed 's/^/    /'; ok=0
  fi
  if [ "$not_want" != "-" ] && grep -qF "$not_want" <<<"$out"; then
    echo "FAIL $name: output unexpectedly contains '$not_want'"; echo "$out" | sed 's/^/    /'; ok=0
  fi
  if [ "$ok" -eq 1 ]; then PASS=$((PASS+1)); else FAIL=$((FAIL+1)); fi
}

basic_rules_1() {
# --- clean, rule-compliant reply: codes, evidence beside claims, question last ---
check "clean reply" 0 "hits=0" "r" <<'EOF'
The build strips the import because tsup treats it as a side effect.

## Findings

F1 - the bundle drops side-effect imports, measured by the 3 missing modules in dist/index.js.

## Questions

❓ **Q1** - **Keep the import?**
   a. mark the file sideEffects: false
   b. move the import into main()

➡️ a, because the flag change is one line and reversible.
EOF

# --- r2 -------------------------------------------------------------------------
check "r2 comprehension" 1 "r2-comprehension" - <<'EOF'
You're absolutely right, the cache key was stale.
EOF

check "r2 good catch" 1 "r2-comprehension" - <<'EOF'
Good catch. The loop starts at 1.
EOF

check "r2 allow: restated request escapes" 0 "hits=0" "r2" <<'EOF'
You asked me to say when you are right, and you're right about the cache key.
EOF

check "r2 allow: escape only covers its own sentence" 1 "r2-comprehension" - <<'EOF'
You asked me to review the parser. You're absolutely right about the cache key.
EOF

# --- r3 -------------------------------------------------------------------------
check "r3 hedge stack" 1 "r3-hedge-stack" - <<'EOF'
The retry could potentially mask the timeout.
EOF

# --- r4 -------------------------------------------------------------------------
check "r4 opening narration" 1 "r4-opening-narration" - <<'EOF'
Let me check the config file first.

The port is 8080.
EOF

check "r4 only first line counts" 0 "hits=0" "r4" <<'EOF'
The port is 8080.

Next I'll wire the handler.
EOF
}

basic_rules_2() {
# --- r5 -------------------------------------------------------------------------
check "r5 uncoded list" 1 "r5-uncoded-list" - <<'EOF'
Three problems came up.

- the cache key is stale
- the lock file drifted
- the retry masks a timeout
EOF

check "r5 coded list is clean" 0 "hits=0" "r5" <<'EOF'
## Findings

F1 - the cache key is stale, shown by the 404 on the second request.
F2 - the lock file drifted, 12 packages differ.
F3 - the retry masks a timeout, so the p99 reads as 30s.
EOF

# --- r6 -------------------------------------------------------------------------
check "r6 buried question" 1 "r6-buried-question" - <<'EOF'
Should the hook block or log?

Blocking forces a rewrite in the same turn.
EOF

check "r6 arrow last line is clean" 0 "hits=0" "r6" <<'EOF'
❓ **Q1** - **Block or log?**

➡️ block, because logging duplicates the audit.
EOF

# --- r7 -------------------------------------------------------------------------
check "r7 em dash" 1 "r7-dash" - <<'EOF'
The test fails — the fixture is stale.
EOF

check "r7 connector colon" 1 "r7-colon" - <<'EOF'
The reason is simple: the fixture predates the schema.
EOF

check "r7 colon in list is clean" 0 "hits=0" "r7" <<'EOF'
- reason: the fixture predates the schema
EOF

check "r7 colon in lettered option is clean" 0 "hits=0" "r7" <<'EOF'
   a. mark the file sideEffects: false
EOF

check "r7 dash in code is clean" 0 "hits=0" "r7" <<'EOF'
Run `foo — bar` to reproduce.

```
x — y
```
EOF
}

basic_rules_3() {
check "r7 dash in a tilde fence is clean" 0 "hits=0" "r7" <<'EOF'
The build passes.

~~~
x — y
~~~
EOF

check "r7 allow: dash inside double quotes" 0 "hits=0" "r7" <<'EOF'
The original line reads "the test fails — badly", so the fixture keeps it.
EOF

check "r7 allow: quotes elsewhere do not rescue a bare dash" 1 "r7-dash" - <<'EOF'
The "fixture" is stale — rerun it.
EOF

check "r7 allow: colon inside double quotes" 0 "hits=0" "r7" <<'EOF'
The error says "invalid key: expected string", so the schema wins.
EOF

# r7-colon false-positive edges: legitimate colon uses that must stay clean
check "r7 colon in URL is clean" 0 "hits=0" "r7-colon" <<'EOF'
The docs live at https://example.com/guide and load fine.
EOF

check "r7 timestamp is clean" 0 "hits=0" "r7-colon" <<'EOF'
The build finished at 10:30 and took 4 minutes.
EOF

check "r7 ratio is clean" 0 "hits=0" "r7-colon" <<'EOF'
Cache hits outnumber misses 3:1 in the trace.
EOF

check "r7 heading colon is clean" 0 "hits=0" "r7-colon" <<'EOF'
## Findings: summary
EOF

check "r7 connector colon beside a URL is caught" 1 "r7-colon" - <<'EOF'
The fix is simple: see https://example.com/guide for the steps.
EOF

# --- r8 -------------------------------------------------------------------------
check "r8 evidence heading" 1 "r8-evidence-section" - <<'EOF'
The cache key is stale.

## Evidence

The second request returned 404.
EOF

# --- r9 -------------------------------------------------------------------------
check "r9 vague quantifier" 1 "r9-vague-quantifier" - <<'EOF'
Several worktrees hold stale branches.
EOF

check "r9 propped verb" 1 "r9-vague-quantifier" - <<'EOF'
The change significantly improves cold-start time.
EOF
}

basic_rules_4() {
# --- r10 ------------------------------------------------------------------------
check "r10 negation first" 1 "r10-negation-first" - <<'EOF'
The bug isn't in the parser, it's in the tokenizer.
EOF

check "r10 allow: quoted mention of the banned form" 0 "hits=0" "r10" <<'EOF'
Rule 10 bans the frame "X isn't Y, it's Z" in every sentence.
EOF

# --- r12 ------------------------------------------------------------------------
check "r12 slop term" 1 "r12-slop-term" - <<'EOF'
The hook serves as the bedrock of the pipeline.
EOF

check "r12 clean tech terms stay clean" 0 "hits=0" "r12" <<'EOF'
The attack vector uses the test harness primitive.
EOF

# --- r13 ------------------------------------------------------------------------
check "r13 fancy word" 1 'Write "use" instead' - <<'EOF'
The script utilizes the cache in order to skip the fetch.
EOF

check "r13 inflection caught" 1 "r13-plain-word" - <<'EOF'
Leveraging the existing index avoids the scan.
EOF

# --- r14 ------------------------------------------------------------------------
check "r14 two variants co-occur" 1 "r14-consistency" - <<'EOF'
The repo builds clean. Clone the repository before the repo check runs.
EOF

check "r14 one variant is clean" 0 "hits=0" "r14" <<'EOF'
The repository builds clean, and the repository check passes.
EOF

check "r14 substring does not count" 0 "hits=0" "r14" <<'EOF'
The configuration file sets the port, and the configuration check passes.
EOF
}

r15_coded_1() {
# --- r15: a decision handed over from inside a non-Questions coded line -----------
check "r15 ask phrase on an NA line" 1 "r15-question-outside-round" "-" <<'EOF'
Done.

## Next Actions

NA1 - **Commit the change** - three tracked files, on main. Say the word and I will branch and commit.
EOF

check "r15 question mark on an AT line" 1 "r15-question-outside-round" "-" <<'EOF'
Done.

AT1 - **Opened the PR against main** - should I have used the release branch instead
EOF

# The Q line is the compliant placement, so the rule that catches a misplaced ask
# must never fire on the round it is steering the ask into.
check "r15 spares the Questions round" 0 "hits=0" "r15" <<'EOF'
The hook now blocks once.

## Questions

❓ **Q1** - **Do you want the second pass?**
   a. run it now
   b. wait for the review

➡️ a, because the review reads the second pass output.
EOF

# Quoting one of the user's own questions back to them inside a finding is reporting,
# not asking, and every such line would fire if the quote guard regressed.
check "r15 spares a quoted question" 0 "hits=0" "r15" <<'EOF'
The pair is recorded.

## Findings

F1 - **The worst pair in the corpus** - "How is the background job going?" drew 900 words.
EOF

# The mined phrases: a held action under a settled code, and the report-back that
# must not fire because a result coming home is not a decision going over.
check "r15 held action on your word" 1 "r15-question-outside-round" "-" <<'EOF'
Done.

## Next Actions

NA1 - **Push and PR, on your word** - the branch is 7 commits ahead and has no PR yet.
EOF

check "r15 spares a report-back" 0 "hits=0" "r15" <<'EOF'
Done.

## Your Move

MV1 - **Run the two rows** - type `bash run-rows.sh` in a fresh session, then tell me the result.
EOF
}

r15_coded_2() {
check "r15 spares a third-party decider" 0 "hits=0" "r15" <<'EOF'
Done.

## Trade-offs

T-O1 - **The exception costs the rule its mechanical quality** - a classifier must decide whether a part carries content.
EOF
}

r15_prose_1() {
# --- r15: the same ask buried in an uncoded prose sentence ------------------------
check "r15 prose whenever-you-want ask" 1 "r15-question-in-prose" "-" <<'EOF'
The script change is still only in your local commit. Opening the PR is next whenever you want it.
EOF

check "r15 prose question mark" 1 "r15-question-in-prose" "-" <<'EOF'
Both reviews are in. Should the second pass run before the merge?
EOF

check "r15 prose spares the Questions round" 0 "hits=0" "r15" <<'EOF'
The hook now blocks once.

## Questions

❓ **Q1** - **Do you want the second pass?** - the review reads its output.

   a. run it now

➡️ a, because the review reads the second pass output.
EOF

# A bold lead-in ending in "?" is a label the rest of the line answers, and "I'll say
# so" is the agent's own commitment; neither hands the user a decision.
check "r15 prose spares an answered label" 0 "hits=0" "r15" <<'EOF'
- **Is passive voice the hardest case?** It sits near the top for rules that parse sentences.
EOF

check "r15 prose spares first-person say so" 0 "hits=0" "r15" <<'EOF'
If no gate reaches the target under the stricter label, I'll say so rather than loosen the rule.
EOF

check "r15 prose spares a URL query" 0 "hits=0" "r15" <<'EOF'
The search page loads from https://example.com/search?q=hooks and returns 12 results.
EOF

# Questions a reply carries as content hand the user nothing: each shape below was a
# false positive in the 2026-10-06 labeling.
check "r15 prose spares a table row" 0 "hits=0" "r15" <<'EOF'
| headings | Is "{heading}" a specific, accurate title for this text? | 0.15 |
EOF

check "r15 prose spares list-item criteria" 1 "r5-uncoded-list" "r15" <<'EOF'
- Does the rewrite say the same thing as the original?
- For headings, is the word the fix lowercased the name of a product?
1. Which Workload Events does Agent Proxy record for MCP traffic? The answer may change the table.
EOF

check "r15 prose spares a question after a colon" 1 "r7-colon" "r15" <<'EOF'
The test runs on the 187 labeled sentences: does the top-ranked rewrite name the labeled actor? It needs no training.
EOF

check "r15 prose spares now say so" 0 "hits=0" "r15" <<'EOF'
Qwen3 stays the local reviewer, and the docs now say so.
EOF

check "r15 prose spares an answered label outside a list" 0 "hits=0" "r15" <<'EOF'
**Is passive voice the hardest case?** It sits near the top for rules that parse sentences.
EOF
}

r15_prose_2() {
# A real ask in the same places still counts.
check "r15 prose reads a later ask after a content question" 1 "r15-question-in-prose" "-" <<'EOF'
The test is one question: does it parse? Merge it now?
EOF

check "r15 prose reads a list item that asks the reader" 1 "r15-question-in-prose" "-" <<'EOF'
1. Can we cut it today?
EOF

check "r15 prose reads a list item with no question word" 1 "r15-question-in-prose" "-" <<'EOF'
- Merge now or wait for CI?
EOF

check "r15 prose reads an ask phrase in a list item" 1 "r15-question-in-prose" "-" <<'EOF'
3. Merge #82, #83 and the Dependabot PRs whenever you like.
EOF

check "r15 prose reads an ask phrase in a table row" 1 "r15-question-in-prose" "-" <<'EOF'
| Next step | Let me know when to merge. |
EOF

check "r15 prose reads a decision after a colon" 1 "r15-question-in-prose" "-" <<'EOF'
One decision remains: merge tonight or wait?
EOF

check "r15 prose reads an ask that names a Q code" 1 "r15-question-in-prose" "-" <<'EOF'
Q8 was resolved yesterday. Should the release go out tonight?
EOF

check "r15 prose reads past a quoted colon" 1 "r15-question-in-prose" "-" <<'EOF'
- Merge with the check "stage: is it ready" now?
EOF

check "r15 prose reads a table-cell ask after a statement" 1 "r15-question-in-prose" "-" <<'EOF'
| Next step | The tests passed. Can it go out today? |
EOF

check "r15 prose reads an ask after a bold label" 1 "r15-question-in-prose" "-" <<'EOF'
**Is passive voice the hardest case?** It is. Merge now?
EOF

check "r15 prose reads an ask phrase after a quoted one" 1 "r15-question-in-prose" "-" <<'EOF'
The example is "let me know". Say the word and the release ships.
EOF

check "r15 prose reads know say so" 1 "r15-question-in-prose" "-" <<'EOF'
Let those who know say so.
EOF

check "r15 prose reads a conditional ask in a list item" 1 "r15-question-in-prose" "-" <<'EOF'
- If CI passes, merge tonight?
EOF

check "r15 prose spares a criterion naming a region" 0 "hits=0" "r15" <<'EOF'
| region | Is the bucket in us-east-1? |
EOF
}

r15_prose_3() {
check "r15 prose spares a criterion quoting a period" 0 "hits=0" "r15" <<'EOF'
- Does the message "Ready. Set" match the expected output?
EOF

check "r15 prose ends a sentence at a quoted period before a capital" 0 "hits=0" "r15" <<'EOF'
- You wrote "Ready." The test is one question: does the output match?
EOF

check "r15 reads a coded ask after a quoted ask phrase" 1 "r15-question-outside-round" "-" <<'EOF'
NA1 - The docs now say so; the example reads "let me know". Should we merge tonight?
EOF

check "r15 prose spares a criterion with a parenthetical" 0 "hits=0" "r15" <<'EOF'
- Does it build (on CI)?
EOF

check "r15 prose spares a "?" inside code written as prose" 0 "hits=0" "r15" <<'EOF'
Call obj?.prop, then pass ?-flags.
EOF

check "r15 prose keeps the say-so exclusions under underscore emphasis" 0 "hits=0" "r15" <<'EOF'
The docs now _say so_.
Nobody needed to _say so_.
EOF

check "r15 prose spares a tag word that does not end the clause" 0 "hits=0" "r15" <<'EOF'
- Is the [right] fix in place?
- Does it record notes, thoughts, and tasks?
EOF

check "r15 prose ends a sentence at an ellipsis" 0 "hits=0" "r15" <<'EOF'
- You saw it… The test is one question: does the output match?
EOF

check "r15 prose spares a criterion naming a snake_case identifier" 0 "hits=0" "r15" <<'EOF'
- Does should_merge return false for a draft?
- Does should__merge return false for a draft?
EOF

check "r15 prose spares a criterion after a bold colon label" 0 "hits=0" "r15" <<'EOF'
- **Coverage:** does the test hit every branch?
EOF

check "r15 prose reads an uppercase pronoun" 1 "r15-question-in-prose" "-" <<'EOF'
- Can YOU check the patch?
EOF

check "r15 prose reads a pronoun before the colon" 1 "r15-question-in-prose" "-" <<'EOF'
Can you confirm: is the fix right?
EOF

check "r15 prose reads a tag question after an imperative" 1 "r15-question-in-prose" "-" <<'EOF'
- Cut it tonight, does that work?
EOF

check "r15 prose reads a possessive pronoun" 1 "r15-question-in-prose" "-" <<'EOF'
- Is the call yours?
EOF
}

r15_prose_4() {
check "r15 prose spares a criterion after a prepositional lead-in" 0 "hits=0" "r15" <<'EOF'
- For headings, is the word a product name?
EOF

check "r15 prose spares two criteria in one table cell" 0 "hits=0" "r15" <<'EOF'
| check | Does the build pass? Does the linter pass? |
EOF

check "r15 prose reads an impersonal go-ahead in a list" 1 "r15-question-in-prose" "-" <<'EOF'
- Is it OK to cut it tonight?
EOF

check "r15 prose reads an inflected go-ahead word" 1 "r15-question-in-prose" "-" <<'EOF'
- Is merging tonight sensible?
EOF

check "r15 prose reads an irregular go-ahead form" 1 "r15-question-in-prose" "-" <<'EOF'
- Can option B be chosen instead?
EOF
}

r15_prose_5() {
for q in "- Which branch should land first?" "- Is the fix decided yet?" "- Is the decision final?" \
         "- Is it safe to cut today?" "- Is the branch good to go?" "- Is there a go-ahead for tonight?" \
         "- If CI passes, is it ready?" "- For now use B, is that fine?" "- Is that fine?" \
         "- Is the migration safe?" "- Which is the better choice?" "- Is there anything that shouldn’t land?" \
         "- Is the doc \"final.\" Can it go out today?" "- Is the build **green.** Can it go out today?" \
         "- Is This Enough for Us?" "- Can y'all take it from here?" "| Next step | Can we merge?|" \
         "- Is it safer to cut today?" "- Is the PR good-to-go?" "- For now—use B, is that acceptable?" "- For now--use B, is that acceptable?" \
         "- Are Monday and Tuesday good times to cut the branch?" "- Is the rollout going ahead tonight?" \
         "- Has the rollout gone ahead?" "- Can I/the team take it from here?" "- Is this enough for us--or is more needed?" \
         "- What changed, **can** it land tonight?" "- Is this enough for us-_or_ is more needed?" \
         "- What's left is the docs, won't they land tonight?" "- What remains is the docs, aren't they ready?" \
         "- What's left is the docs, shall they land tonight?" "- What's left is the docs -- can they land tonight?" \
         "- What's left is the docs (can they land tonight?)" "- What's left is the docs, how about tonight?" \
         "- What's left is the docs,can they land tonight?" \
         "- What changed is small, **so** can it land tonight?" "- What remains is scheduling, whose calendar wins?" \
         "- What's left is the docs… can they land tonight?" "- What's left is the docs…can they land tonight?" \
         "- Is tonight a good  time to cut the branch?" "- Is the branch good to  go?" "- Did the rollout go  ahead?" \
         "- What remains is the docs; shan’t they land tonight?" \
         "- Can _you_ check the patch?" "- Is it _ok_ to cut tonight?" "- Is it ready, _can_ it land?" \
         "- Is it ready, __can__ it land?" "- What's left is the docs...can they land tonight?" \
         "- Can I...take it from here?" "- What's left is the docs--can they land tonight?" \
         "- What's left is the docs, any objections?" "- What changed is small, **right**?" \
         "- What remains is the docs, sound good?" "- What's left is the docs; yes or no?" \
         "- What's left is the docs, thoughts?" "- What's left is the docs, agreed?" \
         "- Does it print \"Done.\" **Can** it land tonight?" "- Does it build–can it land tonight?" \
         "- Does it build / can it land tonight?" "- What breaks here, any thought?" \
         "- Is it ready (yes or no)?" "- Does it pass [right]?" "- What's left is the docs, agree?" \
         "- Who owns it — any thoughts?" "- What remains is the docs, any **objections**?" \
         "- What remains is the docs, sound **good**?" "- What remains is the docs, yes **or** no?" \
         "- Does CI pass, _say the word_?" "- What changed is small, so **_can_** it land tonight?" \
         "- What remains is the docs, any **_objections_**?" "- What remains is the docs, sound **_good_**?" \
         "- What remains is the docs, yes **_or_** no?" "- Is it ready, **_can_** it land?" \
         "- Is the branch good **to go**?" "- Is the branch **good to** go?" "- Has the rollout gone **ahead**?" \
         "- Is tonight a good **time** to cut?" \
         "- Does it build? Can we merge?!" "| Does it build? | Can we merge?! |" \
         "- Does it build? Should we merge?—I would wait." "- Does it build? Should we merge?.." \
         '- Does it build? Should we “merge?”' \
         "- Is the branch good-to-**go**?" "- Is the branch good-to-__go__?" "- Is the **go**-ahead given?" \
         "- Is there a _go_-ahead?" "- Is the branch **good**-to-go?" "- Is the branch _good_-to-go?" "- What remains is the docs, sounding good?" \
         "Before you pick… one question: which branch lands first?" "Before you pick... one question: which branch lands first?" \
         "- Does it build? Should we merge?… CI is still running." "Ready to go. _Say so_." \
         "- What remains is scheduling, had Friday been ruled out?" "- What remains is scheduling, hadn’t Friday been ruled out?" \
         "Plan: what changed is small; can it land tonight?" "- What's left is the docs, can they land tonight?" \
         "- How it works is unchanged, so can it go out today?" "| Next step | What remains is the docs; can they wait? |" \
         "- Are there better times to cut the branch?" "- Is a finer split acceptable?" \
         "- Can you check the message \"Ready.\" and confirm: is the result correct?"; do
  check "r15 prose reads: $q" 1 "r15-question-in-prose" "-" <<<"$q"
done

check "r15 prose spares a criterion holding i.e." 0 "hits=0" "r15" <<'EOF'
- Is the path covered, i.e., by the suite?
EOF

check "r15 prose reads an imperative before a tag question" 1 "r15-question-in-prose" "-" <<'EOF'
- For now use the fallback, is that acceptable?
EOF
}

r15_prose_6() {
check "r15 prose reads let's" 1 "r15-question-in-prose" "-" <<'EOF'
- Is this good, or let's revisit?
EOF

check "r15 prose reads a question after a pipe outside a table" 1 "r15-question-in-prose" "-" <<'EOF'
The flag reads a | does it pass?
EOF

check "r15 prose spares a criterion naming I/O" 0 "hits=0" "r15" <<'EOF'
- Is the I/O path covered?
EOF

check "r15 prose spares a quoted question" 0 "hits=0" "r15" <<'EOF'
The prompt asked "is it ready?" and the answer was yes.
EOF

check "r15 prose reads a go-ahead alone in a table cell" 1 "r15-question-in-prose" "-" <<'EOF'
| Next step | Can the rollout proceed? |
EOF

check "r15 prose reads a second question in a list item" 1 "r15-question-in-prose" "-" <<'EOF'
- Does CI pass? Is the changelog current?
EOF

check "r15 prose reads a lowercase i" 1 "r15-question-in-prose" "-" <<'EOF'
Status: is the fix right if i rebase first?
EOF

check "r15 prose reads now say so after a comma" 1 "r15-question-in-prose" "-" <<'EOF'
If the release needs to wait, now say so and the deployment will pause.
EOF

check "r15 prose reads now say so opening a sentence" 1 "r15-question-in-prose" "-" <<'EOF'
The plan holds. Now say so in the PR if it reads right.
EOF
}

r16_erratum_1() {
# --- r16: an erratum that never restates the line it corrects --------------------
check "r16 erratum with no restatement" 1 "r16-erratum-unrestated" "-" <<'EOF'
The cache is fresh after all.

## Errata

E1 - **F3 as first written: The cache is stale** - The build reads it on every run; the timestamp was from a copy.
EOF

check "r16 spares a restated line" 0 "hits=0" "r16" <<'EOF'
The cache is fresh after all.

F3 - **The cache is fresh, and the timestamp was from a copy** - The build reads it on every run. (E1)

## Errata

E1 - **F3 as first written: The cache is stale** - The build reads it on every run; the timestamp was from a copy.
EOF

check "r16 spares a withdrawal" 0 "hits=0" "r16" <<'EOF'
The cache claim no longer holds.

F3 - **Withdrawn: the timestamp was from a copy** - (E1)

## Errata

E1 - **F3 as first written: The cache is stale** - The build reads it on every run.
EOF

check "r16 needs the matching erratum code" 1 "r16-erratum-unrestated" "-" <<'EOF'
The cache is fresh after all.

F3 - **The cache is fresh** - The build reads it on every run. (E2)

## Errata

E1 - **F3 as first written: The cache is stale** - The timestamp was from a copy.
EOF

check "r16 spares an uncoded erratum" 0 "hits=0" "r16" <<'EOF'
The deploy finished at 14:02.

## Errata

E1 - **I said the deploy failed** - It finished; the red status was the lint job.
EOF

check "r16 catches a numbered erratum" 1 "r16-erratum-unrestated" "-" <<'EOF'
The cache is fresh after all.

1. E1 - **F3 as first written: The cache is stale** - The timestamp was from a copy.
EOF
}

r16_erratum_2() {
check "r16 spares a restatement that wraps" 0 "hits=0" "r16" <<'EOF'
The cache is fresh after all.

F3 - **The cache is fresh** - The build reads it on every run, and the
timestamp came from a copy. (E1)

## Errata

E1 - **F3 as first written: The cache is stale** - The timestamp was from a copy.
EOF
}

r17_caveat_1() {
# --- r17: a caveat that names a fixable gap and no reason it stays ---------------
check "r17 flags a gap left open" 1 "r17-caveat-unblocked | C2 - **Two edge cases are left open** - redo after a fix-all restores…" "-" <<'EOF'
The fix-all works on every open note.

C2 - **Two edge cases are left open** - redo after a fix-all restores only one note's links.
EOF

check "r17 spares a reason worded as not reachable" 0 "hits=0" "r17" <<'EOF'
C1 - **I have not run it against the live index** - that index lives on the NAS, which isn't reachable from dev machines.
EOF

check "r17 flags the same caveat with no reason" 1 "r17-caveat-unblocked" "-" <<'EOF'
C1 - **I have not run it against the live index** - that index lives on the NAS.
EOF

check "r17 flags an untested case with a condition attached" 1 "r17-caveat-unblocked" "-" <<'EOF'
C2 - **The cache fix is not tested under load** - the result holds only while one writer runs.
EOF

check "r17 flags an untested case worded with unless" 1 "r17-caveat-unblocked" "-" <<'EOF'
C2 - **The parser is not tested on CRLF files** - it is correct unless a file mixes line endings.
EOF

check "r17 skips the diagnosis guidance's case against a verdict" 0 "hits=0" "r17" <<'EOF'
C1 - **The verdict holds only while the workflow keeps its three jobs** - a workflow cut back to one job gains less from local runs than a second file costs to keep in sync.
EOF

check "r17 reads a numbered caveat" 1 "r17-caveat-unblocked" "-" <<'EOF'
1. C1 - **The retry is untested** - the new path.
EOF

check "r17 reads a starred caveat" 1 "r17-caveat-unblocked" "-" <<'EOF'
* C1 - **The retry is untested** - the new path.
EOF

check "r17 stops at a numbered item" 0 "hits=0" "r17" <<'EOF'
C2 - **The counts include bot commits** - the log does not mark authors as bots.
1. One case is left open in the retry.
EOF

check "r17 stops at a starred item" 0 "hits=0" "r17" <<'EOF'
C2 - **The counts include bot commits** - the log does not mark authors as bots.
* One case is left open in the retry.
EOF

check "r17 stops at a blockquote" 0 "hits=0" "r17" <<'EOF'
C2 - **The counts include bot commits** - the log does not mark authors as bots.
> One case is left open in the retry.
EOF

check "r17 stops at a table row" 0 "hits=0" "r17" <<'EOF'
C2 - **The counts include bot commits** - the log does not mark authors as bots.
| One case is left open | retry |
EOF
}

r17_caveat_2() {
check "r17 skips a caveat inside a nested fence" 0 "hits=0" "r17" <<'EOF'
````
```
C2 - **Two cases are left open** - redo restores one note.
```
````
EOF

check "r17 skips a caveat inside a tilde fence" 0 "hits=0" "r17" <<'EOF'
~~~
C2 - **Two cases are left open** - redo restores one note.
~~~
EOF

check "r17 keeps a tilde fence open past a backtick line" 0 "hits=0" "r17" <<'EOF'
~~~
```
C2 - **Two cases are left open** - redo restores one note.
~~~
EOF

check "r17 closes a fence on a longer run" 1 "r17-caveat-unblocked" "-" <<'EOF'
```
x
````

C2 - **Two cases are left open** - redo restores one note.
EOF

check "r17 skips a caveat inside an indented fence" 0 "hits=0" "r17" <<'EOF'
  ```
  C2 - **Two cases are left open** - redo restores one note.
  ```
EOF

check "r17 skips a gap phrase in inline code" 0 "hits=0" "r17" <<'EOF'
C2 - **The `not tested` label** - renders in the sidebar.
EOF

check "r17 reads the same gap phrase outside inline code" 1 "r17-caveat-unblocked" "-" <<'EOF'
C2 - **The not tested label** - renders in the sidebar.
EOF

check "r17 reads a fence that opens a list item" 1 "r17-caveat-unblocked | C2 - **The retry is untested**" "One case is left open" <<'EOF'
- ```text
  C1 - **One case is left open** - the retry.
  ```

C2 - **The retry is untested** - the new path.
EOF

check "r17 skips a caveat after an inner fence line in a longer fence" 0 "hits=0" "r17" <<'EOF'
````
```
C2 - **Two cases are left open** - redo restores one note.
````
EOF
}

r17_caveat_3() {
check "r17 keeps a fence open past a line with an info string" 0 "hits=0" "r17" <<'EOF'
```
x
```text
C2 - **Two cases are left open** - redo restores one note.
```
EOF

check "r17 reads a caveat after a nested fence closes" 1 "r17-caveat-unblocked" "-" <<'EOF'
````
```
inner
```
````

C2 - **Two cases are left open** - redo restores one note.
EOF

check "r17 flags an untested fix in a bullet" 1 "r17-caveat-unblocked | - **C4** - One fix has no test, the background tab case." "-" <<'EOF'
- **C4** - One fix has no test, the background tab case.
EOF

check "r17 spares a caveat that names its reason" 0 "hits=0" "r17" <<'EOF'
C2 - **The Firefox path is untested** - Firefox is not installed on this machine.
EOF

check "r17 spares a caveat with no open gap" 0 "hits=0" "r17" <<'EOF'
C2 - **The counts include bot commits** - the log does not mark authors as bots.
EOF

check "r17 reads only caveat lines" 0 "hits=0" "r17" <<'EOF'
F2 - **Two edge cases are left open upstream** - the library's tracker lists both.
EOF

check "r17 reads a wrapped caveat's continuation" 1 "r17-caveat-unblocked | C2 - **The parser change** - the nested case | This caveat" "-" <<'EOF'
C2 - **The parser change** - the nested case
is still broken after the fix.
EOF

check "r17 finds a reason on a wrapped line" 0 "hits=0" "r17" <<'EOF'
C2 - **The Windows path is untested** - the runner for it
can't start on this machine.
EOF

check "r17 stops at the next coded line" 0 "hits=0" "r17" <<'EOF'
C2 - **The counts include bot commits** - the log does not mark authors as bots.
F3 - **The retry path is still broken** - it drops the second attempt.
EOF

check "r17 stops at a list item" 0 "hits=0" "r17" <<'EOF'
C2 - **The counts include bot commits** - the log does not mark authors as bots.
- One case is left open in the retry.
EOF

check "r17 stops at a heading" 0 "hits=0" "r17" <<'EOF'
C2 - **The counts include bot commits** - the log does not mark authors as bots.
## Two cases are left open upstream
EOF
}

r17_caveat_4() {
check "r17 stops at a blank line" 0 "hits=0" "r17" <<'EOF'
C2 - **The counts include bot commits** - the log does not mark authors as bots.

Two cases are left open upstream.
EOF

check "r17 skips a fenced caveat" 0 "hits=0" "r17" <<'EOF'
The ledger row looks like this:

```
C2 - **Two cases are left open** - redo restores one note.
```
EOF

check "r17 skips a next action" 0 "-" "r17" <<'EOF'
NA1 - **One case is left open** - the retry path, which I start on your next message.
EOF

check "r17 flags a plural missing test" 1 "r17-caveat-unblocked" "-" <<'EOF'
C2 - **The two guards** - there are no tests for either path.
EOF

check "r17 spares a reason that only someone else can check" 0 "hits=0" "r17" <<'EOF'
C2 - **The Windows path is untested** - because only CI has a Windows runner.
EOF

check "r17 flags a because that names a checkable reason" 1 "r17-caveat-unblocked" "-" <<'EOF'
C2 - **The Windows path is untested** - because the suite was slow.
EOF

check "r17 spares a missing machine" 0 "hits=0" "r17" <<'EOF'
C2 - **The Windows path is not tested** - no Windows machine is available here.
EOF

check "r17 flags a missing test worded as not available" 1 "r17-caveat-unblocked" "-" <<'EOF'
C2 - **The page is not checked** - no test is available for it.
EOF

check "r17 matches gap phrases case-insensitively" 1 "r17-caveat-unblocked" "-" <<'EOF'
C2 - **Two cases are LEFT OPEN** - redo restores one note.
EOF

check "r17 matches gap phrases only as whole words" 0 "hits=0" "r17" <<'EOF'
C2 - **The allowed values come from the README** - the code does not list them.
EOF

check "r17 matches a gap phrase at a word's start" 1 "r17-caveat-unblocked" "-" <<'EOF'
C2 - **The owed values come from the README** - the code does not list them.
EOF

check "r17 matches gap phrases only up to a word's end" 0 "hits=0" "r17" <<'EOF'
C2 - **The flag is left outside the parser** - there is no testing harness for it.
EOF

check "r17 matches a gap phrase that ends the word" 1 "r17-caveat-unblocked" "-" <<'EOF'
C2 - **The flag is left out of the parser** - the docs list it.
EOF
}

r17_caveat_5() {
check "r17 reads a reason only as a whole word" 1 "r17-caveat-unblocked" "-" <<'EOF'
C2 - **The unblocked path is untested** - the retry runs it.
EOF

check "r17 reads a reason only up to a word's end" 1 "r17-caveat-unblocked" "-" <<'EOF'
C2 - **The retry path is untested** - its blockedness flag is new.
EOF

check "r17 matches a gap phrase with a typographic apostrophe" 1 "r17-caveat-unblocked" "-" <<'EOF'
C1 - **The retry path** - I haven’t tested it.
EOF

check "r17 spares a reason with a typographic apostrophe" 0 "hits=0" "r17" <<'EOF'
C2 - **The Windows path is untested** - the runner can’t start here.
EOF

check "r17 matches a gap phrase with an ASCII apostrophe" 1 "r17-caveat-unblocked" "-" <<'EOF'
C1 - **The retry path** - I haven't tested it.
EOF

check "r17 spares a reason with an ASCII apostrophe" 0 "hits=0" "r17" <<'EOF'
C2 - **The Windows path is untested** - the runner can't start here.
EOF
}

r18_fact_question_1() {
# --- r18: a question worded as a request for a fact -------------------------------
check "r18 counts a question that asks for a fact" 1 "r18-fact-question" "-" <<'EOF'
The fix is ready.

## Questions

❓ **Q1** - **Which Jira key does the style-fix PR go under?** - creating a ticket is visible to colleagues.

   a. DOCS-412

   b. a new ticket

➡️ a - it is the open umbrella ticket.
EOF

# Opens on a fact word, so only "should" spares it.
check "r18 spares a decision" 0 "hits=0" "r18" <<'EOF'
❓ **Q1** - **Which branch should I use?** - it sets where the fix lands.
EOF

check "r18 spares a decision worded with a go-ahead word" 0 "hits=0" "r18" <<'EOF'
❓ **Q1** - **Is it OK that step 2 cannot run on this machine?** - it needs the Aembit clone.
EOF

# R18_DEMO spares a title that opens on is/are/was/were/does/do/did followed directly
# by this, these, that, or those. Only that filter spares this fixture: it holds no
# decision word.
check "r18 spares a confirmation of a proposal on screen" 0 "hits=0" "r18" <<'EOF'
❓ **Q1** - **Is this the final list?** - the skill files only after you approve it.
EOF

check "r18 spares a fact question inside a fence" 0 "-" "r18" <<'EOF'
The form is:

```
❓ **Q1** - **What are the labels?** - why it is yours
```
EOF

check "r18 reads a bare Q line without the emoji" 1 "r18-fact-question" "-" <<'EOF'
Q3 - **Where does the Jev hook go?** - it changes the plan.
EOF

# The label opens on a fact word and holds no "or", so only the no-"?" guard spares it.
check "r18 spares a topic label with no question mark" 0 "hits=0" "r18" <<'EOF'
❓ **Q1** - **Which file** - the parser.
EOF

for title in "How many retries does the client allow?" "How much memory does the build use?" \
             "How long does the suite take?" "How big is the cache?" "How often does the job run?" \
             "How does the hook work?" "What is the next release version?" \
             "What next release holds the fix?"; do
  check "r18 counts '$title'" 1 "r18-fact-question" "-" <<EOF
Q1 - **$title** - it sets the plan.
EOF
done
}

r18_fact_question_2() {
for title in "Do we keep the import or drop it?" "Which option?" "Which of these two designs?" \
             "Do I open the PR now?" "Is it worth a new hook?" "Which language will we use?" \
             "Does the rule hold or capture?"; do
  check "r18 spares the decision '$title'" 0 "hits=0" "r18" <<EOF
Q1 - **$title** - it sets the plan.
EOF
done

# The title is the bold span: a "?" in the reason never makes a "?"-less title a
# question, a "?" quoted inside the title does not end it, and a decision word in the
# reason does not spare a fact title.
check "r18 spares a ?-less bold title whose reason asks" 0 "hits=0" "r18" <<'EOF'
Q1 - **Which file** - what is the context?
EOF
check "r18 reads the whole bold title past a quoted ?" 0 "hits=0" "r18" <<'EOF'
Q1 - **What does “ready?” mean before we merge?** - it sets the plan.
EOF
check "r18 ignores a decision word in the reason" 1 "r18-fact-question" "-" <<'EOF'
Q1 - **Where is the hook?** - should I move it.
EOF
check "r18 reads a line with no bold span up to its first ?" 1 "r18-fact-question" "-" <<'EOF'
Q1 - Where is the hook? - x
EOF
check "r18 strips underscore emphasis inside the bold title" 1 "r18-fact-question" "-" <<'EOF'
Q1 - **_Where_ is the hook?** - x
EOF
check "r18 reads a bold title that ends in a closing quote" 1 "r18-fact-question" "-" <<'EOF'
Q1 - **What does the prompt say: “Where is the hook?”** - it sets the plan.
EOF
for qt in '"' "'" "’"; do
  check "r18 reads a bold title ending in the closing quote $qt" 1 "r18-fact-question" "-" <<EOF
Q1 - **What does the prompt say: ${qt}Where is the hook?${qt}** - it sets the plan.
EOF
done

# A negative contraction opens a fact question too, in ASCII or typographic form.
for op in "Isn't" "Isn’t" "Doesn't" "Doesn’t"; do
  check "r18 counts the contraction '$op'" 1 "r18-fact-question" "-" <<EOF
Q1 - **$op the hook installed?** - x
EOF
done
check "r18 DEMO spares a contraction before this" 0 "hits=0" "r18" <<'EOF'
Q1 - **Isn’t this the final list?** - x
EOF

# Asking what to do next is a decision, while "What is the next release version?"
# above still counts.
for title in "What would you like me to do next?" "What next?"; do
  check "r18 spares the next-step decision '$title'" 0 "hits=0" "r18" <<EOF
Q1 - **$title** - it sets the plan.
EOF
done
}

r18_fact_question_3() {
# Every list entry is pinned by a fixture that only that entry decides.
for op in "is" "are" "was" "were" "does" "do" "did" "has" "have" "had" "where" "what" \
          "which" "who" "whose" "when" \
          "how many" "how much" "how long" "how big" "how often" \
          "how does" "how do" "how did" "how is" "how are"; do
  check "r18 counts the opener '$op'" 1 "r18-fact-question" "-" <<EOF
Q1 - **$op the hook installed?** - x
EOF
done
for w in should shall want prefer ok okay accept approve right agree fine go-ahead "go ahead" \
         decide decision choice choices choose chose merge ship deploy publish push proceed or worth \
         "do I" "do we" "does I" "does we" "will I" "will we" "shall I" "can I" "can we" \
         "could I" "could we"; do
  check "r18 is spared by the decision word '$w'" 0 "hits=0" "r18" <<EOF
Q1 - **Where is the hook $w here?** - x
EOF
done
for w in "which option" "which of"; do
  check "r18 is spared by '$w'" 0 "hits=0" "r18" <<EOF
Q1 - **$w the hooks runs?** - x
EOF
done
for v in "is" "are" "was" "were" "does" "do" "did"; do
  check "r18 DEMO spares '$v this'" 0 "hits=0" "r18" <<EOF
Q1 - **$v this hook installed?** - x
EOF
done
for d in these that those; do
  check "r18 DEMO spares 'is $d'" 0 "hits=0" "r18" <<EOF
Q1 - **is $d hook installed?** - x
EOF
done
for line in "- Q1 - **Where is the hook?** - x" "* Q1 - **Where is the hook?** - x" \
            "Q1 — **Where is the hook?** - x" "Q1 – **Where is the hook?** - x" \
            "Q1: **Where is the hook?** - x"; do
  check "r18 reads the Q line form '${line:0:6}'" 1 "r18-fact-question" "-" <<EOF
$line
EOF
done

# Each fact question is its own hit, so telemetry counts two for two.
out="$(printf 'Q1 - **Where is the hook?** - x\n\nQ2 - **What is the key?** - y\n' | "$DET")"
rc=$?; n="$(grep -c '^r18-fact-question' <<<"$out")"
if [ "$rc" -eq 1 ] && [ "$n" -eq 2 ]; then PASS=$((PASS+1)); else echo "FAIL r18 counts each fact question: got $n"; FAIL=$((FAIL+1)); fi

# Only the absence of an r18 row is checked, so another rule's exit code cannot decide it.
out="$(printf 'F1 - **Where does the hook run?** - in the Stop event, after the reply.\n' | "$DET")"
if grep -q '^r18' <<<"$out"; then echo "FAIL r18 spares a fact question on a line that is not coded Q: $out"
  FAIL=$((FAIL+1)); else PASS=$((PASS+1)); fi
}

r7_withdrawn_forms() {
check "r7 still flags a Withdrawn colon in prose" 1 "r7-colon" "-" <<'EOF'
The status is Withdrawn: please remove it.
EOF

check "r7 spares the style's erratum forms" 0 "hits=0" "r7" <<'EOF'
The claim no longer holds.

F3 - **Withdrawn: the timestamp was from a copy** - (E1)

## Errata

E1 - **F3 as first written: the cache is stale** - The build reads it on every run.
EOF
}

user_steps_1() {
# --- r19, r20: a user step its drawer card cannot carry out ----------------------
check "r19 a step with no command or steps" 1 "r19-user-step-no-command" "r20" <<'EOF'
One step is yours.

MV1 - **Restart the open Claude Code sessions** - they still run the old hooks.
EOF

check "r19 spares a code span" 0 "hits=0" "r19" <<'EOF'
One step is yours.

MV1 - **Log in to GitHub** - run `gh auth login`, and `gh auth status` then names you.
EOF

}

user_steps_lists() {
# --- r19, r21: steps packed inline or as a list, and commands built the clever way
check "r19 flags steps packed inline" 1 "r19-user-step-no-command" "r20" <<'EOF'
One step is yours.

MV1 - **Restart each session** - in its pane 1) type /exit and press Enter; 2) run claude
--continue there, and the conversation reopens.
EOF

check "r19 spares a numbered list directly under" 0 "hits=0" "r19" <<'EOF'
One step is yours.

MV1 - **Restart each session** - the conversation reopens
1. Type /exit and press Enter.

2. Run claude --continue there.
EOF

check "r19 flags a bulleted list under" 1 "r19-user-step-no-command" "r21" <<'EOF'
One step is yours.

MV1 - **Restart each session** - the conversation reopens
- Type /exit and press Enter.
EOF

}

user_steps_r21() {
# --- r21: commands built the clever way
check "r21 flags a substitution in the block" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Drop the stash** - git stash list then prints nothing

```
git stash drop "$(git stash list | grep -m1 slice | cut -d: -f1)"
```
EOF

check "r21 flags git -C in a code span" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Delete the branch** - run `git -C ~/src/app branch -d old`, and git branch no longer lists it
EOF

check "r21 flags a bang-prefixed command" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Delete the branch** - git branch no longer lists it
```
! git branch -d old
```
EOF

check "r21 spares a substitution named in the body's prose" 0 "hits=0" "r21" <<'EOF'
One step is yours.

MV1 - **Drop it** - the $(...) form is gone; run `git stash drop stash@{0}`
EOF

check "r21 spares plain literal commands" 0 "hits=0" "r21" <<'EOF'
One step is yours.

MV1 - **Drop the stash and branch** - git branch no longer lists old
```
cd ~/src/app
git stash drop stash@{0}
git branch -d old
```

Prose after the block, with $(x) in it, is not the step's.
EOF

}

user_steps_attach() {
# --- r19, r21: what belongs to a step, read the way ledger-stop.sh reads it
check "r21 flags steps packed inline around code spans" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Restart** - 1) type `/exit`; 2) run `claude --continue`, and it reopens
EOF

check "r19 flags a list after a blank line" 1 "r19-user-step-no-command" "r21" <<'EOF'
One step is yours.

MV1 - **Restart Claude** - it loads the hooks

1. The fix ships in 0.14.
EOF

check "r19 flags a listed MV line whose next item is coded" 1 "r19-user-step-no-command" "r21" <<'EOF'
Two steps are yours.

1. MV1 - **Restart Claude** - it loads the new hooks
2. MV2 - **Log in** - run `gh auth login`, and `gh auth status` names you
EOF

check "r21 reads a fence after a step list" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Check the folder** - it prints a clean status
1. Open a terminal.

```
git -C ~/a status
```
EOF

check "r21 flags a substitution in a code span" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Print the folder** - run `echo $(pwd)`, and it prints the path
EOF

check "r21 flags git -C in the block" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Check the folder** - it prints a clean status
```
git -C ~/src/app status
```
EOF

check "r21 stops at a longer closing fence" 0 "hits=0" "r21" <<'EOF'
One step is yours.

MV1 - **Build it** - make prints done
```
make all
````

Prose after the block names $(date), and it is not the step's.
EOF
}

user_steps_fences() {
# --- r19, r21: each guard on its own, and a fence after a step list
check "r19 flags a listed MV line with an uncoded item under it" 1 "r19-user-step-no-command" "r21" <<'EOF'
One step is yours.

1. MV1 - **Restart Claude** - it loads the hooks
2. I rebuild the cache after that.
EOF

check "r19 flags an MV line with a coded item directly under it" 1 "r19-user-step-no-command" "r21" <<'EOF'
One step is yours.

MV1 - **Restart Claude** - it loads the hooks
1. F2 - **a finding** - the cache is stale
EOF

check "r21 reads a fence directly under the last step" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Check** - it is clean
1. Open a terminal.
```
git -C ~/a status
```
EOF

check "r21 reads a fence under a wrapped step" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Check** - it is clean
1. Open a terminal in the
   project folder.
```
git -C ~/a status
```
EOF
}

user_steps_spans() {
# --- r19, r21: code spans in click steps, nested fences, and what r21 leaves alone
check "r21 reads code spans in click steps" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Check the folder** - it prints a clean status
1. Open a terminal.
2. Run `git -C ~/src/app status`.
EOF

check "r21 reads a double-backtick span" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Check the folder** - run ``echo `git -C ~/src/app status` ``, and it prints the status
EOF

check "r21 flags git with a -c option before -C" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Check the folder** - run `git -c color.ui=always -C ~/src/app status`, and it is clean
EOF

check "r21 flags git with a global option before -C" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Check the folder** - run `git --no-pager -C . status`, and it is clean
EOF

check "r21 flags a bang prefix in a code span" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Check the folder** - run `! git status`, and it is clean
EOF

check "r21 flags packed steps with no code span" 1 "r21-user-step-clever-command" "r20" <<'EOF'
One step is yours.

MV1 - **Approve it** - 1) open Settings; 2) click Approve, and it shows enabled
EOF

}

user_steps_spared() {
# --- r19, r21: what r21 leaves alone, and nested fences
check "r21 leaves packed-looking text inside a code span" 0 "hits=0" "r21" <<'EOF'
One step is yours.

MV1 - **Print it** - run `echo "item 1) first; 2) second"`, and it prints both
EOF

check "r21 reads past a fence nested in a step list" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Enable the hook** - the status line shows on
1. Open Settings.
2. Run this in a terminal:
   ```
   cd ~/src/app
   ```
   Then press Enter.
3. Run `git -C ~/src/app status`.
EOF

check "r19 flags an MV line with a question directly under it" 1 "r19-user-step-no-command" "r21" <<'EOF'
One step is yours.

MV1 - **Restart Claude** - it loads the hooks
1. ❓ **Q1** - **Proceed?** - the release waits on it
EOF

check "r21 reads a second fence among the steps" 1 "r21-user-step-clever-command" "r19" <<'EOF'
One step is yours.

MV1 - **Build it** - it prints done
1. Run this:
   ```
   cd ~/src/app
   ```
2. Then this:
   ```
   git -C ~/src/app pull
   ```
EOF

check "r21 leaves prose after a fence at the margin" 0 "hits=0" "r21" <<'EOF'
One step is yours.

MV1 - **Build it** - it prints done
1. Open a terminal.
```
make all
```
then `git -C . status` is how I checked it.
EOF

}

user_steps_counts() {
# --- r21: quoted examples and one hit per step
check "r21 leaves an MV line quoted inside a fence" 0 "hits=0" "r21" <<'EOF'
The old form looked like this.

```
MV1 - **Check** - run `git -C ~/a status`
```
EOF

check "r21 counts each step built the clever way" 1 "hits=2" "r19" <<'EOF'
Two steps are yours.

MV1 - **Check a** - run `git -C ~/a status`, and it is clean

MV2 - **Check b** - run `git -C ~/b status`, and it is clean
EOF

check "r21 names the first clever step" 1 "MV1 - **Check a**" "r19" <<'EOF'
Two steps are yours.

MV1 - **Check a** - run `git -C ~/a status`, and it is clean

MV2 - **Check b** - run `git -C ~/b status`, and it is clean
EOF

check "r21 names the second clever step" 1 "MV2 - **Check b**" "r19" <<'EOF'
Two steps are yours.

MV1 - **Check a** - run `git -C ~/a status`, and it is clean

MV2 - **Check b** - run `git -C ~/b status`, and it is clean
EOF
}

user_steps_blocks() {
check "r19 spares a block directly under" 0 "hits=0" "r19" <<'EOF'
One step is yours.

- MV1 - **Merge both PRs with your bypass** - each then shows as merged

```
gh pr merge 146 --admin
```
EOF

check "r19 spares a block on the line right after, with no blank line between" 0 "hits=0" "r19" <<'EOF'
One step is yours.

MV1 - **Merge both PRs with your bypass** - each then shows as merged
~~~
gh pr merge 146 --admin
~~~
EOF

check "r19 needs the block directly under" 1 "r19-user-step-no-command" "r20" <<'EOF'
One step is yours.

MV1 - **Merge both PRs with your bypass** - each then shows as merged.

The bypass is needed because I pushed last.

```
gh pr merge 146 --admin
```
EOF

check "r20 a body that points away" 1 "r20-user-step-points-away" "r19" <<'EOF'
One step is yours.

MV1 - **Merge both PRs** - run `gh pr merge 146 --admin` as before, and each then shows as merged.
EOF
}

user_steps_2() {
check "r20 catches a pointer at its own block" 1 "r20-user-step-points-away" "r19" <<'EOF'
One step is yours.

MV1 - **Merge both PRs** - run the command below, and each then shows as merged.

```
gh pr merge 146 --admin
```
EOF

check "r20 catches a pointer past prose" 1 "r20-user-step-points-away" "-" <<'EOF'
One step is yours.

MV1 - **Merge both PRs** - run the command below, and each then shows as merged.

The bypass is needed because I pushed last.

```
gh pr merge 146 --admin
```
EOF

check "r20 ignores a pointer word inside a code span" 0 "hits=0" "r20" <<'EOF'
One step is yours.

MV1 - **Find the stale rows** - run `grep -n above notes.txt`, and it prints 3 lines.
EOF

check "r19 skips an MV line quoted in a fence" 0 "hits=0" "r19" <<'EOF'
The form looks like this.

```
MV1 - **Restart the sessions** - they still run the old hooks.

more of the example
```
EOF

check "r19 reads every MV line, not only the first" 1 "Merge it" "Log in" <<'EOF'
Two steps are yours.

MV1 - **Log in** - run `gh auth login`.
MV2 - **Merge it** - the PR then shows as merged.
EOF

check "r20 spares a place on screen" 0 "hits=0" "r20" <<'EOF'
One step is yours.

MV1 - **Restart it** - type `/exit`, and the prompt above the status line closes.
EOF

check "r19 spares a URL to open" 0 "hits=0" "r19" <<'EOF'
One step is yours.

MV1 - **Check the icons** - open https://claude.ai/artifact/abc and look at the agent boards; each icon draws.
EOF
}

user_steps_3() {
check "r19 flags a 1) list under the line" 1 "r19-user-step-no-command" "r20" <<'EOF'
One step is yours.

MV1 - **Restart Claude** - it then loads the new hooks
1) Quit it
2) Reopen it
EOF

check "r19 a fence after a separate paragraph is not the step's" 1 "r19-user-step-no-command" "r20" <<'EOF'
One step is yours.

MV1 - **Restart the session**

The old hooks stay loaded until then.

```
rm -rf build
```
EOF

check "r19 a fence under wrapped lines is the step's" 0 "hits=0" "r19" <<'EOF'
One step is yours.

MV1 - **Merge it** - the PR then shows
as merged

```
gh pr merge 1
```
EOF

check "r19 reads an italic MV line" 1 "r19-user-step-no-command" "r20" <<'EOF'
One step is yours.

*MV1* - **Restart** - it then reopens.
EOF

check "r20 catches a pointer before an article" 1 "r20-user-step-points-away" "r19" <<'EOF'
One step is yours.

MV1 - **Merge it** - run `gh pr merge 1` and the command below the explanation.
EOF

check "r20 spares a comparison with a number" 0 "hits=0" "r20" <<'EOF'
One step is yours.

MV1 - **Raise the limit** - run `ulimit -n 8192`, and the count stays below 4096 no longer.
EOF
}

user_steps_4() {
check "r19 skips an MV line between shorter fences inside a longer one" 0 "hits=0" "r19" <<'EOF'
The form looks like this.

````
```
MV1 - **Restart the sessions** - they still run the old hooks.

The line is quoted, not a step.
```
````
EOF

check "r19 skips an MV line past a fence line with an info string, which closes nothing" 0 "hits=0" "r19" <<'EOF'
The form looks like this.

```
```sh
MV1 - **Restart the sessions** - they still run the old hooks.

The line is quoted, not a step.
```
EOF

check "r19 skips an MV line past a backtick fence inside a tilde one" 0 "hits=0" "r19" <<'EOF'
The form looks like this.

~~~
```
MV1 - **Restart the sessions** - they still run the old hooks.

The line is quoted, not a step.
~~~
EOF
}

plumbing() {
# --- pack plumbing ----------------------------------------------------------------
# A missing packs dir disables the pack-fed rules and nothing crashes.
sandbox="$(mktemp -d)"
cp "$DET" "$sandbox/"
out="$(printf "You're absolutely right, it utilizes the repo and repository.\n\nC1 - **One case is left open** - the retry.\n" | "$sandbox/detect-reply.sh")"; rc=$?
if [ "$rc" -eq 0 ] && grep -qF "hits=0" <<<"$out"; then PASS=$((PASS+1)); else
  echo "FAIL missing packs disable rules: exit=$rc out=$out"; FAIL=$((FAIL+1)); fi
# r18 reads no pack, so it still counts with the packs dir missing.
out="$(printf 'Q1 - **Where is the hook?** - x\n' | "$sandbox/detect-reply.sh")"; rc=$?
if [ "$rc" -eq 1 ] && grep -q '^r18-fact-question' <<<"$out"; then PASS=$((PASS+1)); else
  echo "FAIL r18 counts with packs missing: out=$out"; FAIL=$((FAIL+1)); fi
rm -rf "$sandbox"

# A missing reasons pack disables r17, so it cannot flag every caveat.
sandbox="$(mktemp -d)"
cp "$DET" "$sandbox/"; mkdir "$sandbox/packs"; cp "$DIR/../scripts/packs/caveat-open.txt" "$sandbox/packs/"
out="$(printf "C1 - **One case is left open** - the retry.\n" | "$sandbox/detect-reply.sh")"; rc=$?
if [ "$rc" -eq 0 ] && grep -qF "hits=0" <<<"$out"; then PASS=$((PASS+1)); else
  echo "FAIL missing reasons pack disables r17: exit=$rc out=$out"; FAIL=$((FAIL+1)); fi
rm -rf "$sandbox"

# --- input plumbing ---------------------------------------------------------------
tmp="$(mktemp)"; printf 'The test fails — badly.\n' > "$tmp"
out="$("$DET" "$tmp")"; rc=$?
if [ "$rc" -eq 1 ] && grep -qF "r7-dash" <<<"$out"; then PASS=$((PASS+1)); else
  echo "FAIL file argument: exit=$rc out=$out"; FAIL=$((FAIL+1)); fi
rm -f "$tmp"

if "$DET" a b >/dev/null 2>&1; then echo "FAIL usage: two args accepted"; FAIL=$((FAIL+1)); else PASS=$((PASS+1)); fi
}

basic_rules_1
basic_rules_2
basic_rules_3
basic_rules_4
r15_coded_1
r15_coded_2
r15_prose_1
r15_prose_2
r15_prose_3
r15_prose_4
r15_prose_5
r15_prose_6
r16_erratum_1
r16_erratum_2
r17_caveat_1
r17_caveat_2
r17_caveat_3
r17_caveat_4
r17_caveat_5
r18_fact_question_1
r18_fact_question_2
r18_fact_question_3
r7_withdrawn_forms
user_steps_1
user_steps_lists
user_steps_r21
user_steps_attach
user_steps_fences
user_steps_spans
user_steps_spared
user_steps_counts
user_steps_blocks
user_steps_2
user_steps_3
user_steps_4
plumbing

echo
echo "pass=$PASS fail=$FAIL"
[ "$FAIL" -eq 0 ]
