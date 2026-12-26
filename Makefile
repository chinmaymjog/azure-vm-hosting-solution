-include .env

.PHONY: help setup bootstrap hub-init hub-deploy infra-init infra-deploy clean

# --- 🏷️ Configuration ---
PROJECT_NAME_INPUT ?= $(PROJECT_NAME)
ifeq ($(PROJECT_NAME_INPUT),)
  PROJECT_NAME_INPUT = shrdhosting
endif

# Sanitise PROJECT_NAME: lowercase, remove all non-alphanumeric characters (spaces, special chars, hyphens), max 12 chars (Key Vault name limit)
PROJECT_NAME := $(shell echo "$(PROJECT_NAME_INPUT)" | tr 'A-Z' 'a-z' | tr -dc 'a-z0-9' | cut -c1-12)

# Storage account name for state (must be unique, loaded from .env if generated)
TF_STATE_STORAGE ?= st$(PROJECT_NAME)tfstate
# Resource group for state (loaded from .env if generated)
TF_STATE_RG ?= rg-$(PROJECT_NAME)-state

# azurerm 4.x requires the subscription ID; default to the Azure CLI's current one.
TF_ENV = ARM_SUBSCRIPTION_ID="$${ARM_SUBSCRIPTION_ID:-$$(az account show --query id -o tsv)}"

# MySQL server names are unique across Azure. 'make setup' picks one for new
# checkouts; without it Terraform keeps the name mysql-shared-<environment>.
MYSQL_ARG = $(if $(MYSQL_SERVER_NAME),-var="mysql_server_name=$(MYSQL_SERVER_NAME)")

help:
	@echo "🛠️ Azure Shared Hosting Platform - Makefile"
	@echo ""
	@echo "Project: $(PROJECT_NAME)"
	@echo "State Storage RG: $(TF_STATE_RG)"
	@echo "State Storage Account: $(TF_STATE_STORAGE)"
	@echo ""
	@echo "Usage:"
	@echo "  make setup          Initialize unique prefix for Azure (.env)"
	@echo "  make bootstrap      Bootstrap Azure state storage (RG & SA)"
	@echo "  make hub-init       Initialize Shared Hub"
	@echo "  make hub-deploy     Deploy Shared Hub"
	@echo "  make infra-init     Initialize Platform Spoke"
	@echo "  make infra-deploy   Deploy the Platform Spoke"
	@echo "  make jenkins-sync   Sync Automation Stack (Ansible + Jenkins)"
	@echo "  make jenkins-up     Spin up Jenkins Management Portal"
	@echo "  make infra-destroy  Destroy the Platform Spoke"
	@echo "  make hub-destroy    Destroy the Shared Hub (after the spoke)"

setup:
	@if [ ! -f .env ] || [ "$(origin PROJECT_NAME_INPUT)" = "environment" ] || [ "$(origin PROJECT_NAME_INPUT)" = "command line" ]; then \
		CLEAN_PROJECT_NAME=$$(echo "$(PROJECT_NAME_INPUT)" | tr 'A-Z' 'a-z' | tr -dc 'a-z0-9' | cut -c1-12); \
		RAND_SUFFIX=$$(LC_ALL=C tr -dc 'a-z0-9' < /dev/urandom | head -c 6); \
		echo "PROJECT_NAME=$$CLEAN_PROJECT_NAME" > .env; \
		echo "TF_STATE_STORAGE=st$${CLEAN_PROJECT_NAME}$$RAND_SUFFIX" >> .env; \
		echo "TF_STATE_RG=rg-$${CLEAN_PROJECT_NAME}-state" >> .env; \
		echo "TF_STATE_CONTAINER=tfstate" >> .env; \
		echo "MYSQL_SERVER_NAME=mysql-$${CLEAN_PROJECT_NAME}-$$RAND_SUFFIX" >> .env; \
		echo "✅ Created/Updated .env with:"; \
		echo "   PROJECT_NAME=$$CLEAN_PROJECT_NAME"; \
		echo "   TF_STATE_RG=rg-$${CLEAN_PROJECT_NAME}-state"; \
		echo "   TF_STATE_STORAGE=st$${CLEAN_PROJECT_NAME}$$RAND_SUFFIX"; \
		echo "   TF_STATE_CONTAINER=tfstate"; \
		echo "   MYSQL_SERVER_NAME=mysql-$${CLEAN_PROJECT_NAME}-$$RAND_SUFFIX"; \
	else \
		echo "✅ .env already exists:"; \
		cat .env; \
	fi

