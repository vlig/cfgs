#!/usr/bin/env bash

# vim: ts=2 sw=2 et

prg_name=$(basename "$0")

####################
# EXCLUDE PATTERNS #
####################
#
# Basic:
src_excl='"/dev/*","/proc/*","/sys/*","/tmp/*","/run/*","/media/*","/mnt/*","/export/*","\$RECYCLE.BIN/*","lost+found/","/swapfile","/var/swap","/var/empty/*","/var/run/*","/var/tmp/*","/.snapshots/",".gvfs/","/var/lib/dhcpcd/"'
# Separate mounts (backups, net dirs, etc.)
# are already excluded via -x flag, see cmd_opts variable below.
#
# Extra (caches, thumbnails, etc):
src_exc2='".thumbnails/",".cache/mozilla/",".cache/chromium/",".cache/google-chrome/",".local/share/Trash/",".ccache/",".cache/yay/**/src/"'
#
# BSD-hosts specific:
src_excb='"/usr/src/*","/usr/ports/*","/usr/doc/*","/usr/obj/*","/compat/linux/dev/*","/compat/linux/proc/*","/compat/linux/sys/*","/compat/linux/var/empty/*","/compat/linux/var/run/*","/usr/home/*/*.core","/usr/home/*/*.raw*"'
####################
src_excf=""

# Pre-set options, do not change:
cmd_opts="-aHAXxPESh --info=progress2 --no-compress --numeric-ids --filter='-x \$LX*' --delete --delete-excluded --delete-after"
# --filter='-x $LX*' - filter WSL metadata on Windows files ($LXUID, $LXGID, $LXMOD, $LXDEV):
# https://learn.microsoft.com/en-us/windows/wsl/file-permissions#wsl-metadata-on-windows-files

help_usage="Usage:
./$prg_name [ --host hostname [ --port port ] ] --dest backup/destination/dir [ options ]"
help_display()
{
  echo -e "$help_usage"
  echo
  echo "PERMIT SSH ROOT LOGIN TO BACKUPPED HOST FIRSTLY."
  echo "Personal rsync CLI-wrapper for backups. GNU getopt is required."
  echo
  echo "Options (check the script for an EXCLUDE PATTERNS section):"
  echo "--exclude-2	also exclude extra patterns"
  echo "--exclude-bsd	also exclude BSD-hosts specific patterns"
  echo "--exclude-from	also read exclude patterns from file"
  echo "--dry-run,-n	perform a trial run with no changes made"
  echo "--no-confirm,-y	run non-interactively"
  echo "--help, -h (*)	show this help (* -h is help only on its own"
}

# Input and usage/help section

src_port=22
opts_shrt="nyh"
opts_long="host:,port:,dest:,exclude-2,exclude-bsd,exclude-from:,dry-run,no-confirm,help"
TEMP=$(getopt -o $opts_shrt -l $opts_long -n $prg_name -- "$@")
eval set -- "$TEMP"
while true; do
	case "$1" in
		--host)			src_host="$2"; shift ;;
		--port)			src_port="$2"; shift ;;
		--dest)			dst_root="$2"; shift ;;
		--exclude-2)		src_excl+=",$src_exc2" ;;
		--exclude-bsd)		src_excl+=",$src_excb" ;;
		--exclude-from) 	src_excf="\"${2}\""; shift ;;
		-n|--dry-run)		cmd_opts+=" --dry-run"
					log_test=" (in TEST mode)" ;;
		-y|--no-confirm)	ans_true=true;;
		-h|--help)		help_display && exit 0 ;;
		--)			shift; break ;;
		*)	echo "$help_usage"
			echo '# Use "-h\--help" for more help.'
			exit 2 ;;
	esac
	shift
done

echo -n "# Check if non-root..."
[ $(id -u) != 0 ] && \
echo && echo "# Must be executed as the superuser only. Exiting..." && \
exit 2 || \
echo " User is root - OK"

# Ping the host if it's remote

if ! { [ -z $src_host ] || [ $src_host == localhost ]; }; then
	echo; echo "# Ping the remote host $src_host... "
	ping -c1 $src_host  # &>/dev/null
	if [ $? -eq 0 ]
		then echo "# OK"; echo; sleep 1
		else echo "# not responding. Exiting..."
		exit 1
	fi
