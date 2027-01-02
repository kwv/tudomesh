DOCKERHUB_USER ?= kwv4
IMAGE_NAME ?= tudomesh
# VERSION is the strict, exact tag for releases
VERSION ?= $(shell git describe --tags --exact-match 2>/dev/null | sed 's/^v//' || git tag -l 'v*' | sort -V | tail -n1 | sed 's/^v//')

# DEV_VERSION gets a descriptive version for local builds (e.g., "1.2.3-1-gabcdef-dirty")
# Falls back to "local-dev" if no tags exist
DEV_VERSION := $(shell git describe --tags --dirty --always 2>/dev/null | sed 's/^v//' || echo "local-dev")

REMOTE_IMAGE := $(DOCKERHUB_USER)/$(IMAGE_NAME)

.PHONY: build build-dev test lint run clean docker-build check-version show-version verify-release coverage coverage-report coverage-html calibrate

# Build binary
build:
	CGO_ENABLED=0 go build -ldflags="-s -w" -o tudomesh .

# Build for local development with version info
build-dev:
	@echo "Building local binary for dev: $(DEV_VERSION)"
	CGO_ENABLED=0 go build -ldflags "-s -w -X main.Version=$(DEV_VERSION)" -o tudomesh .
	@echo "Building dev image: $(IMAGE_NAME):$(DEV_VERSION)"
	docker build -t $(IMAGE_NAME):$(DEV_VERSION) .

# Run tests
test:
	go test -v ./...

# Coverage target (default 70%)
COVERAGE_TARGET ?= 70

# Quick coverage summary with machine-parseable output
coverage:
	@go test -coverprofile=coverage.out ./... > /dev/null 2>&1
	@TOTAL=$$(go tool cover -func=coverage.out | tail -n1 | awk '{print $$NF}' | sed 's/%//'); \
	echo "COVERAGE_TOTAL=$$TOTAL"; \
	echo "COVERAGE_TARGET=$(COVERAGE_TARGET)"; \
	if [ $$(echo "$$TOTAL >= $(COVERAGE_TARGET)" | bc -l) -eq 1 ]; then \
		echo "COVERAGE_MET=true"; \
	else \
		echo "COVERAGE_MET=false"; \
		exit 1; \
	fi

# Detailed per-file coverage with machine-parseable output
coverage-report:
	@go test -coverprofile=coverage.out ./... > /dev/null 2>&1
	@TOTAL=$$(go tool cover -func=coverage.out | tail -n1 | awk '{print $$NF}' | sed 's/%//'); \
	echo "COVERAGE_TOTAL=$$TOTAL"; \
	echo "COVERAGE_TARGET=$(COVERAGE_TARGET)"; \
	if [ $$(echo "$$TOTAL >= $(COVERAGE_TARGET)" | bc -l) -eq 1 ]; then \
		echo "COVERAGE_MET=true"; \
	else \
		echo "COVERAGE_MET=false"; \
	fi; \
	go tool cover -func=coverage.out | grep -v "total:" | awk '{split($$1, a, ":"); file=a[1]; cov=$$NF; gsub(/%/, "", cov); files[file]+=cov; counts[file]++} END {for (f in files) printf "FILE=%s COVERAGE=%.1f\n", f, files[f]/counts[f]}' | sort -t= -k3 -rn; \
	if [ $$(echo "$$TOTAL < $(COVERAGE_TARGET)" | bc -l) -eq 1 ]; then \
		exit 1; \
	fi

# Generate HTML coverage report for human review
coverage-html:
	@go test -coverprofile=coverage.out ./... > /dev/null 2>&1
	@go tool cover -html=coverage.out -o coverage.html
	@echo "Coverage report generated: coverage.html"

# Run linter
lint:
	$(shell go env GOPATH)/bin/golangci-lint run

# Verify release config without publishing
verify-release:
	goreleaser release --snapshot --clean --skip=publish

# Run locally
run:
	go run . --data-dir tudomesh-data --mqtt --http

# Run with example config
run-example:
	go run . --config config.example.yaml

# Parse JSON exports (test mode)
parse:
	go run . --parse-only

# Clean build artifacts
clean:
	rm -f tudomesh
	-docker rmi $(IMAGE_NAME):$(DEV_VERSION) || true
	-docker rmi $(REMOTE_IMAGE):latest || true

# Docker build
docker-build:
	docker build -t $(REMOTE_IMAGE) .

# Docker compose up
up:
	docker-compose up -d

# Docker compose down
down:
	docker-compose down

# Version management
check-version:
	@if [ -z "$(VERSION)" ]; then \
		echo "No Git tag found. Please tag your commit (e.g., git tag v1.0.0)"; \
		exit 1; \
	else \
		echo "Using version: $(VERSION)"; \
	fi

show-version:
	@echo "Release VERSION: $(VERSION)"
	@echo "Dev VERSION: $(DEV_VERSION)"

# Realign the maps in tudomesh-data from scratch and print each robot's fit
calibrate: build
	@rm -f tudomesh-data/.calibration-cache.json
	@./tudomesh --data-dir tudomesh-data --calibrate