bootstrap:
	@echo "🚀 Idempotent Bootstrapping of Azure State Storage..."
	@if ! az group show --name rg-$(PROJECT_NAME)-state >/dev/null 2>&1; then \
		echo "Creating Resource Group: rg-$(PROJECT_NAME)-state..."; \
		az group create --name rg-$(PROJECT_NAME)-state --location eastus2 --only-show-errors > /dev/null; \
	else \
		echo "✅ Resource Group rg-$(PROJECT_NAME)-state already exists."; \
	fi
	@if ! az storage account show --name $(TF_STATE_STORAGE) --resource-group rg-$(PROJECT_NAME)-state >/dev/null 2>&1; then \
		echo "Creating Storage Account: $(TF_STATE_STORAGE)..."; \
		az storage account create --name $(TF_STATE_STORAGE) --resource-group rg-$(PROJECT_NAME)-state --sku Standard_LRS --encryption-services blob --min-tls-version TLS1_2 --only-show-errors > /dev/null; \
	else \
		echo "✅ Storage Account $(TF_STATE_STORAGE) already exists."; \
	fi
	@CONNECTION_STRING=$$(az storage account show-connection-string --name $(TF_STATE_STORAGE) --resource-group rg-$(PROJECT_NAME)-state --query connectionString -o tsv 2>/dev/null); \
	if [ -n "$$CONNECTION_STRING" ]; then \
		if ! az storage container show --name tfstate --connection-string "$$CONNECTION_STRING" >/dev/null 2>&1; then \
			echo "Creating Blob Container: tfstate..."; \
			az storage container create --name tfstate --connection-string "$$CONNECTION_STRING" --only-show-errors >/dev/null; \
		else \
			echo "✅ Blob Container tfstate already exists."; \
		fi; \
	else \
		echo "❌ Error: Could not retrieve Storage Account connection string."; \
		exit 1; \
	fi
	@echo "🎉 State storage bootstrap complete!"

# --- Shared Hub ---
hub-init:
	cd infra/terraform/shared-hub && $(TF_ENV) terraform init \
		-backend-config="resource_group_name=$(TF_STATE_RG)" \
		-backend-config="storage_account_name=$(TF_STATE_STORAGE)"

hub-deploy:
	cd infra/terraform/shared-hub && $(TF_ENV) terraform apply \
		-var="project_name=$(PROJECT_NAME)" \
		-auto-approve

# --- Platform Spoke ---
infra-init:
	cd infra/terraform/platform && $(TF_ENV) terraform init \
		-backend-config="resource_group_name=$(TF_STATE_RG)" \
		-backend-config="storage_account_name=$(TF_STATE_STORAGE)"

infra-deploy:
	cd infra/terraform/platform && $(TF_ENV) terraform apply \
		-var-file="environments/main.tfvars" \
		-var="project_name=$(PROJECT_NAME)" $(MYSQL_ARG) \
		-auto-approve

# --- 🏗️ Configuration & Onboarding ---

