# Multi-arch image (amd64, arm64, arm/v7, ...):
#   docker build -t flexhub .
#   docker buildx build --platform linux/amd64,linux/arm64,linux/arm/v7 -t flexhub .
#
#   docker run -d --name flexhub -p 411:411 -v flexhub-data:/data -e FLEXHUB_PASS \
#          flexhub --port=411 --nick=Owner
#   (FLEXHUB_PASS exported in your shell: the owner's password, used only on first start;
#    keep it off the command line, where every local user can read it with ps)
# Settings, accounts, logs and the TLS certificate (/data/certificates) live in the /data volume.
# TLS port: add -e FLEXHUB_SPORT=1411 (or --sport=1411) and -p 1411:1411; create a certificate in the hub with !createcert
# or put cert.pem and key.pem in /data/certificates.

FROM debian:bookworm-slim AS build
RUN apt-get update \
 && apt-get install -y --no-install-recommends gcc make libc6-dev zlib1g-dev libssl-dev openssl \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY . .
RUN make clean && make -j"$(nproc)" && make test \
 && make install DESTDIR=/out PREFIX=/opt/flexhub

FROM debian:bookworm-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends zlib1g libssl3 openssl \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --home /opt/flexhub --shell /usr/sbin/nologin flexhub \
 && mkdir /data && chown flexhub:flexhub /data
COPY --from=build --chown=flexhub:flexhub /out/opt/flexhub /opt/flexhub
USER flexhub
VOLUME /data
EXPOSE 411
ENTRYPOINT ["/opt/flexhub/flexhub", "-C", "/opt/flexhub", "--storagedir=/data/"]
