#!/bin/bash

# Script version and metadata
SCRIPT_VERSION="1.0.0"
SCRIPT_NAME="$(basename "$0")"

# Default values
NAMESPACE=""
INFERENCE_SERVICE=""
HELP_REQUESTED=false
VERSION_REQUESTED=false

# Color codes for better output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

# Function to display help
show_help() {
    cat << EOF
${BLUE}KServe InferenceService Raw Deployment Converter${NC}

${YELLOW}DESCRIPTION:${NC}
    Converts KServe InferenceServices from serverless mode to raw deployment mode
    while preserving authentication configurations and associated resources.

${YELLOW}USAGE:${NC}
    $SCRIPT_NAME --inference-service=<name> [--namespace=<namespace>]
    $SCRIPT_NAME -i <name> [-n <namespace>]
    $SCRIPT_NAME --help
    $SCRIPT_NAME --version

${YELLOW}REQUIRED PARAMETERS:${NC}
    --inference-service=<name>, -i <name>
        Name of the existing InferenceService to convert

${YELLOW}OPTIONAL PARAMETERS:${NC}
    --namespace=<namespace>, -n <namespace>
        Target namespace containing the InferenceService
        If not provided, uses the current OpenShift context namespace
        
    --help, -h
        Display this help message and exit
        
    --version, -v
        Display script version and exit

${YELLOW}EXAMPLES:${NC}
    # Convert using current namespace (will ask for confirmation)
    $SCRIPT_NAME --inference-service=fraud-detector
    $SCRIPT_NAME -i my-nlp-model
    
    # Convert with explicit namespace
    $SCRIPT_NAME --namespace=fraud-models --inference-service=fraud-detector
    $SCRIPT_NAME -n production -i my-nlp-model

${YELLOW}FILE PRESERVATION:${NC}
    After successful conversion, you'll be prompted whether to preserve the 
    exported and transformed files. If you choose to keep them, they'll 
    be organized as follows:
    
    <inference-service-name>/
    ├── original/
    │   ├── <name>-isvc.yaml              # Original InferenceService (YAML)
    │   ├── <runtime>-sr.yaml             # Original ServingRuntime (YAML)
    │   ├── <name>-sa.yaml                # Original ServiceAccount (YAML, if auth enabled)
    │   ├── <name>-view-role.yaml         # Original Role (YAML, if auth enabled)
    │   ├── <name>-view-rolebinding.yaml  # Original RoleBinding (YAML, if auth enabled)
    │   └── <name>-secret.yaml            # Original Secret (YAML, if auth enabled)
    └── raw/
        ├── <name>-raw-isvc.yaml          # Transformed InferenceService (YAML)
        ├── <runtime>-raw-sr.yaml         # Transformed ServingRuntime (YAML)
        ├── <name>-raw-sa-raw.yaml        # Transformed ServiceAccount (YAML, if auth enabled)
        ├── <name>-raw-view-role-raw.yaml # Transformed Role (YAML, if auth enabled)
        ├── <name>-raw-view-rolebinding-raw.yaml # Transformed RoleBinding (YAML, if auth enabled)
        └── <name>-raw-secret-raw.yaml    # Transformed Secret (YAML, if auth enabled)

${YELLOW}WHAT IT DOES:${NC}
    1. Exports existing InferenceService configuration to YAML
    2. Creates raw deployment version with appropriate transformations
    3. Processes ServingRuntime dependencies and creates raw versions
    4. Handles authentication resources (ServiceAccounts, Roles, RoleBindings, Secrets)
    5. Applies all resources to the target namespace
    6. Maintains ownership relationships between resources

${YELLOW}GENERATED RESOURCES:${NC}
    Original Resource              Raw Deployment Resource
    ─────────────────             ─────────────────────────
    my-model                   →  my-model-raw
    my-model-sa               →  my-model-raw-sa
    my-model-view-role        →  my-model-raw-view-role
    my-model-view             →  my-model-raw-view
    runtime-v1                →  runtime-v1-raw

${YELLOW}PREREQUISITES:${NC}
    - OpenShift CLI (oc) installed and configured
    - yq (YAML processor) v4.x+ installed
    - jq (JSON processor) v1.6+ installed
    - Access to the OpenShift cluster with appropriate permissions
    - Existing InferenceService in serverless mode

${YELLOW}REQUIRED PERMISSIONS:${NC}
    - Read/write access to InferenceServices and ServingRuntimes
    - Manage ServiceAccounts, Roles, RoleBindings, and Secrets
    - Access to the target namespace

${YELLOW}ERROR HANDLING:${NC}
    The script includes comprehensive error handling and will:
    - Validate all prerequisites before starting
    - Check if source resources exist
    - Verify permissions
    - Clean up temporary files on failure
    - Provide detailed error messages

${YELLOW}TROUBLESHOOTING:${NC}
    Common issues and solutions:
    
    • InferenceService not found:
      Verify the name and namespace: oc get isvc -n <namespace>
    
    • Permission denied:
      Check RBAC permissions: oc auth can-i create serviceaccounts -n <namespace>
    
    • ServingRuntime missing:
      Verify runtime exists: oc get servingruntimes -n <namespace>

${YELLOW}EXAMPLES OF SUCCESSFUL OUTPUT:${NC}
    ✅ Processing InferenceService: fraud-detector in namespace: fraud-models
    ✅ Step 1: Exporting InferenceService to fraud-detector-isvc.yaml...
    ✅ Step 2: Creating fraud-detector-raw-isvc.yaml with raw deployment configuration...
    ✅ Step 3: Processing and applying serving runtime tensorflow-serving...
    ✅ Step 4: Applying tensorflow-serving-raw-sr.yaml...
    ✅ Step 5: Checking if 'enable-auth' annotation is present and true...
    ✅ Step 6: Applying fraud-detector-raw-isvc.yaml...
    ✅ Successfully completed all steps!

${YELLOW}VERSION:${NC} $SCRIPT_VERSION

For more information, visit: https://issues.redhat.com/browse/RHOAIENG-33168
EOF
}

