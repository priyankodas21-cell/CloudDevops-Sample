# Multi-stage: the build stage has npm and a shell; the final image has neither.
# Base images are pinned by digest, so the same Dockerfile always builds on the same bytes.
FROM node:22-slim@sha256:c88745c2d38bc82ba20d2bdfdb18423b1d2b8968dbcfc6dbae140044ed14b31e AS deps
WORKDIR /app
ENV NODE_ENV=production
COPY package.json package-lock.json ./
RUN npm ci --omit=dev

# Distroless: just node and its libraries. No shell or package manager, runs as uid 65532.
FROM gcr.io/distroless/nodejs22-debian13:nonroot@sha256:985b7a195968208e02e7af9713e0941b395b71a0cc861f218991076a73a28533
WORKDIR /app
ENV NODE_ENV=production
COPY --from=deps /app/node_modules ./node_modules
COPY package.json ./
COPY src ./src
COPY migrations ./migrations
USER 65532
EXPOSE 3000 9464
# The base image's ENTRYPOINT is node itself, so node is PID 1 and receives SIGTERM directly.
CMD ["src/server.js"]
