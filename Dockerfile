# Multi-arch image (amd64, arm64, arm/v7, ...):
#   docker build -t flexhub .
#   docker buildx build --platform linux/amd64,linux/arm64,linux/arm/v7 -t flexhub .
#
#   docker run -d --name flexhub -p 411:411 -v flexhub-data:/data -e FLEXHUB_PASS \
#          flexhub --port=411 --nick=Owner
#   (FLEXHUB_PASS exported in your shell: the owner's password, used only on first start;
#    keep it off the command line, where every local user can read it with ps)
# Settings, accounts and logs live in the /data volume.

FROM debian:bookworm-slim AS build
RUN apt-get update \
 && apt-get install -y --no-install-recommends gcc make libc6-dev zlib1g-dev \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /src
COPY . .
RUN make clean && make -j"$(nproc)" && make test \
 && make install DESTDIR=/out PREFIX=/opt/flexhub

FROM debian:bookworm-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends zlib1g \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --system --home /opt/flexhub --shell /usr/sbin/nologin flexhub \
 && mkdir /data && chown flexhub:flexhub /data
COPY --from=build --chown=flexhub:flexhub /out/opt/flexhub /opt/flexhub
USER flexhub
VOLUME /data
EXPOSE 411
ENTRYPOINT ["/opt/flexhub/flexhub", "-C", "/opt/flexhub", "--storagedir=/data/"]
