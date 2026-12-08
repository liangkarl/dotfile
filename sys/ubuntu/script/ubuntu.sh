#! /usr/bin/env bash

source "$(bash-env)" || { return 1 2>/dev/null || exit 1; }

load devel

list=(curl vim make gawk sharutils build-essential gcc python2 python3 libncurses-dev openjdk-8-jdk xclip quilt wireshark)
tmp=/tmp/install.log
found_err=n

# APT
sudo add-apt-repository -y ppa:mozillateam/ppa
sudo add-apt-repository -y ppa:hluk/copyq
sudo add-apt-repository -y ppa:pinta-maintainers/pinta-stable
sudo add-apt-repository -y ppa:wireshark-dev/stable
sudo apt update

if cmd.has apt; then
	for c in ${list[@]}; do
		if sudo apt install -y $c; then
			user-alts install $c $(which $c)
			msg.info "==== Install $c completed ===="
		else
			found_err=y
		fi
	done
fi | tee $tmp

if [[ "$found_err" == y ]]; then
	msg.err "Error found!"
	msg.err "Please reference log: $tmp"
else
	rm $tmp
fi

# Development
# Using /dev/ttyUSBX without root permissions
sudo usermod -aG dialout "$USER"
newgrp dialout
