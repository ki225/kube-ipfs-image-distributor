FROM moby/buildkit:latest AS buildkit

FROM python:3.11-slim

WORKDIR /app

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates \
        coreutils \
        curl \
        git \
        jq \
        skopeo \
        tar \
    && rm -rf /var/lib/apt/lists/*

COPY --from=buildkit /usr/bin/buildctl /usr/local/bin/buildctl

COPY docker/builder/requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt

COPY src/builder/builder_api.py /app/builder_api.py
COPY src/builder/builder_service.py /app/builder_service.py
COPY src/builder/registry_store.py /app/registry_store.py
COPY docker/builder/entrypoint.sh /entrypoint.sh

RUN chmod +x /entrypoint.sh

EXPOSE 8080

ENTRYPOINT ["/entrypoint.sh"]
