FROM node:24-alpine AS build
WORKDIR /app
COPY package.json package-lock.json ./
# Cache mount: npm's download cache survives between builds, but is not part of any image layer.
RUN --mount=type=cache,target=/root/.npm \
    npm ci --no-audit --no-fund
COPY . .
RUN npm run build

# Static files only: no Node at runtime. nginx listens on 8080 and runs as uid 101 (non-root).
# Official nginx image (security updates arrive within days), made unprivileged here: no root
# needed for the pid file, temp files or the config rendered at container start.
FROM nginx:1.30-alpine
# Patch OS packages the base image tag may not have picked up yet. CI passes PATCH_DATE
# (changes daily), which busts this layer in the build cache.
ARG PATCH_DATE
RUN echo "OS patch level: ${PATCH_DATE:-unset}" && apk upgrade --no-cache \
    && sed -i -e '/^user[[:space:]]/d' -e 's,^pid[[:space:]].*,pid /tmp/nginx.pid;,' /etc/nginx/nginx.conf \
    && printf '%s\n' \
        'client_body_temp_path /tmp/client_temp;' 'proxy_temp_path /tmp/proxy_temp;' \
        'fastcgi_temp_path /tmp/fastcgi_temp;' 'uwsgi_temp_path /tmp/uwsgi_temp;' 'scgi_temp_path /tmp/scgi_temp;' \
        > /etc/nginx/conf.d/00-temp-paths.conf \
    && rm /etc/nginx/conf.d/default.conf \
    && chown -R 101:0 /var/cache/nginx /etc/nginx/conf.d \
    && chmod -R g+w /var/cache/nginx /etc/nginx/conf.d
USER 101
ARG APP_VERSION=dev
LABEL org.opencontainers.image.title="frontend" \
      org.opencontainers.image.description="TODO system: React UI behind nginx" \
      org.opencontainers.image.version="${APP_VERSION}"
ENV APP_VERSION=${APP_VERSION} \
    TODO_SERVICE_URL=http://todo-service:8080 \
    ACTIVITY_SERVICE_URL=http://activity-service:8080
# Derives NGINX_RESOLVER from /etc/resolv.conf unless it is set explicitly.
COPY --chmod=0755 nginx/10-resolver.envsh /docker-entrypoint.d/10-resolver.envsh
COPY nginx/default.conf.template /etc/nginx/templates/default.conf.template
COPY --from=build /app/dist /usr/share/nginx/html
EXPOSE 8080
