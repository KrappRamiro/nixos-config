# An agent reviews specs and plans, not the user

The user does not read design specs or implementation plans. After writing
or changing one, launch an AI agent to review it critically against the
real code (citing file:line), verify its main claims yourself, and fix the
spec with what holds up. Then report to the user only a short summary of
what changed and the decisions that are genuinely theirs.

Never ask "do you want to read it first?". This replaces any skill step
that asks the user to review a written spec or plan.
