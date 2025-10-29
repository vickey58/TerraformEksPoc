#!/bin/bash
# deploy.sh - Automated deployment script for Spark on EKS
# This script deploys the infrastructure in proper order to avoid connection issues

set -e  # Exit on any error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Function to print colored output
print_status() {
    echo -e "${GREEN}[INFO]${NC} $1"
}

print_error() {
    echo -e "${RED}[ERROR]${NC} $1"
}

print_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $1"
}

# Function to check if command exists
command_exists() {
    command -v "$1" >/dev/null 2>&1
}

# Check prerequisites
print_status "Checking prerequisites..."

if ! command_exists terraform; then
    print_error "Terraform is not installed. Please install it first."
    exit 1
fi

if ! command_exists aws; then
    print_error "AWS CLI is not installed. Please install it first."
    exit 1
fi

if ! command_exists kubectl; then
    print_error "kubectl is not installed. Please install it first."
    exit 1
fi

# Check AWS credentials
print_status "Checking AWS credentials..."
if ! aws sts get-caller-identity >/dev/null 2>&1; then
    print_error "AWS credentials are not configured. Run 'aws configure' first."
    exit 1
fi

print_status "AWS Account: $(aws sts get-caller-identity --query Account --output text)"
print_status "AWS Region: $(aws configure get region)"

# Verify iam-policy.json exists
if [ ! -f "iam-policy.json" ]; then
    print_error "iam-policy.json file not found in current directory!"
    print_error "Please create this file with the AWS Load Balancer Controller IAM policy."
    exit 1
fi

# Verify scripts directory exists
if [ ! -d "scripts" ]; then
    print_error "scripts/ directory not found!"
    print_error "Please create scripts/ directory with spark_job.py and web_server.py"
    exit 1
fi

if [ ! -f "scripts/spark_job.py" ] || [ ! -f "scripts/web_server.py" ]; then
    print_error "Required scripts not found in scripts/ directory!"
    exit 1
fi

# Clean up old state if requested
if [ "$1" == "--clean" ]; then
    print_warning "Cleaning up old Terraform state..."
    rm -rf .terraform .terraform.lock.hcl terraform.tfstate terraform.tfstate.backup
    print_status "Clean up completed."
fi

# Step 1: Initialize Terraform
print_status "Step 1/6: Initializing Terraform..."
terraform init

# Step 2: Validate configuration
print_status "Step 2/6: Validating Terraform configuration..."
terraform validate

# Step 3: Plan
print_status "Step 3/6: Creating Terraform plan..."
terraform plan -out=tfplan

# Step 4: Deploy VPC and EKS cluster first
print_status "Step 4/6: Deploying VPC and EKS cluster (this takes ~10-12 minutes)..."
terraform apply \
    -target=module.vpc \
    -target=aws_s3_bucket.spark_data \
    -target=aws_s3_bucket_versioning.spark_data \
    -target=aws_s3_bucket_public_access_block.spark_data \
    -target=aws_s3_object.raw_csv \
    -target=aws_iam_role.eks_cluster \
    -target=aws_iam_role.eks_nodes \
    -target=aws_iam_role_policy_attachment.eks_cluster_policy \
    -target=aws_iam_role_policy_attachment.eks_worker_node_policy \
    -target=aws_iam_role_policy_attachment.eks_cni_policy \
    -target=aws_iam_role_policy_attachment.eks_container_registry_policy \
    -target=aws_iam_role_policy.eks_s3_policy \
    -target=aws_iam_policy.aws_load_balancer_controller \
    -target=aws_eks_cluster.main \
    -target=aws_iam_openid_connect_provider.eks \
    -target=aws_iam_role.aws_load_balancer_controller \
    -target=aws_iam_role_policy_attachment.aws_load_balancer_controller_policy \
    -target=aws_eks_node_group.workers \
    -target=null_resource.configure_kubectl \
    -auto-approve

print_status "EKS cluster created successfully!"

# Step 5: Wait for cluster to be fully ready
print_status "Step 5/6: Waiting for EKS cluster to be fully operational..."
sleep 30

# Configure kubectl
print_status "Configuring kubectl..."
CLUSTER_NAME=$(terraform output -raw eks_cluster_name 2>/dev/null || echo "spark-cluster")
AWS_REGION=$(terraform output -raw aws_region 2>/dev/null || aws configure get region)
aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_NAME

