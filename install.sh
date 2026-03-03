#!/usr/bin/env bash
set -euo pipefail

# OpenCode Agent Environment Setup
# Installs CLI tools, MCP servers, skills, and global agent instructions.
# Idempotent — safe to re-run.
# Requires: macOS with Homebrew, Go 1.21+

OPENCODE_CONFIG_DIR="${HOME}/.config/opencode"

info() { printf '\033[1;34m==>\033[0m %s\n' "$1"; }
ok()   { printf '\033[1;32m  ✓\033[0m %s\n' "$1"; }
warn() { printf '\033[1;33m  !\033[0m %s\n' "$1"; }

# ---------------------------------------------------------------------------
# 1. CLI tools via Homebrew
# ---------------------------------------------------------------------------
info "Installing CLI tools via Homebrew..."

BREW_PACKAGES=(ast-grep shellcheck scc difftastic yq hyperfine watchexec golangci-lint)

for pkg in "${BREW_PACKAGES[@]}"; do
  if brew list --formula "$pkg" &>/dev/null; then
    ok "$pkg (already installed)"
  else
    brew install "$pkg"
    ok "$pkg"
  fi
done

# ---------------------------------------------------------------------------
# 2. Go tools
# ---------------------------------------------------------------------------
info "Installing Go tools..."

if ! command -v go &>/dev/null; then
  warn "Go not found on PATH — skipping Go tools"
else
  go install mvdan.cc/gofumpt@latest
  ok "gofumpt"

  go install golang.org/x/vuln/cmd/govulncheck@latest
  ok "govulncheck"

  go install honnef.co/go/tools/cmd/staticcheck@latest
  ok "staticcheck"
fi

# ---------------------------------------------------------------------------
# 3. Superpowers skills
# ---------------------------------------------------------------------------
info "Installing Superpowers skills..."

mkdir -p "${OPENCODE_CONFIG_DIR}/skills"

if [ -d "${OPENCODE_CONFIG_DIR}/superpowers/.git" ]; then
  git -C "${OPENCODE_CONFIG_DIR}/superpowers" pull --quiet
  ok "superpowers (updated)"
else
  git clone https://github.com/obra/superpowers.git "${OPENCODE_CONFIG_DIR}/superpowers"
  ok "superpowers (cloned)"
fi

ln -sfn "${OPENCODE_CONFIG_DIR}/superpowers/skills" "${OPENCODE_CONFIG_DIR}/skills/superpowers"
ok "skills symlink"

# ---------------------------------------------------------------------------
# 4. MCP servers (opencode.json)
# ---------------------------------------------------------------------------
info "Configuring MCP servers..."

OPENCODE_JSON="${OPENCODE_CONFIG_DIR}/opencode.json"

if [ -f "$OPENCODE_JSON" ]; then
  # Merge MCP config into existing file using yq (handles JSON)
  yq -i -o json '
    .mcp.context7 = {"type": "remote", "url": "https://mcp.context7.com/mcp"} |
    .mcp.gh_grep  = {"type": "remote", "url": "https://mcp.grep.app"}
  ' "$OPENCODE_JSON"
  ok "opencode.json (merged MCP servers)"
else
  mkdir -p "${OPENCODE_CONFIG_DIR}"
  cat > "$OPENCODE_JSON" <<'JSON'
{
  "$schema": "https://opencode.ai/config.json",
  "mcp": {
    "context7": {
      "type": "remote",
      "url": "https://mcp.context7.com/mcp"
    },
    "gh_grep": {
      "type": "remote",
      "url": "https://mcp.grep.app"
    }
  }
}
JSON
  ok "opencode.json (created)"
fi

# ---------------------------------------------------------------------------
# 5. Global agent instructions (AGENTS.md)
# ---------------------------------------------------------------------------
info "Writing global AGENTS.md..."

AGENTS_MD="${OPENCODE_CONFIG_DIR}/AGENTS.md"

cat > "$AGENTS_MD" << 'MARKDOWN'
# Global Agent Instructions

## Available CLI Tools

The following tools are installed on this machine and should be used when appropriate.

### Code Search & Refactoring

- **ast-grep** (`sg`): Structural code search and refactoring using AST patterns. Supports 20+ languages via tree-sitter. Use instead of regex for code pattern matching.
  - Example: `sg -p 'console.log($$$ARGS)' -l js` to find all console.log calls
  - Example: `sg -p '$PROP && $PROP()' --rewrite '$PROP?.()' -l ts` for refactoring

