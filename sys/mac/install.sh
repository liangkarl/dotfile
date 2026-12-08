#!/usr/bin/env bash

source "$(bash-env)" || { return 1 2>/dev/null || exit 1; }

# install package manager

# install core utils
brew install findutils
brew install gnu-indent
brew install gnu-sed
brew install gnutls
brew install grep
brew install gnu-tar
brew install gawk

# gls, and etc
brew install coreutils

# update-alternative
brew install dpkg

brew install bash-completion@2

brew install neovim

url='https://github.com/junegunn/fzf.git'
pos="${XDG_CONFIG_HOME}/fzf"
git clone --depth=1 $url $pos
eval ${pos}/install

nvim +PlugInstall +qa

user-alts auto ls
user-alts auto vim
user-alts install vim $(which nvim)