# Wait for nodes to be ready
print_status "Waiting for nodes to be ready..."
RETRY_COUNT=0
MAX_RETRIES=30

while [ $RETRY_COUNT -lt $MAX_RETRIES ]; do
    if kubectl get nodes 2>/dev/null | grep -q "Ready"; then
        print_status "Nodes are ready!"
        kubectl get nodes
        break
    fi
    RETRY_COUNT=$((RETRY_COUNT+1))
    echo "Waiting for nodes... attempt $RETRY_COUNT/$MAX_RETRIES"
    sleep 10
done

if [ $RETRY_COUNT -eq $MAX_RETRIES ]; then
    print_error "Timeout waiting for nodes to be ready"
    exit 1
fi

# Step 6: Deploy remaining Kubernetes resources
print_status "Step 6/6: Deploying Kubernetes resources (this takes ~5-10 minutes)..."
terraform apply -auto-approve

print_status "Deployment completed successfully!"

# Wait for ALB to be created
print_status "Waiting for Application Load Balancer to be created..."
print_warning "This can take 3-5 minutes..."

RETRY_COUNT=0
MAX_RETRIES=30

while [ $RETRY_COUNT -lt $MAX_RETRIES ]; do
    ALB_DNS=$(kubectl get ingress spark-app-ingress -n spark-jobs -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null)
    if [ ! -z "$ALB_DNS" ]; then
        print_status "ALB created successfully!"
        break
    fi
    RETRY_COUNT=$((RETRY_COUNT+1))
    echo "Waiting for ALB... attempt $RETRY_COUNT/$MAX_RETRIES"
    sleep 10
done

# Display summary
echo ""
echo "=========================================="
echo "         DEPLOYMENT SUMMARY"
echo "=========================================="
echo ""

# Get outputs
CLUSTER_NAME=$(terraform output -raw eks_cluster_name 2>/dev/null || echo "N/A")
VPC_ID=$(terraform output -raw vpc_id 2>/dev/null || echo "N/A")
S3_BUCKET=$(terraform output -raw s3_bucket_name 2>/dev/null || echo "N/A")
ALB_DNS=$(kubectl get ingress spark-app-ingress -n spark-jobs -o jsonpath='{.status.loadBalancer.ingress[0].hostname}' 2>/dev/null || echo "Still creating...")

echo "Cluster Name: $CLUSTER_NAME"
echo "VPC ID: $VPC_ID"
echo "S3 Bucket: $S3_BUCKET"
echo ""
echo "Application URL: http://$ALB_DNS"
echo ""
echo "=========================================="
echo "         NEXT STEPS"
echo "=========================================="
echo ""
echo "1. Test health endpoint:"
echo "   curl http://$ALB_DNS/health"
echo ""
echo "2. Open in browser:"
echo "   http://$ALB_DNS"
echo ""
echo "3. View pods:"
echo "   kubectl get pods -n spark-jobs"
echo ""
echo "4. View logs:"
echo "   kubectl logs -f -l app=spark-app -n spark-jobs"
echo ""
echo "5. Check S3 output:"
echo "   aws s3 ls s3://$S3_BUCKET/output/"
echo ""
echo "=========================================="

# Save info to file
cat > deployment-info.txt << EOF
Spark on EKS Deployment Information
====================================

Deployed: $(date)

Cluster Name: $CLUSTER_NAME
VPC ID: $VPC_ID
S3 Bucket: $S3_BUCKET
Application URL: http://$ALB_DNS

Quick Commands:
---------------
Configure kubectl: aws eks update-kubeconfig --region $AWS_REGION --name $CLUSTER_NAME
View pods: kubectl get pods -n spark-jobs
View logs: kubectl logs -f -l app=spark-app -n spark-jobs
Test health: curl http://$ALB_DNS/health
Execute job: curl -X POST http://$ALB_DNS/execute
Check S3: aws s3 ls s3://$S3_BUCKET/output/

Cleanup:
--------
terraform destroy -auto-approve
EOF

print_status "Deployment information saved to deployment-info.txt"

print_status "🎉 All done! Your Spark on EKS cluster is ready!"