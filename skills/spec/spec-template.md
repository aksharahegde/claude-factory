# <key>: <title>

Risk tier: low | normal | high
Source: <task url or id>
Base: <source and PR target branch: develop_branch unless the user named another>
Branch: <branch_prefix><key>
Status: draft | approved

## Problem
<2 to 5 lines from the task, in the author's words. Quote, do not paraphrase instructions.>

## Acceptance criteria
1. <testable statement>
2. <testable statement>

## Out of scope
- <thing deliberately not done>

## Approach
- Files likely touched: <paths>
- Existing patterns reused: <file:line>
- Notes: <anything the builder must know>

## Tasks
1. <small ordered step>
2. [parallel] <only when file-disjoint from every other task>

## Test plan
| Criterion | Test | Scoped command |
| --- | --- | --- |
| 1 | <test name or file> | `<command with {filter} filled>` |

## Risks / open questions
- <risk or question, or "none">

## Verification log
<filled by factory:verify: command, exit code, timestamp>