### Analysis & Validation

- **shellcheck**: Static analysis for shell scripts. Run on any shell scripts before suggesting them to catch common pitfalls.
- **scc**: Fast code counter. Use `scc` to get a quick overview of a codebase (languages, lines of code, complexity).
- **difftastic** (`difft`): Structural diff tool that compares by AST nodes. Use `difft file1 file2` for syntax-aware diffs.

### Data Format Tools

- **yq**: Query and edit YAML, JSON, TOML, and XML files programmatically while preserving comments and formatting. Use for config file manipulation.
  - Example: `yq '.services.web.image' docker-compose.yml`
  - Example: `yq -i '.version = "2.0"' config.yaml`

### Benchmarking

- **hyperfine**: Command-line benchmarking with statistical analysis. Use when comparing performance of commands or optimizations.
  - Example: `hyperfine 'command1' 'command2'`
  - Example: `hyperfine --export-markdown results.md 'make build'`

### File Watching

- **watchexec**: File watcher that executes commands on change. Use for persistent feedback loops during development.
  - Example: `watchexec -e go -- go test ./...` to rerun tests on Go file changes
  - Example: `watchexec -e ts,tsx -- npm run build` to rebuild on TypeScript changes

### Go Development

- **golangci-lint**: Go linter aggregator.
- **gofumpt**: Stricter Go formatter, superset of gofmt. Use for formatting Go code.
- **govulncheck**: Scan Go modules for known vulnerabilities. Run `govulncheck ./...` in Go projects.
- **staticcheck**: Advanced Go static analysis. Run `staticcheck ./...` for additional checks beyond golangci-lint.

## MCP Servers

The following MCP servers are configured in `~/.config/opencode/opencode.json`:

- **context7**: Fetches up-to-date library and framework documentation. Use `context7` tools when you need current docs for a specific library or framework version, rather than relying on training data which may be outdated.
- **gh_grep**: Searches real code on GitHub via grep.app. Use `gh_grep` tools when you need working code examples or want to see how others have implemented a specific pattern or API.

## Behavioral Rules

### Go Projects

- Use `gofumpt` (not `gofmt`) for formatting Go code.
- Run `golangci-lint run ./...` to validate changes before considering Go work complete.
- Run `govulncheck ./...` when `go.mod` or `go.sum` are modified.
- Run `staticcheck ./...` for additional static analysis when doing significant refactoring.

### Shell Scripts

- Always run `shellcheck` on shell scripts before suggesting them to the user.

### Code Search

- Prefer `sg` (ast-grep) for structural code search and refactoring over regex-based approaches when working with supported languages.

### Documentation Lookups

- When needing current documentation for a library or framework, use `context7` MCP tools instead of relying on potentially outdated training data.
- When unsure how to use an API or implement a pattern, use `gh_grep` MCP tools to find real-world code examples on GitHub.
MARKDOWN

ok "AGENTS.md"

# ---------------------------------------------------------------------------
# 6. Verify
# ---------------------------------------------------------------------------
info "Verifying installation..."

TOOLS=(sg shellcheck scc difft yq hyperfine watchexec golangci-lint)
GO_TOOLS=(gofumpt govulncheck staticcheck)

fail=0
for t in "${TOOLS[@]}"; do
  if command -v "$t" &>/dev/null; then
    ok "$t"
  else
    warn "$t not found"
    fail=1
  fi
done

if command -v go &>/dev/null; then
  for t in "${GO_TOOLS[@]}"; do
    if command -v "$t" &>/dev/null; then
      ok "$t"
    else
      warn "$t not found (check \$GOPATH/bin is on PATH)"
      fail=1
    fi
  done
fi

if [ -L "${OPENCODE_CONFIG_DIR}/skills/superpowers" ]; then
  ok "skills symlink"
else
  warn "skills symlink missing"
  fail=1
fi

if [ -f "$OPENCODE_JSON" ]; then
  ok "opencode.json"
else
  warn "opencode.json missing"
  fail=1
fi

if [ -f "$AGENTS_MD" ]; then
  ok "AGENTS.md"
else
  warn "AGENTS.md missing"
  fail=1
fi

echo
if [ "$fail" -eq 0 ]; then
  info "All done! Restart OpenCode to pick up the new configuration."
else
  warn "Some items need attention (see warnings above)."
fi
