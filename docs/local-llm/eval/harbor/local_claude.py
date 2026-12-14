"""Harbor's Claude Code agent plus the `--tools` flag that claude-local uses.

Harbor's claude-code agent has --allowedTools/--disallowedTools (permission
rules) but not --tools (which tools exist at all). claude-local offers only
Bash, Read, Edit, Write and WebFetch, which also keeps about 15k tokens of
tool descriptions out of every request, so an arm that should match daily use
needs it.

    PYTHONPATH=docs/local-llm/eval/harbor harbor run -a local_claude:LocalClaudeCode \
      --ak tools=Bash,Read,Edit,Write,WebFetch --ak permission_mode=acceptEdits ...

Always pass permission_mode: Harbor's default is bypassPermissions.
"""

from typing import Annotated

from pydantic import Field

from harbor.agents.installed.claude_code import ClaudeCode, ClaudeCodeOptions
from harbor.agents.options import Cli


class LocalClaudeCodeOptions(ClaudeCodeOptions):
    tools: Annotated[str | None, Cli("--tools")] = Field(
        default=None, description="Comma-separated tools Claude Code offers the model."
    )


class LocalClaudeCode(ClaudeCode):
    options_model = LocalClaudeCodeOptions
    options: LocalClaudeCodeOptions
