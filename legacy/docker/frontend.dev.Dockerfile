FROM node:20.19.2-alpine3.22
# chromium: solo para `ng test` en contenedor (ChromeHeadless)
RUN apk add --no-cache chromium \
 && mkdir -p /app/node_modules && chmod 777 /app /app/node_modules
ENV CHROME_BIN=/usr/bin/chromium-browser HOME=/tmp NG_CLI_ANALYTICS=false
WORKDIR /app
EXPOSE 4200
CMD ["sh", "-c", "npm install --no-audit --no-fund && exec npx ng serve --host 0.0.0.0 --proxy-config proxy.conf.json --poll 2000"]
