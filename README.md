# Agentic

Highly opinionated skills for coding agents packaged as plugins for Claude Code and GitHub Copilot CLI.

## Plugins

### `ethos`

The core skills, optimized for everyday work.

#### General working

- [`foundational-coding-principles`](./plugins/ethos/skills/foundational-coding-principles/SKILL.md)<br/>Sets the coding principles every plan and change must follow.

#### Implementation flow

- [`decision-dialogue`](./plugins/ethos/skills/decision-dialogue/SKILL.md)<br/>Refines an idea into an approved plan through a Q&A with the user.
- [`implement-plan`](./plugins/ethos/skills/implement-plan/SKILL.md)<br/>Implements an approved plan created by the `decision-dialogue` skill.
- [`ship-change`](./plugins/ethos/skills/ship-change/SKILL.md) <mark>[beta]</mark><br/>Ships a change from a feature branch through commits and a pull request to a squash merge.

#### Documentation

- [`context-authoring`](./plugins/ethos/skills/context-authoring/SKILL.md) <mark>[beta]</mark><br/>Creates and edits `docs/context/`, the record of why the code is the way it is, and keeps it current.
- [`contract-authoring`](./plugins/ethos/skills/contract-authoring/SKILL.md) <mark>[beta]</mark><br/>Creates and edits `docs/contract/`, the architecture overview of the code, and keeps it current.
- [`guidance-authoring`](./plugins/ethos/skills/guidance-authoring/SKILL.md)<br/>Creates and edits `README.md`, `CONTRIBUTING.md`, `AGENTS.md` and `CLAUDE.md`, the guidance for people and agents across the repository, and keeps them current.

#### File formats

- [`markdown-authoring`](./plugins/ethos/skills/markdown-authoring/SKILL.md)<br/>Creates and edits any Markdown file.
- [`workflow-authoring`](./plugins/ethos/skills/workflow-authoring/SKILL.md)<br/>Creates and edits GitHub Actions workflows and reusable actions/workflows.

### `empty-house-refactoring`

- [`empty-house-refactoring`](./plugins/empty-house-refactoring/skills/empty-house-refactoring/SKILL.md) <mark>[beta]</mark><br/>Rewrites a repository from its idea in an emptied checkout.

### `list-github-findings`

- [`list-github-findings`](./plugins/list-github-findings/skills/list-github-findings/SKILL.md)<br/>Lists every open code scanning, secret scanning, Dependabot and code quality finding of the current GitHub repository.

## Installation

To set up or update the plugins, run the installer inside each Git repository that should use them.

On Linux and macOS:

```sh
curl -fsSL https://raw.githubusercontent.com/lennartmoeller/agentic-plugins/main/install.sh | bash
```

On Windows, download [install.ps1](https://raw.githubusercontent.com/lennartmoeller/agentic-plugins/main/install.ps1), review it, change to the repository, and run it in Windows PowerShell 5.1:

```powershell
Set-Location C:\path\to\your\repository
Unblock-File -LiteralPath "$HOME\Downloads\install.ps1"
& "$HOME\Downloads\install.ps1"
```

Administrator privileges are not required.
PowerShell's `RemoteSigned` execution policy may block unsigned scripts downloaded from the Internet.
`Unblock-File` removes the Internet zone marker without modifying the script or changing the execution policy.
Only unblock the script after reviewing its contents and verifying its source.

The Windows installer needs Git but not Bash or `jq`.
Copilot CLI runs the skills' scripts in PowerShell, which finds `sh` only on `PATH`, so for Copilot CLI the installer offers to add Git's `bin` folder to your user `PATH`.

### What the installer does

The installer asks for Claude Code or Copilot CLI and for each plugin, then enables the chosen plugins for this repository only in `.claude/settings.json` or `.github/copilot/settings.json`.
The tools download the plugins from this repository into their own plugin cache in your home directory, never into the repository:

| Tool | When the plugins are downloaded | How they update |
|---|---|---|
| Claude Code | During the installer run, through `claude plugin install --scope project` | Automatically, or at once when you run the installer again |
| Copilot CLI | When you next start `copilot` in the repository and trust the folder | When you run the installer again |

A plugin in the cache is active only in repositories whose settings enable it, so `copilot plugin list` shows it with `"enabled": false`.
Commit the settings file so everyone working in the repository gets the same plugins.

## Change it

[CONTRIBUTING.md](./CONTRIBUTING.md) describes how to try, check and publish a change.

## License

[MIT](./LICENSE)

`context-authoring` is inspired by [Keep the Why](https://github.com/oliver-zehentleitner/keep-the-why) by Oliver Zehentleitner.
