#!/bin/sh
# Finder has a minimal PATH. Prefer supported interpreters in common locations.
set -eu
base=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
for python in /opt/homebrew/bin/python3 /usr/local/bin/python3 /opt/homebrew/bin/python3.* /Library/Frameworks/Python.framework/Versions/Current/bin/python3 /usr/bin/python3; do
    case "$python" in *-config) continue ;; esac
    if [ -x "$python" ] && "$python" -I -c 'import sys; sys.exit(sys.version_info < (3,10))' 2>/dev/null; then
        exec "$python" -I -B -u "$base/builder.py" "$@"
    fi
done
echo 'Ошибка сборки: требуется Python 3.10 или новее. Установите Python для macOS с python.org.' >&2
exit 1
