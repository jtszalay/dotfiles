# zsh reads only zshenv for a command over ssh (`ssh box just ...`), so the nix profile goes on PATH here.
if [ -e /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh ]; then
  . /nix/var/nix/profiles/default/etc/profile.d/nix-daemon.sh
fi

# Set the personal bins here, not in zshrc. /etc/zsh/zshrc loads the ngrok
# direnv hook before ~/.zshrc, and direnv then restores the PATH it saw. A
# zshrc prepend is lost, and /usr/bin/open (run-mailcap) wins over ~/bin/open.
typeset -U path PATH
path=("$HOME/.bun/bin" "$HOME/bin" "$HOME/.local/bin" $path)
export PATH
