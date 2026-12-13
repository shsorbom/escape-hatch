FROM node:22-alpine AS build
WORKDIR /site
COPY package.json package-lock.json* ./
RUN npm install --no-audit --no-fund
COPY . .
ARG DOMAIN=example.org
ARG COMMUNITY_NAME="Our Community"
ARG CONTACT_EMAIL=friends@example.org
ENV DOMAIN=$DOMAIN COMMUNITY_NAME=$COMMUNITY_NAME CONTACT_EMAIL=$CONTACT_EMAIL
RUN npx eleventy

FROM nginx:1.27-alpine
COPY --from=build /site/_site /usr/share/nginx/html
