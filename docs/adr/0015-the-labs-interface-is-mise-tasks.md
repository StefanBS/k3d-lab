# The Lab's interface is mise tasks, not just

mise already pins and installs every tool the Lab uses, and CI runs it. The Lab's commands were a `Justfile` with a module per part of the Lab, and `just` was one more tool for mise to install. Every recipe only called one script. So the commands are now tasks in `mise.toml`, run as `mise run <task>`, and `just` is gone.

- A task is one line naming its script, with a description; the script checks its own arguments. mise passes a task's arguments on with their quoting, and passes standard input and the terminal through, so `mise run gpu:ssh 'cat > <path>' < <file>` works as the recipe did.
- A part of the Lab with several tasks prefixes them with its name, as `gpu:join`. `mise tasks` lists them all; just's modules needed a private first recipe each, and a lint check, so that `just gpu` listed rather than ran.
- `mise run` loads `.env` and puts the pinned tools on `PATH`, but `scripts/lib.sh` still does both: scripts are also run directly, as `sudo scripts/host-setup.sh`, which drops both mise and the environment.
- Commands are written in full, `mise run up`, never as mise's shorthand `mise up`: `up` and `doctor` are mise's own commands too, and mise's win.

## Considered Options

- **Keeping just**: shorter commands, but a second tool and file format for what is a list of scripts.
- **mise file tasks**, the scripts themselves as tasks: every executable file in a task folder becomes a task, including the ones only other scripts run, and the descriptions move into each script's header.
