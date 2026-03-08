FROM docker:27-cli

WORKDIR /workspace

RUN apk add --no-cache bash curl jq tar coreutils

COPY src/puller.sh /usr/local/bin/puller.sh
COPY deploy/images/puller/entrypoint.sh /entrypoint.sh

RUN chmod +x /usr/local/bin/puller.sh /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
