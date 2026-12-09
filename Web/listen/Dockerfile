# The listen page on nginx. Mount the file server's root on /srv/files; TLS is the reverse proxy's (docs/listen.md).
FROM nginx:1.27-alpine
COPY nginx/nginx.conf /etc/nginx/nginx.conf
COPY nginx/default.conf /etc/nginx/conf.d/default.conf
COPY site/_listen /usr/share/k7/_listen
VOLUME /srv/files
EXPOSE 8080
HEALTHCHECK --interval=30s --timeout=3s CMD wget -qO- http://127.0.0.1:8080/healthz || exit 1
