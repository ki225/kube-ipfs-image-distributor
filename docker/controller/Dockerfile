FROM python:3.11-slim

WORKDIR /app

COPY docker/controller/requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt

COPY src/controller/IPFSImageController.py /app/IPFSImageController.py
COPY src/controller/registry_client.py /app/registry_client.py
COPY docker/controller/entrypoint.sh /entrypoint.sh

RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
