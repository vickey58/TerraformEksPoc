# kubernetes/main.tf - COMPLETE FIXED VERSION with Ivy cache fix

terraform {
  required_version = ">= 1.0"
  
  required_providers {
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.23"
    }
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

variable "aws_region" {
  type    = string
  default = "us-east-1"
}

variable "cluster_name" {
  type = string
}

variable "s3_bucket_name" {
  type = string
}

variable "node_role_arn" {
  type = string
}

# Get EKS cluster info
data "aws_eks_cluster" "main" {
  name = var.cluster_name
}

data "aws_eks_cluster_auth" "main" {
  name = var.cluster_name
}

provider "aws" {
  region = var.aws_region
}

provider "kubernetes" {
  host                   = data.aws_eks_cluster.main.endpoint
  cluster_ca_certificate = base64decode(data.aws_eks_cluster.main.certificate_authority[0].data)
  token                  = data.aws_eks_cluster_auth.main.token
}

# Namespace
resource "kubernetes_namespace" "spark" {
  metadata {
    name = "spark-jobs"
  }
}

# Service Account
resource "kubernetes_service_account" "spark" {
  metadata {
    name      = "spark-sa"
    namespace = kubernetes_namespace.spark.metadata[0].name
    annotations = {
      "eks.amazonaws.com/role-arn" = var.spark_sa_role_arn
    }
  }
}

# ConfigMap with Spark job script
resource "kubernetes_config_map" "spark_script" {
  metadata {
    name      = "spark-job-script"
    namespace = kubernetes_namespace.spark.metadata[0].name
  }

  data = {
    "spark_job.py" = file("${path.module}/../scripts/spark_job.py")
  }
}

# CronJob template (suspend=true, triggered manually via kubectl)
resource "kubernetes_cron_job_v1" "spark_job" {
  metadata {
    name      = "spark-csv-processor"
    namespace = kubernetes_namespace.spark.metadata[0].name
    labels = {
      app = "spark-job"
    }
  }

  spec {
    schedule = "0 0 * * *"
    suspend  = true

    concurrency_policy            = "Allow"
    successful_jobs_history_limit = 3
    failed_jobs_history_limit     = 3

    job_template {
      metadata {
        labels = {
          app = "spark-job"
        }
      }

      spec {
        backoff_limit           = 4
        active_deadline_seconds = 1800

        template {
          metadata {
            labels = {
              app     = "spark-job"
              version = "1.0"
            }
          }

          spec {
            service_account_name = kubernetes_service_account.spark.metadata[0].name
            restart_policy       = "OnFailure"

            container {
              name  = "spark"
              image = "apache/spark:3.5.0"
              
              command = ["/bin/bash", "-c"]
              
              args = [
                <<-EOT
                set -e
                
                echo "=========================================="
                echo "Starting Spark Job"
                echo "Time: $$(date)"
                echo "=========================================="
                
                echo ""
                echo "Setting up Ivy cache directory..."
                mkdir -p /tmp/.ivy2/cache
                mkdir -p /tmp/.ivy2/jars
                export IVY_CACHE_DIR=/tmp/.ivy2/cache
                
                echo "Environment:"
                echo "  AWS_REGION: $$AWS_REGION"
                echo "  S3_BUCKET: $$S3_BUCKET"
                echo "  SPARK_HOME: $$SPARK_HOME"
                echo "  IVY_CACHE_DIR: $$IVY_CACHE_DIR"
                
                echo ""
                echo "Checking script files..."
                ls -la /app/
                
                if [ ! -f /app/spark_job.py ]; then
                    echo "ERROR: spark_job.py not found!"
                    exit 1
                fi
                
                echo ""
                echo "Python version:"
                python3 --version
                
                echo ""
                echo "Java version:"
                java -version 2>&1 | head -3
                
                echo ""
                echo "Spark version:"
                /opt/spark/bin/spark-submit --version 2>&1 | head -5
                
                echo ""
                echo "=========================================="
                echo "Submitting Spark job..."
                echo "=========================================="
                
                /opt/spark/bin/spark-submit \
                  --master local[1] \
                  --driver-memory 512m \
                  --executor-memory 512m \
                  --conf spark.driver.maxResultSize=256m \
                  --conf spark.sql.shuffle.partitions=2 \
                  --conf spark.jars.ivy=/tmp/.ivy2 \
                  --conf spark.hadoop.fs.s3a.impl=org.apache.hadoop.fs.s3a.S3AFileSystem \
                  --conf spark.hadoop.fs.s3a.aws.credentials.provider=com.amazonaws.auth.WebIdentityTokenCredentialsProvider \
                  --packages org.apache.hadoop:hadoop-aws:3.3.4,com.amazonaws:aws-java-sdk-bundle:1.12.367 \
                  /app/spark_job.py \
                  "$${S3_BUCKET}"
                
                EXIT_CODE=$$?
                
                echo ""
                echo "=========================================="
                if [ $$EXIT_CODE -eq 0 ]; then
                  echo "✓ Job completed successfully!"
                  echo "Check output: aws s3 ls s3://$$S3_BUCKET/output/"
                else
                  echo "✗ Job failed with exit code: $$EXIT_CODE"
                fi
                echo "=========================================="
                
                exit $$EXIT_CODE
                EOT
              ]

              resources {
                limits = {
                  cpu    = "2000m"
                  memory = "2Gi"
                }
                requests = {
                  cpu    = "1000m"
                  memory = "1Gi"
                }
              }

              env {
                name  = "AWS_REGION"
                value = var.aws_region
              }

              env {
                name  = "S3_BUCKET"
                value = var.s3_bucket_name
              }

              env {
                name  = "SPARK_HOME"
                value = "/opt/spark"
              }

              env {
                name  = "PYSPARK_PYTHON"
                value = "python3"
              }

              volume_mount {
                name       = "spark-script"
                mount_path = "/app"
                read_only  = true
              }
            }

            volume {
              name = "spark-script"
              config_map {
                name         = kubernetes_config_map.spark_script.metadata[0].name
                default_mode = "0755"
              }
            }
          }
        }
      }
    }
  }
}

# ConfigMap for trigger script
resource "kubernetes_config_map" "trigger_script" {
  metadata {
    name      = "trigger-script"
    namespace = kubernetes_namespace.spark.metadata[0].name
  }

  data = {
    "trigger.sh" = <<-EOT
      #!/bin/bash
      NAMESPACE="${kubernetes_namespace.spark.metadata[0].name}"
      CRONJOB="${kubernetes_cron_job_v1.spark_job.metadata[0].name}"
      JOB_NAME="$$CRONJOB-$$(date +%s)"
      
      echo "=========================================="
      echo "Triggering Spark Job"
      echo "Time: $$(date)"
      echo "Job Name: $$JOB_NAME"
      echo "=========================================="
      
      kubectl create job $$JOB_NAME \
        --from=cronjob/$$CRONJOB \
        -n $$NAMESPACE
      
      echo ""
      echo "✓ Job created successfully!"
      echo ""
      echo "Monitor job:"
      echo "  kubectl get jobs -n $$NAMESPACE"
      echo "  kubectl get jobs $$JOB_NAME -n $$NAMESPACE -w"
      echo ""
      echo "View logs:"
      echo "  kubectl logs -n $$NAMESPACE -l app=spark-job --tail=100"
      echo "  kubectl logs -n $$NAMESPACE job/$$JOB_NAME"
      echo ""
      echo "Check output:"
      echo "  aws s3 ls s3://${var.s3_bucket_name}/output/"
      echo ""
    EOT
  }
}

# Create trigger script locally
resource "local_file" "trigger_script_local" {
  content = <<-EOT
    #!/bin/bash
    
    NAMESPACE="${kubernetes_namespace.spark.metadata[0].name}"
    CRONJOB="${kubernetes_cron_job_v1.spark_job.metadata[0].name}"
    JOB_NAME="$$CRONJOB-$$(date +%s)"
    
    echo "=========================================="
    echo "🚀 Triggering Spark Job"
    echo "=========================================="
    echo "Time: $$(date)"
    echo "Cluster: ${var.cluster_name}"
    echo "Namespace: $$NAMESPACE"
    echo "Job: $$JOB_NAME"
    echo ""
    
    kubectl create job $$JOB_NAME \
      --from=cronjob/$$CRONJOB \
      -n $$NAMESPACE
    
    echo ""
    echo "✅ Job created successfully!"
    echo ""
    echo "📊 Monitor Progress:"
    echo "-------------------"
    echo "Watch jobs:  kubectl get jobs -n $$NAMESPACE -w"
    echo "View logs:   kubectl logs -n $$NAMESPACE -l app=spark-job -f"
    echo "Get pods:    kubectl get pods -n $$NAMESPACE -l app=spark-job"
    echo ""
    echo "📦 Check Output:"
    echo "---------------"
    echo "List files:  aws s3 ls s3://${var.s3_bucket_name}/output/"
    echo "Download:    aws s3 cp s3://${var.s3_bucket_name}/output/<filename> ."
    echo ""
    echo "🧹 Cleanup:"
    echo "----------"
    echo "Delete job:  kubectl delete job $$JOB_NAME -n $$NAMESPACE"
    echo "Delete all:  kubectl delete jobs -n $$NAMESPACE --all"
    echo ""
  EOT
  
  filename        = "${path.module}/../trigger-spark-job.sh"
  file_permission = "0755"
}

# Outputs
output "trigger_command" {
  description = "Command to trigger Spark job"
  value       = "./trigger-spark-job.sh"
}

output "manual_trigger_command" {
  description = "Manual kubectl command to trigger job"
  value       = "kubectl create job spark-job-$$(date +%s) --from=cronjob/${kubernetes_cron_job_v1.spark_job.metadata[0].name} -n ${kubernetes_namespace.spark.metadata[0].name}"
}

output "watch_jobs_command" {
  description = "Command to watch jobs"
  value       = "kubectl get jobs -n ${kubernetes_namespace.spark.metadata[0].name} -w"
}

output "view_logs_command" {
  description = "Command to view job logs"
  value       = "kubectl logs -n ${kubernetes_namespace.spark.metadata[0].name} -l app=spark-job -f"
}

output "check_s3_command" {
  description = "Command to check S3 output"
  value       = "aws s3 ls s3://${var.s3_bucket_name}/output/"
}

output "cleanup_command" {
  description = "Command to cleanup completed jobs"
  value       = "kubectl delete jobs -n ${kubernetes_namespace.spark.metadata[0].name} --field-selector status.successful=1"
}

output "namespace" {
  description = "Kubernetes namespace"
  value       = kubernetes_namespace.spark.metadata[0].name
}

output "cronjob_name" {
  description = "CronJob name"
  value       = kubernetes_cron_job_v1.spark_job.metadata[0].name
}

output "s3_bucket" {
  description = "S3 bucket name"
  value       = var.s3_bucket_name
}
variable "spark_sa_role_arn" {
  type        = string
  description = "IAM role ARN for Spark ServiceAccount"
}