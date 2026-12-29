# syntax=docker/dockerfile:1.7
# Imagen única de producción: Go sirve la API (/api) y el SPA Angular (/).
# Arquitectura: por defecto linux/amd64. Para Fargate Graviton:
#   docker buildx build --platform linux/arm64 ...   y   runtime_platform ARM64 en Terraform (var.cpu_architecture).
# Digest en producción: pasar --build-arg RUNTIME_IMAGE=gcr.io/distroless/static-debian12@sha256:<digest>
ARG NODE_IMAGE=node:20.19.2-alpine3.22
ARG GO_IMAGE=golang:1.26-alpine
ARG RUNTIME_IMAGE=gcr.io/distroless/static-debian12:nonroot

# ---------- 1) Frontend ----------
FROM ${NODE_IMAGE} AS frontend-build
WORKDIR /src
COPY frontend/package.json frontend/package-lock.json* ./
RUN --mount=type=cache,target=/root/.npm \
    if [ -f package-lock.json ]; then npm ci --no-audit --no-fund; else npm install --no-audit --no-fund; fi
COPY frontend/ ./
RUN npx ng build --configuration production

# ---------- 2) Backend ----------
FROM ${GO_IMAGE} AS backend-build
ARG TARGETARCH
ARG VERSION=dev
ARG COMMIT_SHA=unknown
WORKDIR /src
COPY backend/ ./
# go.sum se versiona (make deps); `tidy` garantiza coherencia si no existe.
RUN --mount=type=cache,target=/go/pkg/mod --mount=type=cache,target=/root/.cache/go-build \
    go mod tidy && \
    CGO_ENABLED=0 GOOS=linux GOARCH=${TARGETARCH:-amd64} \
    go build -trimpath -ldflags="-s -w -X main.version=${VERSION} -X main.commit=${COMMIT_SHA}" \
    -o /out/condo-api ./cmd/api

# ---------- 3) Runtime ----------
FROM ${RUNTIME_IMAGE}
ARG VERSION=dev
ARG COMMIT_SHA=unknown
LABEL org.opencontainers.image.title="condo-assistant" \
      org.opencontainers.image.description="Asistente RAG Condominio Los Olivos" \
      org.opencontainers.image.version="${VERSION}" \
      org.opencontainers.image.revision="${COMMIT_SHA}"
COPY --from=backend-build /out/condo-api /app/condo-api
COPY --from=frontend-build /src/dist/condo-assistant/browser /app/static
ENV PORT=8080 STATIC_DIR=/app/static APP_ENV=prod
USER nonroot:nonroot
EXPOSE 8080
# Compatible con read_only: el binario no escribe en disco.
HEALTHCHECK --interval=30s --timeout=3s --start-period=10s --retries=3 CMD ["/app/condo-api", "-healthcheck"]
ENTRYPOINT ["/app/condo-api"]
