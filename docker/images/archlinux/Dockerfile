# Built by ../../update.sh, which copies your /etc/pacman.d/mirrorlist here first.
# By hand: cp /etc/pacman.d/mirrorlist . && docker build -t archlinux:latest .

FROM archlinux:latest

# Mirrors: yours first, then the image's own and geo.mirror.pkgbuild.com, so one mirror
# that is down or in the middle of a sync doesn't stop the update. localhost entries
# (a pacman cache on this machine) are dropped: inside a container that is not your machine.
COPY mirrorlist /etc/pacman.d/mirrorlist.host
RUN { grep -E '^[[:space:]]*Server[[:space:]]*=' /etc/pacman.d/mirrorlist.host | \
		grep -vE '://(localhost|127\.|\[::1\])'; \
	grep -E '^[[:space:]]*Server[[:space:]]*=' /etc/pacman.d/mirrorlist; \
	echo 'Server = https://geo.mirror.pkgbuild.com/$repo/os/$arch'; } | \
	awk '!seen[$0]++' > /tmp/mirrorlist && \
	mv /tmp/mirrorlist /etc/pacman.d/mirrorlist && rm /etc/pacman.d/mirrorlist.host

# Update packages
RUN pacman --cachedir /tmp -Syyu --noconfirm && \
	rm -rf /tmp/*
