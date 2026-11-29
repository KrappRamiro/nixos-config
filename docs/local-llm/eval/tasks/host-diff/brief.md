Question: which Home Manager modules are enabled (enable = true) for the `desktop` host but not for the `thinkpad` host, and which are enabled for `thinkpad` but not for `desktop`? The host settings are in hosts/desktop/home.nix and hosts/thinkpad/home.nix; note that some modules are enabled inside a block like `name = { enable = true; ... };`. Only consider top-level modules, but mention sub-options that differ if you notice them.

End the report with a JSON block listing only the top-level modules, exactly like this (module names as they appear before `.enable` or before `= {`):

```json
{"desktop_only": ["..."], "thinkpad_only": ["..."]}
```
