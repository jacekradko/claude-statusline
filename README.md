# claude-statusline

A fast, good-looking [status line](https://docs.claude.com/en/docs/claude-code/statusline) for [Claude Code](https://claude.com/claude-code). Nerd Font icons, powerline separators, and a green→red danger gradient on the numbers that matter (context usage, rate-limit windows). The expensive git work is cached to disk and refreshed in the background, so the line stays responsive even in large monorepos.

<!-- TODO before publishing: add a real terminal screenshot at docs/statusline.png and embed it here. -->

It shows, left to right:

-  **cwd**: current directory, collapsed to `a/b/c/…/leaf` when deep
-  **branch**: git branch, green when clean, amber with a red ● when dirty, plus a worktree glyph when you're in one
-  **model**: the active Claude model
-  **context**: context-window usage %, colored by the danger gradient
-  **effort**: the current effort level (low → max)
-  **5h / 7d**: rate-limit window usage % and time until each resets (shown only for Claude.ai Pro/Max plans, and only after the first API response; absent on API/Console billing)

## Requirements

- **zsh**: the scripts are zsh (uses zsh-only features; not bash-compatible)
- **[jq](https://jqlang.github.io/jq/)**: parses the JSON Claude Code pipes in
- **git**: optional; the branch segment just disappears without it
- **A [Nerd Font](https://www.nerdfonts.com/)** in your terminal: for the icons. Without one you'll see tofu boxes where the glyphs should be ([install steps below](#installing-a-nerd-font)).
- **A truecolor (24-bit) terminal** (recommended): the green→red gradient on the percentages uses 24-bit color. iTerm2, Warp, Kitty, WezTerm, Ghostty, and VS Code's terminal all support it; macOS Terminal.app does not, so on it those numbers just show in the default color (the rest of the line is unaffected).

## Install

### Easiest: let Claude Code install it

This is a status line *for* Claude Code, so the simplest install is to hand the job to Claude Code. Paste this into a session:

```text
Install the claude-statusline status line for me:

1. Download these two files into ~/.claude/ and make them executable (they must
   stay together in the same directory):
     https://raw.githubusercontent.com/jacekradko/claude-statusline/main/statusline.sh
     https://raw.githubusercontent.com/jacekradko/claude-statusline/main/statusline-refresh.sh
2. Merge this into ~/.claude/settings.json WITHOUT removing or overwriting any
   existing keys (create the file if it's missing, and back it up first):
     "statusLine": { "type": "command", "command": "zsh <ABSOLUTE path to ~/.claude/statusline.sh>", "refreshInterval": 30 }
   Use my real home directory in the path, not a literal "~".
3. Confirm zsh and jq are installed; warn me if either is missing.
4. Check whether a Nerd Font is installed. If not, install one: on macOS run
   `brew install --cask font-hack-nerd-font`; on Linux download Hack from
   https://github.com/ryanoasis/nerd-fonts/releases into ~/.local/share/fonts and
   run `fc-cache -f`. You can't change my terminal's font yourself, so after
   installing, tell me exactly where to select a Nerd Font in my terminal app.
5. Verify it works: pipe a small sample of Claude Code status JSON into
   ~/.claude/statusline.sh and show me the rendered line. (A truecolor terminal is
   recommended for the color gradient.)
6. Then tell me to restart Claude Code or run /statusline to see it.
```

### Manual

Clone the repo and copy both scripts into `~/.claude/` (they must stay together; `statusline.sh` finds its refresher as a sibling):

```sh
git clone https://github.com/jacekradko/claude-statusline.git
cd claude-statusline
mkdir -p ~/.claude
cp statusline.sh statusline-refresh.sh ~/.claude/
chmod +x ~/.claude/statusline.sh ~/.claude/statusline-refresh.sh
```

Then point Claude Code at it in `~/.claude/settings.json`:

```json
{
  "statusLine": {
    "type": "command",
    "command": "zsh /Users/you/.claude/statusline.sh",
    "refreshInterval": 30
  }
}
```

Use an absolute path in `command`. Start a new Claude Code session (or `/statusline`) and the line should appear.

## Installing a Nerd Font

The glyphs only render if your terminal is set to a [Nerd Font](https://www.nerdfonts.com/). This is two steps, and the second is the one people miss: install the font, then point your terminal at it. If you skip the second step you'll see boxes (□) or question marks where the icons should be.

**macOS (Homebrew):**

```sh
brew install --cask font-hack-nerd-font
```

Any Nerd Font works; browse alternatives with `brew search nerd-font` (e.g. `font-jetbrains-mono-nerd-font`, `font-fira-code-nerd-font`, `font-meslo-lg-nerd-font`).

**Linux:**

```sh
mkdir -p ~/.local/share/fonts && cd ~/.local/share/fonts
curl -fLO https://github.com/ryanoasis/nerd-fonts/releases/latest/download/Hack.zip
unzip -o Hack.zip && rm Hack.zip && fc-cache -f
```

**Windows / manual:** download a font from the [Nerd Fonts releases](https://github.com/ryanoasis/nerd-fonts/releases), unzip, then install the `.ttf` files (on Windows: select them, right-click, Install).

Then set that font as your terminal's font:

- **iTerm2:** Settings, Profiles, Text, Font
- **Warp:** Settings, Appearance, Text, Font
- **VS Code terminal:** add `"terminal.integrated.fontFamily": "Hack Nerd Font"` to settings.json
- **Ghostty:** `font-family = "Hack Nerd Font"` in the config file
- **Kitty / Alacritty / WezTerm / GNOME Terminal:** set the font in that terminal's config

## Configuration

Both are optional environment variables (set them wherever Claude Code can see them, e.g. your shell profile):

| Variable | Effect |
|---|---|
| `STATUSLINE_BRANCH_PREFIX` | Strips this prefix from the displayed branch name. e.g. `STATUSLINE_BRANCH_PREFIX="alice/"` turns `alice/fix-bug` into `fix-bug`. Unset = show the branch as-is. |
| `STATUSLINE_SENSOR_CMD` | Path to an executable invoked fire-and-forget after each render with four arguments: 5h used %, 5h reset (epoch), 7d used %, 7d reset (epoch). A hook for feeding an external usage tracker. Unset = off. |

Colors and glyphs are defined near the top of `statusline.sh` (the `C_*` palette and `G_*` glyphs) if you want to retune them.

## How it works

The slow part of a status line is the git `status`/`diff` that decides whether the tree is dirty. That's kept off the hot path: each render reads a per-repo cache file and, only when the cache is stale (git index changed, or older than 2s), forks `statusline-refresh.sh` in the background to recompute branch + dirty state. (A cheap `git rev-parse` still runs each render to locate the repo.) The refresh is single-flight locked, and the lock is self-healing so a killed refresh can't freeze the cache. On a cold cache the branch is fetched synchronously once so the first render isn't empty.

All fields are pulled from Claude Code's JSON in a single `jq` call, joined with the ASCII Unit Separator (`\u001f`) rather than tabs so empty fields keep their position.

## License

MIT, see [LICENSE](LICENSE).
