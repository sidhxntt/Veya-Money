# syntax=docker/dockerfile:1

# ---- deps: every dependency, cached on the lockfile
FROM node:22-bookworm-slim AS deps
RUN apt-get update && apt-get install -y --no-install-recommends openssl ca-certificates && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci

# ---- dev: used by docker compose; the source is bind-mounted over /app
FROM deps AS dev
ENV NODE_ENV=development
COPY . .
EXPOSE 3000
CMD ["npm", "run", "dev"]

# ---- build: generate the Prisma client and compile
FROM deps AS build
COPY . .
# prisma.config.ts reads DATABASE_URL; generating the client never connects, so a placeholder will do.
RUN DATABASE_URL=postgresql://build:build@localhost:5432/build npx prisma generate && npm run build

# ---- prod: compiled JS and runtime deps only
FROM node:22-bookworm-slim AS prod
RUN apt-get update && apt-get install -y --no-install-recommends openssl ca-certificates && rm -rf /var/lib/apt/lists/*
WORKDIR /app
ENV NODE_ENV=production
# The commit being shipped (`docker build --build-arg GIT_SHA=$(git rev-parse HEAD)`): Sentry's release.
ARG GIT_SHA=
ENV GIT_SHA=$GIT_SHA
COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force
COPY --from=build /app/dist ./dist
USER node
EXPOSE 3000
# The host restarts the API if /health stops answering (Postgres or Redis down counts). Run the worker
# from this image with the health check off (`--no-healthcheck`, or `healthcheck: disable: true`) and the
# command `node --enable-source-maps --import ./dist/worker/instrument.js dist/worker/index.js`. `--import`
# loads Sentry first; source maps make its stack traces point at the TypeScript lines.
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
  CMD node -e "fetch('http://127.0.0.1:'+(process.env.PORT||3000)+'/health').then(r=>process.exit(r.ok?0:1),()=>process.exit(1))"
CMD ["node", "--enable-source-maps", "--import", "./dist/instrument.js", "dist/index.js"]

# ---- migrate: runs `prisma migrate deploy` before a release (needs the Prisma CLI)
FROM deps AS migrate
COPY prisma ./prisma
COPY prisma.config.ts ./
CMD ["npx", "prisma", "migrate", "deploy"]