# Function to display version
show_version() {
    echo "${BLUE}$SCRIPT_NAME${NC} version ${GREEN}$SCRIPT_VERSION${NC}"
    echo "KServe InferenceService Raw Deployment Converter"
}

# Function for colored output
log_info() {
    echo -e "${GREEN}✅${NC} $1"
}

log_warn() {
    echo -e "${YELLOW}⚠️${NC} $1"
}

log_error() {
    echo -e "${RED}❌${NC} $1" >&2
}

log_step() {
    echo -e "${BLUE}🔄${NC} $1"
}

# Function to get current namespace
get_current_namespace() {
    local current_ns
    
    # Try to get the current namespace from oc context
    current_ns=$(oc config view --minify -o jsonpath='{..namespace}' 2>/dev/null)
    
    # If not set in context, try the project command
    if [ -z "$current_ns" ]; then
        current_ns=$(oc project -q 2>/dev/null)
    fi
    
    # If still empty, default to 'default'
    if [ -z "$current_ns" ]; then
        current_ns="default"
    fi
    
    echo "$current_ns"
}

# Function to confirm namespace with user
confirm_namespace() {
    local namespace=$1
    local source_msg=""
    
    if [ -z "$NAMESPACE" ]; then
        source_msg=" (from current OpenShift context)"
    fi
    
    echo ""
    echo -e "${BLUE}Namespace Configuration:${NC}"
    echo -e "  Target namespace: ${GREEN}$namespace${NC}$source_msg"
    echo ""
    
    # Show some context about the namespace
    if oc get namespace "$namespace" &>/dev/null; then
        log_info "Namespace '$namespace' exists and is accessible"
        
        # Show InferenceServices in this namespace
        local isvc_count=$(oc get isvc -n "$namespace" --no-headers 2>/dev/null | wc -l)
        if [ "$isvc_count" -gt 0 ]; then
            echo -e "${YELLOW}InferenceServices in namespace '$namespace':${NC}"
            oc get isvc -n "$namespace" --no-headers -o custom-columns=NAME:.metadata.name,STATUS:.status.conditions[0].type 2>/dev/null | sed 's/^/  • /' | head -10
            if [ "$isvc_count" -gt 10 ]; then
                echo "  ... and $((isvc_count - 10)) more"
            fi
        else
            log_warn "No InferenceServices found in namespace '$namespace'"
        fi
    else
        log_error "Namespace '$namespace' does not exist or is not accessible"
        return 1
    fi
    
    echo ""
    echo -e "${YELLOW}Do you want to continue with namespace '${namespace}'? [y/N]:${NC} \c"
    
    # Read user input with timeout
    local response
    read -t 30 response || {
        echo ""
        log_error "No response received within 30 seconds. Exiting."
        exit 1
    }
    
    # Convert to lowercase and check response
    response=$(echo "$response" | tr '[:upper:]' '[:lower:]')
    
    case "$response" in
        y|yes)
            log_info "Proceeding with namespace '$namespace'"
            return 0
            ;;
        n|no|"")
            echo ""
            log_warn "Operation cancelled by user"
            echo -e "${YELLOW}You can specify a different namespace using:${NC}"
            echo "  $SCRIPT_NAME -n <namespace> -i $INFERENCE_SERVICE"
            exit 0
            ;;
        *)
            echo ""
            log_error "Invalid response '$response'. Please answer 'y' for yes or 'n' for no."
            return 1
            ;;
    esac
}

