# Neon Tails (Godot 4.8) as a browser game, for Coolify or any Docker host.
# Stage 1 downloads the official Godot 4.8 editor, imports the project and exports the web build.
# Stage 2 serves it with nginx. The Godot web template (MIT licence) is kept in deploy/templates.
FROM ubuntu:24.04 AS build
ARG GODOT_VERSION=4.8
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates curl unzip libfontconfig1 \
    && rm -rf /var/lib/apt/lists/*
RUN curl -fsSL -o /tmp/godot.zip \
      "https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip" \
    && unzip -q /tmp/godot.zip -d /opt && mv /opt/Godot_v${GODOT_VERSION}-stable_linux.x86_64 /usr/local/bin/godot \
    && rm /tmp/godot.zip
COPY deploy/templates/ /root/.local/share/godot/export_templates/${GODOT_VERSION}.stable/
COPY neon-tails/ /src/neon-tails/
WORKDIR /src/neon-tails
RUN mkdir -p /src/web \
    && (godot --headless --path . --import || true) \
    && godot --headless --path . --export-release Web ../web/index.html \
    && test -s /src/web/index.pck

FROM nginx:1.27-alpine
COPY deploy/nginx.conf /etc/nginx/conf.d/default.conf
COPY --from=build /src/web/ /usr/share/nginx/html/
EXPOSE 80
