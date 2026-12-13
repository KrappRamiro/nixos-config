# Overnight steps

overnight.sh copies every `*.sh` here into a new night's `queue/` and runs
them in name order. Each file defines two functions:

- `requires`: exit 0 when the step can run now (a model is downloaded, an
  earlier step wrote its choice). A step that cannot run yet waits.
- `run`: the step. It runs in a subshell with overnight-lib.sh loaded,
  `STEP` set to the file name, and its output in `steps/<name>.log`.
  Comparisons set `ARMS` ("name|server flags|suite args") and call
  `compare MODEL REPS TASKSET...`; results go to the night's results.csv
  with label `<step>-<arm>`.

Arms that compare against the deployed configuration with the clean
context reuse `s2-effort-high` from the same night as their base.
