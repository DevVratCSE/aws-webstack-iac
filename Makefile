# aws-webstack-iac - one-command workflow.
#
#   make bootstrap   # once per account: state bucket, lock table, budget alert
#   make init plan apply
#   make destroy     # after every session: stop paying for the stack
#
# Override on the command line, e.g.  make plan ENV=dev

SHELL        := /usr/bin/env bash
.SHELLFLAGS  := -euo pipefail -c
.DEFAULT_GOAL := help

ENV          ?= dev
TF_ROOT      := terraform/envs/$(ENV)
TF_BOOTSTRAP := terraform/bootstrap
TF_PLAN      := tfplan
ANSIBLE_DIR  := ansible
VENV         := .venv
PY           := $(VENV)/bin/python

TF           := terraform
TF_VARS      := $(wildcard $(TF_ROOT)/terraform.tfvars)

.PHONY: help bootstrap init plan apply destroy output fmt fmt-check validate lint \
        tflint checkov ansible-lint cost ansible-deps ansible-run ansible-test \
        venv offline-check clean

help: ## Show this help
	@grep -hE '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | \
	  awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-15s\033[0m %s\n", $$1, $$2}'

# ---------------------------------------------------------------------------
# Terraform
# ---------------------------------------------------------------------------

bootstrap: ## Create the remote-state bucket + lock table (+ optional budget/OIDC roles); local state
	$(TF) -chdir=$(TF_BOOTSTRAP) init -input=false
	$(TF) -chdir=$(TF_BOOTSTRAP) apply
	@echo
	@echo "Paste this into $(TF_ROOT)/backend.hcl:"
	@$(TF) -chdir=$(TF_BOOTSTRAP) output -raw backend_hcl

init: ## terraform init with the S3 backend (needs $(TF_ROOT)/backend.hcl)
	@test -f $(TF_ROOT)/backend.hcl || { echo "Missing $(TF_ROOT)/backend.hcl - copy backend.hcl.example and fill it from 'make bootstrap'"; exit 1; }
	$(TF) -chdir=$(TF_ROOT) init -input=false -backend-config=backend.hcl

plan: ## terraform plan -> saved plan file
	$(TF) -chdir=$(TF_ROOT) plan -input=false -out=$(TF_PLAN)

apply: ## Apply the saved plan (run `make plan` first)
	@test -f $(TF_ROOT)/$(TF_PLAN) || { echo "No saved plan - run 'make plan' first"; exit 1; }
	$(TF) -chdir=$(TF_ROOT) apply -input=false $(TF_PLAN)
	@rm -f $(TF_ROOT)/$(TF_PLAN)
	@echo
	@echo "Reminder: run 'make destroy' when you are done to stop charges."

destroy: ## Destroy the whole environment (asks for confirmation); see docs/runbook-destroy.md
	@echo "This destroys EVERYTHING in $(TF_ROOT) (ALB, ASG, RDS, backups bucket contents in dev)."
	@read -r -p "Type the environment name ($(ENV)) to continue: " ans && [ "$$ans" = "$(ENV)" ]
	$(TF) -chdir=$(TF_ROOT) destroy -input=false

output: ## Show outputs of the environment
	$(TF) -chdir=$(TF_ROOT) output

fmt: ## Format all Terraform code
	$(TF) fmt -recursive terraform

fmt-check: ## Fail if Terraform code is not formatted
	$(TF) fmt -check -recursive -diff terraform

validate: ## init -backend=false + validate for every root and module
	@for dir in $(TF_BOOTSTRAP) $(TF_ROOT) terraform/modules/*; do \
	  echo "==> $$dir"; \
	  $(TF) -chdir=$$dir init -backend=false -input=false >/dev/null; \
	  $(TF) -chdir=$$dir validate; \
	done

tflint: ## Run tflint across all Terraform code
	cd terraform && tflint --init --config "$(CURDIR)/.tflint.hcl" && tflint --recursive --config "$(CURDIR)/.tflint.hcl"

checkov: ## Run checkov (if installed)
	@if command -v checkov >/dev/null; then checkov --config-file .checkov.yaml -d terraform; \
	 else echo "checkov not installed - skipping (pip install checkov)"; fi

ansible-lint: ## Run ansible-lint (if installed)
	@if command -v ansible-lint >/dev/null; then cd $(ANSIBLE_DIR) && ansible-lint; \
	 else echo "ansible-lint not installed - skipping"; fi

lint: fmt-check validate tflint checkov ansible-lint ## All static checks

cost: ## Cost estimate with Infracost (optional; needs `infracost auth login` once)
	@if command -v infracost >/dev/null; then \
	  infracost breakdown --path $(TF_ROOT) $(if $(TF_VARS),--terraform-var-file terraform.tfvars,); \
	else \
	  echo "infracost not installed - see docs/cost.md for how to estimate cost without it"; \
	fi

# ---------------------------------------------------------------------------
# Ansible
# ---------------------------------------------------------------------------

ansible-deps: ## Install Ansible collections into ansible/collections
	cd $(ANSIBLE_DIR) && ansible-galaxy collection install -r requirements.yml -p ./collections

ansible-run: ## Apply site.yml to instances found by the aws_ec2 inventory
	cd $(ANSIBLE_DIR) && ansible-playbook -i inventory/aws_ec2.yml site.yml

ansible-test: ## Molecule test (needs Docker)
	cd $(ANSIBLE_DIR) && molecule test

# ---------------------------------------------------------------------------
# Offline checks (no terraform/ansible binaries needed)
# ---------------------------------------------------------------------------

venv: ## Create a local virtualenv with the offline-check dependencies
	@command -v uv >/dev/null && uv venv $(VENV) || python3 -m venv $(VENV)
	@if command -v uv >/dev/null; then uv pip install --python $(PY) -r scripts/requirements.txt; \
	 else $(PY) -m pip install -r scripts/requirements.txt; fi

offline-check: ## Parse every .tf/.yml file and cross-check module wiring
	$(PY) scripts/offline_check.py

clean: ## Remove local caches and plan files (never touches state)
	find terraform -type d -name .terraform -prune -exec rm -rf {} +
	rm -rf $(TF_ROOT)/$(TF_PLAN) $(ANSIBLE_DIR)/.cache
