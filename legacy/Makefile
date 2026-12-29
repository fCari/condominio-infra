# Interfaz única del proyecto. Requisitos en el host: Docker y Make.
SHELL := /bin/bash
export HOST_UID := $(shell id -u)
export HOST_GID := $(shell id -g)
export AWS_DIR  := $(if $(wildcard $(HOME)/.aws),$(HOME)/.aws,$(CURDIR)/.docker/aws-empty)

IMAGE   ?= condo-assistant
TAG     ?= $(shell git rev-parse --short=12 HEAD 2>/dev/null || echo dev)
VERSION ?= $(TAG)
ARCH    ?= amd64          # arm64 si Fargate usa Graviton (y var.cpu_architecture=ARM64 en Terraform)
DC      := docker compose
TOOLS   := docker compose -f docker-compose.tools.yml
TEST    := docker compose -f docker-compose.test.yml
TF      := $(TOOLS) run --rm terraform
VARFILE ?= envs/dev.tfvars

.DEFAULT_GOAL := help
.PHONY: help init up up-aws down logs clean deps test test-e2e lint build scan push \
        tf-bootstrap tf-init tf-fmt tf-fmt-check tf-validate tf-plan tf-apply tf-destroy tf-output secrets destroy-cleanup

help: ## Lista de comandos
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*?## "}{printf "  \033[36m%-16s\033[0m %s\n",$$1,$$2}'

init:
	@mkdir -p .docker/aws-empty
	@[ -f .env ] || cp .env.example .env

up: init ## Levanta todo en local (LocalStack + mock-bedrock + backend + frontend)
	$(DC) --profile mock up -d --build --wait
	@echo "→ App: http://localhost:4200   API: http://localhost:8080/health"
	@echo "→ Usuarios dev: resident/resident123  admin/admin123"

up-aws: init ## Backend contra Bedrock/S3 reales (requiere ~/.aws y variables en .env)
	$(DC) --profile aws up -d --build frontend backend-aws

down: ## Detiene el entorno
	$(DC) --profile mock --profile aws down

logs: ## Logs en vivo
	$(DC) --profile mock logs -f --tail=100

clean: ## Borra contenedores, volúmenes e imágenes locales
	$(DC) --profile mock --profile aws down -v --rmi local --remove-orphans
	$(TEST) down -v --remove-orphans
	rm -rf frontend/dist frontend/.angular backend/tmp .docker

deps: init ## Genera/actualiza backend/go.sum (versionar el resultado)
	$(DC) run --rm --no-deps --entrypoint sh backend -c "go mod tidy"

test: init ## Tests backend (Go) + frontend en contenedores
	$(TEST) run --rm backend-test
	$(TEST) run --rm frontend-test
	$(TEST) down -v --remove-orphans

test-e2e: init ## consultar → subir → sincronizar → repetir
	$(TEST) run --rm e2e; rc=$$?; $(TEST) down -v --remove-orphans; exit $$rc

lint: init ## golangci-lint, hadolint, eslint
	$(TOOLS) run --rm golangci-lint
	$(TOOLS) run --rm hadolint Dockerfile docker/backend.dev.Dockerfile docker/frontend.dev.Dockerfile docker/mock-bedrock/Dockerfile
	$(TOOLS) run --rm eslint

build: ## Imagen de producción
	docker buildx build --load --platform linux/$(ARCH) \
	  --build-arg VERSION=$(VERSION) --build-arg COMMIT_SHA=$(TAG) \
	  -t $(IMAGE):$(TAG) .
	@docker image ls $(IMAGE):$(TAG)

scan: init ## Trivy sobre la imagen (falla con CRITICAL)
	mkdir -p .docker && docker save $(IMAGE):$(TAG) -o .docker/image.tar
	$(TOOLS) run --rm trivy image --input /work/.docker/image.tar --severity CRITICAL --exit-code 1 --ignore-unfixed

# ---- Terraform (siempre en contenedor) ----
tf-bootstrap: init ## Crea bucket de estado + proveedor OIDC + roles de GitHub (estado local, una sola vez)
	$(TF) -chdir=bootstrap init
	$(TF) -chdir=bootstrap apply -var-file=bootstrap.tfvars

tf-init: init ## terraform init con backend remoto (BACKEND_BUCKET=...)
	$(TF) init -reconfigure -backend-config="bucket=$(BACKEND_BUCKET)" -backend-config="region=us-east-1"

tf-fmt: init ## Formatea el código Terraform (escribe cambios)
	$(TF) fmt -recursive

tf-fmt-check: init ## Verifica formato (CI): falla si hay diferencias
	$(TF) fmt -recursive -check -diff

tf-validate: init ## Validate (sin backend)
	$(TF) init -backend=false -input=false >/dev/null
	$(TF) validate
	$(TOOLS) run --rm tflint --recursive

tf-plan: init
	$(TF) plan -var-file=$(VARFILE) -out=tfplan -lock-timeout=60s

tf-apply: init
	$(TF) apply -auto-approve tfplan

tf-output: init
	$(TF) output

tf-destroy: init ## Destruye la infraestructura (ver docs/runbook-destroy.md; ejecuta antes make destroy-cleanup)
	$(TF) destroy -var-file=$(VARFILE)

secrets: init ## Carga JWT/hashes en Secrets Manager (pide contraseñas, no quedan en el estado)
	bash scripts/set-secrets.sh

destroy-cleanup: init ## Vacía buckets (con versiones) y borra el índice vectorial
	$(TOOLS) run --rm -e NAME awscli scripts/destroy-cleanup.sh

push: init ## Login ECR + push con tag = git SHA
	@REPO=$$($(TOOLS) run --rm -T terraform output -raw ecr_repository_url) ; \
	REG=$${REPO%%/*} ; \
	$(TOOLS) run --rm -T awscli -c "aws ecr get-login-password" | docker login --username AWS --password-stdin $$REG ; \
	docker tag $(IMAGE):$(TAG) $$REPO:$(TAG) && docker push $$REPO:$(TAG)
