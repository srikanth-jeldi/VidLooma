FROM node:22-bookworm-slim
RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY package*.json ./
RUN npm ci --omit=dev && mkdir /app/.videos && chown node:node /app/.videos
COPY server.mjs check-r2-video.mjs cloud-storage.mjs creator-site.mjs policy-pages.mjs moderation.html index.html watch-flow.js vidlooma-white.png studio.css studio-hero.webp viewer.css premium.html premium.css ./
COPY native-player/assets/mobile-home-hero.webp native-player/assets/premium-hero.webp ./native-player/assets/
COPY vidlooma-spot.mp4 ./
COPY db/*.mjs ./db/
USER node
ENV VIDLOOMA_CLOUD=1 PORT=8080
EXPOSE 8080
CMD ["node", "server.mjs"]
