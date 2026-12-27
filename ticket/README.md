# Ticket check

Fails when a pull request links no open ticket. `Closes #12`, `Fixes #12`, `Resolves #12` and `Part of #12` in the description count, and so do `owner/repo#12` and the address of the issue. Only Dependabot's own pull requests need none.

Each repository of devoptixnl has this file as `.github/workflows/ticket.yml`:

```yaml
name: Ticket

# pull_request_target runs this file as it is on main, so a pull request cannot
# change its own check. It checks out no code and can only read.
on:
  pull_request_target:
    types: [opened, synchronize, reopened, edited]

permissions:
  contents: read
  issues: read
  pull-requests: read

jobs:
  ticket:
    runs-on: ${{ vars.CI_RUNNER || 'ubuntu-slim' }}
    steps:
      - uses: devoptixnl/.github/ticket@<commit> # main, <date>
```

The action lives in this public repository because a public repository cannot use an action from a private one. Closing a ticket does not turn a green check red: it runs again only when the pull request changes.

`ticket/check.test.sh` runs the check against a fake `gh`.
