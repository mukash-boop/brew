# Claude Instructions for Homebrew/brew

@AGENTS.md

## Extended Guidance for AI Assistants

### Overview

This is the `homebrew/brew` repository — the core of the [Homebrew](https://brew.sh) package manager. It provides the `brew` CLI command, written primarily in Ruby (≥ 3.4) with Bash scripts for performance-critical bootstrapping. It runs on macOS and Linux.

---

## Repository Layout

```
bin/brew                        # Bash entry point; sets up env then delegates to Library/Homebrew/brew.rb
Library/Homebrew/               # Core Ruby logic (see below)
Library/Homebrew/cmd/           # User-facing brew commands (e.g. install, upgrade, search)
Library/Homebrew/dev-cmd/       # Developer/maintainer commands (e.g. audit, bottle, pr-pull, lgtm)
Library/Homebrew/cask/          # Cask DSL, installer, auditor, artifact handling
Library/Homebrew/bundle/        # brew bundle / Brewfile support
Library/Homebrew/cli/           # CLI argument parser (CLI::Parser, CLI::Args)
Library/Homebrew/extend/        # Monkey-patches on stdlib classes (Array, String, Pathname, etc.)
Library/Homebrew/extend/os/     # macOS- and Linux-specific overrides of core classes
Library/Homebrew/language/      # Language helpers (Java, Node, Perl, PHP, Python)
Library/Homebrew/livecheck/     # brew livecheck version-checking strategies
Library/Homebrew/rubocops/      # Custom RuboCop cops for formula/cask style enforcement
Library/Homebrew/services/      # brew services (launchd / systemd) support
Library/Homebrew/sorbet/        # Sorbet RBI files and tapioca configuration
Library/Homebrew/test/          # RSpec test suite mirroring lib structure (*_spec.rb)
Library/Homebrew/utils/         # Shared utility modules (curl, git, GitHub API, output, etc.)
completions/                    # Generated shell completions — do not edit manually
docs/                           # User, contributor and maintainer documentation (Markdown)
manpages/                       # Generated man pages — do not edit manually
package/                        # macOS .pkg packaging assets
```

### Key Source Files

| File | Purpose |
|---|---|
| `Library/Homebrew/brew.rb` | Ruby entry point; dispatches commands |
| `Library/Homebrew/brew.sh` | Bash environment bootstrap |
| `Library/Homebrew/abstract_command.rb` | Base class for all `brew` commands |
| `Library/Homebrew/formula.rb` | `Formula` class and DSL |
| `Library/Homebrew/tap.rb` | `Tap` class (third-party repositories) |
| `Library/Homebrew/cask/cask.rb` | `Cask` class |
| `Library/Homebrew/cli/parser.rb` | Argument parsing (`CLI::Parser`) |
| `Library/Homebrew/env_config.rb` | `HOMEBREW_*` environment variable declarations |
| `Library/Homebrew/exceptions.rb` | Homebrew exception hierarchy |

---

## Command Architecture

All user-visible commands live in `Library/Homebrew/cmd/` and developer commands in `Library/Homebrew/dev-cmd/`. Each command is a Ruby file that defines a class inheriting from `AbstractCommand`:

```ruby
# typed: strict
# frozen_string_literal: true

require "abstract_command"

module Homebrew
  module Cmd          # use DevCmd for dev-cmd/
    class MyCmd < AbstractCommand
      cmd_args do
        description "Short description of what the command does."
        switch "--some-flag", description: "What this flag does."
        flag   "--value=",   description: "Accepts a value."
        named_args :formula, min: 1
      end

      sig { override.void }
      def run
        # implementation using args.some_flag?, args.value, args.named, etc.
      end
    end
  end
end
```

- The `cmd_args` block drives both `--help` output and man-page generation.
- Use `safe_system HOMEBREW_BREW_FILE, "other-cmd", *options` to call other brew subcommands rather than `require`-ing them.
- Shell-based commands can also be `.sh` scripts (e.g. `cmd/update.sh`).

---

## Type System (Sorbet)

All non-test Ruby files use [Sorbet](https://sorbet.org) type annotations.

- Every file must start with `# typed: strict` (new code) or the existing sigil.
- Use `sig { ... }` for method signatures.
- Never add Sorbet annotations (`sig`, `typed:`) to RSpec (`*_spec.rb`) files.
- RBI shims live in `Library/Homebrew/sorbet/rbi/`.
- Run `brew typecheck` to validate — it cannot be scoped to individual files.
- Run `brew typecheck --update` to regenerate RBIs after gem updates.

---

## Style and Linting (RuboCop)

Style is enforced by RuboCop with custom cops in `Library/Homebrew/rubocops/`.

- Run `brew style --fix --changed` before committing (or pass specific files).
- Custom cops cover formula-specific conventions (component ordering, homepage, checksums, etc.).
- `# frozen_string_literal: true` is required at the top of every Ruby file.
- nokogiri is disallowed — use `rexml` for XML parsing.

---

## Testing (RSpec)

Tests live in `Library/Homebrew/test/`, mirroring the source structure:
- `Library/Homebrew/cmd/install.rb` → `Library/Homebrew/test/cmd/install_spec.rb`
- `Library/Homebrew/formula.rb` → `Library/Homebrew/test/formula_spec.rb`

### Running tests

```bash
brew tests --changed              # only files changed from main
brew tests --only=cmd/install     # single spec file
brew tests --online --changed     # include network-dependent tests
brew tests --only=cmd/install:42  # start at a specific line
```

### Writing tests

- Use `# frozen_string_literal: true` but **no** Sorbet sigil.
- Prefer one `expect` per unit test; combine expectations only for integration tests with expensive `before` setup.
- Limit `:integration_test` tagged tests to one per file (they are slow).
- Use shared examples (`it_behaves_like "parseable arguments"`) where applicable.
- Sandbox setup: in restricted environments, copy `$(brew --cache)/api/` to `tmp/cache/api/` and `export HOMEBREW_CACHE` to that path before running tests.

---

## OS-Specific Code

Platform differences are handled via the `extend/os/` mechanism rather than `if OS.mac?` guards sprinkled throughout core logic:

- `Library/Homebrew/extend/os/mac/` — macOS overrides
- `Library/Homebrew/extend/os/linux/` — Linux overrides

These files reopen existing classes to add or override methods for the target platform. Prefer this pattern over inline conditionals when adding platform-specific behaviour.

---

## Formula and Cask DSL

- **Formulae**: subclass `Formula`. See `Library/Homebrew/formula.rb` and the [Formula Cookbook](https://docs.brew.sh/Formula-Cookbook).
- **Casks**: use the Cask DSL under `Library/Homebrew/cask/dsl/`. See the [Cask Cookbook](https://docs.brew.sh/Cask-Cookbook).
- Generated completions and man pages must be regenerated with `brew generate-man-completions` after changing command argument definitions.

---

## Dependency and Gem Management

- Gems are declared in `Library/Homebrew/Gemfile` with `require: false` and grouped by use (`:style`, `:tests`, `:sorbet`, etc.).
- nokogiri is explicitly disallowed; use `rexml`.
- Install optional gem groups with `brew install-bundler-gems --groups=<group>`.

---

## Environment Variables

All `HOMEBREW_*` environment variables are declared in `Library/Homebrew/env_config.rb`. Consult this file before adding new env vars to understand naming and documentation conventions.

---

## AI/LLM Contribution Policy

Per `CONTRIBUTING.md`, AI-generated contributions require:
1. Disclosure that AI was used (tool, model) in the PR/issue.
2. Human review of all generated content before requesting maintainer review.
3. The contributor must be able to address all review comments manually.

---

## Quick Reference: Pre-Commit Checklist

```bash
brew typecheck                    # Sorbet type checking (global, always)
brew style --fix --changed        # RuboCop auto-fix for changed files
brew tests --online --changed     # RSpec tests for changed files
# Or run all three at once:
brew lgtm [--online]
```