# Sync Jenkins and Ansible logic
jenkins-sync:
	@echo "📡 Generating inventory and database settings from Terraform outputs..."
	@set -e; \
	export $(TF_ENV); \
	WEB_IPS=$$(cd infra/terraform/platform && terraform output -json vm_private_ips | jq -r '.[]'); \
	DB_HOST=$$(cd infra/terraform/platform && terraform output -raw mysql_host); \
	VAULT=$$(cd infra/terraform/shared-hub && terraform output -raw hub_vault_name); \
	test -n "$$WEB_IPS" || { echo "❌ No web VMs in the Terraform output; run make infra-deploy first"; exit 1; }; \
	{ \
		printf '[local]\nlocalhost ansible_connection=local\n\n[preproduction]\n'; \
		count=1; \
		for ip in $$WEB_IPS; do \
			printf 'webvm-%s ansible_host=%s\n' "$$count" "$$ip"; \
			count=$$((count+1)); \
		done; \
		printf '\n[all:vars]\nansible_user=azureuser\n'; \
	} > infra/ansible/hosts; \
	printf 'preproduction:\n  db_host: %s\n  db_port: 3306\n  db_user: dbadmin\n  keyvault_name: %s\n  keyvault_secret: mysql-admin-password\n' \
		"$$DB_HOST" "$$VAULT" > infra/ansible/playbooks/var_files/database_vars.yml
	@echo "📡 Syncing Automation Stack to Jumpbox..."
	@rsync -avz -e "ssh -o StrictHostKeyChecking=no -i ./ssh-key" --exclude=".DS_Store" --exclude=".terraform" --exclude="*.tfstate*" --exclude="installed_php_versions.json" ./infra/ azureuser@$$(cd infra/terraform/shared-hub && $(TF_ENV) terraform output -raw ssh_command_jumpbox | awk '{print $$NF}' | cut -d@ -f2):~/infra/

# Spin up Jenkins on the Jumpbox with Secure Credential Injection
jenkins-up:
	@if [ -z "$$JENKINS_ADMIN_PASSWORD" ]; then \
		echo "❌ Error: Set JENKINS_ADMIN_PASSWORD before running make jenkins-up"; \
		exit 1; \
	fi
	@SSH_KEY=$$(cat ssh-key); \
	JUMPBOX_IP=$$(cd infra/terraform/shared-hub && $(TF_ENV) terraform output -raw ssh_command_jumpbox | awk '{print $$NF}' | cut -d@ -f2); \
	echo "🚀 Spinning up Jenkins on the Jumpbox ($$JUMPBOX_IP)..."; \
	ssh -o StrictHostKeyChecking=no -i ./ssh-key -A azureuser@$$JUMPBOX_IP \
		"export SSH_PRIVATE_KEY=\"$$SSH_KEY\" JENKINS_ADMIN_PASSWORD=\"$$JENKINS_ADMIN_PASSWORD\" && cd ~/infra/jenkins && docker compose up --build -d" && \
	echo "" && \
	echo "========================================================================" && \
	echo "🔒 SECURE PORTAL ACCESS (Jenkins UI is fully hardened & shielded)" && \
	echo "========================================================================" && \
	echo "Step 1: Open a secure SSH tunnel in a new terminal window:" && \
	echo "        ssh -L 8080:localhost:8080 -i ./ssh-key azureuser@$$JUMPBOX_IP" && \
	echo "" && \
	echo "Step 2: Access the Hosting Management Portal in your browser:" && \
	echo "        👉 http://localhost:8080" && \
	echo "" && \
	echo "Step 3: Log in using the default portal credentials:" && \
	echo "        👤 Username: admin" && \
	echo "        🔑 Password: value of JENKINS_ADMIN_PASSWORD from your local shell" && \
	echo "========================================================================" && \
	echo ""

# Destroy the Platform Spoke
infra-destroy:
	cd infra/terraform/platform && $(TF_ENV) terraform destroy -var-file="environments/main.tfvars" -var="project_name=$(PROJECT_NAME)" $(MYSQL_ARG) -auto-approve

# Destroy the Hub (Run this LAST)
hub-destroy:
	cd infra/terraform/shared-hub && $(TF_ENV) terraform destroy -var="project_name=$(PROJECT_NAME)" -auto-approve

clean:
	@echo "Cleanup targets: 'make infra-destroy' or 'make hub-destroy'"
