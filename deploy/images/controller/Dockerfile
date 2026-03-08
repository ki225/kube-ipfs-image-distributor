FROM python:3.11-slim

WORKDIR /app

COPY deploy/images/controller/requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt

COPY src/IPFSImageController.py /app/IPFSImageController.py
COPY deploy/images/controller/entrypoint.sh /entrypoint.sh

RUN chmod +x /entrypoint.sh

ENTRYPOINT ["/entrypoint.sh"]
