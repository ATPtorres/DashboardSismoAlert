FROM node:22-alpine

WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci --omit=dev --ignore-scripts --no-audit --no-fund
COPY ws ./ws

ENV NODE_ENV=production
EXPOSE 8444
USER node
CMD ["node", "ws/server.js"]
