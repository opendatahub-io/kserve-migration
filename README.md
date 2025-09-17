# KServe InferenceService Raw Deployment Conversion Tool

## JIRA Ticket: RHOAIENG-33168

### Problem Statement

Users need a reliable method to convert existing KServe InferenceServices from serverless mode to raw deployment mode in OpenShift AI environments while preserving all authentication configurations and associated resources.

## Overview

The `convert.sh` script provides an automated solution for migrating KServe InferenceServices from serverless (Knative) deployment mode to raw (Kubernetes native) deployment mode. This conversion is essential for users who need:

- Better control over resource allocation and scaling
- Reduced cold start times
- Integration with existing Kubernetes tooling
- Simplified debugging and monitoring

## Architecture & Process Flow

```mermaid
graph TD
    A[Original InferenceService] --> B[Export to YAML]
    B --> C[Transform Configuration]
    C --> D[Create Raw ServingRuntime]
    D --> E[Apply Raw InferenceService]
    E --> F{Auth Enabled?}
    F -->|Yes| G[Process Auth Resources]
    F -->|No| H[Complete]
    G --> I[ServiceAccount]
    G --> J[Role]
    G --> K[RoleBinding]
    G --> L[Secret]
    I --> H
    J --> H
    K --> H
    L --> H
```

## Features

### Core Functionality

- ✅ **Automated YAML Export**: Extracts existing InferenceService configurations in clean YAML format
- ✅ **Smart Transformation**: Converts serverless annotations to raw deployment settings
- ✅ **ServingRuntime Management**: Creates and manages raw deployment runtimes
- ✅ **Authentication Preservation**: Maintains security configurations and RBAC
- ✅ **Resource Ownership**: Preserves Kubernetes owner-reference relationships
- ✅ **Enhanced Error Handling**: Comprehensive validation, permission checks, and rollback capabilities
- ✅ **Interactive Prompts**: User confirmation for namespace and file preservation
- ✅ **File Organization**: Optional structured preservation of exported and transformed files

### Authentication Support

- ServiceAccount creation and management
- Role and RoleBinding configuration
- Secret token generation for service authentication
- Owner reference maintenance for resource lifecycle

## Prerequisites

### System Requirements

```bash
# Required tools
oc --version          # OpenShift CLI 4.x+
yq --version          # YAML processor 4.x+
jq --version          # JSON processor 1.6+
```

### Permissions Required

```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: inferenceservice-converter
rules:
  - apiGroups: ["serving.kserve.io"]
    resources: ["inferenceservices", "servingruntimes"]
    verbs: ["get", "list", "create", "update", "patch"]
  - apiGroups: [""]
    resources: ["serviceaccounts", "secrets"]
    verbs: ["get", "list", "create", "update", "patch"]
  - apiGroups: ["rbac.authorization.k8s.io"]
    resources: ["roles", "rolebindings"]
    verbs: ["get", "list", "create", "update", "patch"]
  - apiGroups: ["serving.knative.dev"]
    resources: ["routes"]
    verbs: ["get", "list"]
```

## Usage Guide

### Basic Syntax

```bash
./convert_new.sh --inference-service=<name> [--namespace=<namespace>]
./convert_new.sh -i <name> [-n <namespace>]
./convert_new.sh --help
./convert_new.sh --version
```

### Parameters

| Parameter                          | Description                                      | Required |
| ---------------------------------- | ------------------------------------------------ | -------- |
| `--inference-service=<name>`, `-i` | Name of existing InferenceService to convert     | Yes      |
| `--namespace=<namespace>`, `-n`    | Target namespace containing the InferenceService | No\*     |
| `--help`, `-h`                     | Display help message and exit                    | No       |
| `--version`, `-v`                  | Display script version and exit                  | No       |

\*If namespace is not provided, the script uses the current OpenShift context namespace and prompts for confirmation.

### Example Conversions

#### Example 1: Simple Model Conversion

```bash
# Convert using current namespace (will ask for confirmation)
./convert_new.sh --inference-service=fraud-detector
./convert_new.sh -i my-nlp-model

# Expected Resources Created:
# - fraud-detector-raw (InferenceService)
# - fraud-detector-runtime-raw (ServingRuntime)
```

#### Example 2: Explicit Namespace Conversion

```bash
# Convert with explicit namespace
./convert_new.sh --namespace=fraud-models --inference-service=fraud-detector
./convert_new.sh -n production -i secure-nlp-model

# Expected Resources Created:
# - secure-nlp-model-raw (InferenceService)
# - secure-nlp-model-runtime-raw (ServingRuntime)
# - secure-nlp-model-raw-sa (ServiceAccount, if auth enabled)
# - secure-nlp-model-raw-view-role (Role, if auth enabled)
# - secure-nlp-model-raw-view (RoleBinding, if auth enabled)
# - token-secure-nlp-model-raw-sa (Secret, if auth enabled)
```

