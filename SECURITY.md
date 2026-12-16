# Security policy

## Supported versions

Only the latest release gets fixes. Update with:

```bash
claude plugin marketplace update claude-op && claude plugin update op-secrets@claude-op
```

## Reporting a vulnerability

Report privately through GitHub:
[**Report a vulnerability**](https://github.com/dimasorik/claude-op/security/advisories/new).
Please don't open a public issue for these:

- a command that the hook lets through and that shows a secret value to the agent, when the agent writes it
  in an ordinary way, for example while doing a normal task, not on purpose;
- a way to make the hook rewrite a command into something other than what was asked, such as command injection
  through a reference or a `.env.op` file;
- anything that writes secret values to the audit log or to the state files.

Include the command, the plugin version, `op --version`, your OS and the bash version. Use made-up secrets.
You'll get an answer within a week.

## Out of scope

The plugin prevents accidental exposure. As the README says, it doesn't stop an agent that is
determined to get around it, for example with a script in `python -c` that writes the value somewhere.
Such cases are welcome as ordinary issues, so they can be weighed against false positives.
