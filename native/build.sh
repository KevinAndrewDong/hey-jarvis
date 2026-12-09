#!/bin/zsh -f
set -eu
export PATH="/usr/bin:/bin:/usr/sbin:/sbin"
exec /usr/bin/python3 -I -B "${0:A:h}/install.py" "$@"
