#!/bin/zsh -f
set -eu
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin"
exec /usr/bin/python3 -I -B "${0:A:h}/install.py" "$@"
