FROM golang:1.26-alpine
RUN apk add --no-cache git ca-certificates \
 && GOBIN=/usr/local/bin go install github.com/air-verse/air@v1.61.7 \
 && mkdir -p /go/pkg/mod /tmp/gocache && chmod -R 777 /go /tmp/gocache
ENV GOCACHE=/tmp/gocache GOFLAGS=-buildvcs=false HOME=/tmp CGO_ENABLED=0
WORKDIR /app
EXPOSE 8080
CMD ["sh", "-c", "go mod tidy && exec air -c .air.toml"]
