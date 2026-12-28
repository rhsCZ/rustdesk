#!/bin/bash
# The screenshots show the runner's throwaway ID and one-time password: encrypt them.
set -euo pipefail
mkdir -p out res; K=$(openssl rand -hex 32); IV=$(openssl rand -hex 16)
tar czf - out | openssl enc -aes-256-cbc -K "$K" -iv "$IV" -out res/out.tgz.enc
printf '%s\n%s\n' "$K" "$IV" | openssl pkeyutl -encrypt -pubin -inkey e2e/t/results.pub.pem -pkeyopt rsa_padding_mode:oaep -pkeyopt rsa_oaep_md:sha256 -pkeyopt rsa_mgf1_md:sha256 | openssl base64 -A > res/key.b64
