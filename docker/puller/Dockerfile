FROM alpine:3.20

WORKDIR /workspace

RUN apk add --no-cache bash curl jq tar coreutils containerd-ctr

COPY src/puller/puller.sh /usr/local/bin/puller.sh
COPY docker/puller/entrypoint.sh /entrypoint.sh

RUN chmod +x /usr/local/bin/puller.sh /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
