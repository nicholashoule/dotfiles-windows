# shellcheck shell=bash
# Windows' PATH, set aside while the other snippets load
# https://learn.microsoft.com/windows/wsl/filesystems#run-windows-tools-from-linux
# WSL appends Windows' PATH to Linux's, and looking in each of its folders crosses into Windows: a search for a command
# that is not installed took about 50 ms with them and 2 ms without, and several snippets make one. zz-windows-path.sh
# puts the folders back, last, so Windows commands such as code still run. Snippets that load between the two, local.sh
# included, see Linux's commands only.
windows_path=''
linux_path=''
while IFS= read -r -d : path_entry; do
    case $path_entry in
        /mnt/[a-z] | /mnt/[a-z]/*) windows_path+=":$path_entry" ;;
        *) linux_path+=":$path_entry" ;;
    esac
done <<<"$PATH:"
PATH=${linux_path#:}
unset linux_path path_entry
