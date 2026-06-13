# persona-deploy-jocelyn

Idempotent installer for the **Jocelyn elder-companion persona** on wintermute.

Applies the built-in `jocelyn` persona profile to `~/.config/wintermute/brain.toml`,
sets the assistant's chosen name and wake word, activates redline enforcement, and
restarts wm-brain — all reversibly.

## Why this exists

Every piece of the elder persona shipped in wintermute-brain v0.22.0 (forbidden-term
list, redline enforcement, warm-elder register, name-ceremony introduction) but none
of it was ever *deployed* to a live config. This tool is the missing link.

## What it does

```
deploy.sh --self-name Clara [--wake-word "hey clara"] [--redline <phrase|off>] [--execute]
```

**Default (dry-run):** prints the planned diff and exits 0 without writing anything.

**With `--execute`:**
1. Snapshots `brain.toml` to a timestamped backup in `~/.local/share/persona-deploy-jocelyn/`
2. Applies the `jocelyn` profile via `wmd persona profile apply jocelyn --write`
   (injects `forbidden_terms`, `introduction`, `register = warm-elder`)
3. Patches `self_name`, `wake_word`, and `[persona].redline` to the chosen values
4. Restarts `wm-brain` (unless `--no-restart`)
5. Verifies the result with `wmd persona profile diff jocelyn`

## The name decision

The `jocelyn` profile sets `self_name = "jocelyn"` by default because **Jocelyn is the
principal** (the elderly user), not what the assistant should call *itself*. Naming the
assistant after the user conflates their identities, which is disorienting.

Choose a distinct companion name: **Clara, Rose, Nora, or Wren** are all good candidates.
Pass `--self-name Clara` (or whatever name you settle on). The installer will refuse
`--self-name jocelyn` unless you also pass `--allow-principal-name`.

Open Question #1 from the persona vision (`visions/persona.md`): the right name is
ultimately Joe's choice and should feel warm and grandmotherly to Jocelyn.

## Rollback

```bash
rollback.sh
```

Restores the most recent timestamped backup byte-for-byte and restarts wm-brain.
Backups live in `~/.local/share/persona-deploy-jocelyn/`.

## Options

| Flag | Default | Description |
|------|---------|-------------|
| `--self-name <NAME>` | required | The name the assistant answers to |
| `--wake-word <PHRASE>` | `hey <name>` | Voice wake phrase |
| `--redline <phrase\|off>` | `"Let me rephrase that."` | Redline safe-phrase or `off` |
| `--dry-run` | (default) | Print diff, write nothing |
| `--execute` | — | Actually write config and restart daemon |
| `--no-restart` | — | Skip wm-brain restart |
| `--allow-principal-name` | — | Allow `--self-name jocelyn` (discouraged) |
| `--config <path>` | `~/.config/wintermute/brain.toml` | Config path override (for tests) |

## Requirements

- `wmd` (wintermute-brain ≥ v0.22.0) on `$PATH` or at
  `~/wintermute/wintermute-brain/target/release/wmd`
- Python 3 (for safe TOML patching)
- systemd user session (for wm-brain restart)

## Tests

```bash
tests/run.sh
```

Runs 7 test suites (20 assertions) entirely in temp dirs.
No network required. No writes outside `/tmp`.

## License

MIT — Joe Yen &lt;jyen.tech@gmail.com&gt;
