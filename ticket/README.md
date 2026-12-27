# Ticket check

Fails when a pull request links no open ticket. `Closes #12`, `Fixes #12`, `Resolves #12` and `Part of #12` in the description count, and so do `owner/repo#12` and the address of the issue. Only Dependabot's own pull requests need none.

It is a step of the job every repository of devoptixnl already requires, `ci-passed`, so it costs no build minutes of its own:

```yaml
  ci-passed:
    permissions:
      issues: read
      pull-requests: read
    steps:
      - name: The pull request links an open ticket
        if: always()
        uses: devoptixnl/.github/ticket@main
```

`always()` shows a missing ticket and a failed test in the same run. The action decides itself when there is something to check: it passes on main and for a release made from main, and fails for a run started by hand on a branch, which would otherwise report a green `ci-passed` without a ticket. A workflow that runs on releases also gives the job `contents: read`.

It also warns when the section `Proof` is missing or empty. That fails nothing: the check sees that something is written there, and the reviewer judges whether it proves the change. A pull request opened by a bot, such as a release, gets no warning.

After adding a ticket, press **Re-run failed jobs**: the description is read again and only `ci-passed` repeats. Closing or removing a ticket does not turn a green check red until the next push.

The action lives in this public repository because a public repository cannot use an action from a private one. Every repository uses `@main`, so a change here reaches all of them at once; `quorum.hcl` leaves it to the Infra team. `ticket/check.test.sh` runs the check against a fake `gh`.
