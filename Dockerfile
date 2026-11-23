FROM node:22-alpine
# Alpine's security fixes, even before the official Node image is rebuilt with them.
RUN apk upgrade --no-cache
WORKDIR /app
COPY package.json server.js maintenance.js ./
COPY src ./src
RUN mkdir -p /data && chown node:node /data
ENV NODE_ENV=production PORT=8080 DB_FILE=/data/events.db TZ=Europe/Warsaw
EXPOSE 8080
USER node
CMD ["node", "--disable-warning=ExperimentalWarning", "server.js"]
