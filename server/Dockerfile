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
RUN npx prisma generate && npm run build

# ---- prod: compiled JS and runtime deps only
FROM node:22-bookworm-slim AS prod
RUN apt-get update && apt-get install -y --no-install-recommends openssl ca-certificates && rm -rf /var/lib/apt/lists/*
WORKDIR /app
ENV NODE_ENV=production
COPY package.json package-lock.json ./
RUN npm ci --omit=dev && npm cache clean --force
COPY --from=build /app/dist ./dist
USER node
EXPOSE 3000
CMD ["node", "dist/index.js"]

# ---- migrate: runs `prisma migrate deploy` before a release (needs the Prisma CLI)
FROM deps AS migrate
COPY prisma ./prisma
COPY prisma.config.ts ./
CMD ["npx", "prisma", "migrate", "deploy"]
