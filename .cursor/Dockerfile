# Cloud Agent base image for grokbot-linux.
#
# grokbot-linux is a Fedora-first packaging project: its test suite asserts the
# build host reports the "rpm" package format and its primary artifact is a
# Fedora RPM (scripts/rpm.sh, packaging/grokbot-linux.spec). A Fedora base is
# therefore required for `make test` to pass and for `make rpm` /
# `make install-native` to build the host-native package end to end.
#
# System packages mirror scripts/install-deps.sh install_dnf(), plus the extra
# tools rpmbuild and the git checkout need (systemd-rpm-macros for the spec's
# BuildRequires, git, sudo). Repository-derived state is not built here; Cursor
# checks the repository out separately.
FROM fedora:41

RUN dnf install -y --setopt=install_weak_deps=False \
      bash \
      binutils \
      ca-certificates \
      coreutils \
      curl \
      desktop-file-utils \
      diffutils \
      dpkg \
      findutils \
      gawk \
      grep \
      gzip \
      git \
      libnotify \
      make \
      polkit \
      procps-ng \
      python3 \
      rpm-build \
      sed \
      shadow-utils \
      sudo \
      systemd-rpm-macros \
      tar \
      unzip \
      util-linux \
      which \
      xz \
    && dnf clean all \
    && rm -rf /var/cache/dnf

# Non-root user for the agent. Passwordless sudo lets `make install-native`
# install the freshly built RPM (scripts/install-built-package.sh) when the
# user exercises the full native install flow.
RUN useradd --create-home --shell /bin/bash --uid 1000 agent \
    && printf 'agent ALL=(ALL) NOPASSWD:ALL\n' > /etc/sudoers.d/agent \
    && chmod 0440 /etc/sudoers.d/agent

USER agent
WORKDIR /home/agent
