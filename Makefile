PROVIDER_VERSION ?= 0.3.0
# Set PROVIDER_DIR to test a local build in place of the Registry package.
PROVIDER_DIR ?=
PROVIDER_RELEASE := https://github.com/chanric/terraform-provider-temporal-ns/releases/download/v$(PROVIDER_VERSION)
PROVIDER_FILES := terraform-provider-temporal-ns_$(PROVIDER_VERSION)
PROVIDER_ZIP = $(PROVIDER_FILES)_$(shell go env GOOS)_$(shell go env GOARCH).zip
PROVIDER_BINARY := $(abspath dist/pulumi-provider)/terraform-provider-temporalns
PULUMI ?= pulumi
AGENTCORE_PROJECTS := pulumi/aws-agentcore pulumi/aws-agentcore-full
PULUMI_EXAMPLES := $(patsubst %/Pulumi.yaml,%,$(wildcard pulumi/*/Pulumi.yaml))
SELECTED_AGENTCORE := $(filter $(abspath $(AGENTCORE_PROJECTS)),$(abspath $(PULUMI_EXAMPLES)))
BRIDGE := terraform-provider@1.5.1
REGISTRY_PROVIDER := registry.terraform.io/chanric/temporal-ns "$(PROVIDER_VERSION)" --provider-name temporalns

.PHONY: agentcore lambda pulumi-provider pulumi-sdk pulumi-agentcore-release

# Builds the Lambda Worker ZIP that both Terraform and Pulumi deploy.
lambda:
	mkdir -p dist
	cd worker && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -o ../dist/bootstrap ./cmd/lambda
	zip -q -j - dist/bootstrap > dist/worker.zip

# Installs a local build or a checksum-verified release in the selected projects.
pulumi-provider:
	mkdir -p "$(dir $(PROVIDER_BINARY))"
ifeq ($(strip $(PROVIDER_DIR)),)
	cd "$(dir $(PROVIDER_BINARY))" && \
		curl -fsSL --remote-name-all "$(PROVIDER_RELEASE)/$(PROVIDER_ZIP)" "$(PROVIDER_RELEASE)/$(PROVIDER_FILES)_SHA256SUMS" && \
		grep "  $(PROVIDER_ZIP)$$" "$(PROVIDER_FILES)_SHA256SUMS" | shasum -a 256 -c - && \
		unzip -p "$(PROVIDER_ZIP)" 'terraform-provider-temporal-ns_v*' > "$(PROVIDER_BINARY)"
	chmod +x "$(PROVIDER_BINARY)"
else
	cd "$(PROVIDER_DIR)" && go build -o "$(PROVIDER_BINARY)" .
endif
ifneq ($(SELECTED_AGENTCORE),)
	$(PULUMI) package get-schema $(BRIDGE) -- "$(PROVIDER_BINARY)" | node pulumi/check-agentcore.mjs
endif
	for example in $(PULUMI_EXAMPLES); do \
		mkdir -p "$$example/bin" && cp "$(PROVIDER_BINARY)" "$$example/bin/" || exit 1; \
	done

# Re-pin the selected projects, including any that previously used a local build.
ifeq ($(strip $(PROVIDER_DIR)),)
SDK_SOURCE := -- $(REGISTRY_PROVIDER)
else
pulumi-sdk: pulumi-provider
SDK_SOURCE := ./bin/terraform-provider-temporalns
endif

pulumi-sdk:
ifeq ($(strip $(PROVIDER_DIR)),)
ifneq ($(SELECTED_AGENTCORE),)
	$(PULUMI) package get-schema $(BRIDGE) $(SDK_SOURCE) | node pulumi/check-agentcore.mjs
endif
endif
	for example in $(PULUMI_EXAMPLES); do \
		(cd "$$example" && $(PULUMI) package add $(BRIDGE) $(SDK_SOURCE)) || exit 1; \
	done

pulumi-agentcore-release:
	$(MAKE) pulumi-sdk PROVIDER_DIR= PULUMI_EXAMPLES="$(AGENTCORE_PROJECTS)"

# AgentCore direct deployment starts the Go Worker through main.py.
agentcore:
	mkdir -p dist
	cd worker && CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -buildvcs=false -trimpath -ldflags="-s -w" -o ../dist/worker ./cmd/agentcore
	cp worker/cmd/agentcore/main.py dist/main.py
	TZ=UTC touch -t 200001010000 dist/worker dist/main.py
	TZ=UTC zip -X -q -j - dist/worker dist/main.py > dist/agentcore.zip
