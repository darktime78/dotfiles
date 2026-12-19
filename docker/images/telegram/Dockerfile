# docker build -t my/telegram .

FROM my/base

RUN pacman --cachedir /tmp -Sy --noconfirm telegram-desktop icu && \
	pacman --cachedir /tmp -Scc --noconfirm && \
	rm -rf /tmp/*

# Arch's package now installs the program as /usr/bin/Telegram (it was telegram-desktop):
# keep the old name working, and fail the build, not the start, if neither is there
RUN if [ ! -e /usr/bin/telegram-desktop ] && [ -e /usr/bin/Telegram ]; then \
		ln -s Telegram /usr/bin/telegram-desktop; \
	fi && \
	command -v telegram-desktop

RUN chown user:users /tmp
WORKDIR /home/user
USER user

ENTRYPOINT [ "telegram-desktop" ]
