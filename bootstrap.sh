#!/usr/bin/env bash
set -euo pipefail

DOTFILES="${DOTFILES:-$HOME/dotfiles}"

# 1. Homebrew
command -v brew >/dev/null || \
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
eval "$(/opt/homebrew/bin/brew shellenv)"

# 2. stow, before anything can be linked
brew install stow

# 3. These directories must exist BEFORE stow runs. Stow folds a directory -
#    symlinks the whole thing into the repo - only when the target does not
#    already exist. A folded ~/.config/tmux would make tpm write plugins and
#    multi-megabyte logs straight into version control, and a folded
#    ~/.config/lazygit would put lazygit's state into a public repo. The same
#    applies to ~/.config/herdr, which holds herdr.sock, herdr-client.sock,
#    session.json and .plugins.lock - live sockets and session state.
#    aerc's :new-account wizard writes accounts.conf into ~/.config/aerc.
#    ~/.local/bin gets installers' binaries (claude, sweatshop, ...); folded,
#    they would land in the repo.
mkdir -p "$HOME/.config/tmux" "$HOME/.config/kitty" "$HOME/.config/ghostty" \
         "$HOME/.config/lazygit" "$HOME/.config/herdr" "$HOME/.config/aerc" \
         "$HOME/.local/bin"

# 4. link the packages
cd "$DOTFILES"
#    -R (restow = unstow, then stow) rather than a plain stow, so this script
#    doubles as the update path. Plain stow only ever adds links: a config file
#    renamed or deleted in this repo since the last run leaves its old symlink
#    behind in ~/.config, dangling and invisible. -R clears those orphans. On a
#    machine that has never been stowed the unstow half is a no-op, so this is
#    also correct on a fresh install.
stow -n -R -v tmux kitty ghostty zsh lazygit starship herdr git aerc goimapnotify bin   # dry run first, always
stow -R -v tmux kitty ghostty zsh lazygit starship herdr git aerc goimapnotify bin
#    aerc refuses an accounts.conf that group or others can read, and git
#    checks files out as 0644. The file holds no secret (Keychain instead).
chmod 600 "$DOTFILES/aerc/.config/aerc/accounts.conf"

# 5. everything the configs depend on
brew bundle install --file="$DOTFILES/Brewfile"

#    New-mail notifications (goimapnotify -> mail-notify). It needs the mail
#    password in the Keychain item contact-achere-dev; without it the service
#    would only fail and restart, so start it only when the item exists.
if security find-generic-password -s contact-achere-dev >/dev/null 2>&1; then
  brew services start goimapnotify
else
  echo "skip goimapnotify: no Keychain item contact-achere-dev"
fi
#    mailto: links open a composer in aerc: build ~/Applications/Aerc
#    Mailto.app from apps/aerc-mailto/ and make it the mailto: handler.
"$DOTFILES/apps/aerc-mailto/build.sh"

# 6. Go tools for nvim's gopher.nvim (lua/custom/plugins/gopher.lua in the
#    kickstart-modular.nvim repo). The plugin installs these itself, but only
#    from a PackChanged autocmd that fires on plugin install/update - a machine
#    that has the plugin already will never re-run it, and the call is wrapped
#    in pcall + `silent!`, so a failure leaves no trace. Installing them here
#    makes bootstrap the source of truth. None of these are in Homebrew except
#    gomodifytags, gotests and delve; installing that subset with brew would put
#    a second copy in /opt/homebrew/bin that ~/go/bin shadows anyway, since
#    .zshrc puts $HOME/go/bin ahead of Homebrew on PATH. So: one mechanism,
#    go install.
go_tools=(
  github.com/koron/iferr@latest
  github.com/josharian/impl@latest
  github.com/fatih/gomodifytags@latest
  github.com/cweill/gotests/...@develop
  olexsmir.xyz/json2go/cmd/json2go@latest
  github.com/go-delve/delve/cmd/dlv@latest
)
for tool in "${go_tools[@]}"; do
  echo "go install $tool"
  go install "$tool"
done

# 7. tmux plugins: tmux.conf clones tpm itself on first launch. If the
#    plugins do not appear, press prefix + I once.

# 8. the numbering plugin keeps each tab's number in its name and reports
#    each space's number to the sidebar. Stow alone does not arm it: herdr's
#    plugin registry lives at ~/.config/herdr/plugins.json, which is
#    machine-local and gitignored alongside the sockets and session.json, so a
#    fresh machine has to be told about the plugin explicitly. The plugin's
#    files themselves DO arrive by stow, under
#    herdr/.config/herdr/plugins/numbering. Linking is idempotent, so this
#    doubles as the update path, like the restow above.
herdr plugin link "$HOME/.config/herdr/plugins/numbering"
# The panes plugin (prefix+q display-panes, prefix+] copy mode) needs the
# same explicit link, for the same reason. It was called display-panes
# before; a machine that linked that id gets it unlinked, and a machine that
# never had it gets an error that is ignored.
herdr plugin unlink dotfiles.display-panes >/dev/null 2>&1 || true
herdr plugin link "$HOME/.config/herdr/plugins/panes"
