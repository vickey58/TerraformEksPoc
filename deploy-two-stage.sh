#!/bin/bash
# deploy-two-stage.sh - Two-stage deployment for Spark on EKS
# Stage 1: Deploy AWS infrastructure (VPC, EKS, IAM, S3)
# Stage 2: Deploy Kubernetes Job template (no web server)

set -e

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

print_status() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

print_header() {
    echo ""
    echo -e "${BLUE}========================================${NC}"
    echo -e "${BLUE} $1${NC}"
    echo -e "${BLUE}========================================${NC}"
    echo ""
}

# Check prerequisites
print_header "Checking Prerequisites"

command_exists() {
    command -v "$1" >/dev/null 2>&1
}

if ! command_exists terraform; then
    print_error "Terraform not installed"
    exit 1
fi

if ! command_exists aws; then
    print_error "AWS CLI not installed"
    exit 1
fi

if ! command_exists kubectl; then
    print_error "kubectl not installed"
    exit 1
fi

if ! aws sts get-caller-identity >/dev/null 2>&1; then
    print_error "AWS credentials not configured"
    exit 1
fi

print_status "✓ Terraform: $(terraform version -json | grep -o '"terraform_version":"[^"]*' | cut -d'"' -f4)"
print_status "✓ AWS CLI: $(aws --version | cut -d' ' -f1 | cut -d'/' -f2)"
print_status "✓ kubectl: $(kubectl version --client -o json 2>/dev/null | grep -o '"gitVersion":"[^"]*' | cut -d'"' -f4)"
print_status "✓ AWS Account: $(aws sts get-caller-identity --query Account --output text)"
print_status "✓ AWS Region: $(aws configure get region)"

# Verify required files
if [ ! -f "iam-policy.json" ]; then
    print_error "iam-policy.json not found in current directory"
    print_error "Please create this file with the AWS Load Balancer Controller IAM policy"
    exit 1
fi

if [ ! -d "scripts" ] || [ ! -f "scripts/spark_job.py" ]; then
    print_error "Required scripts not found in scripts/ directory"
    print_error "Please ensure scripts/spark_job.py exists"
    exit 1
fi

# Create kubernetes directory if it doesn't exist
if [ ! -d "kubernetes" ]; then
    print_status "Creating kubernetes/ directory"
    mkdir -p kubernetes
fi

# Verify kubernetes/main.tf exists
if [ ! -f "kubernetes/main.tf" ]; then
    print_error "kubernetes/main.tf not found"
    print_error "Please create kubernetes/main.tf with the Kubernetes job configuration"
    exit 1
fi

# Clean and initialize if requested
if [ "$1" == "--clean" ]; then
    print_warning "Cleaning up old state..."
    rm -rf .terraform .terraform.lock.hcl terraform.tfstate terraform.tfstate.backup
    rm -rf kubernetes/.terraform kubernetes/.terraform.lock.hcl kubernetes/terraform.tfstate*
    print_status "✓ Cleanup complete"
fi

##############################################################################
# STAGE 1: Deploy AWS Infrastructure
##############################################################################

print_header "STAGE 1: Deploying AWS Infrastructure"
print_status "This will create: VPC, EKS Cluster, Node Group, IAM Roles, S3 Bucket"
print_warning "Estimated time: 15-20 minutes"
echo ""

# Initialize Terraform for infrastructure
print_status "Initializing Terraform..."
terraform init

# Validate configuration
print_status "Validating configuration..."
if ! terraform validate; then
    print_error "Terraform validation failed"
    exit 1
fi

# Deploy infrastructure
print_status "Deploying infrastructure (please be patient)..."
terraform apply -auto-approve

if [ $? -ne 0 ]; then
    print_error "Infrastructure deployment failed"
    exit 1
fi

# Get outputs
print_status "✓ Infrastructure deployed successfully!"
echo ""

CLUSTER_NAME=$(terraform output -raw eks_cluster_name 2>/dev/null || echo "spark-cluster")
AWS_REGION=$(terraform output -raw aws_region 2>/dev/null || aws configure get region)
S3_BUCKET=$(terraform output -raw s3_bucket_name 2>/dev/null)
NODE_ROLE_ARN=$(terraform output -raw node_role_arn 2>/dev/null)
SPARK_SA_ROLE=$(terraform output -raw spark_sa_role_arn 2>/dev/null)

print_status "Cluster Name: $CLUSTER_NAME"
print_status "AWS Region: $AWS_REGION"
print_status "S3 Bucket: $S3_BUCKET"
print_status "Node Role ARN: $NODE_ROLE_ARN"
print_status "Spark SA Role: $SPARK_SA_ROLE"

##############################################################################
# Configure kubectl
##############################################################################

print_header "Configuring kubectl"

print_status "Updating kubeconfig..."
aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_NAME

if [ $? -ne 0 ]; then
    print_error "Failed to configure kubectl"
    exit 1
fi

print_status "Waiting for nodes to be ready..."
RETRY=0
MAX_RETRY=60

while [ $RETRY -lt $MAX_RETRY ]; do
    READY_NODES=$(kubectl get nodes --no-headers 2>/dev/null | grep -c "Ready" || echo "0")
    if [ "$READY_NODES" -ge 2 ]; then
        print_status "✓ Nodes are ready!"
        kubectl get nodes
        break
    fi
    RETRY=$((RETRY+1))
    echo "Waiting for nodes... attempt $RETRY/$MAX_RETRY (Ready: $READY_NODES/2)"
    sleep 10
done

if [ $RETRY -eq $MAX_RETRY ]; then
    print_error "Timeout waiting for nodes to be ready"
    print_error "Please check: kubectl get nodes"
    print_warning "You can manually continue to stage 2 when nodes are ready"
    exit 1
fi

echo ""

##############################################################################
# STAGE 2: Deploy Kubernetes Resources
##############################################################################

print_header "STAGE 2: Deploying Kubernetes Resources"
print_status "This will deploy: CronJob template, ConfigMaps, ServiceAccount"
print_warning "Estimated time: 2-3 minutes"
echo ""

# Check if kubernetes/main.tf exists
if [ ! -f "kubernetes/main.tf" ]; then
    print_error "kubernetes/main.tf not found!"
    print_error "Please create the kubernetes directory with the Kubernetes resources"
    exit 1
fi

# Initialize Terraform for Kubernetes
cd kubernetes
print_status "Initializing Terraform for Kubernetes resources..."
terraform init

if [ $? -ne 0 ]; then
    print_error "Failed to initialize Terraform in kubernetes directory"
    cd ..
    exit 1
fi

# Create tfvars file with variables from infrastructure
print_status "Creating terraform.tfvars with infrastructure outputs..."
cat > terraform.tfvars << EOF
cluster_name    = "$CLUSTER_NAME"
aws_region      = "$AWS_REGION"
s3_bucket_name  = "$S3_BUCKET"
node_role_arn   = "$NODE_ROLE_ARN"
spark_sa_role_arn = "$SPARK_SA_ROLE"
EOF

# Validate Kubernetes configuration
print_status "Validating Kubernetes configuration..."
if ! terraform validate; then
    print_error "Kubernetes Terraform validation failed"
    cd ..
    exit 1
fi

# Deploy Kubernetes resources
print_status "Deploying Kubernetes resources..."
terraform apply -auto-approve

if [ $? -ne 0 ]; then
    print_error "Kubernetes deployment failed"
    cd ..
    exit 1
fi

cd ..

print_status "✓ Kubernetes resources deployed successfully!"
echo ""

##############################################################################
# Verify Deployment
##############################################################################

print_header "Verifying Deployment"

# Check namespace
print_status "Checking namespace..."
if kubectl get namespace spark-jobs >/dev/null 2>&1; then
    print_status "✓ Namespace 'spark-jobs' exists"
else
    print_warning "⚠ Namespace 'spark-jobs' not found"
fi

# Check cronjob
print_status "Checking CronJob..."
if kubectl get cronjob spark-csv-processor -n spark-jobs >/dev/null 2>&1; then
    print_status "✓ CronJob 'spark-csv-processor' exists"
else
    print_warning "⚠ CronJob not found"
fi

# Check configmaps
print_status "Checking ConfigMaps..."
CONFIGMAP_COUNT=$(kubectl get configmap -n spark-jobs --no-headers 2>/dev/null | wc -l)
print_status "✓ Found $CONFIGMAP_COUNT ConfigMap(s)"

# Check service account
print_status "Checking ServiceAccount..."
if kubectl get serviceaccount spark-sa -n spark-jobs >/dev/null 2>&1; then
    print_status "✓ ServiceAccount 'spark-sa' exists"
else
    print_warning "⚠ ServiceAccount not found"
fi

echo ""

##############################################################################
# Deployment Summary
##############################################################################

print_header "🎉 DEPLOYMENT COMPLETE!"

cat << EOF

$(print_status "Cluster Information:")
  Name:      $CLUSTER_NAME
  Region:    $AWS_REGION
  VPC:       $(terraform output -raw vpc_id 2>/dev/null || echo "N/A")

$(print_status "S3 Storage:")
  Bucket:    $S3_BUCKET
  Input:     s3://$S3_BUCKET/input/raw.csv
  Output:    s3://$S3_BUCKET/output/

$(print_status "Trigger Spark Job:")
  Script:    ./trigger-spark-job.sh
  Manual:    kubectl create job spark-job-\$(date +%s) --from=cronjob/spark-csv-processor -n spark-jobs

$(print_status "Monitor Execution:")
  Jobs:      kubectl get jobs -n spark-jobs -w
  Logs:      kubectl logs -n spark-jobs -l app=spark-job -f
  Pods:      kubectl get pods -n spark-jobs

$(print_status "Check Results:")
  List:      aws s3 ls s3://$S3_BUCKET/output/
  Download:  aws s3 cp s3://$S3_BUCKET/output/<file> ./output.csv

$(print_status "Cleanup:")
  Jobs:      kubectl delete jobs -n spark-jobs --all
  K8s:       cd kubernetes && terraform destroy -auto-approve && cd ..
  All:       terraform destroy -auto-approve

EOF

# Save deployment info
cat > deployment-info.txt << EOF
Spark on EKS - Two-Stage Deployment
====================================

Deployed: $(date)

Infrastructure:
  Cluster:        $CLUSTER_NAME
  Region:         $AWS_REGION
  VPC:            $(terraform output -raw vpc_id 2>/dev/null || echo "N/A")
  S3 Bucket:      $S3_BUCKET
  Node Role:      $NODE_ROLE_ARN

Kubernetes:
  Namespace:      spark-jobs
  CronJob:        spark-csv-processor
  ServiceAccount: spark-sa

Quick Commands:
===============

Trigger Job:
  ./trigger-spark-job.sh
  OR
  kubectl create job spark-job-\$(date +%s) --from=cronjob/spark-csv-processor -n spark-jobs

Monitor:
  kubectl get jobs -n spark-jobs -w
  kubectl logs -n spark-jobs -l app=spark-job -f
  kubectl get pods -n spark-jobs

Check Output:
  aws s3 ls s3://$S3_BUCKET/output/
  aws s3 cp s3://$S3_BUCKET/output/<filename> ./output.csv

View Logs:
  kubectl logs -n spark-jobs job/<job-name>

Cleanup:
  kubectl delete jobs -n spark-jobs --all
  cd kubernetes && terraform destroy -auto-approve && cd ..
  terraform destroy -auto-approve

Cost Estimate:
==============
  EKS Control Plane: ~\$73/month
  EC2 (2x t2.small): ~\$34/month
  NAT Gateway:       ~\$32/month
  S3 + misc:         ~\$3/month
  -------------------------------
  Total:             ~\$142/month

Notes:
======
- Jobs auto-cleanup after 5 minutes
- CronJob is suspended (manual trigger only)
- Spark uses apache/spark:3.5.0 image
- No web server or ALB required
- Costs only apply when infrastructure is running

EOF

print_status "Deployment information saved to deployment-info.txt"
echo ""

# Test trigger script exists
if [ -f "trigger-spark-job.sh" ]; then
    print_status "✓ Trigger script created: ./trigger-spark-job.sh"
    chmod +x trigger-spark-job.sh
    echo ""
    print_header "Ready to Use!"
    echo ""
    echo "Run your first Spark job:"
    echo "  ${GREEN}./trigger-spark-job.sh${NC}"
    echo ""
else
    print_warning "⚠ Trigger script not found. Use manual kubectl command."
fi

print_status "🚀 Deployment successful! Your Spark job infrastructure is ready!"
echo ""