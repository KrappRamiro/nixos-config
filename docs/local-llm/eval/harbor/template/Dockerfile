FROM debian:stable-slim
# @ENV@ is the harbor-eval-env store path (env.nix), visible through the
# /nix bind mount from docker-compose.yaml.
ENV PATH=@ENV@/bin:/usr/local/bin:/usr/bin:/bin \
    NIX_REMOTE=daemon \
    NIX_CONFIG="experimental-features = nix-command flakes" \
    SSL_CERT_FILE=@ENV@/etc/ssl/certs/ca-bundle.crt \
    NIX_SSL_CERT_FILE=@ENV@/etc/ssl/certs/ca-bundle.crt \
    LANG=C.UTF-8
COPY app /app
COPY entrypoint.sh /entrypoint.sh
WORKDIR /app
ENTRYPOINT ["/entrypoint.sh"]
