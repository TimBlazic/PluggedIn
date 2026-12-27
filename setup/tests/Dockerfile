ARG IMAGE
FROM ${IMAGE}
RUN if command -v apt-get; then \
        apt-get update && apt-get install -y systemd-sysv sudo iproute2 openssh-client sshpass; \
    elif command -v dnf; then \
        dnf install -y systemd sudo iproute openssh-clients sshpass procps-ng; \
    elif command -v zypper; then \
        zypper --non-interactive install systemd sudo iproute2 openssh-clients sshpass gawk; \
    else \
        pacman -Syu --noconfirm systemd sudo iproute2 sshpass; \
    fi
RUN useradd -m ana && echo 'ana:correct-horse' | chpasswd && \
    mkdir -p /etc/sudoers.d && printf 'Defaults:ana !authenticate\nana ALL=(ALL) ALL\n' >/etc/sudoers.d/ana
COPY tailscale tailscale-status.json /usr/local/bin/
CMD ["/sbin/init"]
