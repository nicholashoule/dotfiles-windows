# shellcheck shell=bash
# Windows' PATH, put back after the other snippets (see 00-windows-path.sh)
PATH+=${windows_path-}
unset windows_path
