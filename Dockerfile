# Neon Tails (Godot 4.8) as a browser game, for Coolify or any Docker host.
# Stage 1 downloads the official Godot 4.8 editor, imports the project and exports the web build.
# Stage 2 serves it with nginx. The Godot web template (MIT licence) is kept in deploy/templates.
FROM ubuntu:24.04 AS build
ARG GODOT_VERSION=4.8
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl unzip libfontconfig1 \
    && rm -rf /var/lib/apt/lists/*
# Godot publishes Linux builds for x86_64 and arm64; take the one for the machine doing the build.
RUN case "$(uname -m)" in \
      x86_64|amd64) ARCH=x86_64 ;; \
      aarch64|arm64) ARCH=arm64 ;; \
      *) echo "No Godot Linux build for $(uname -m)" >&2; exit 1 ;; \
    esac \
    && curl -fsSL -o /tmp/godot.zip \
      "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.${ARCH}.zip" \
    && unzip -q /tmp/godot.zip -d /opt && mv /opt/Godot_v${GODOT_VERSION}-stable_linux.${ARCH} /usr/local/bin/godot \
    && rm /tmp/godot.zip && godot --version
COPY deploy/templates/ /root/.local/share/godot/export_templates/${GODOT_VERSION}.stable/
COPY neon-tails/ /src/neon-tails/
WORKDIR /src/neon-tails
RUN mkdir -p /src/web \
    && (godot --headless --path . --import || true) \
    && godot --headless --path . --export-release Web ../web/index.html \
    && test -s /src/web/index.pck
COPY deploy/fingerprint.sh /src/fingerprint.sh
RUN sh /src/fingerprint.sh /src/web

FROM nginx:1.27-alpine
COPY deploy/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /src/web/ /usr/share/nginx/html/
EXPOSE 80
