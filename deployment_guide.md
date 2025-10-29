# Spark on EKS Auto Mode - Deployment Guide

## 📋 Table of Contents
1. [Prerequisites](#prerequisites)
2. [Project Structure](#project-structure)
3. [Initial Setup](#initial-setup)
4. [Deployment Steps](#deployment-steps)
5. [Verification](#verification)
6. [Using the Application](#using-the-application)
7. [Monitoring and Troubleshooting](#monitoring-and-troubleshooting)
8. [Cleanup](#cleanup)
9. [Cost Optimization Tips](#cost-optimization-tips)

---

## Prerequisites

### Required Tools
Before starting, ensure you have the following tools installed:

1. **AWS CLI** (version 2.x or higher)
   ```bash
   # Install AWS CLI
   curl "https://awscli.amazonaws.com/awscli-exe-linux-x86_64.zip" -o "awscliv2.zip"
   unzip awscliv2.zip
   sudo ./aws/install
   
   # Verify installation
   aws --version
   ```

2. **Terraform** (version 1.0 or higher)
   ```bash
   # Install Terraform
   wget https://releases.hashicorp.com/terraform/1.6.0/terraform_1.6.0_linux_amd64.zip
   unzip terraform_1.6.0_linux_amd64.zip
   sudo mv terraform /usr/local/bin/
   
   # Verify installation
   terraform --version
   ```

3. **kubectl** (Kubernetes CLI)
   ```bash
   # Install kubectl
   curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"
   chmod +x kubectl
   sudo mv kubectl /usr/local/bin/
   
   # Verify installation
   kubectl version --client
   ```

4. **AWS Account with appropriate permissions**
   - IAM permissions to create VPC, EKS, EC2, S3, IAM roles
   - Configured AWS credentials

### Configure AWS Credentials
```bash
# Configure AWS CLI with your credentials
aws configure

# Enter the following when prompted:
# AWS Access Key ID: YOUR_ACCESS_KEY
# AWS Secret Access Key: YOUR_SECRET_KEY
# Default region name: us-east-1 (or your preferred region)
# Default output format: json
```

### Verify AWS Configuration
```bash
# Test AWS credentials
aws sts get-caller-identity

# Should return your account details
```

---

## Project Structure

Create the following directory structure:

```
spark-eks-terraform/
├── main.tf                 # Main infrastructure configuration
├── variables.tf            # Variable definitions
├── outputs.tf             # Output values
├── kubernetes.tf          # Kubernetes resources
├── terraform.tfvars       # Variable values (optional)
├── scripts/
│   ├── spark_job.py      # Spark job script
│   └── web_server.py     # Flask web server
└── README.md             # This file
```

---

## Initial Setup

### Step 1: Create Project Directory
```bash
# Create project directory
mkdir -p spark-eks-terraform/scripts
cd spark-eks-terraform
```

### Step 2: Create Terraform Files
Copy all the Terraform files provided:
- `main.tf`
- `variables.tf`
- `outputs.tf`
- `kubernetes.tf`

### Step 3: Create Script Files
Copy the script files to the `scripts/` directory:
- `scripts/spark_job.py`
- `scripts/web_server.py`

### Step 4: Create terraform.tfvars (Optional)
If you want to customize variables, create a `terraform.tfvars` file:

```hcl
# terraform.tfvars
aws_region   = "us-east-1"
project_name = "spark-eks-auto"
environment  = "dev"
cluster_name = "spark-cluster"

# Customize if needed
# vpc_cidr = "10.0.0.0/16"
# spark_executor_memory = "512m"
```

---

## Deployment Steps

### Step 1: Initialize Terraform
```bash
# Initialize Terraform (downloads providers and modules)
terraform init

# Expected output:
# Terraform has been successfully initialized!
```

### Step 2: Validate Configuration
```bash
# Validate Terraform configuration
terraform validate

# Expected output:
# Success! The configuration is valid.
```

### Step 3: Review Deployment Plan
```bash
# Generate and review the deployment plan
terraform plan

# This shows what resources will be created
# Review carefully before proceeding
```

### Step 4: Deploy Infrastructure
```bash
# Apply the Terraform configuration
terraform apply

# When prompted, type 'yes' to confirm
# This will take approximately 15-20 minutes
```

**What happens during deployment:**
- ✅ VPC with public and private subnets
- ✅ NAT Gateway for private subnet internet access
- ✅ EKS cluster with Auto Mode
- ✅ 2 worker nodes (t2.micro instances)
- ✅ Security groups with restricted access
- ✅ Application Load Balancer (ALB)
- ✅ S3 bucket with sample CSV file
- ✅ IAM roles and policies
- ✅ Kubernetes deployments and services

### Step 5: Save Important Outputs
```bash
# After successful deployment, save the outputs
terraform output > deployment-outputs.txt

# View the ALB URL
terraform output alb_url

# View the S3 bucket name
terraform output s3_bucket_name
```

### Step 6: Configure kubectl
```bash
# Configure kubectl to access the EKS cluster
aws eks update-kubeconfig --region us-east-1 --name spark-cluster

# Verify connection
kubectl get nodes

# Should show 2 nodes in Ready state
```

---

## Verification

### Check Infrastructure Status

1. **Verify EKS Cluster**
   ```bash
   # Check cluster status
   aws eks describe-cluster --name spark-cluster --region us-east-1 --query 'cluster.status'
   
   # Should return "ACTIVE"
   ```

2. **Verify Worker Nodes**
   ```bash
   # List nodes
   kubectl get nodes
   
   # Check node details
   kubectl describe nodes
   ```

3. **Verify Pods**
   ```bash
   # Check pods in spark-jobs namespace
   kubectl get pods -n spark-jobs
   
   # Should show 2 pods in Running state
   ```

4. **Check Services**
   ```bash
   # List services
   kubectl get svc -n spark-jobs
   
   # Check service details
   kubectl describe svc spark-app-service -n spark-jobs
   ```

5. **Verify Load Balancer**
   ```bash
   # Get ALB DNS name
   terraform output alb_dns_name
   
   # Check ALB status
   aws elbv2 describe-load-balancers --region us-east-1 --query 'LoadBalancers[?contains(LoadBalancerName, `spark`)].State.Code'
   ```

6. **Verify S3 Bucket**
   ```bash
   # List S3 buckets
   aws s3 ls | grep spark
   
   # Check raw.csv file
   S3_BUCKET=$(terraform output -raw s3_bucket_name)
   aws s3 ls s3://$S3_BUCKET/input/
   ```

---

## Using the Application

### Access the Web Interface

1. **Get the ALB URL**
   ```bash
   # Get the ALB DNS name
   ALB_URL=$(terraform output -raw alb_url)
   echo "Access the application at: $ALB_URL"
   ```

2. **Open in Browser**
   - Open your web browser
   - Navigate to the ALB URL: `http://<alb-dns-name>`
   - You should see the "Spark Job Executor" page

3. **Execute Spark Job**
   - Click the "Execute Spark Job" button
   - Wait for the job to complete (typically 30-60 seconds)
   - View the results showing the processed file location

### Alternative: Use curl

```bash
# Trigger job via curl
curl -X POST http://<alb-dns-name>/execute

# Check health endpoint
curl http://<alb-dns-name>/health

# List processed files
curl http://<alb-dns-name>/list-files
```

### Verify Output in S3

```bash
# List processed files
S3_BUCKET=$(terraform output -raw s3_bucket_name)
aws s3 ls s3://$S3_BUCKET/output/

# Download a processed file
aws s3 cp s3://$S3_BUCKET/output/processed_at_<timestamp>.csv ./output.csv

# View the processed file
cat output.csv
```

**Expected Output:**
- The `country` column should be removed
- The `birthday` column should be replaced with `age` column
- Data should be in CSV format with header

---

## Monitoring and Troubleshooting

### View Application Logs

```bash
# Get pod names
kubectl get pods -n spark-jobs

# View logs from a specific pod
kubectl logs <pod-name> -n spark-jobs

# Follow logs in real-time
kubectl logs -f <pod-name> -n spark-jobs

# View logs from all pods
kubectl logs -l app=spark-app -n spark-jobs --all-containers=true
```

### Debug Pod Issues

```bash
# Describe pod to see events
kubectl describe pod <pod-name> -n spark-jobs

# Check pod resource usage
kubectl top pods -n spark-jobs

# Get shell access to pod
kubectl exec -it <pod-name> -n spark-jobs -- /bin/bash
```

### Check ALB Target Health

```bash
# Get target group ARN
TG_ARN=$(aws elbv2 describe-target-groups --region us-east-1 --query 'TargetGroups[?contains(TargetGroupName, `spark`)].TargetGroupArn' --output text)

# Check target health
aws elbv2 describe-target-health --target-group-arn $TG_ARN --region us-east-1
```

### Common Issues and Solutions

1. **Pods not starting**
   ```bash
   # Check pod events
   kubectl get events -n spark-jobs --sort-by='.lastTimestamp'
   
   # Check if images are pulled
   kubectl describe pod <pod-name> -n spark-jobs | grep -A 5 Events
   ```

2. **ALB returning 503 errors**
   ```bash
   # Check if pods are ready
   kubectl get pods -n spark-jobs
   
   # Verify target group health
   aws elbv2 describe-target-health --target-group-arn $TG_ARN
   ```

3. **S3 access issues**
   ```bash
   # Verify IAM role has S3 permissions
   aws iam get-role-policy --role-name <node-role-name> --policy-name spark-eks-auto-eks-s3-policy
   
   # Test S3 access from pod
   kubectl exec -it <pod-name> -n spark-jobs -- aws s3 ls s3://$S3_BUCKET/
   ```

### View Infrastructure in AWS Console

1. **EKS Cluster**: AWS Console → EKS → Clusters → spark-cluster
2. **EC2 Instances**: AWS Console → EC2 → Instances (filter by cluster name)
3. **Load Balancer**: AWS Console → EC2 → Load Balancers
4. **S3 Bucket**: AWS Console → S3 → Buckets
5. **CloudWatch Logs**: AWS Console → CloudWatch → Log groups

---

## Cleanup

### Remove All Resources

**⚠️ Warning:** This will delete all resources created by Terraform, including the S3 bucket and all data.

```bash
# Step 1: Destroy Kubernetes resources first (optional but recommended)
kubectl delete namespace spark-jobs

# Step 2: Destroy all Terraform-managed resources
terraform destroy

# When prompted, type 'yes' to confirm

# This will take approximately 10-15 minutes
```

### Verify Cleanup

```bash
# Check if EKS cluster is deleted
aws eks list-clusters --region us-east-1

# Check if S3 bucket is deleted
aws s3 ls | grep spark

# Check if VPC is deleted
aws ec2 describe-vpcs --region us-east-1 --filters "Name=tag:Project,Values=spark-eks-auto"
```

### Manual Cleanup (if needed)

If `terraform destroy` fails:

```bash
# 1. Delete load balancers manually
aws elbv2 delete-load-balancer --load-balancer-arn <arn>

# 2. Delete target groups
aws elbv2 delete-target-group --target-group-arn <arn>

# 3. Delete EKS cluster
aws eks delete-cluster --name spark-cluster --region us-east-1

# 4. Wait for cluster deletion
aws eks wait cluster-deleted --name spark-cluster --region us-east-1

# 5. Delete node groups
aws eks delete-nodegroup --cluster-name spark-cluster --nodegroup-name <nodegroup-name> --region us-east-1

# 6. Retry terraform destroy
terraform destroy
```

---

## Cost Optimization Tips

### Estimated Monthly Costs
Based on us-east-1 pricing (as of 2024):

| Resource | Type | Quantity | Monthly Cost |
|----------|------|----------|--------------|
| EKS Cluster | Control Plane | 1 | $73 |
| EC2 Instances | t2.micro | 2 | $16 |
| NAT Gateway | Standard | 1 | $32 |
| ALB | Application LB | 1 | $16 |
| S3 | Storage + Requests | Minimal | $1-5 |
| Data Transfer | Outbound | Minimal | $1-5 |
| **Total** | | | **~$140-150/month** |

### Cost Reduction Strategies

1. **Stop/Start When Not in Use**
   ```bash
   # Stop worker nodes (scale to 0)
   kubectl scale deployment spark-app --replicas=0 -n spark-jobs
   
   # Or delete node group when not needed
   aws eks delete-nodegroup --cluster-name spark-cluster --nodegroup-name spark-eks-auto-workers
   ```

2. **Use Spot Instances** (Modify main.tf)
   ```hcl
   capacity_type = "SPOT"  # Change from "ON_DEMAND"
   ```

3. **Reduce NAT Gateway Costs**
   - Use VPC endpoints for S3 and ECR instead of NAT Gateway

4. **Delete Cluster When Not in Use**
   ```bash
   terraform destroy
   # Redeploy when needed with: terraform apply
   ```

5. **Use Fargate Instead of EC2** (for lower, variable workloads)
   - Modify to use EKS Fargate profiles

---

## Additional Commands

### Useful kubectl Commands

```bash
# Get all resources in namespace
kubectl get all -n spark-jobs

# Watch pod status in real-time
kubectl get pods -n spark-jobs -w

# Port-forward to access service directly
kubectl port-forward svc/spark-app-service 8080:8080 -n spark-jobs

# Get pod resource usage
kubectl top pods -n spark-jobs

# View cluster information
kubectl cluster-info

# Get configmaps
kubectl get configmaps -n spark-jobs

# Describe configmap
kubectl describe configmap spark-job-script -n spark-jobs
```

### Useful AWS CLI Commands

```bash
# List all EKS clusters
aws eks list-clusters --region us-east-1

# Describe node group
aws eks describe-nodegroup --cluster-name spark-cluster --nodegroup-name spark-eks-auto-workers --region us-east-1

# List S3 objects
aws s3 ls s3://$(terraform output -raw s3_bucket_name)/ --recursive

# View CloudWatch logs
aws logs tail /aws/eks/spark-cluster/cluster --follow

# Get ALB metrics
aws cloudwatch get-metric-statistics \
  --namespace AWS/ApplicationELB \
  --metric-name RequestCount \
  --dimensions Name=LoadBalancer,Value=<alb-id> \
  --start-time 2024-01-01T00:00:00Z \
  --end-time 2024-01-02T00:00:00Z \
  --period 3600 \
  --statistics Sum
```

---

## Support and Documentation

### Official Documentation
- **Terraform AWS Provider**: https://registry.terraform.io/providers/hashicorp/aws
- **EKS Documentation**: https://docs.aws.amazon.com/eks/
- **Kubernetes Documentation**: https://kubernetes.io/docs/
- **Apache Spark**: https://spark.apache.org/docs/latest/

### Troubleshooting Resources
- Check Terraform logs: `TF_LOG=DEBUG terraform apply`
- Check AWS CloudTrail for API calls
- Review EKS cluster logs in CloudWatch

---

## Summary

This deployment creates a complete, production-ready Spark job execution environment on AWS EKS with:
- ✅ Secure network architecture (private subnets for workers)
- ✅ Load balancer for external access
- ✅ Automatic scaling with EKS Auto Mode
- ✅ Cost-optimized resources (t2.micro instances)
- ✅ S3 integration for data storage
- ✅ Web interface for easy job triggering
- ✅ Comprehensive monitoring and logging

**Total deployment time**: ~20 minutes  
**Total cleanup time**: ~15 minutes  
**Estimated monthly cost**: ~$140-150 (can be reduced with optimization)

---

## Quick Reference

### Essential Commands
```bash
# Deploy
terraform init && terraform apply

# Configure kubectl
aws eks update-kubeconfig --region us-east-1 --name spark-cluster

# Get ALB URL
terraform output alb_url

# View logs
kubectl logs -l app=spark-app -n spark-jobs

# Cleanup
terraform destroy
```

### Important URLs
- **Application**: http://[ALB-DNS-NAME]
- **Health Check**: http://[ALB-DNS-NAME]/health
- **API Endpoint**: http://[ALB-DNS-NAME]/execute

---

**Need Help?** Check the troubleshooting section or review AWS CloudWatch logs for detailed error messages.