#### Example 3: Batch Conversion Script

```bash
#!/bin/bash
# batch-convert.sh - Convert multiple models

NAMESPACE="ml-production"
MODELS=("model-a" "model-b" "model-c" "model-d")

echo "Starting batch conversion for namespace: $NAMESPACE"

for model in "${MODELS[@]}"; do
    echo "================================================"
    echo "Converting: $model"
    echo "================================================"

    if ./convert_new.sh -n "$NAMESPACE" -i "$model"; then
        echo "✅ Successfully converted: $model"
    else
        echo "❌ Failed to convert: $model"
        # Log the failure but continue with other models
        echo "$(date): Failed to convert $model" >> conversion-failures.log
    fi

    echo ""
done

echo "Batch conversion completed!"
echo "Check conversion-failures.log for any issues."
```

## Detailed Process Breakdown

### Step 1: Resource Discovery and Export

```bash
# The script performs these operations:
oc get isvc -n $NAMESPACE $NAME -o yaml | yq eval 'del(.metadata.finalizers, .metadata.resourceVersion, .metadata.uid, .status)' - > $NAME-isvc.yaml
oc get servingruntimes -n $NAMESPACE $RUNTIME_NAME -o yaml > $RUNTIME-sr.yaml
```

### Step 2: Configuration Transformation

The script applies these key transformations using `yq`:

**InferenceService Changes:**

```yaml
metadata:
  name: "original-name-raw"
  annotations:
    serving.kserve.io/deploymentMode: "RawDeployment"
    openshift.io/display-name: "original-display-name-raw"
  labels:
    networking.kserve.io/visibility: "exposed"
spec:
  predictor:
    model:
      runtime: "original-runtime-raw"
```

### Step 3: Authentication Resource Processing

For models with `security.opendatahub.io/enable-auth: "true"`:

1. **ServiceAccount Discovery**: Finds SA using owner references
2. **Role/RoleBinding Processing**: Updates resource names and references
3. **Secret Management**: Creates new service account tokens
4. **Owner Reference Updates**: Links all resources to new InferenceService

## Resource Naming Conventions

| Original Resource    | Raw Deployment Resource  | Pattern                |
| -------------------- | ------------------------ | ---------------------- |
| `my-model`           | `my-model-raw`           | `{name}-raw`           |
| `my-model-sa`        | `my-model-raw-sa`        | `{name}-raw-sa`        |
| `my-model-view-role` | `my-model-raw-view-role` | `{name}-raw-view-role` |
| `my-model-view`      | `my-model-raw-view`      | `{name}-raw-view`      |
| `runtime-v1`         | `runtime-v1-raw`         | `{runtime}-raw`        |

## File Preservation

After successful conversion, you'll be prompted whether to preserve the exported and transformed files. If you choose to keep them, they'll be organized as follows:

<inference-service-name>/
├── original/
│ ├── <name>-isvc.yaml # Original InferenceService (YAML)
│ ├── <runtime>-sr.yaml # Original ServingRuntime (YAML)
│ ├── <name>-sa.yaml # Original ServiceAccount (YAML, if auth enabled)
│ ├── <name>-view-role.yaml # Original Role (YAML, if auth enabled)
│ ├── <name>-view-rolebinding.yaml # Original RoleBinding (YAML, if auth enabled)
│ └── <name>-secret.yaml # Original Secret (YAML, if auth enabled)
└── raw/
├── <name>-raw-isvc.yaml # Transformed InferenceService (YAML)
├── <runtime>-raw-sr.yaml # Transformed ServingRuntime (YAML)
├── <name>-raw-sa-raw.yaml # Transformed ServiceAccount (YAML, if auth enabled)
├── <name>-raw-view-role-raw.yaml # Transformed Role (YAML, if auth enabled)
├── <name>-raw-view-rolebinding-raw.yaml # Transformed RoleBinding (YAML, if auth enabled)
└── <name>-raw-secret-raw.yaml # Transformed Secret (YAML, if auth enabled)

## Configuration Reference

### Environment Variables

```bash
export NAME_RAW="${NAME}-raw"  # Override raw suffix if needed
```

### Key Script Variables

```bash
# Service Account names
SA_NAME="${NAME}-sa"
SA_NAME_RAW="${NAME_RAW}-sa"

# Role names
ROLE_NAME="${NAME}-view-role"
ROLE_NAME_RAW="${NAME_RAW}-view-role"

# RoleBinding names
ROLEBINDING_NAME="${NAME}-view"
ROLEBINDING_NAME_RAW="${NAME_RAW}-view"

# Knative route name
KNATIVE_ROUTE_NAME="${NAME}-predictor"
```