fi

echo -n "# Set more variables..."

[ -z $dst_root ] && echo &&  echo "# No destination specified. Exiting..." && exit 1
if { [ -z $src_host ] || [ $src_host == localhost ]; }; then
	src_path=/
	src_host="$(hostname -s)"
	log_host="$src_host (this host)"
	unset src_port
else
	src_path="root@$src_host:/"
	log_host="$src_host"
	cmd_opts+=" --rsh=\"ssh -T -c aes128-gcm@openssh.com -o Compression=no -x -i /root/.ssh/rsync -p $src_port\""
fi
echo " OK"

echo -n "# Check if root backup directory for the host exists..."

dst_root=$(echo $dst_root |sed -E 's/\/*$/\//g')	# check "/" on the path end
dst_host="$dst_root$src_host/"
if [ -z $log_test ]; then
	if [ ! -d $dst_host ]; then
		echo; read -ern 1 -p \
		"# $src_host backup directory doesn't exist ($dst_host). Create? [Y/n] "
		REPLY=${REPLY:-y}
		if [[ "${REPLY}" = [Yy] ]]; then  # TODO: bashism [[
			mkdir $dst_host && chmod 750 $dst_host && \
			echo "# Done. Ready for backup." || { \
			echo "# $src_host backup directory creation error." && exit 2; }
		else
			echo "# $src_host backup directory creation rejected. Exiting..." && exit 1
		fi
	fi
fi	
echo " OK"

echo; echo "# Build the full command to run. Final touches..."

cmd_line="rsync $cmd_opts --exclude={$src_excl} --exclude-from=$src_excf $src_path $dst_host"
echo "# Command to run:"
echo "$cmd_line"
if [ -z $ans_true ]; then
	echo
	read -p "# Type \"yes\" to start full $log_host backup$log_test: "
	[ "${REPLY}" != "yes" ] && \
	echo "# No \"yes\" typed. Exiting..." && exit 1
fi
# TODO: dated dirs rotating, using hardlinks
# by 28-day 13 "months", no quarters, "year" = 364 days = 13 months,
# do backup every day OR on every successful boot:
# day(D), 7D(W), 4*7D(M), 13*4*7D(Y):
# days:    a01d a02d a03d a04d a05d a06d b01w - 1st week
# weeks:   b01w b02w b03w c01m - 1st month
# months:  c01m c02m c03m c04m c05m c06m c07m c08m c09m c10m c11m c12m d01y - 1st year
# years:   d01y d02y d03y e01l - 1st leap year
# l.years: e01l e02l e03l ...
# a-e is for sorting.
# (or)
# by Days, Weeks, Months, Quarters, Years, Leap years
# by day(D), 7D(W), 4*7D(M), 3*4*7D(Q), 4*3*4*7D(Y), 4*4*3*4*7D(L)
# by day(D), 6D(W), 5*6D(M), 3*5*6D(Q), 4*3*5*6D(Y), 4*4*3*5*6D(L)
# by quarter(Q): 90(91)D 91D 92D 92D
#dst_date=$(LC_ALL=C date +%y%m%d-%a)
dst_date="last"
dst_path=$dst_host$dst_date
if [ -z $log_test ]; then
	if [ ! -d $dst_path ]; then
		mkdir $dst_path && chmod 750 $dst_path || \
		echo "# Dated directory creation error:" && \
		echo $dst_path && exit 2
	fi
fi

# ... including logs setup

log_date="+%F %a %X"
log_mesg="-- $log_host -- backup"
# TODO: logs
# TODO: logs rotating

# Run at last!

echo
echo "# $(LC_ALL=C date "$log_date") $log_mesg start$log_test ..."
eval time $cmd_line$dst_date
if [ $? -eq 0 ]; then
	echo
	echo "# $(LC_ALL=C date "$log_date") $log_mesg completed successfully$log_test"
	echo "# Exiting..."
	exit 0
else
	echo
	echo "# $(LC_ALL=C date "$log_date") $log_mesg completed with warning(s)$log_test!"
	echo "# Consider rerun. Exiting..."
	exit 1
fi

