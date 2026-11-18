---
name: review
description: Independent review of a built task. Runs the read-only spec-reviewer subagent plus /code-review (and /security-review on high tier), then loops findings back to build, at most 2 rework loops.
argument-hint: <task key>
---

# factory:review

Stage 5 of 6. Input: a verified branch. Output: a review verdict recorded in the spec.

## 1. Preconditions

The latest verification log run says `Result: pass`. If not, send the user to `/factory:verify`.

## 2. Reviewers

Run these on the branch diff against `Base:` (`git diff <base>...HEAD`):

1. Subagent `spec-reviewer` (Agent tool, `subagent_type: spec-reviewer`). Give it only the spec path, the base branch and the branch name. Do not describe what you built or argue the code is right.
2. `/code-review` at medium effort on the same range. Tier `high` adds `/security-review`; if dependencies changed on high tier also run `dep-vuln-scan`.
3. Tier check: compare changed paths against `high_risk_paths`. A match on a tier below `high` is a blocking finding.

Run 1 and 2 in parallel when possible.

## 3. Triage

Merge findings into one list by severity (`blocking`, `important`, `note`). Show the user the list. Drop style-only items. Re-state "no blocking findings" plainly when true; do not invent findings.

## 4. Rework loop

Blocking or important findings: return to `factory:build` with the list (fix, add the missing test), then `factory:verify`, then re-run this review. At most 2 loops. After the second loop with findings still open, stop and ask the user what to do. Record each loop in the spec under `## Risks / open questions` as `Rework <n>: <finding> -> <fix commit>`.

## 5. Done

Clean review: append `Review: <date>, <n> loops, no blocking findings` to the spec, commit it, and name the next step, `/factory:ship <key>`. On a PR into `develop_branch` this review is the gate for the autonomous merge in `/factory:ship`. A PR into `base_branch` still needs a human.