# Function to check prerequisites
check_prerequisites() {
    log_step "Checking prerequisites..."
    
    local missing_deps=()
    
    # Check for oc command
    if ! command -v oc &> /dev/null; then
        missing_deps+=("oc (OpenShift CLI)")
    fi
    
    # Check for yq command
    if ! command -v yq &> /dev/null; then
        missing_deps+=("yq (YAML processor)")
    fi
    
    # Check for jq command
    if ! command -v jq &> /dev/null; then
        missing_deps+=("jq (JSON processor)")
    fi
    
    if [ ${#missing_deps[@]} -ne 0 ]; then
        log_error "Missing required dependencies:"
        for dep in "${missing_deps[@]}"; do
            echo -e "  ${RED}•${NC} $dep"
        done
        echo ""
        echo -e "${YELLOW}Installation instructions:${NC}"
        echo -e "  ${BLUE}oc:${NC} https://docs.openshift.com/container-platform/latest/cli_reference/openshift_cli/getting-started-cli.html"
        echo -e "  ${BLUE}yq:${NC} https://github.com/mikefarah/yq#install"
        echo -e "  ${BLUE}jq:${NC} https://stedolan.github.io/jq/download/"
        exit 1
    fi
    
    # Check if oc is logged in
    if ! oc whoami &> /dev/null; then
        log_error "Not logged into OpenShift cluster"
        echo -e "${YELLOW}Please login first:${NC} oc login <cluster-url>"
        exit 1
    fi
    
    log_info "All prerequisites satisfied"
    log_info "Logged in as: $(oc whoami)"
    log_info "Current context: $(oc config current-context 2>/dev/null || echo 'unknown')"
}

# Function to validate parameters
validate_parameters() {
    local errors=()
    
    # InferenceService name is required
    if [ -z "$INFERENCE_SERVICE" ]; then
        errors+=("InferenceService name is required (use --inference-service=<name> or -i <name>)")
    fi
    
    # If namespace not provided, get current namespace
    if [ -z "$NAMESPACE" ]; then
        NAMESPACE=$(get_current_namespace)
        if [ -z "$NAMESPACE" ]; then
            errors+=("Could not determine current namespace and none was provided")
        fi
    fi
    
    if [ ${#errors[@]} -ne 0 ]; then
        log_error "Parameter validation failed:"
        for error in "${errors[@]}"; do
            echo -e "  ${RED}•${NC} $error"
        done
        echo ""
        echo -e "${YELLOW}Use --help for usage information${NC}"
        exit 1
    fi
    
    # Confirm namespace with user (this will exit if user declines)
    if ! confirm_namespace "$NAMESPACE"; then
        exit 1
    fi
    
    # Validate InferenceService exists
    if ! oc get isvc -n "$NAMESPACE" "$INFERENCE_SERVICE" &> /dev/null; then
        log_error "InferenceService '$INFERENCE_SERVICE' not found in namespace '$NAMESPACE'"
        echo -e "${YELLOW}Available InferenceServices in namespace '$NAMESPACE':${NC}"
        local available_isvcs=$(oc get isvc -n "$NAMESPACE" --no-headers -o custom-columns=NAME:.metadata.name 2>/dev/null)
        if [ -n "$available_isvcs" ]; then
            echo "$available_isvcs" | sed 's/^/  • /'
        else
            echo "  (none found)"
        fi
        exit 1
    fi
    
    log_info "Parameter validation successful"
}

# Function to check permissions
check_permissions() {
    log_step "Checking permissions..."
    
    local permission_checks=(
        "get:inferenceservices"
        "create:inferenceservices" 
        "patch:inferenceservices"
        "get:servingruntimes"
        "create:servingruntimes"
        "patch:servingruntimes"
        "get:serviceaccounts"
        "create:serviceaccounts"
        "patch:serviceaccounts"
        "get:roles"
        "create:roles"
        "patch:roles"
        "get:rolebindings"
        "create:rolebindings"
        "patch:rolebindings"
        "get:secrets"
        "create:secrets"
        "patch:secrets"
    )
    
    local failed_checks=()
    
    for check in "${permission_checks[@]}"; do
        IFS=':' read -r verb resource <<< "$check"
        if ! oc auth can-i "$verb" "$resource" -n "$NAMESPACE" &> /dev/null; then
            failed_checks+=("$verb $resource")
        fi
    done
    
    if [ ${#failed_checks[@]} -ne 0 ]; then
        log_error "Insufficient permissions in namespace '$NAMESPACE':"
        for failed in "${failed_checks[@]}"; do
            echo -e "  ${RED}•${NC} Cannot $failed"
        done
        echo ""
        echo -e "${YELLOW}Please contact your cluster administrator to grant the required permissions${NC}"
        exit 1
    fi
    
    log_info "Permission check successful"
}

# Parse command line arguments
parse_arguments() {
    if [ $# -eq 0 ]; then
        echo -e "${YELLOW}No arguments provided${NC}"
        show_help
        exit 0
    fi
    
    while [[ $# -gt 0 ]]; do
        case $1 in
            --namespace=*)
                NAMESPACE="${1#*=}"
                shift
                ;;
            -n|--namespace)
                if [ -n "$2" ] && [[ $2 != --* ]]; then
                    NAMESPACE="$2"
                    shift 2
                else
                    log_error "Option $1 requires a value"
                    exit 1
                fi
                ;;
            --inference-service=*)
                INFERENCE_SERVICE="${1#*=}"
                shift
                ;;
            -i|--inference-service)
                if [ -n "$2" ] && [[ $2 != --* ]]; then
                    INFERENCE_SERVICE="$2"
                    shift 2
                else
                    log_error "Option $1 requires a value"
                    exit 1
                fi
                ;;
            -h|--help)
                HELP_REQUESTED=true
                shift
                ;;
            -v|--version)
                VERSION_REQUESTED=true
                shift
                ;;
            *)
                log_error "Unknown option: $1"
                echo -e "${YELLOW}Use --help for usage information${NC}"
                exit 1
                ;;
        esac
    done
    
    # Handle help and version requests
    if [ "$HELP_REQUESTED" = true ]; then
        show_help
        exit 0
    fi
    
    if [ "$VERSION_REQUESTED" = true ]; then
        show_version
        exit 0
    fi
}

# Enhanced function to find secrets associated with a service account
find_service_account_secrets() {
    local sa_name=$1
    local namespace=$2
    local output_file=$3
    
    log_step "Looking for secrets associated with ServiceAccount: $sa_name..."
    
    # Method 1: Find secrets with service account annotation (most reliable)
    log_step "  Checking secrets with kubernetes.io/service-account.name annotation..."
    
    # Get all secrets and filter with yq
    local secrets_yaml=$(oc get secrets -n "$namespace" -o yaml 2>/dev/null)
    if [ -z "$secrets_yaml" ]; then
        log_warn "Could not retrieve secrets from namespace $namespace"
        return 1
    fi
    
    # Use yq to find secrets with the service account annotation
    # First, let's debug what we're working with
    log_step "  Searching for secrets with annotation kubernetes.io/service-account.name = $sa_name"
    
    # Try a more explicit yq approach
    local matching_secrets=$(echo "$secrets_yaml" | yq eval "
        .items[] | 
        select(.metadata.annotations != null) |
        select(.metadata.annotations[\"kubernetes.io/service-account.name\"] == \"$sa_name\")
    " -)
    
    if [ -n "$matching_secrets" ] && [ "$matching_secrets" != "null" ]; then
        # Found matching secrets
        echo "$matching_secrets" > "$output_file"
        
        # Check if the file has content
        if [ -s "$output_file" ]; then
            local secret_name=$(echo "$matching_secrets" | yq eval '.metadata.name' -)
            log_info "Found secret: $secret_name (by service account annotation)"
            
            # Convert to List format for consistency with original script
            yq eval '. as $item | {"apiVersion": "v1", "kind": "List", "items": [$item]}' "$output_file" > "${output_file}.tmp" && mv "${output_file}.tmp" "$output_file"
            
            echo "$secret_name"
            return 0
        fi
    fi
    
    # Method 2: Find secrets referenced directly by the ServiceAccount
    log_step "  Checking secrets referenced by ServiceAccount..."
    local sa_yaml=$(oc get serviceaccount -n "$namespace" "$sa_name" -o yaml 2>/dev/null)
    if [ -n "$sa_yaml" ]; then
        local referenced_secrets=$(echo "$sa_yaml" | yq eval '.secrets[]?.name // empty' -)
        if [ -n "$referenced_secrets" ]; then
            # Get the first referenced secret
            local first_secret=$(echo "$referenced_secrets" | head -n1)
            if [ -n "$first_secret" ] && [ "$first_secret" != "null" ]; then
                log_info "Found secret referenced by ServiceAccount: $first_secret"
                
                # Export this secret
                oc get secret -n "$namespace" "$first_secret" -o yaml > "$output_file" 2>/dev/null
                if [ -s "$output_file" ]; then
                    # Convert to List format
                    yq eval '. as $item | {"apiVersion": "v1", "kind": "List", "items": [$item]}' "$output_file" > "${output_file}.tmp" && mv "${output_file}.tmp" "$output_file"
                    echo "$first_secret"
                    return 0
                fi
            fi
        fi
    fi
    
    # Method 3: Find secrets by naming pattern (ServiceAccount name prefix)
    log_step "  Checking secrets with naming pattern matching ServiceAccount..."
    local pattern_secrets=$(oc get secrets -n "$namespace" --no-headers -o custom-columns=NAME:.metadata.name 2>/dev/null | grep "^$sa_name" | head -n1)
    if [ -n "$pattern_secrets" ]; then
        log_info "Found secret by naming pattern: $pattern_secrets"
        
        # Export this secret
        oc get secret -n "$namespace" "$pattern_secrets" -o yaml > "$output_file" 2>/dev/null
        if [ -s "$output_file" ]; then
            # Convert to List format
            yq eval '. as $item | {"apiVersion": "v1", "kind": "List", "items": [$item]}' "$output_file" > "${output_file}.tmp" && mv "${output_file}.tmp" "$output_file"
            echo "$pattern_secrets"
            return 0
        fi
    fi
    
    # Method 4: Debug - show what secrets exist and their annotations
    log_warn "No secrets found for ServiceAccount $sa_name"
    log_step "Debug: Available secrets in namespace $namespace:"
    
    echo "$secrets_yaml" | yq eval '.items[] | {
        "name": .metadata.name,
        "type": .type,
        "sa-annotation": .metadata.annotations["kubernetes.io/service-account.name"] // "none"
    }' - | head -10
    
    return 1
}

# Main conversion logic (keeping the existing logic but with better variable names)
main() {
    # Parse arguments
    parse_arguments "$@"
    
    # Validate environment
    check_prerequisites
    validate_parameters
    check_permissions
    
    # Set up variables using the validated parameters
    NAME="$INFERENCE_SERVICE"
    NAMESPACE="$NAMESPACE"
    
    # Always create resource directories (we'll decide later whether to keep them)
    RESOURCE_DIR="$NAME"
    ORIGINAL_DIR="$RESOURCE_DIR/original"
    RAW_DIR="$RESOURCE_DIR/raw"
    
    log_step "Creating temporary resource directories..."
    mkdir -p "$ORIGINAL_DIR" "$RAW_DIR"
    
    # Define all variables at the top
    export NAME_RAW="${NAME}-raw"
    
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
    
    # File names for original resources (change ISVC extension to .yaml)
    ISVC_FILE="$ORIGINAL_DIR/${NAME}-isvc.yaml"
    SA_FILE="$ORIGINAL_DIR/${NAME}-sa.yaml"
    ROLE_FILE="$ORIGINAL_DIR/${NAME}-view-role.yaml"
    ROLEBINDING_FILE="$ORIGINAL_DIR/${NAME}-view-rolebinding.yaml"
    SECRET_FILE="$ORIGINAL_DIR/${NAME}-secret.yaml"
    
    # File names for raw resources (change ISVC extension to .yaml)
    ISVC_RAW_FILE="$RAW_DIR/${NAME_RAW}-isvc.yaml"
    SA_RAW_FILE="$RAW_DIR/${NAME_RAW}-sa-raw.yaml"
    ROLE_RAW_FILE="$RAW_DIR/${NAME_RAW}-view-role-raw.yaml"
    ROLEBINDING_RAW_FILE="$RAW_DIR/${NAME_RAW}-view-rolebinding-raw.yaml"
    SECRET_RAW_FILE="$RAW_DIR/${NAME_RAW}-secret-raw.yaml"
    
    # ServingRuntime variables (will be set after we get the runtime name)
    SERVINGRUNTIME_NAME=""
    SERVINGRUNTIME_NAME_RAW=""
    SERVINGRUNTIME_FILE=""
    SERVINGRUNTIME_RAW_FILE=""
    
    log_info "Processing InferenceService: $NAME in namespace: $NAMESPACE"
    
    # Cleanup function (always removes directories unless user chooses to keep)
    cleanup() {
        log_step "Cleaning up temporary directories and files..."
        rm -rf "$RESOURCE_DIR" 2>/dev/null
        log_info "Cleanup completed"
    }
    
    # Set up trap for cleanup on error only
    trap cleanup ERR
    
    # Step 1: Export as YAML and clean up metadata
    log_step "Step 1: Exporting InferenceService to $ISVC_FILE..."
    oc get isvc -n "$NAMESPACE" "$NAME" -o yaml | yq eval 'del(.metadata.finalizers, .metadata.resourceVersion, .metadata.uid, .status)' - > "$ISVC_FILE"
    if [ $? -ne 0 ] || [ ! -s "$ISVC_FILE" ]; then
        log_error "Failed to export InferenceService $NAME or file is empty"
        exit 1
    fi

    # Step 2: Transform YAML to YAML using yq instead of jq
    log_step "Step 2: Creating $ISVC_RAW_FILE with raw deployment configuration..."

    yq eval 'del(.metadata.finalizers, .metadata.resourceVersion, .metadata.uid, .status) | 
      .metadata.name += "-raw" | 
      .metadata.annotations |= with_entries(select(.key | test("istio|knative") | not)) |
      .metadata.labels |= with_entries(select(.key | test("istio|knative") | not)) |
      .metadata.labels."networking.kserve.io/visibility" = "exposed" |
      (.metadata.annotations."openshift.io/display-name" | select(. != null)) |= . + "-raw" |
      .metadata.annotations."serving.kserve.io/deploymentMode" = "RawDeployment" |
      .spec.predictor.model.runtime += "-raw"' "$ISVC_FILE" > "$ISVC_RAW_FILE"

    if [ $? -ne 0 ]; then
        log_error "Failed to transform YAML file"
        exit 1
    fi
    
    # Step 3: Get the serving runtime name and create new serving runtime for raw deployment
    SERVINGRUNTIME_NAME=$(oc get isvc -n $NAMESPACE $NAME -o yaml | yq eval '.spec.predictor.model.runtime // ""' -)
    if [ -z "$SERVINGRUNTIME_NAME" ] || [ "$SERVINGRUNTIME_NAME" == "null" ]; then
        log_error "Could not determine serving runtime name from InferenceService"
        exit 1
    fi
    
    # Now set the ServingRuntime variables
    SERVINGRUNTIME_NAME_RAW="${SERVINGRUNTIME_NAME}-raw"
    SERVINGRUNTIME_FILE="$ORIGINAL_DIR/${SERVINGRUNTIME_NAME}-sr.yaml"
    SERVINGRUNTIME_RAW_FILE="$RAW_DIR/${SERVINGRUNTIME_NAME_RAW}-sr.yaml"
    
    log_step "Step 3: Processing and applying serving runtime $SERVINGRUNTIME_NAME..."
    
    if ! oc get servingruntimes -n $NAMESPACE $SERVINGRUNTIME_NAME &>/dev/null; then
        log_error "ServingRuntime $SERVINGRUNTIME_NAME not found in namespace $NAMESPACE"
        echo -e "${YELLOW}Available ServingRuntimes:${NC}"
        oc get servingruntimes -n "$NAMESPACE" --no-headers -o custom-columns=NAME:.metadata.name 2>/dev/null | sed 's/^/  • /' || echo "  (none found)"
        exit 1
    fi
    
    oc get servingruntimes -n $NAMESPACE $SERVINGRUNTIME_NAME -o yaml > "$SERVINGRUNTIME_FILE"
    if [ $? -ne 0 ] || [ ! -s "$SERVINGRUNTIME_FILE" ]; then
        log_error "Failed to export ServingRuntime or file is empty"
        exit 1
    fi
    
    yq eval '
    del(.metadata.finalizers, .metadata.resourceVersion, .metadata.uid, .status) |
    .metadata.name += "-raw" |
    .metadata.annotations."openshift.io/display-name" = (.metadata.annotations."openshift.io/display-name" // "") + "-raw"
    ' "$SERVINGRUNTIME_FILE" > "$SERVINGRUNTIME_RAW_FILE"
    
    if [ $? -ne 0 ] || [ ! -s "$SERVINGRUNTIME_RAW_FILE" ]; then
        log_error "Failed to process serving runtime $SERVINGRUNTIME_NAME"
        exit 1
    fi
    
    # Step 4: Apply the transformed ServingRuntime
    log_step "Step 4: Applying $SERVINGRUNTIME_RAW_FILE..."
    oc apply -f "$SERVINGRUNTIME_RAW_FILE" -n "$NAMESPACE"
    if [ $? -ne 0 ]; then
        log_error "Failed to apply $SERVINGRUNTIME_RAW_FILE"
        exit 1
    fi
    
    # Helper function to find resources by ownerReference
    find_owned_resource() {
        local resource_type=$1
        local owner_uid=$2
        local namespace=$3
        local output_file=$4
        
        # Send log messages to stderr to avoid interfering with return value
        log_step "Looking for $resource_type with ownerReference..." >&2
        
        local resource_yaml=$(oc get $resource_type -n $namespace -o yaml 2>/dev/null)
        if [ -n "$resource_yaml" ]; then
            echo "$resource_yaml" | yq eval ".items[] | select(.metadata.ownerReferences[]?.uid == \"$owner_uid\")" - > "$output_file" 2>/dev/null
            
            if [ -s "$output_file" ]; then
                local found_name=$(yq eval '.metadata.name' "$output_file" 2>/dev/null)
                if [ -n "$found_name" ] && [ "$found_name" != "null" ]; then
                    log_info "Found $resource_type: $found_name (owned by InferenceService)" >&2
                    echo "$found_name"  # This goes to stdout for capture
                    return 0
                fi
            fi
        fi
        
        log_warn "No $resource_type found with ownerReference" >&2
        rm -f "$output_file" 2>/dev/null
        return 1
    }
    
    # Step 5: Check if "enable-auth" annotation is present and true
    log_step "Step 5: Checking if 'enable-auth' annotation is present and true..."
    ENABLE_AUTH=$(oc get isvc -n $NAMESPACE $NAME -o yaml 2>/dev/null | yq eval '.metadata.annotations["security.opendatahub.io/enable-auth"] // "false"' -)
    
    if [ "$ENABLE_AUTH" == "true" ]; then
        log_info "enable-auth annotation is present and true"
        log_step "Finding resources owned by InferenceService $NAME..."
        
        # Get the UID of the original InferenceService for ownerReference queries
        ORIGINAL_ISVC_UID=$(oc get isvc -n $NAMESPACE $NAME -o yaml | yq eval '.metadata.uid // ""' -)
        if [ -z "$ORIGINAL_ISVC_UID" ] || [ "$ORIGINAL_ISVC_UID" == "null" ]; then
            log_error "Could not get UID for original InferenceService $NAME"
            exit 1
        fi
        
        log_info "Original InferenceService UID: $ORIGINAL_ISVC_UID"
        
        # Initialize all flags to false
        SERVICE_ACCOUNT_EXISTS="false"
        ROLE_EXISTS="false"
        ROLE_BINDING_EXISTS="false"
        KNATIVE_ROUTE_EXISTS="false"
        SECRET_EXISTS="false"
        
        # Find resources using ownerReferences
        if FOUND_SA_NAME=$(find_owned_resource "serviceaccounts" "$ORIGINAL_ISVC_UID" "$NAMESPACE" "$SA_FILE"); then
            SERVICE_ACCOUNT_EXISTS="true"
            SA_NAME="$FOUND_SA_NAME"
        fi
        
        if FOUND_ROLE_NAME=$(find_owned_resource "roles" "$ORIGINAL_ISVC_UID" "$NAMESPACE" "$ROLE_FILE"); then
            ROLE_EXISTS="true"
            ROLE_NAME="$FOUND_ROLE_NAME"
        fi
        
        if FOUND_ROLEBINDING_NAME=$(find_owned_resource "rolebindings" "$ORIGINAL_ISVC_UID" "$NAMESPACE" "$ROLEBINDING_FILE"); then
            ROLE_BINDING_EXISTS="true"
            ROLEBINDING_NAME="$FOUND_ROLEBINDING_NAME"
        fi
        
        if [ "$SERVICE_ACCOUNT_EXISTS" == "true" ]; then
            log_step "Looking for Secret with service account annotation for $SA_NAME..."
            SECRET_JSON=$(oc get secrets -n $NAMESPACE -o json 2>/dev/null | jq --arg sa_name "$SA_NAME" '.items[] | select(.metadata.annotations."kubernetes.io/service-account.name" == $sa_name)' 2>/dev/null)
            if [ -n "$SECRET_JSON" ] && [ "$SECRET_JSON" != "null" ]; then
                echo "$SECRET_JSON" | jq -s '{"apiVersion": "v1", "kind": "List", "items": .}' > "$SECRET_FILE" 2>/dev/null
                if [ -s "$SECRET_FILE" ]; then
                    SECRET_EXISTS="true"
                    FOUND_SECRET_NAME=$(echo "$SECRET_JSON" | jq -r '.metadata.name')
                    log_info "Found Secret: $FOUND_SECRET_NAME (for service account $SA_NAME)"
                else
                    log_warn "Secret found but failed to process"
                fi
            else
                log_warn "No secrets found with service account annotation $SA_NAME"
            fi
        fi
        
        # Check for Knative route
        if oc get routes.serving.knative.dev -n $NAMESPACE $KNATIVE_ROUTE_NAME &>/dev/null; then
            KNATIVE_ROUTE_EXISTS="true"
            log_info "Found Knative Route: $KNATIVE_ROUTE_NAME"
        else
            log_warn "Knative Route $KNATIVE_ROUTE_NAME not found"
        fi
        
    else
        log_info "enable-auth annotation is false or not present, skipping auth resource checks"
        SERVICE_ACCOUNT_EXISTS="false"
        ROLE_EXISTS="false"
        ROLE_BINDING_EXISTS="false"
        KNATIVE_ROUTE_EXISTS="false"
        SECRET_EXISTS="false"
    fi
    
    if [ "$KNATIVE_ROUTE_EXISTS" == "true" ]; then
        yq eval '.metadata.labels."networking.kserve.io/visibility" = "exposed"' "$ISVC_RAW_FILE" > "${ISVC_RAW_FILE}.tmp" && mv "${ISVC_RAW_FILE}.tmp" "$ISVC_RAW_FILE"
    fi
    
    # Final Step: Apply the transformed InferenceService first
    log_step "Step 6: Applying $ISVC_RAW_FILE..."
    oc apply -f "$ISVC_RAW_FILE" -n "$NAMESPACE"
    
    if [ $? -ne 0 ]; then
        log_error "Failed to apply $ISVC_RAW_FILE"
        exit 1
    fi
    
    # Get the UID of the newly created InferenceService for ownerReferences
    ISVC_RAW_UID=$(oc get isvc -n $NAMESPACE $NAME_RAW -o yaml | yq eval '.metadata.uid' -)
    
    if [ "$SERVICE_ACCOUNT_EXISTS" == "true" ]; then
        log_step "Processing ServiceAccount..."
        if ! yq eval "
            del(.metadata.finalizers, .metadata.resourceVersion, .metadata.uid, .status) |
            .metadata.name = \"$NAME_RAW-sa\" |
            .metadata.ownerReferences[0].name = \"$NAME_RAW\" |
            .metadata.ownerReferences[0].uid = \"$ISVC_RAW_UID\"
        " "$SA_FILE" > "$SA_RAW_FILE" 2>/dev/null; then
            log_error "Failed to process ServiceAccount YAML"
            exit 1
        fi
        
        if [ ! -s "$SA_RAW_FILE" ]; then
            log_error "Processed ServiceAccount file is empty"
            exit 1
        fi
        
        oc apply -f "$SA_RAW_FILE" -n "$NAMESPACE"
        if [ $? -ne 0 ]; then
            log_error "Failed to apply ServiceAccount"
            exit 1
        fi
    fi
    
    if [ "$ROLE_EXISTS" == "true" ]; then
        log_step "Processing Role..."
        if ! yq eval "
            del(.metadata.finalizers, .metadata.resourceVersion, .metadata.uid, .status) |
            .metadata.name = \"$NAME_RAW-view-role\" |
            .metadata.ownerReferences[0].name = \"$NAME_RAW\" |
            .metadata.ownerReferences[0].uid = \"$ISVC_RAW_UID\" |
            .rules[0].resourceNames[0] = \"$NAME_RAW\"
        " "$ROLE_FILE" > "$ROLE_RAW_FILE" 2>/dev/null; then
            log_error "Failed to process Role YAML"
            exit 1
        fi
        
        if [ ! -s "$ROLE_RAW_FILE" ]; then
            log_error "Processed Role file is empty"
            exit 1
        fi
        
        oc apply -f "$ROLE_RAW_FILE" -n "$NAMESPACE"
        if [ $? -ne 0 ]; then
            log_error "Failed to apply Role"
            exit 1
        fi
    fi
    
    if [ "$ROLE_BINDING_EXISTS" == "true" ]; then
        log_step "Processing RoleBinding..."
        if ! yq eval "
            del(.metadata.finalizers, .metadata.resourceVersion, .metadata.uid, .status) |
            .metadata.name = \"$NAME_RAW-view\" |
            .subjects[0].name = \"$NAME_RAW-sa\" |
            .roleRef.name = \"$NAME_RAW-view-role\" |
            .metadata.ownerReferences[0].name = \"$NAME_RAW\" |
            .metadata.ownerReferences[0].uid = \"$ISVC_RAW_UID\"
        " "$ROLEBINDING_FILE" > "$ROLEBINDING_RAW_FILE" 2>/dev/null; then
            log_error "Failed to process RoleBinding YAML"
            exit 1
        fi
        
        if [ ! -s "$ROLEBINDING_RAW_FILE" ]; then
            log_error "Processed RoleBinding file is empty"
            exit 1
        fi
        
        oc apply -f "$ROLEBINDING_RAW_FILE" -n "$NAMESPACE"
        if [ $? -ne 0 ]; then
            log_error "Failed to apply RoleBinding"
            exit 1
        fi
    fi
    
    if [ "$SECRET_EXISTS" == "true" ]; then
        log_step "Processing Secret..."
        
        # Check if there are actually items in the secret list
        SECRET_COUNT=$(yq eval '.items | length' "$SECRET_FILE" 2>/dev/null || echo "0")
        if [ "$SECRET_COUNT" -eq 0 ]; then
            log_warn "No secrets found in exported list"
            log_warn "Skipping secret creation..."
        else
            # Create a new service account token secret
            DISPLAY_NAME=$(yq eval '.items[0].metadata.annotations."openshift.io/display-name" // "default-name"' "$SECRET_FILE" 2>/dev/null || echo "default-name")
            
            # Wait for service account to be ready and get its UID
            log_step "Waiting for ServiceAccount to be ready..."
            for i in {1..30}; do
                SA_UID=$(oc get serviceaccount -n $NAMESPACE $SA_NAME_RAW -o yaml | yq eval '.metadata.uid' - 2>/dev/null)
                if [ -n "$SA_UID" ] && [ "$SA_UID" != "null" ]; then
                    log_info "ServiceAccount UID: $SA_UID"
                    break
                fi
                echo -e "  ${YELLOW}Waiting for ServiceAccount... ($i/30)${NC}"
                sleep 2
            done
            
            if [ -z "$SA_UID" ] || [ "$SA_UID" == "null" ]; then
                log_error "Could not get UID for service account $SA_NAME_RAW after waiting"
                exit 1
            fi
            
            # Create the secret manifest
            cat > "$SECRET_RAW_FILE" << EOF
apiVersion: v1
kind: Secret
metadata:
  name: ${DISPLAY_NAME}-${SA_NAME_RAW}
  namespace: ${NAMESPACE}
  labels:
    opendatahub.io/dashboard: "true"
  annotations:
    kubernetes.io/service-account.name: ${SA_NAME_RAW}
    kubernetes.io/service-account.uid: ${SA_UID}
    openshift.io/display-name: ${DISPLAY_NAME}
type: kubernetes.io/service-account-token
EOF
            
            if [ ! -s "$SECRET_RAW_FILE" ]; then
                log_error "Failed to create secret YAML file"
                exit 1
            fi
            
            oc apply -f "$SECRET_RAW_FILE" -n "$NAMESPACE"
            if [ $? -ne 0 ]; then
                log_error "Failed to apply Secret"
                exit 1
            fi
        fi
    fi
    
    # Resources have been applied above
    log_step "Step 7: Auth resources applied (if they existed)..."
    if [ "$SERVICE_ACCOUNT_EXISTS" == "true" ]; then
        log_info "  - ServiceAccount: $SA_NAME_RAW"
    fi
    if [ "$ROLE_EXISTS" == "true" ]; then
        log_info "  - Role: $ROLE_NAME_RAW"
    fi
    if [ "$ROLE_BINDING_EXISTS" == "true" ]; then
        log_info "  - RoleBinding: $ROLEBINDING_NAME_RAW"
    fi
    if [ "$SECRET_EXISTS" == "true" ]; then
        log_info "  - Secret: ${DISPLAY_NAME:-default-name}-$SA_NAME_RAW"
    fi
    
    echo ""
    log_info "Successfully completed all steps!"
    
    # At the very end, after successful completion, prompt the user
    echo ""
    echo -e "${BLUE}📁 File Preservation${NC}"
    echo "The conversion process created the following resource files:"
    echo ""
    echo -e "${YELLOW}Original resources exported:${NC}"
    echo "  • $ISVC_FILE"
    echo "  • $SERVINGRUNTIME_FILE"
    if [ "$SERVICE_ACCOUNT_EXISTS" == "true" ]; then
        echo "  • $SA_FILE"
    fi
    if [ "$ROLE_EXISTS" == "true" ]; then
        echo "  • $ROLE_FILE"
    fi
    if [ "$ROLE_BINDING_EXISTS" == "true" ]; then
        echo "  • $ROLEBINDING_FILE"
    fi
    if [ "$SECRET_EXISTS" == "true" ]; then
        echo "  • $SECRET_FILE"
    fi
    
    echo ""
    echo -e "${YELLOW}Raw deployment resources created:${NC}"
    echo "  • $ISVC_RAW_FILE"
    echo "  • $SERVINGRUNTIME_RAW_FILE"
    if [ "$SERVICE_ACCOUNT_EXISTS" == "true" ]; then
        echo "  • $SA_RAW_FILE"
    fi
    if [ "$ROLE_EXISTS" == "true" ]; then
        echo "  • $ROLE_RAW_FILE"
    fi
    if [ "$ROLE_BINDING_EXISTS" == "true" ]; then
        echo "  • $ROLEBINDING_RAW_FILE"
    fi
    if [ "$SECRET_EXISTS" == "true" ]; then
        echo "  • $SECRET_RAW_FILE"
    fi
    
    echo ""
    echo -e "${YELLOW}Would you like to keep these files for review or future use? [y/N]:${NC} \c"
    
    # Read user input with timeout
    local preserve_response
    read -t 30 preserve_response || {
        echo ""
        log_warn "No response received within 30 seconds. Files will be cleaned up."
        preserve_response="y"
    }
    
    # Convert to lowercase and check response
    preserve_response=$(echo "$preserve_response" | tr '[:upper:]' '[:lower:]')
    
    case "$preserve_response" in
        y|yes)
            echo ""
            log_info "Files preserved in directory: ${GREEN}$RESOURCE_DIR${NC}"
            echo ""
            echo -e "${BLUE}Directory structure:${NC}"
            echo "  📁 $RESOURCE_DIR/"
            echo "     ├── 📁 original/     (exported original resources)"
            echo "     └── 📁 raw/          (transformed raw deployment resources)"
            echo ""
            echo -e "${YELLOW}You can:${NC}"
            echo "  • Review the exported configurations"
            echo "  • Modify the raw deployment files if needed"
            echo "  • Reapply resources using: oc apply -f $RAW_DIR/"
            echo "  • Compare original vs transformed configurations"
            ;;
        n|no|"")
            echo ""
            log_info "Cleaning up temporary files..."
            cleanup
            echo -e "${GREEN}✅${NC} Temporary files cleaned up"
            ;;
        *)
            echo ""
            log_warn "Invalid response '$preserve_response'. Cleaning up files by default."
            cleanup
            ;;
    esac
    
    echo ""
    echo -e "${YELLOW}Next steps:${NC}"
    echo "  1. Verify the raw deployment: oc get isvc -n $NAMESPACE $NAME_RAW"
    echo "  2. Test the endpoint: oc get isvc -n $NAMESPACE $NAME_RAW -o jsonpath='{.status.url}'"
    echo "  3. Monitor the deployment: oc get pods -n $NAMESPACE -l serving.kserve.io/inferenceservice=$NAME_RAW"
}

# Run the main function with all arguments
main "$@"