## Error Handling & Troubleshooting

### Enhanced Validation

The script now includes comprehensive validation:

- **Prerequisites Check**: Verifies `oc` and `yq` are installed and accessible
- **Authentication Check**: Confirms user is logged into OpenShift
- **Permission Validation**: Tests all required RBAC permissions before starting
- **Resource Existence**: Validates InferenceService and ServingRuntime exist
- **Namespace Confirmation**: Interactive confirmation of target namespace

### Common Error Scenarios

#### 1. InferenceService Not Found

**Error Message:**
❌ InferenceService 'my-model' not found in namespace 'my-namespace'

**Resolution:**

```bash
# Verify the InferenceService exists
oc get isvc -n my-namespace
oc get isvc -n my-namespace my-model -o yaml
```

#### 2. ServingRuntime Missing

**Error Message:**
❌ ServingRuntime 'my-runtime' not found in namespace my-namespace

**Resolution:**

```bash
# Check available ServingRuntimes
oc get servingruntimes -n my-namespace
# Verify the runtime referenced in the InferenceService
oc get isvc -n my-namespace my-model -o jsonpath='{.spec.predictor.model.runtime}'
```

#### 3. Permission Denied

**Error Message:**
❌ Insufficient permissions in namespace 'my-namespace':
Cannot create serviceaccounts
Cannot create roles

**Resolution:**

```bash
# Check current user permissions
oc auth can-i create serviceaccounts -n my-namespace
oc auth can-i create roles -n my-namespace
oc auth can-i create rolebindings -n my-namespace
```

#### 4. Missing Dependencies

**Error Message:**

```
❌ Missing required dependencies:
  • yq (YAML processor)
  • jq (JSON processor)
```

**Resolution:**

```bash
# Install yq
# For Linux/macOS:
wget -qO- https://github.com/mikefarah/yq/releases/latest/download/yq_linux_amd64.tar.gz | tar xvz && sudo mv yq_linux_amd64 /usr/local/bin/yq

# For macOS with Homebrew:
brew install yq

# Install jq
# For Linux:
sudo apt-get install jq  # Ubuntu/Debian
sudo yum install jq      # RHEL/CentOS/Fedora

# For macOS with Homebrew:
brew install jq

# For manual installation:
curl -L https://github.com/stedolan/jq/releases/download/jq-1.6/jq-linux64 -o jq && chmod +x jq && sudo mv jq /usr/local/bin/
```

### Debug Mode

Enable detailed logging:

```bash
#!/bin/bash
set -x  # Enable debug mode
./convert_new.sh -i my-model -n my-namespace 2>&1 | tee conversion.log
```

### Verification Commands

Post-conversion validation:

```bash
# Verify InferenceService
oc get isvc -n $NAMESPACE $NAME-raw -o yaml

# Check deployment mode
oc get isvc -n $NAMESPACE $NAME-raw -o jsonpath='{.metadata.annotations.serving\.kserve\.io/deploymentMode}'

# Verify ServingRuntime
oc get servingruntimes -n $NAMESPACE $RUNTIME-raw

# Check authentication resources (if applicable)
oc get sa,role,rolebinding,secret -n $NAMESPACE | grep $NAME-raw

# Test model endpoint
ENDPOINT=$(oc get isvc -n $NAMESPACE $NAME-raw -o jsonpath='{.status.url}')
curl -X POST $ENDPOINT/v1/models/$NAME-raw:predict -d @test-data.json
```

## Version History

### v1.0.0 (convert_new.sh)

- Enhanced command-line argument parsing with help and version options
- Interactive namespace confirmation with context awareness
- Comprehensive prerequisite and permission validation
- YAML-native processing with both yq and jq support
- Structured file preservation with user choice
- Improved error handling and user feedback
- Clean metadata export (removes status, finalizers, etc.)
- Better resource discovery and debugging capabilities

### Legacy (convert.sh)

- Basic conversion functionality
- JSON-based processing with jq only
- Limited error handling
- No file preservation options

## Migration from Legacy Script

If you're upgrading from the legacy `convert.sh` script:

1. **Install both yq and jq**: The new script requires both `yq` for YAML processing and `jq` for JSON operations
2. **Update command syntax**: Use the new parameter format with `--inference-service` and `--namespace`
3. **Review file outputs**: Files are now saved in YAML format and optionally preserved in organized directories
4. **Benefit from enhanced validation**: The new script provides better error messages and validation
