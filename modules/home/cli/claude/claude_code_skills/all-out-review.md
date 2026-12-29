---
name: all-out-review
description: Use when the user asks for an aggressive, exhaustive or many-angle review of a design, plan, decision, script or change ("con todo", "revisalo a fondo", "muchas veces", "desde muchos ángulos", "buscale errores", "go all out", "tear it apart"), or when they will have to defend the result in front of others. Not for a quick look or a normal pull request review.
---

# All-out review

Fresh reviewers attack the work in rounds, each round attacks the corrected version, and the result can be defended with evidence.
Invoking this skill is the user's permission to start several subagents and to work alone until the end.

## 1. Prepare

- Copy the work to a scratch folder as `v1`. If it is only an idea, write it down first: problem, goal, proposal, known risks.
- Write your own suspicions in a private file. Never put them in a prompt: they bias the reviewers. Use them at the end to see what nobody found.
- Put everything in a folder that survives a reboot if the user will need the evidence.

## 2. Round 1: three to five reviewers in parallel, one angle each

These two angles are always there:

- **Is it worth it?** Compare with the simplest version and with doing nothing. **Measure how often the case really happens** (git history, logs, metrics) and what each occurrence costs.
- **Break it.** Look for the worst silent failure: the sequence that ends in success with a wrong result. Prototype it in scratch and run many sequences.

Choose the rest for the subject: official documentation of every external claim, security and permissions, operation and recovery, concurrency, cost, the reader who has no context.

Every prompt has these parts:

1. The path of the work and of the code. "Trust the code, not the documents."
2. One angle, with concrete things to look at. Other angles belong to others.
3. **The real target.** Name where this will really run, and ask whether it holds there and not only in the example, fork or fixture.
4. Permissions: read only, where scratch files go, no subagents, stop every process it starts, and what to do if a command is blocked: skip it and say so.
5. Evidence for every finding: a concrete scenario plus `file:line`, a quoted official URL, or the output of something it ran. Without that it is "unverified".
6. The report: findings by severity with the smallest fix, what holds up, what could not be checked, and a one-line verdict. Word limit.

## 3. Verify and correct

- Reports are claims. Open the line, the page or the output of every serious finding, or run it again. Agreement between reviewers is not proof.
- **Recount every number that will reach the user**, and look at the sample behind it: period, size, whether it is comparable.
- Decide the shape first: if the simple option wins, stop patching the other one.
- Write the next version, not a list of patches. Say what was discarded and why.

## 4. More rounds

Send the corrected version to **at least two new reviewers**: one attacks what changed, one reads the whole from start to end. Corrections bring their own errors.
Stop when a round brings no new serious finding that you can confirm. After four rounds with serious findings, the approach is wrong: say so.
While reviewers work, tell the user in a few lines what each round found. Do not wait for their answer.

## 5. Deliver

- The verdict first, "do not do it" included.
- What changed between versions and why, in a short table.
- **Correct out loud anything you told the user before that turned out wrong.**
- What nobody tested, and the decisions that are the user's.

If the user has to defend it, or asks for everything, write a document with: summary, likely questions with honest answers, how it was measured and the limits of the sample, every round with its findings, the experiments with their numbers, what was discarded, what was not tested, and how to repeat it. Copy the evidence and the unedited reports of the reviewers out of the temporary folder first.

Then send the document and the evidence to one last new reviewer: a sceptical reader who checks every number against the evidence, asks the ten hardest questions and marks what an outsider cannot follow. Fix it before the user presents it.
