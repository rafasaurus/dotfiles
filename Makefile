BASE_IMAGE = archlinux:base-devel

DOCKER_IMAGE ?= dotfiles-test-arch
HOSTNAME := $(shell hostname)
PINGFANG_CONF := etc/fonts/conf.d/55-fonts-pingfang.conf
UDEV_RULES_DIR ?= /etc/udev/rules.d
UDEV_RULES := $(notdir $(wildcard etc/udev/rules.d/*.rules))
STOW_PACKAGES := common $(if $(wildcard $(HOSTNAME)),$(HOSTNAME))

.DEFAULT_GOAL := stow

.PHONY: all stow restow destow install-prereqs install-paru \
	install-aur install-udev install-gui install-themes \
	install-mimir install-login \
	install-vim-plug reinstall reinstall-gui \
	uninstall-gui uninstall-udev check_dirs install-cursors toggle help \
	docker-build test test-security docker-shell

help:
	@printf "%-28s %s\n" "Target" "Description"
	@printf "%-28s %s\n" "------" "-----------"
	@printf "%-28s %s\n" "stow"              "Symlink common and hostname dotfiles into HOME (default)"
	@printf "%-28s %s\n" "restow"            "Re-symlink common and hostname dotfiles (refresh)"
	@printf "%-28s %s\n" "destow"            "Remove common and hostname dotfile symlinks from HOME"
	@printf "%-28s %s\n" "install-full"      "Bootstrap: paru + pacman pkgs + AUR pkgs + mimir"
	@printf "%-28s %s\n" "install-prereqs"   "Install official packages via pacman (packages.txt)"
	@printf "%-28s %s\n" "install-paru"      "Install paru AUR helper (if not present)"
	@printf "%-28s %s\n" "install-aur"       "Install AUR packages via paru (packages-aur.txt)"
	@printf "%-28s %s\n" "install-gui"       "Build and install dwl, dwlb, dwlb-status, wlbubble, wslider"
	@printf "%-28s %s\n" "install-login"     "Install greetd + tuigreet; enable text login for next boot"
	@printf "%-28s %s\n" "reinstall"         "Reinstall GUI + packages"
	@printf "%-28s %s\n" "reinstall-gui"     "Reinstall GUI only"
	@printf "%-28s %s\n" "uninstall-gui"     "Uninstall dwl, dwlb-status and wslider"
	@printf "%-28s %s\n" "install-udev"      "Deploy udev rules and reload"
	@printf "%-28s %s\n" "uninstall-udev"    "Remove only this repository's udev rules"
	@printf "%-28s %s\n" "install-themes"    "Clone Mac-OS-9 GTK theme"
	@printf "%-28s %s\n" "install-cursors"   "Build and install dwlcursor (Apple cursor)"
	@printf "%-28s %s\n" "install-mimir"     "Install mimir from source"
	@printf "%-28s %s\n" "install-vim-plug"  "Install pinned, checksum-verified vim-plug for Vim and Neovim"
	@printf "%-28s %s\n" "toggle"            "Toggle git remote visibility"
	@printf "%-28s %s\n" "docker-build"      "Build Arch Linux docker test image"
	@printf "%-28s %s\n" "test"              "Run dotfile tests in Arch Linux docker"
	@printf "%-28s %s\n" "test-security"     "Run isolated security and shell-cache regression tests"
	@printf "%-28s %s\n" "docker-shell"      "Interactive shell in test container"

toggle:
	./toggle-git.sh

docker-build :
	docker build --build-arg BASE_IMAGE=$(BASE_IMAGE) -t $(DOCKER_IMAGE) -f test/Dockerfile test

test : docker-build
	docker run --rm -v $(CURDIR):/root/dotfiles:ro $(DOCKER_IMAGE)

test-security:
	python3 test/security.py
	python3 test/shell-startup.py

docker-shell : docker-build
	docker run -it --rm --hostname arch -v $(CURDIR):/root/dotfiles $(DOCKER_IMAGE) /bin/zsh -l

stow : check_dirs
	python3 "$(CURDIR)/scripts/migrate-weekly-todo.py"
	stow --target $(HOME) --verbose $(STOW_PACKAGES)

restow :
	python3 "$(CURDIR)/scripts/migrate-weekly-todo.py"
	stow --target $(HOME) --verbose --restow $(STOW_PACKAGES)

destow :
	stow -D --target $(HOME) --verbose $(STOW_PACKAGES)

install-prereqs :
	sudo pacman -S --needed - < packages.txt

install-paru :
	@if ! command -v paru >/dev/null; then \
		git clone https://aur.archlinux.org/paru.git && \
		cd paru && makepkg -si --noconfirm && \
		cd .. && rm -rf paru; \
	fi

install-aur :
	paru -S --needed - < packages-aur.txt

install-udev :
	sudo install -d "$(UDEV_RULES_DIR)"
	@for rule in $(UDEV_RULES); do \
		sudo install -m 0644 "etc/udev/rules.d/$$rule" "$(UDEV_RULES_DIR)/$$rule" || exit; \
	done
	sudo udevadm control --reload-rules && sudo udevadm trigger

install-login : stow
	sudo pacman -S --needed greetd greetd-tuigreet
	sudo install -Dm755 common/.local/bin/dwl-session /usr/local/bin/dwl-session
	sudo install -Dm644 etc/greetd/config.toml /etc/greetd/config.toml
	sudo systemctl enable greetd.service
	@echo "Text login enabled for next boot. Save your work and reboot."

reinstall : uninstall-gui install-gui install-prereqs install-aur
reinstall-gui: uninstall-gui install-gui

install-gui :
	if ! git -C external/dwl apply --reverse --check ../../patches/dwl-hex-languages.patch 2>/dev/null; then \
		(git -C external/dwl apply --reverse --check ../../patches/dwl-hex.patch 2>/dev/null || \
		 git -C external/dwl apply ../../patches/dwl-hex.patch) && \
		git -C external/dwl apply ../../patches/dwl-hex-languages.patch; \
	fi
	cp common/.config/wall.png $(HOME)/.config/wall.png
	sudo $(MAKE) -C external/dwl install -j
	sudo $(MAKE) -C external/wlbubble install -j
	$(MAKE) -C external/wslider install
	$(MAKE) -C dwlb-status install
	cd external/dwlb && \
		(git apply --reverse --check ../../patches/dwlb-color-emoji.patch 2>/dev/null || git apply ../../patches/dwlb-color-emoji.patch) && \
		cp ../../patches/dwlb-config.h config.h && \
		sed -i 's/CFLAGS += -Wall -Wextra -Wno-unused-parameter -Wno-format-truncation -g/CFLAGS += -Wall -Wextra -Wno-unused-parameter -Wno-format-truncation -O2 -march=native/' Makefile && \
		sudo $(MAKE) install -j && \
		git checkout -f .
	grep -qxF 'NoExtract = $(PINGFANG_CONF)' /etc/pacman.conf || \
		sudo sed -i '/^\[options\]/a NoExtract = $(PINGFANG_CONF)' /etc/pacman.conf
	sudo rm -f /$(PINGFANG_CONF)

uninstall-gui :
	sudo $(MAKE) -C external/dwl uninstall
	$(MAKE) -C dwlb-status uninstall
	rm -f -- "$(HOME)/.local/bin/wslider"

uninstall-udev :
	@for rule in $(UDEV_RULES); do \
		sudo rm -f -- "$(UDEV_RULES_DIR)/$$rule" || exit; \
	done
	sudo udevadm control --reload-rules

install-themes :
	[ -d $(HOME)/.themes/Mac-OS-9 ] || \
		git clone https://github.com/B00merang-Project/Mac-OS-9 ~/.themes/Mac-OS-9

install-mimir :
	cd ./external/mimir && git checkout main && make install

check_dirs:
	[ ! -f ~/.config/mimeapps.list ] || [ -L ~/.config/mimeapps.list ] || rm ~/.config/mimeapps.list
	[ -d $(HOME)/.config ] || mkdir $(HOME)/.config
	[ -d $(HOME)/.local ] || mkdir $(HOME)/.local
	[ -d $(HOME)/.local/share ] || mkdir -p $(HOME)/.local/share
	[ -d $(HOME)/.local/bin ] || mkdir -p $(HOME)/.local/bin
	[ -d $(HOME)/.local/share/applications ] || mkdir -p $(HOME)/.local/share/applications
	[ -d $(HOME)/.local/share/fonts ] || mkdir -p $(HOME)/.local/share/fonts
	[ -d $(HOME)/.cache/zsh ] || mkdir -p $(HOME)/.cache/zsh
	[ -d $(HOME)/.todo ] || mkdir $(HOME)/.todo

install-cursors:
	rm -rf apple_cursor
	git clone https://github.com/ful1e5/apple_cursor
	cd apple_cursor && \
	python -m venv env && \
	. env/bin/activate && \
	pip install clickgen && \
	git checkout v2.0.0 && \
	wget https://github.com/ful1e5/apple_cursor/releases/download/v1.2.0/bitmaps.zip && \
	unzip bitmaps.zip && \
	mv macOSBigSur/* bitmaps/macOS-BigSur/ && \
	ctgen build.toml -s 38 -p x11 -d "bitmaps/macOS-BigSur" -n "dwlcursor" -c "Custom Sizes macOS XCursors" && \
	cp themes/dwlcursor ~/.icons/ -r
	@echo "you have to install cursor with nwg-look in wayland"

install-vim-plug:
	sh common/.local/bin/install-vim-plug
