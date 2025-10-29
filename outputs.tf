# outputs.tf - Infrastructure outputs

output "vpc_id" {
  description = "ID of the VPC"
  value       = module.vpc.vpc_id
}

output "eks_cluster_endpoint" {
  description = "Endpoint for EKS cluster"
  value       = aws_eks_cluster.main.endpoint
}

output "eks_cluster_name" {
  description = "Name of the EKS cluster"
  value       = aws_eks_cluster.main.name
}

output "s3_bucket_name" {
  description = "Name of the S3 bucket for Spark data"
  value       = aws_s3_bucket.spark_data.id
}

output "s3_bucket_arn" {
  description = "ARN of the S3 bucket"
  value       = aws_s3_bucket.spark_data.arn
}

output "aws_region" {
  description = "AWS region"
  value       = var.aws_region
}

output "lb_controller_role_arn" {
  description = "IAM role ARN for AWS Load Balancer Controller"
  value       = aws_iam_role.aws_load_balancer_controller.arn
}

output "node_role_arn" {
  description = "IAM role ARN for EKS nodes"
  value       = aws_iam_role.eks_nodes.arn
}

output "spark_sa_role_arn" {
  description = "IAM role ARN for Spark ServiceAccount"
  value       = aws_iam_role.spark_sa.arn
}

output "configure_kubectl" {
  description = "Command to configure kubectl"
  value       = "aws eks update-kubeconfig --region ${var.aws_region} --name ${aws_eks_cluster.main.name}"
}

output "next_steps" {
  description = "Next steps after infrastructure deployment"
  value       = <<-EOT
    
    Infrastructure deployed successfully!
    
    Next steps:
    1. Configure kubectl:
       ${local_file.kubeconfig_setup.filename}
       
    2. Deploy Kubernetes resources:
       cd kubernetes
       terraform init
       terraform apply \
         -var="cluster_name=${aws_eks_cluster.main.name}" \
         -var="s3_bucket_name=${aws_s3_bucket.spark_data.id}" \
         -var="lb_controller_role_arn=${aws_iam_role.aws_load_balancer_controller.arn}" \
         -var="node_role_arn=${aws_iam_role.eks_nodes.arn}" \
         -var="aws_region=${var.aws_region}"
  EOT
}