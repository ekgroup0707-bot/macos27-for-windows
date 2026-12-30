#!/bin/sh
# runs a Windows program under wine with a clean environment, in the current directory
exec env -i HOME=/root/wt PATH=/usr/bin:/bin WINEPREFIX=/root/wt/p WINEDEBUG=${WD:--all} $WE wine "$@" 2>&1
