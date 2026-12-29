PROVIDER_VERSION ?= 0.2.0
# Set PROVIDER_DIR to build a local provider checkout instead of downloading PROVIDER_VERSION.
PROVIDER_DIR ?=
PROVIDER_RELEASE := https://github.com/chanric/terraform-provider-temporal-ns/releases/download/v$(PROVIDER_VERSION)
PROVIDER_FILES := terraform-provider-temporal-ns_$(PROVIDER_VERSION)
PROVIDER_ZIP := $(PROVIDER_FILES)_$(shell go env GOOS)_$(shell go env GOARCH).zip
PROVIDER_BINARY := $(abspath dist/pulumi-provider)/terraform-provider-temporalns
PULUMI ?= pulumi
AGENTCORE_PROJECTS := pulumi/aws-agentcore pulumi/aws-agentcore-full
PULUMI_EXAMPLES := $(patsubst %/Pulumi.yaml,%,$(wildcard pulumi/*/Pulumi.yaml))
# AgentCore requires the preview provider until 0.3.0 is published.
ifeq ($(strip $(PROVIDER_DIR))$(PROVIDER_VERSION),0.2.0)
PULUMI_EXAMPLES := $(filter-out $(AGENTCORE_PROJECTS),$(PULUMI_EXAMPLES))
endif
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

# Keep the AgentCore projects pinned to the Registry on release builds.
REGISTRY_EXAMPLES := $(if $(strip $(PROVIDER_DIR)),,$(SELECTED_AGENTCORE))
BINARY_EXAMPLES := $(filter-out $(REGISTRY_EXAMPLES),$(abspath $(PULUMI_EXAMPLES)))
pulumi-sdk: pulumi-provider
ifneq ($(BINARY_EXAMPLES),)
	for example in $(BINARY_EXAMPLES); do \
		(cd "$$example" && $(PULUMI) package add terraform-provider ./bin/terraform-provider-temporalns) || exit 1; \
	done
endif
ifneq ($(REGISTRY_EXAMPLES),)
	for example in $(REGISTRY_EXAMPLES); do \
		(cd "$$example" && $(PULUMI) package add $(BRIDGE) -- $(REGISTRY_PROVIDER)) || exit 1; \
	done
endif

# Pin both projects to a published provider while keeping the temporalns package name.
pulumi-agentcore-release:
	$(PULUMI) package get-schema $(BRIDGE) -- $(REGISTRY_PROVIDER) | node pulumi/check-agentcore.mjs
	for example in $(AGENTCORE_PROJECTS); do \
		(cd "$$example" && $(PULUMI) package add $(BRIDGE) -- $(REGISTRY_PROVIDER)) || exit 1; \
	done

# AgentCore direct deployment starts the Go Worker through main.py.
agentcore:
	mkdir -p dist
	cd worker && CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -buildvcs=false -trimpath -ldflags="-s -w" -o ../dist/worker ./cmd/agentcore
	cp worker/cmd/agentcore/main.py dist/main.py
	TZ=UTC touch -t 200001010000 dist/worker dist/main.py
	TZ=UTC zip -X -q -j - dist/worker dist/main.py > dist/agentcore.zip
