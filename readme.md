# Spark on AWS EKS Auto Mode - Terraform Project

## 🎯 Project Overview

This Terraform project deploys a complete **Apache Spark job execution platform** on AWS Kubernetes (EKS) with Auto Mode. Users can trigger Spark jobs through a web interface accessed via an Application Load Balancer (ALB).

### What This Project Does

The infrastructure processes CSV files stored in S3:
1. **Input**: Reads `raw.csv` from S3 bucket
2. **Processing**: 
   - Drops the `country` column
   - Converts `birthday` column to `age` column
3. **Output**: Saves processed data as `processed_at_DD_MM_YY_HH_MM_SS.csv`

## 🏗️ Architecture

```
Internet → ALB (Public) → Worker Nodes (Private) → S3 Bucket
                              ↓
                         EKS Cluster
```

### Key Components

- **VPC**: Isolated network with public and private subnets
- **EKS Cluster**: Managed Kubernetes with Auto Mode
- **Worker Nodes**: 2x t2.micro EC2 instances in private subnets
- **Application Load Balancer**: Entry point for user requests
- **S3 Bucket**: Storage for input/output CSV files
- **Security Groups**: Restricted access (ALB → Workers only)

## 📁 File Descriptions

### Terraform Configuration Files

| File | Purpose | Key Resources |
|------|---------|---------------|
| `main.tf` | Main infrastructure configuration | VPC, EKS cluster, ALB, S3, IAM roles, Security Groups |
| `variables.tf` | Input variable definitions | AWS region, instance types, memory settings |
| `outputs.tf` | Output values after deployment | ALB URL, S3 bucket name, kubectl config command |
| `kubernetes.tf` | Kubernetes resources | Deployments, Services, ConfigMaps, Target Group Bindings |

### Application Scripts

| File | Purpose | Technology |
|------|---------|------------|
| `scripts/spark_job.py` | Spark job for CSV processing | PySpark |
| `scripts/web_server.py` | Web interface for triggering jobs | Flask |

## 🚀 Quick Start

### Prerequisites
- AWS CLI installed and configured
- Terraform >= 1.0
- kubectl installed
- Active AWS account with appropriate permissions

### Deploy in 3 Steps

```bash
# 1. Initialize Terraform
terraform init

# 2. Deploy infrastructure
terraform deploy

# 3 . delete infrastructure
terraform delete