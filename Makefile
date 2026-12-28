PROVIDER_VERSION ?= 0.1.0
# Set PROVIDER_DIR to build a local provider checkout instead of downloading PROVIDER_VERSION.
PROVIDER_DIR ?=
PROVIDER_RELEASE := https://github.com/chanric/terraform-provider-temporal-ns/releases/download/v$(PROVIDER_VERSION)
PROVIDER_FILES := terraform-provider-temporal-ns_$(PROVIDER_VERSION)
PROVIDER_ZIP := $(PROVIDER_FILES)_$(shell go env GOOS)_$(shell go env GOARCH).zip
PROVIDER_BINARY := $(abspath dist/pulumi-provider)/terraform-provider-temporalns
PULUMI ?= pulumi
# Each directory under pulumi/ with a Pulumi.yaml is one example project.
PULUMI_EXAMPLES := $(patsubst %/Pulumi.yaml,%,$(wildcard pulumi/*/Pulumi.yaml))
# Provider release 0.1.0 has no AgentCore support, so those examples need PROVIDER_DIR.
ifeq ($(PROVIDER_DIR)$(filter-out 0.1.0,$(PROVIDER_VERSION)),)
PULUMI_EXAMPLES := $(filter-out pulumi/aws-agentcore%,$(PULUMI_EXAMPLES))
endif

.PHONY: agentcore lambda pulumi-provider pulumi-sdk

# Builds the Lambda Worker ZIP that both Terraform and Pulumi deploy.
lambda:
	mkdir -p dist
	cd worker && CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -o ../dist/bootstrap ./cmd/lambda
	zip -q -j - dist/bootstrap > dist/worker.zip

# Puts the released provider binary in each Pulumi example after checking its SHA-256.
pulumi-provider:
	mkdir -p "$(dir $(PROVIDER_BINARY))"
ifeq ($(PROVIDER_DIR),)
	cd "$(dir $(PROVIDER_BINARY))" && \
		curl -fsSL --remote-name-all "$(PROVIDER_RELEASE)/$(PROVIDER_ZIP)" "$(PROVIDER_RELEASE)/$(PROVIDER_FILES)_SHA256SUMS" && \
		grep "  $(PROVIDER_ZIP)$$" "$(PROVIDER_FILES)_SHA256SUMS" | shasum -a 256 -c - && \
		unzip -p "$(PROVIDER_ZIP)" 'terraform-provider-temporal-ns_v*' > "$(PROVIDER_BINARY)"
	chmod +x "$(PROVIDER_BINARY)"
else
	cd "$(PROVIDER_DIR)" && go build -o "$(PROVIDER_BINARY)" .
endif
	for example in $(PULUMI_EXAMPLES); do \
		mkdir -p "$$example/bin" && cp "$(PROVIDER_BINARY)" "$$example/bin/" || exit 1; \
	done

# Regenerates each Pulumi example's SDK from the provider binary's schema.
pulumi-sdk: pulumi-provider
	for example in $(PULUMI_EXAMPLES); do \
		(cd "$$example" && $(PULUMI) package add terraform-provider ./bin/terraform-provider-temporalns) || exit 1; \
	done

# AgentCore direct deployment starts the Go Worker through main.py.
agentcore:
	mkdir -p dist
	cd worker && CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -buildvcs=false -trimpath -ldflags="-s -w" -o ../dist/worker ./cmd/agentcore
	cp worker/cmd/agentcore/main.py dist/main.py
	TZ=UTC touch -t 200001010000 dist/worker dist/main.py
	TZ=UTC zip -X -q -j - dist/worker dist/main.py > dist/agentcore.zip
