# Quickstart: check the feature by hand

Run from the root of the feature worktree. Never run `tests/test_marketplace_install.sh`, `make test-install` or `make release`: they uninstall the real plugin or publish.

## 1. A tampered state file runs nothing

```bash
mkdir -p /tmp/spex-063/.specify && cd /tmp/spex-063 && git init -q .
printf '%s' '{"mode":"ship","stage":"plan","stage_index":"a[$(touch /tmp/spex-063/owned)]","total_stages":8}' > .specify/.spex-state
echo '{}' | bash <worktree>/spex/scripts/spex-ship-statusline.sh; ls owned
```

Expected: no ship line, and `owned` does not exist.

## 2. A mode change makes a verification stale

`sh spex/scripts/spex-verify-record.sh record`, then `chmod +x README.md`, then `... check`. Expected: `"state": "stale"`, exit 1. Undo the `chmod`: `verified` again, and `... describe` prints time, commit and feature.

## 3. The reminder follows the commit's target

See the table in [contracts/scripts.md](contracts/scripts.md). `printf '%s' 'git -C ../other commit -m x' | python3 spex/scripts/hooks/shared/commit_target.py "$PWD"`.

## 4. Suites

```bash
tests/run-suites.sh --list                  # 28 or more, without the marketplace suite
tests/run-suites.sh test_verify_record      # one suite
make test                                   # everything, one at a time (about 15 minutes)
make sync-scripts-check                     # scripts and help files are in sync
```
