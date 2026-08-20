#!/bin/bash
set -euo pipefail

# docker-compose.yml declares variables_data and gromox_letsencrypt as bind
# mounts under ${PWD}. Docker will not create these host directories itself,
# so the mount fails with "no such file or directory" if they are missing.

cd "$(dirname "$0")"

mkdir -p variables_data gromox_letsencrypt

cp var.env variables_data/var.env

echo "Prepared variables_data/var.env and gromox_letsencrypt/"
