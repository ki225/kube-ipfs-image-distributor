FROM docker:27-cli

WORKDIR /workspace

RUN apk add --no-cache bash curl jq coreutils tar

COPY src/builder.sh /usr/local/bin/builder.sh
COPY deploy/images/builder/entrypoint.sh /entrypoint.sh

RUN chmod +x /usr/local/bin/builder.sh /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
