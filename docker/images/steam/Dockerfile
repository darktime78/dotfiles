# docker build -t my/steam .

FROM my/base

RUN sed -ie 's/^#en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/' /etc/locale.gen && \
	locale-gen

# Graphics drivers for the GPU the container gets (/dev/dri: Intel, AMD), 64- and 32-bit,
# installed first. Steam needs "a" Vulkan driver, and with --noconfirm pacman takes the first
# provider in the list (NVIDIA's, Asahi's ...), which can't drive these GPUs here. Since
# November 2026 the Steam client is 64-bit and runs in Valve's runtime container, which checks
# the Vulkan driver at start: with the wrong one Steam updated itself and closed.
RUN echo -e '\n[multilib]\nInclude = /etc/pacman.d/mirrorlist' >> /etc/pacman.conf && \
	pacman --cachedir /tmp -Sy --noconfirm --needed \
		mesa lib32-mesa vulkan-icd-loader lib32-vulkan-icd-loader \
		vulkan-intel lib32-vulkan-intel vulkan-radeon lib32-vulkan-radeon && \
	pacman --cachedir /tmp -S --noconfirm steam dbus xorg-xwayland xdg-user-dirs lsof && \
	pacman --cachedir /tmp -Scc --noconfirm && \
	rm -rf /tmp/*

WORKDIR /home/user
USER user

# The Steam client (SteamRT3, since late 2026) starts a launcher service in Valve's runtime
# container that needs a D-Bus session bus; without one: "Can't find session bus ...
# Couldn't start subprocess launcher" and Steam exits. dbus-run-session gives it a private
# bus inside the container (not the desktop's).
ENTRYPOINT [ "dbus-run-session", "--", "steam" ]
CMD [ "-no-cef-sandbox" ]
