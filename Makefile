SHELL := /bin/bash
export AWS_DIR := $(if $(wildcard $(HOME)/.aws),$(HOME)/.aws,$(CURDIR)/.docker/aws-empty)
ENV     ?= dev
VARFILE ?= envs/$(ENV).tfvars
# dev conserva la clave de estado original; los demás entornos usan la suya.
STATE_KEY := $(if $(filter dev,$(ENV)),condo-assistant/terraform.tfstate,condo-assistant/$(ENV)/terraform.tfstate)
TOOLS := docker compose -f docker-compose.tools.yml
TF    := $(TOOLS) run --rm terraform
LOCAL := docker compose -f local/docker-compose.yml

.PHONY: init up down logs tf-bootstrap tf-init tf-fmt tf-fmt-check tf-validate tf-plan tf-apply tf-destroy tf-output secrets destroy-cleanup

init:
	@mkdir -p .docker/aws-empty

up: ## Entorno local completo (requiere los otros dos repos al lado)
	$(LOCAL) up -d --build --wait
down:
	$(LOCAL) down
logs:
	$(LOCAL) logs -f --tail=100

tf-bootstrap: init
	$(TF) -chdir=bootstrap init
	$(TF) -chdir=bootstrap apply -var-file=bootstrap.tfvars
tf-init: init
	$(TF) init -reconfigure -backend-config="bucket=$(BACKEND_BUCKET)" -backend-config="region=us-east-1" -backend-config="key=$(STATE_KEY)"
tf-fmt: init
	$(TF) fmt -recursive
tf-fmt-check: init
	$(TF) fmt -recursive -check -diff
tf-validate: init
	$(TF) init -backend=false -input=false >/dev/null
	$(TF) validate
	$(TOOLS) run --rm tflint --recursive
tf-plan: init
	$(TF) plan -var-file=$(VARFILE) -out=tfplan -lock-timeout=60s
tf-apply: init
	$(TF) apply -auto-approve tfplan
tf-output: init
	$(TF) output
tf-destroy: init
	$(TF) destroy -var-file=$(VARFILE)
secrets: init
	bash scripts/set-secrets.sh
destroy-cleanup: init
	$(TOOLS) run --rm -e NAME awscli scripts/destroy-cleanup.sh
