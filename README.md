# persona-deploy-jocelyn

Installs the Jocelyn elder-companion persona into a live wintermute `brain.toml` — reversibly, and idempotently.

wintermute-brain v0.22.0 shipped every piece of the elder persona: the forbidden-term list, redline enforcement, the warm-elder register, the name-ceremony introduction. None of it was ever written into a running config. The profile existed; the deployment didn't. This is that step — it applies the `jocelyn` profile, sets the assistant's name and wake word, turns on the redline, and restarts the daemon, with a byte-for-byte backup so any of it can be undone.

## Run it

`deploy.sh` is a bash script; no build step. It defaults to a dry run — it shows you the diff and writes nothing until you pass `--execute`.

```bash
# Preview. Prints the profile diff and the planned overrides, writes nothing.
./deploy.sh --self-name Clara

# Apply it.
./deploy.sh --self-name Clara --execute
```

What `--execute` does, in order:

1. Snapshots `brain.toml` to a timestamped backup in `~/.local/share/persona-deploy-jocelyn/`.
2. Applies the profile via `wmd persona profile apply jocelyn --write` — this injects `forbidden_terms`, the `introduction`, and the warm-elder register.
3. Patches `self_name`, `wake_word`, and `[persona].redline` with a TOML-safe Python edit that leaves the rest of the file untouched.
4. Restarts `wm-brain` (skip with `--no-restart`).
5. Verifies by running `wmd persona profile diff jocelyn` — what remains should be only the name, wake word, and redline you chose.

Run it twice and you get the same file: the patch replaces keys in place rather than appending.

## The name decision

The profile sets `self_name = "jocelyn"` by default, and that default is a trap. Jocelyn is the *principal* — the elderly user — not what the assistant should call itself. Naming the assistant after the user collapses two identities into one, which is exactly the confusion an elder companion should avoid. So `deploy.sh` refuses `--self-name jocelyn` unless you also pass `--allow-principal-name`.

Pick a distinct, warm companion name instead — Clara, Rose, Nora, Wren. Which one is the right one is the principal's call, not the installer's.

## Rollback

```bash
./rollback.sh
```

Restores the most recent timestamped backup byte-for-byte and restarts `wm-brain`. Backups live in `~/.local/share/persona-deploy-jocelyn/`.

## Options

| Flag | Default | Meaning |
|------|---------|---------|
| `--self-name <NAME>` | required | the name the assistant answers to |
| `--wake-word <PHRASE>` | `hey <name>` | voice wake phrase |
| `--redline <phrase\|off>` | `Let me rephrase that.` | redline safe-phrase, or `off` to disable |
| `--dry-run` | default | print the diff, write nothing |
| `--execute` | — | write the config and restart the daemon |
| `--no-restart` | — | write the config but skip the `wm-brain` restart |
| `--allow-principal-name` | — | permit `--self-name jocelyn` (discouraged) |
| `--config <path>` | `~/.config/wintermute/brain.toml` | override the config path (used by the tests) |

## Requirements

- `wmd` (wintermute-brain ≥ v0.22.0) on `$PATH`, or at `~/wintermute/wintermute-brain/target/release/wmd`
- Python 3 (the TOML patch is done in Python to avoid corrupting neighboring sections)
- a systemd user session (for the `wm-brain` restart)

## Where it fits

The deploy half of the Jocelyn elder-persona family on wintermute. This installs the persona; `persona-deploy-doctor` watches it for drift on a schedule; `persona-redline-eval` measures whether the redline actually holds when the model is generating. Install, watch, prove.

## Tests

```bash
tests/run.sh
```

Seven suites — help output, dry-run-writes-nothing, the safety fields after `--execute`, name and redline correctness, the principal-name guard, byte-for-byte rollback, and idempotency. Everything runs in temp dirs; no network, no writes outside `/tmp`.

## License

MIT — Joe Yen <jyen.tech@gmail.com>
