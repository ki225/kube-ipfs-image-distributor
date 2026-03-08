#!/bin/sh
set -eu

docker build -f docker/controller/Dockerfile -t myrepo/image-controller:latest .
docker build -f docker/builder/Dockerfile -t myrepo/image-builder:latest .
docker build -f docker/puller/Dockerfile -t myrepo/image-puller:latest .
