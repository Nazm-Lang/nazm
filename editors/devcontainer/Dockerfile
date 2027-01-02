# A machine to write Nazm on: the released toolchain, checked against the release's own sums, and what it builds with (clang, the C library's
# headers, lld to link for other systems, lldb to debug). For a program's repository; Nazm itself is built with docker/contained.Dockerfile.
FROM debian:trixie-slim
ARG NAZM_VERSION=0.13.2
RUN apt-get update \
 && apt-get install -y --no-install-recommends ca-certificates clang curl git less libc6-dev lld lldb openssh-client python3-lldb \
 && rm -rf /var/lib/apt/lists/*
RUN set -eu; cd /tmp; a="nazm-$(uname -m)-unknown-linux-gnu"; from="https://github.com/Nazm-Lang/nazm/releases/download/v$NAZM_VERSION"; \
    curl -fsSL --retry 3 -o "$a.tar.gz" "$from/$a.tar.gz"; curl -fsSL --retry 3 -o SHA256SUMS "$from/SHA256SUMS"; \
    grep " [ *]$a.tar.gz\$" SHA256SUMS > one; test -s one; sha256sum -c one; \
    mkdir -p /opt/nazm; tar -xzf "$a.tar.gz" -C /opt/nazm --strip-components 1; rm "$a.tar.gz" SHA256SUMS one; \
    ln -s /opt/nazm/bin/nazm /usr/local/bin/nazm
RUN useradd --create-home --shell /bin/bash nazm
USER nazm
# Docker forbids a program to turn address randomisation off, which lldb does unless told not to; so no protection of Docker's is given up for it.
RUN echo 'settings set target.disable-aslr false' > ~/.lldbinit && nazm --version
